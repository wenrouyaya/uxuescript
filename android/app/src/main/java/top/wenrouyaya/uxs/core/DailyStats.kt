package top.wenrouyaya.uxs.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Calendar
import java.util.TimeZone

/**
 * Android 1.0 (4): 「今日学习」 (port of ios Welcome/DailyStats.swift). Per account and local day:
 * study time (seconds the account was 运行中), chapters completed, questions answered automatically,
 * plus where the account was last seen (「上次停在」). Built only from the app's own state. Pure.
 */
data class LastPosition(val course: String, val chapter: String, val completed: Int, val total: Int, val updatedAt: Long)

data class AccountDailyStats(
    val day: String,
    val studySeconds: Double = 0.0,
    val chapters: Int = 0,
    val questions: Int = 0,
    val last: LastPosition? = null,
) {
    companion object {
        /** Gaps longer than this between two samples are not counted (process or page was stopped). */
        const val MAX_SAMPLE_GAP_MS = 60_000L

        fun dayKey(timeMs: Long, zone: TimeZone = TimeZone.getDefault()): String {
            val c = Calendar.getInstance(zone).apply { timeInMillis = timeMs }
            return String.format(java.util.Locale.ROOT, "%04d-%02d-%02d", c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH))
        }

        fun startOfDay(timeMs: Long, zone: TimeZone = TimeZone.getDefault()): Long {
            val c = Calendar.getInstance(zone).apply {
                timeInMillis = timeMs
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            return c.timeInMillis
        }

        /** "1 时 42 分" / "42 分" / "0 分". */
        fun durationText(seconds: Double): String {
            val minutes = maxOf(0, (seconds / 60).toInt())
            return if (minutes >= 60) "${minutes / 60} 时 ${minutes % 60} 分" else "$minutes 分"
        }

        /** Chapters newly finished between two tracker readings: only a rise within the same list. */
        fun chapterDelta(oldCompleted: Int, oldTotal: Int, newCompleted: Int, newTotal: Int): Int =
            if (oldTotal <= 0 || oldTotal != newTotal || newCompleted <= oldCompleted) 0 else newCompleted - oldCompleted
    }

    /** Counters as of [nowMs]: zeros (last position kept) once the stored day has passed. */
    fun current(nowMs: Long, zone: TimeZone = TimeZone.getDefault()): AccountDailyStats {
        val today = dayKey(nowMs, zone)
        return if (today == day) this else AccountDailyStats(today, last = last)
    }

    /** Adds the running time between two samples (gap capped at 60 s; only the part after midnight). */
    fun addStudy(startMs: Long, endMs: Long, zone: TimeZone = TimeZone.getDefault()): AccountDailyStats {
        if (endMs <= startMs) return this
        val rolled = current(endMs, zone)
        var from = maxOf(startMs, endMs - MAX_SAMPLE_GAP_MS)
        val midnight = startOfDay(endMs, zone)
        if (from < midnight) from = midnight
        val seconds = (endMs - from) / 1000.0
        return if (seconds > 0) rolled.copy(studySeconds = rolled.studySeconds + seconds) else rolled
    }

    fun addChapters(count: Int, nowMs: Long, zone: TimeZone = TimeZone.getDefault()): AccountDailyStats =
        if (count <= 0) this else current(nowMs, zone).let { it.copy(chapters = it.chapters + count) }

    fun addQuestions(count: Int, nowMs: Long, zone: TimeZone = TimeZone.getDefault()): AccountDailyStats =
        if (count <= 0) this else current(nowMs, zone).let { it.copy(questions = it.questions + count) }

    /** 「上次停在」: course + chapter; missing parts keep the old values of the same course. */
    fun withLast(course: String?, chapterTitle: String, completed: Int, total: Int, nowMs: Long): AccountDailyStats {
        val name = course?.trim() ?: ""
        if (name.isEmpty() && chapterTitle.isEmpty() && total <= 0) return this
        val old = last
        val sameCourse = name.isEmpty() || old?.course == name
        return copy(
            last = LastPosition(
                course = name.ifEmpty { old?.course ?: "" },
                chapter = if (chapterTitle.isEmpty() && sameCourse) old?.chapter ?: "" else chapterTitle,
                completed = if (total > 0) completed else if (sameCourse) old?.completed ?: 0 else 0,
                total = if (total > 0) total else if (sameCourse) old?.total ?: 0 else 0,
                updatedAt = nowMs,
            ),
        )
    }

    fun json(): JsonObject = Js.obj(
        "day" to JsonPrimitive(day),
        "studySeconds" to JsonPrimitive(studySeconds),
        "chapters" to JsonPrimitive(chapters),
        "questions" to JsonPrimitive(questions),
        "last" to (last?.let {
            Js.obj(
                "course" to JsonPrimitive(it.course),
                "chapter" to JsonPrimitive(it.chapter),
                "completed" to JsonPrimitive(it.completed),
                "total" to JsonPrimitive(it.total),
                "updatedAt" to JsonPrimitive(it.updatedAt),
            )
        } ?: JsonNull),
    )
}

object DailyStatsCodec {
    fun encode(stats: Map<String, AccountDailyStats>): String = JsonObject(stats.mapValues { it.value.json() }).toString()

    fun decode(text: String?): Map<String, AccountDailyStats> {
        val root = try { text?.let { Js.parse(it) } as? JsonObject } catch (_: Exception) { null } ?: return emptyMap()
        val out = LinkedHashMap<String, AccountDailyStats>()
        for ((id, value) in root) {
            val day = value["day"].stringValue ?: continue
            val last: JsonElement? = value["last"]
            out[id] = AccountDailyStats(
                day = day,
                studySeconds = value["studySeconds"].doubleValue?.takeIf { it.isFinite() && it >= 0 } ?: 0.0,
                chapters = maxOf(0, value["chapters"].intValue ?: 0),
                questions = maxOf(0, value["questions"].intValue ?: 0),
                last = if (last.isNull) null else LastPosition(
                    course = last["course"].stringValue ?: "",
                    chapter = last["chapter"].stringValue ?: "",
                    completed = last["completed"].intValue ?: 0,
                    total = last["total"].intValue ?: 0,
                    updatedAt = last["updatedAt"].longValue ?: 0L,
                ),
            )
        }
        return out
    }
}
