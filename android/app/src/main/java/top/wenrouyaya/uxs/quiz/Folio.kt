package top.wenrouyaya.uxs.quiz

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.arrayValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.isNull
import top.wenrouyaya.uxs.core.longValue
import top.wenrouyaya.uxs.core.objectValue
import top.wenrouyaya.uxs.core.stringValue

/** Port of ios/uXueScript/Quiz/Folio.swift (src-tauri core/quiz/{folio,payload}.rs). */
data class QuestionImage(val marker: String, val url: String)

data class QuestionData(
    val id: String,
    val kind: String,
    val stem: String,
    val options: List<String>,
    val blankCount: Int?,
)

data class Question(val data: QuestionData, val images: List<QuestionImage>)

data class Passage(val text: String, val images: List<QuestionImage>)

sealed class Entry {
    data class Section(val title: String, val passage: Passage?, val entries: List<Entry>) : Entry()
    data class Item(val question: Question) : Entry()
}

data class FolioContext(val course: String? = null, val chapter: String? = null, val title: String? = null) {
    /** skip_serializing_if = "Option::is_none" on every field. */
    fun json(): JsonObject {
        val map = LinkedHashMap<String, JsonElement>()
        course?.let { map["course"] = JsonPrimitive(it) }
        chapter?.let { map["chapter"] = JsonPrimitive(it) }
        title?.let { map["title"] = JsonPrimitive(it) }
        return JsonObject(map)
    }
}

data class Folio(val entries: List<Entry>, val font: ByteArray?, val context: FolioContext) {
    val questionCount: Int get() = count(entries)

    override fun equals(other: Any?): Boolean =
        other is Folio && entries == other.entries && context == other.context &&
            (font?.contentEquals(other.font ?: ByteArray(0)) ?: (other.font == null))

    override fun hashCode(): Int = entries.hashCode() * 31 + context.hashCode()

    companion object {
        fun count(entries: List<Entry>): Int = entries.sumOf {
            when (it) {
                is Entry.Item -> 1
                is Entry.Section -> count(it.entries)
            }
        }
    }
}

data class AnswerItem(val index: String, val explanation: String, val content: String) {
    fun json(): JsonObject = Js.obj(
        "index" to JsonPrimitive(index),
        "explanation" to JsonPrimitive(explanation),
        "content" to JsonPrimitive(content),
    )
}

open class QuizError(message: String) : Exception(message)

/** Answer JSON / completeness failures; only these trigger the per-batch retry. */
class AnswerError(val detail: String) : QuizError("答案格式错误: $detail")

/** Decoding follows serde: missing required fields are errors, `#[serde(default)]` fields optional. */
object FolioDecoder {
    fun decodeFolio(json: JsonElement?): Folio {
        val obj = json.objectValue ?: throw QuizError("payload 必须是对象")
        val entriesJson = obj["entries"].arrayValue ?: throw QuizError("payload 缺少 entries")
        val entries = entriesJson.map(::decodeEntry)
        var font: ByteArray? = null
        val fontJson = obj["font"]
        if (!fontJson.isNull) {
            val items = fontJson.arrayValue ?: throw QuizError("font 必须是字节数组")
            font = ByteArray(items.size) { i ->
                val v = items[i].longValue ?: throw QuizError("font 字节无效")
                if (v < 0 || v > 255) throw QuizError("font 字节无效")
                v.toInt().toByte()
            }
        }
        val ctx = obj["context"].objectValue
        val context = if (ctx != null) FolioContext(ctx["course"].stringValue, ctx["chapter"].stringValue, ctx["title"].stringValue) else FolioContext()
        return Folio(entries, font, context)
    }

    fun decodeEntry(json: JsonElement): Entry {
        val type = json["type"].stringValue
        val data = json["data"]
        if (type == null || data == null) throw QuizError("条目缺少 type 或 data")
        return when (type) {
            "question" -> Entry.Item(decodeQuestion(data))
            "section" -> {
                val title = data["title"].stringValue ?: throw QuizError("篇缺少 title")
                val entries = data["entries"].arrayValue ?: throw QuizError("篇缺少 entries")
                var passage: Passage? = null
                val p = data["passage"]
                if (!p.isNull) {
                    val text = p["text"].stringValue
                    val images = p["images"].arrayValue
                    if (text == null || images == null) throw QuizError("材料缺少 text 或 images")
                    passage = Passage(text, images.map(::decodeImage))
                }
                Entry.Section(title, passage, entries.map(::decodeEntry))
            }
            else -> throw QuizError("未知条目类型 $type")
        }
    }

    fun decodeQuestion(json: JsonElement): Question {
        val id = json["id"].stringValue
        val kind = json["kind"].stringValue
        val stem = json["stem"].stringValue
        val optionsJson = json["options"].arrayValue
        if (id == null || kind == null || stem == null || optionsJson == null) throw QuizError("题目缺少 id、kind、stem 或 options")
        val options = optionsJson.map { it.stringValue ?: throw QuizError("选项必须是字符串") }
        var blankCount: Int? = null
        val blank = json["blank_count"]
        if (!blank.isNull) {
            val v = blank.longValue
            if (v == null || v < 0 || v > Int.MAX_VALUE) throw QuizError("blank_count 无效")
            blankCount = v.toInt()
        }
        val images = (json["images"].arrayValue ?: emptyList()).map(::decodeImage)
        return Question(QuestionData(id, kind, stem, options, blankCount), images)
    }

    fun decodeImage(json: JsonElement): QuestionImage {
        val marker = json["marker"].stringValue
        val url = json["url"].stringValue
        if (marker == null || url == null) throw QuizError("图片缺少 marker 或 url")
        return QuestionImage(marker, url)
    }
}
