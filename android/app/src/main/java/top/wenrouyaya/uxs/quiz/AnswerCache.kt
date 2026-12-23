package top.wenrouyaya.uxs.quiz

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.doubleValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.intValue
import top.wenrouyaya.uxs.core.objectValue
import top.wenrouyaya.uxs.core.stringValue
import java.io.File
import java.security.MessageDigest

/**
 * Port of ios/uXueScript/Quiz/AnswerCache.swift 「本地答案缓存」: answers that passed the self-check
 * are kept on this device under SHA-256 of 题型 + 题干 + 选项 + 空数 + material text. Questions with
 * pictures are never cached. Only the answer text is stored.
 */
class AnswerCache(private val file: File?) {
    companion object {
        const val LIMIT = 5000
        const val CACHED_EXPLANATION = "本机答案缓存"
        @Volatile var shared: AnswerCache = AnswerCache(null)

        fun normalize(text: String): String = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

        fun sha256(text: String): String =
            MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }

        fun key(question: Question, materials: List<Passage>): String? {
            if (question.images.isNotEmpty() || materials.any { it.images.isNotEmpty() }) return null
            val data = question.data
            val stem = normalize(data.stem)
            if (stem.isEmpty()) return null
            val parts = listOf(
                "uxs-answer-v1", normalize(data.kind), stem,
                data.options.joinToString("\u0002") { normalize(it) },
                data.blankCount?.toString() ?: "-",
                materials.joinToString("\u0002") { normalize(it.text) },
            )
            return sha256(parts.joinToString("\u0001"))
        }

        fun split(folio: Folio, lookup: (String) -> String?): Split {
            val hits = mutableListOf<AnswerItem>()
            val keys = LinkedHashMap<String, String>()
            var remaining = 0
            fun walk(entries: List<Entry>, materials: List<Passage>): List<Entry> {
                val kept = mutableListOf<Entry>()
                for (entry in entries) {
                    when (entry) {
                        is Entry.Item -> {
                            val key = key(entry.question, materials)
                            if (key != null) {
                                val answer = lookup(key)
                                if (!answer.isNullOrEmpty()) {
                                    hits.add(AnswerItem(entry.question.data.id, CACHED_EXPLANATION, answer))
                                    continue
                                }
                                keys[entry.question.data.id] = key
                            }
                            remaining += 1
                            kept.add(entry)
                        }
                        is Entry.Section -> {
                            val chain = materials + listOfNotNull(entry.passage)
                            val inner = walk(entry.entries, chain)
                            if (inner.isNotEmpty()) kept.add(entry.copy(entries = inner))
                        }
                    }
                }
                return kept
            }
            val entries = walk(folio.entries, emptyList())
            return Split(Folio(entries, folio.font, folio.context), hits, keys, remaining)
        }
    }

    data class Split(val remaining: Folio, val hits: List<AnswerItem>, val keys: Map<String, String>, val remainingQuestions: Int)

    private data class Item(val a: String, val t: Double)

    @Volatile var enabled: Boolean = true
    private val lock = Any()
    private var items: MutableMap<String, Item>? = null

    val count: Int get() = synchronized(lock) { loadLocked().size }

    fun split(folio: Folio): Split {
        val snapshot = synchronized(lock) { HashMap(loadLocked()) }
        return split(folio) { snapshot[it]?.a }
    }

    fun store(answers: List<AnswerItem>, keys: Map<String, String>, now: Long = System.currentTimeMillis()): Int {
        val pairs = answers.mapNotNull { a ->
            val content = a.content.trim()
            val key = keys[a.index]
            if (key == null || content.isEmpty()) null else key to content
        }
        if (pairs.isEmpty()) return 0
        synchronized(lock) {
            val stored = loadLocked()
            for ((k, v) in pairs) stored[k] = Item(v, now / 1000.0)
            if (stored.size > LIMIT) {
                stored.entries.sortedBy { it.value.t }.take(stored.size - LIMIT).map { it.key }.forEach { stored.remove(it) }
            }
            saveLocked(stored)
        }
        return pairs.size
    }

    fun clear() = synchronized(lock) {
        items = HashMap()
        file?.delete()
    }

    private fun loadLocked(): MutableMap<String, Item> {
        items?.let { return it }
        val loaded = HashMap<String, Item>()
        try {
            if (file != null && file.exists()) {
                val root = Js.parse(file.readText())
                if (root["v"].intValue == 1) {
                    root["items"].objectValue?.forEach { (k, v) ->
                        val a = v["a"].stringValue
                        if (a != null) loaded[k] = Item(a, v["t"].doubleValue ?: 0.0)
                    }
                }
            }
        } catch (_: Exception) {
        }
        items = loaded
        return loaded
    }

    private fun saveLocked(stored: Map<String, Item>) {
        val target = file ?: return
        try {
            target.parentFile?.mkdirs()
            val json = Js.obj(
                "v" to JsonPrimitive(1),
                "items" to JsonObject(stored.mapValues { Js.obj("a" to JsonPrimitive(it.value.a), "t" to JsonPrimitive(it.value.t)) }),
            )
            val tmp = File(target.path + ".tmp")
            tmp.writeText(json.toString())
            tmp.renameTo(target)
        } catch (_: Exception) {
        }
    }
}
