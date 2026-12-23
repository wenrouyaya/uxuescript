package top.wenrouyaya.uxs.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Android 1.0 (4): 「学习总览」 (port of ios Welcome/StudyOverview.swift, default off). Model + parsing,
 * unit-tested. The data is read only when the user taps 「刷新」, by a separate hidden WebView that uses
 * the account's own profile (cookies); the course WebView is never touched. Only course / homework /
 * exam names, progress, deadlines and statuses are read — never the user's name, 学号 or phone.
 * UNVERIFIED on a device (same addresses / selectors as iOS, from public read-only tools).
 */
enum class OverviewKind(val raw: String, val title: String) {
    COURSE("course", "课程"), HOMEWORK("homework", "作业"), EXAM("exam", "考试");

    companion object {
        fun of(raw: String?): OverviewKind? = entries.firstOrNull { it.raw == raw }
    }
}

data class OverviewItem(
    val kind: OverviewKind,
    val name: String,
    val course: String?,
    val progress: Double?,
    val deadline: String?,
    val status: String,
) {
    val key: String get() = "${kind.raw}|${course ?: ""}|$name|${deadline ?: ""}"
}

data class OverviewSnapshot(val items: List<OverviewItem>, val updatedAt: Long, val skipped: Int = 0) {
    fun items(kind: OverviewKind): List<OverviewItem> = items.filter { it.kind == kind }
}

data class OverviewCourseRef(val courseId: String, val classId: String, val cpi: String, val name: String)

object StudyOverviewParse {
    const val MAX_COURSES = 15

    private fun text(e: JsonElement?): String = (e as? JsonPrimitive)?.content?.takeIf { e !is JsonNull } ?: ""

    fun isId(text: String): Boolean = text.isNotEmpty() && text.all { it.isDigit() }

    /** mycourse/backclazzdata?view=json&rss=1 → courses (retired classes left out). */
    fun courses(json: String): List<OverviewCourseRef> {
        val root = try { Js.parse(json) } catch (_: Exception) { return emptyList() }
        val channels = root["channelList"].arrayValue ?: return emptyList()
        val result = mutableListOf<OverviewCourseRef>()
        for (channel in channels) {
            val content = channel["content"] as? JsonObject ?: continue
            if (content["isretire"].intValue == 1) continue
            val classId = text(content["id"])
            val cpi = text(content["cpi"] ?: channel["cpi"])
            val list = content["course"]["data"].arrayValue ?: continue
            for (entry in list) {
                val id = text(entry["id"])
                val name = (entry["name"].stringValue ?: "").trim()
                if (!isId(id) || !isId(classId) || name.isEmpty()) continue
                result.add(OverviewCourseRef(id, classId, if (isId(cpi)) cpi else "", name))
            }
        }
        return result.take(MAX_COURSES)
    }

    private val progressPattern = Regex("已完成任务点[:：]?\\s*(\\d+)\\s*/\\s*(\\d+)")

    /** 「已完成任务点: 12/40」 → 0.3. */
    fun progress(text: String): Double? {
        val m = progressPattern.find(text) ?: return null
        val done = m.groupValues[1].toIntOrNull() ?: return null
        val total = m.groupValues[2].toIntOrNull() ?: return null
        if (total <= 0) return null
        return minOf(1.0, done.toDouble() / total)
    }

    fun homeworkOpen(status: String): Boolean = status.contains("未交") || status.contains("未完成") || status.contains("待重做")

    fun examOpen(status: String): Boolean {
        val done = listOf("已完成", "待批阅", "已结束", "已过期", "已批阅", "已交")
        return status.isNotEmpty() && done.none { status.contains(it) }
    }

    fun clean(text: String?): String = (text ?: "").split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

    /** Rows `{ok, rows: [{title, status, time}]}` from the read script → open items of [kind]. */
    fun rows(json: String, kind: OverviewKind, course: String): List<OverviewItem>? {
        val root = try { Js.parse(json) } catch (_: Exception) { return null }
        if (root["ok"].boolValue != true) return null
        val rows = root["rows"].arrayValue ?: return null
        val items = mutableListOf<OverviewItem>()
        for (row in rows) {
            val title = clean(row["title"].stringValue)
            val status = clean(row["status"].stringValue)
            if (title.isEmpty()) continue
            val open = if (kind == OverviewKind.HOMEWORK) homeworkOpen(status) else examOpen(status)
            if (!open) continue
            val time = clean(row["time"].stringValue)
            items.add(OverviewItem(kind, title.take(80), course, null, time.takeIf { it.isNotEmpty() }?.take(40), status.take(20)))
        }
        return items
    }

    fun updatedText(updatedAt: Long, nowMs: Long): String {
        val minutes = ((nowMs - updatedAt) / 60_000).toInt()
        return when {
            minutes < 1 -> "刚刚更新"
            minutes < 60 -> "$minutes 分钟前更新"
            minutes < 60 * 24 -> "${minutes / 60} 小时前更新"
            else -> "${minutes / 60 / 24} 天前更新"
        }
    }
}

object StudyOverviewCodec {
    fun encode(map: Map<String, OverviewSnapshot>): String = JsonObject(map.mapValues { (_, s) ->
        Js.obj(
            "updatedAt" to JsonPrimitive(s.updatedAt),
            "skipped" to JsonPrimitive(s.skipped),
            "items" to JsonArray(s.items.map { item ->
                Js.obj(
                    "kind" to JsonPrimitive(item.kind.raw),
                    "name" to JsonPrimitive(item.name),
                    "course" to (item.course?.let { JsonPrimitive(it) } ?: JsonNull),
                    "progress" to (item.progress?.let { JsonPrimitive(it) } ?: JsonNull),
                    "deadline" to (item.deadline?.let { JsonPrimitive(it) } ?: JsonNull),
                    "status" to JsonPrimitive(item.status),
                )
            }),
        )
    }).toString()

    fun decode(text: String?): Map<String, OverviewSnapshot> {
        val root = try { text?.let { Js.parse(it) } as? JsonObject } catch (_: Exception) { null } ?: return emptyMap()
        val out = LinkedHashMap<String, OverviewSnapshot>()
        for ((id, value) in root) {
            val items = (value["items"].arrayValue ?: emptyList()).mapNotNull { e ->
                val kind = OverviewKind.of(e["kind"].stringValue) ?: return@mapNotNull null
                val name = e["name"].stringValue ?: return@mapNotNull null
                OverviewItem(kind, name, e["course"].stringValue, e["progress"].doubleValue, e["deadline"].stringValue, e["status"].stringValue ?: "")
            }
            out[id] = OverviewSnapshot(items, value["updatedAt"].longValue ?: 0L, value["skipped"].intValue ?: 0)
        }
        return out
    }
}

/** Read-only scripts of the overview reader (try/catch; list rows only — never names / 学号 / phone). */
object StudyOverviewScripts {
    const val COURSES_URL = "https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1"

    fun middleUrl(c: OverviewCourseRef) =
        "https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=${c.courseId}&clazzid=${c.classId}&vc=1&cpi=${c.cpi}&ismooc2=1&v=2"

    fun workUrl(c: OverviewCourseRef, enc: String) =
        "https://mooc1.chaoxing.com/mooc-ans/mooc2/work/list?courseId=${c.courseId}&classId=${c.classId}&cpi=${c.cpi}&ut=s&enc=${java.net.URLEncoder.encode(enc, "UTF-8")}"

    fun examUrl(c: OverviewCourseRef, enc: String) =
        "https://mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list?courseid=${c.courseId}&clazzid=${c.classId}&cpi=${c.cpi}&ut=s&enc=${java.net.URLEncoder.encode(enc, "UTF-8")}"

    const val BODY = "(function () { try { return document.body ? document.body.innerText : ''; } catch (e) { return ''; } })()"

    const val MIDDLE = """(function () { try {
  function v(id) { var el = document.getElementById(id); return el && el.value ? String(el.value) : ""; }
  var m = (document.body ? document.body.innerText : "").match(/已完成任务点[:：]?\s*\d+\s*\/\s*\d+/);
  return JSON.stringify({ ok: true, workEnc: v("workEnc"), examEnc: v("examEnc"), text: m ? m[0] : "" });
} catch (e) { return JSON.stringify({ ok: false }); } })()"""

    const val WORK = """(function () { try {
  var rows = [];
  document.querySelectorAll('li[onclick*="goTask"]').forEach(function (li) {
    var label = li.getAttribute("aria-label") || "";
    var parts = label.split(" ; ");
    var title = parts[0] || (li.querySelector(".overHidden2, .fl") || {}).textContent || "";
    var status = parts.length > 1 ? parts[parts.length - 1] : ((li.querySelector(".status") || {}).textContent || "");
    var time = (li.querySelector(".time, .toTime, .fr") || {}).textContent || "";
    rows.push({ title: String(title), status: String(status), time: String(time) });
  });
  return JSON.stringify({ ok: true, rows: rows });
} catch (e) { return JSON.stringify({ ok: false }); } })()"""

    const val EXAM = """(function () { try {
  var rows = [];
  document.querySelectorAll("li").forEach(function (li) {
    var t = li.querySelector(".right-content .overHidden2");
    if (!t) return;
    var s = li.querySelector(".right-content .status");
    var time = li.querySelector(".time, .span_tip");
    rows.push({ title: t.textContent || "", status: s ? s.textContent || "" : "", time: time ? time.textContent || "" : "" });
  });
  return JSON.stringify({ ok: true, rows: rows });
} catch (e) { return JSON.stringify({ ok: false }); } })()"""
}
