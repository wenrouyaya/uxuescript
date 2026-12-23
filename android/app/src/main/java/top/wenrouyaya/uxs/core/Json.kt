package top.wenrouyaya.uxs.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** Small helpers over kotlinx JsonElement, mirroring ios/uXueScript/Core/JSON.swift accessors. */
object Js {
    val parser: Json = Json { isLenient = false; ignoreUnknownKeys = true }

    fun parse(text: String): JsonElement = parser.parseToJsonElement(text)

    fun str(value: String): JsonPrimitive = JsonPrimitive(value)

    /** JSON literal of a string, safe to splice into JavaScript source. */
    fun literal(value: String): String = JsonPrimitive(value).toString()

    fun obj(vararg pairs: Pair<String, JsonElement>): JsonObject = JsonObject(mapOf(*pairs))

    fun arr(items: List<JsonElement>): JsonArray = JsonArray(items)

    /** Compact JSON with object keys sorted by UTF-8 bytes, like serde_json without preserve_order. */
    fun sorted(element: JsonElement): String = sortKeys(element).toString()

    private fun sortKeys(element: JsonElement): JsonElement = when (element) {
        is JsonObject -> JsonObject(
            element.entries.sortedWith { a, b -> compareUtf8(a.key, b.key) }
                .associateTo(LinkedHashMap()) { it.key to sortKeys(it.value) }
        )
        is JsonArray -> JsonArray(element.map { sortKeys(it) })
        else -> element
    }

    private fun compareUtf8(a: String, b: String): Int {
        val x = a.toByteArray(Charsets.UTF_8)
        val y = b.toByteArray(Charsets.UTF_8)
        for (i in 0 until minOf(x.size, y.size)) {
            val c = (x[i].toInt() and 0xff) - (y[i].toInt() and 0xff)
            if (c != 0) return c
        }
        return x.size - y.size
    }
}

operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)

val JsonElement?.isNull: Boolean get() = this == null || this is JsonNull

val JsonElement?.stringValue: String?
    get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

val JsonElement?.longValue: Long?
    get() {
        val p = this as? JsonPrimitive ?: return null
        if (p.isString) return null
        p.longOrNull?.let { return it }
        val d = p.doubleOrNull ?: return null
        return if (d.isFinite() && d == Math.floor(d)) d.toLong() else null
    }

val JsonElement?.intValue: Int?
    get() = longValue?.let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) it.toInt() else null }

val JsonElement?.doubleValue: Double?
    get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull

val JsonElement?.boolValue: Boolean?
    get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull

val JsonElement?.arrayValue: List<JsonElement>? get() = this as? JsonArray

val JsonElement?.objectValue: Map<String, JsonElement>? get() = this as? JsonObject

/** RFC 6901 pointer ("/choices/0/message/content"). */
fun JsonElement?.pointer(path: String): JsonElement? {
    if (path.isEmpty()) return this
    var current: JsonElement? = this
    for (raw in path.removePrefix("/").split("/")) {
        val token = raw.replace("~1", "/").replace("~0", "~")
        current = when (current) {
            is JsonObject -> current[token]
            is JsonArray -> token.toIntOrNull()?.let { current.getOrNull(it) }
            else -> null
        }
        if (current == null) return null
    }
    return current
}
