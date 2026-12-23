package top.wenrouyaya.uxs.quiz

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.Js

/** Port of ios/uXueScript/Quiz/Batch.swift (llm/batch.rs). */
data class ScopedQuestion(val question: Question, val passages: List<String>)

data class Material(val id: String, val title: String, val text: String, val images: List<QuestionImage>) {
    /** MaterialData through serde_json::Value (sorted keys: id, text, title). */
    fun json(): JsonObject = Js.obj("id" to JsonPrimitive(id), "text" to JsonPrimitive(text), "title" to JsonPrimitive(title))
}

data class Batch(val context: FolioContext, val materials: List<Material>, val questions: List<ScopedQuestion>) {
    val firstId: String get() = questions.firstOrNull()?.question?.data?.id ?: ""
    val lastId: String get() = questions.lastOrNull()?.question?.data?.id ?: ""
}

object Batcher {
    private class Leaf(val question: Question, val passages: List<Pair<String, Entry.Section>>)

    private fun collect(entries: List<Entry>, path: String, passages: List<Pair<String, Entry.Section>>, leaves: MutableList<Leaf>) {
        entries.forEachIndexed { index, entry ->
            when (entry) {
                is Entry.Item -> leaves.add(Leaf(entry.question, passages))
                is Entry.Section -> {
                    val id = "$path.${index + 1}"
                    val ancestors = if (entry.passage != null) passages + (id to entry) else passages
                    collect(entry.entries, id, ancestors, leaves)
                }
            }
        }
    }

    private fun validate(leaves: List<Leaf>) {
        if (leaves.isEmpty()) throw QuizError("接收到空的题目列表")
        val ids = HashSet<String>()
        for (leaf in leaves) {
            val data = leaf.question.data
            if (!ids.add(data.id)) throw QuizError("题号 ${data.id} 重复")
            if (data.kind.contains("填空") || data.kind.contains("分录")) {
                if ((data.blankCount ?: 0) < 1) throw QuizError("${data.kind} ${data.id} 缺少有效空数")
            }
        }
    }

    private fun samePassages(a: Leaf, b: Leaf): Boolean =
        a.passages.size == b.passages.size && a.passages.zip(b.passages).all { (l, r) -> l.first == r.first }

    private fun assemble(leaves: List<Leaf>, context: FolioContext): Batch {
        val materials = mutableListOf<Material>()
        leaves.firstOrNull()?.passages?.forEach { (id, section) ->
            val passage = section.passage ?: return@forEach
            materials.add(Material(id, section.title, passage.text, passage.images))
        }
        return Batch(context, materials, leaves.map { leaf -> ScopedQuestion(leaf.question, leaf.passages.map { it.first }) })
    }

    fun prepare(folio: Folio, size: Int): List<Batch> {
        val leaves = mutableListOf<Leaf>()
        collect(folio.entries, "p", emptyList(), leaves)
        validate(leaves)
        val chunk = maxOf(1, size)
        val batches = mutableListOf<Batch>()
        var groupStart = 0
        while (groupStart < leaves.size) {
            var groupEnd = groupStart + 1
            while (groupEnd < leaves.size && samePassages(leaves[groupEnd - 1], leaves[groupEnd])) groupEnd++
            var start = groupStart
            while (start < groupEnd) {
                val end = minOf(start + chunk, groupEnd)
                batches.add(assemble(leaves.subList(start, end), folio.context))
                start = end
            }
            groupStart = groupEnd
        }
        return batches
    }
}
