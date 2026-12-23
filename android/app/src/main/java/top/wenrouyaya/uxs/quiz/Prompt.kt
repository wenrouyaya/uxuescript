package top.wenrouyaya.uxs.quiz

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.arrayValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.stringValue

/** Port of ios/uXueScript/Quiz/Prompt.swift (llm/prompt.rs, answers.rs). */
data class PromptImage(val owner: String, val marker: String, val mime: String, val base64: String) {
    val dataUrl: String get() = "data:$mime;base64,$base64"
}

sealed class PromptPart {
    data class Text(val text: String) : PromptPart()
    data class Image(val image: PromptImage) : PromptPart()
}

data class Prompt(val system: String, val parts: List<PromptPart>)

object PromptBuilder {
    val rules = listOf(
        "单选" to "single", "多选" to "multiple", "判断" to "judgment", "填空" to "completion",
        "分录" to "entry", "简答" to "short", "论述" to "essay", "计算" to "calculation",
        "翻译" to "translation", "连线" to "matching",
    )

    private fun ruleText(file: String): String =
        Resources.text("Prompts/$file.txt") ?: throw QuizError("缺少内置提示词 $file.txt")

    fun instructions(batch: Batch): String {
        for (item in batch.questions) {
            val kind = item.question.data.kind
            if (rules.none { kind.contains(it.first) }) throw QuizError("题号 ${item.question.data.id} 的题型 $kind 尚未支持")
        }
        val text = StringBuilder(ruleText("common"))
        for ((kind, file) in rules) {
            if (batch.questions.any { it.question.data.kind.contains(kind) }) {
                text.append("\n\n").append(ruleText(file))
            }
        }
        return text.toString()
    }

    fun questionJson(item: ScopedQuestion): JsonElement {
        val data = item.question.data
        return Js.obj(
            "id" to JsonPrimitive(data.id),
            "kind" to JsonPrimitive(data.kind),
            "stem" to JsonPrimitive(data.stem),
            "options" to Js.arr(data.options.map { JsonPrimitive(it) }),
            "blank_count" to (data.blankCount?.let { JsonPrimitive(it) } ?: JsonNull),
            "passages" to Js.arr(item.passages.map { JsonPrimitive(it) }),
        )
    }

    private fun appendImages(parts: MutableList<PromptPart>, images: List<PromptImage>) {
        for (image in images) {
            parts.add(PromptPart.Text("${image.owner} 的 [${image.marker}]"))
            parts.add(PromptPart.Image(image))
        }
    }

    fun assemble(batch: Batch, images: List<PromptImage>, system: String): Prompt {
        val parts = mutableListOf<PromptPart>()
        val context = batch.context.json()
        if (context.isNotEmpty()) parts.add(PromptPart.Text(Js.sorted(Js.obj("context" to context))))
        var cursor = 0
        for (material in batch.materials) {
            parts.add(PromptPart.Text(Js.sorted(Js.obj("passage" to material.json()))))
            val end = minOf(images.size, cursor + material.images.size)
            appendImages(parts, images.subList(cursor, end))
            cursor = end
        }
        parts.add(PromptPart.Text(Js.sorted(Js.obj("questions" to Js.arr(batch.questions.map(::questionJson))))))
        appendImages(parts, images.subList(minOf(cursor, images.size), images.size))
        return Prompt(system, parts)
    }

    fun sources(batch: Batch): List<Pair<String, List<QuestionImage>>> =
        batch.materials.map { "材料 ${it.id}" to it.images } +
            batch.questions.map { "题号 ${it.question.data.id}" to it.question.images }

    /** A batch with its pictures loaded, minus the questions whose pictures could not be read. */
    data class Prepared(val batch: Batch, val prompt: Prompt?, val skipped: List<Pair<String, String>>)

    suspend fun prepare(batch: Batch, fetch: suspend (String) -> Pair<String, ByteArray> = ImageDownloader::download): Prepared {
        val system = instructions(batch)
        val loaded = MediaLoader.loadEach(sources(batch), fetch)
        val materialCount = batch.materials.size
        val materialFailure = loaded.failed.keys.filter { it < materialCount }.minOrNull()
        if (materialFailure != null) {
            val reason = loaded.failed.getValue(materialFailure)
            return Prepared(batch, null, batch.questions.map { it.question.data.id to reason })
        }
        val skipped = mutableListOf<Pair<String, String>>()
        val kept = mutableListOf<ScopedQuestion>()
        batch.questions.forEachIndexed { offset, item ->
            val reason = loaded.failed[materialCount + offset]
            if (reason != null) skipped.add(item.question.data.id to reason) else kept.add(item)
        }
        val keptBatch = batch.copy(questions = kept)
        if (kept.isEmpty()) return Prepared(keptBatch, null, skipped)
        val keptSystem = if (skipped.isEmpty()) system else instructions(keptBatch)
        return Prepared(keptBatch, assemble(keptBatch, loaded.images, keptSystem), skipped)
    }

    /** The reply as a list (a bare array or {"answers": [...]}); format errors throw [AnswerError]. */
    fun parseAnswerList(content: String): List<AnswerItem> {
        val parsed = try { Js.parse(content) } catch (e: Exception) {
            throw AnswerError("JSON 解析失败: ${e.message ?: "无效 JSON"}")
        }
        val list = parsed.arrayValue ?: parsed["answers"].arrayValue
            ?: throw AnswerError("JSON 解析失败: data did not match any variant of untagged enum Output")
        return list.map { item ->
            val index = item["index"].stringValue
            val explanation = item["explanation"].stringValue
            val text = item["content"].stringValue
            if (index == null || explanation == null || text == null) {
                throw AnswerError("JSON 解析失败: data did not match any variant of untagged enum Output")
            }
            AnswerItem(index, explanation, text)
        }
    }
}
