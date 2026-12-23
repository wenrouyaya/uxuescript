package top.wenrouyaya.uxs.core

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

enum class LogLevel(val raw: Int, val label: String) {
    TRACE(1, "TRACE"), DEBUG(2, "DEBUG"), INFO(3, "INFO"), WARN(4, "WARN"), ERROR(5, "ERROR");

    companion object {
        fun of(raw: Int): LogLevel = entries.firstOrNull { it.raw == raw } ?: INFO
        fun named(name: String): LogLevel = when (name.uppercase(Locale.ROOT)) {
            "TRACE" -> TRACE
            "DEBUG" -> DEBUG
            "WARN" -> WARN
            "ERROR" -> ERROR
            else -> INFO
        }
    }
}

data class LogEntry(val id: Long, val time: Long, val level: LogLevel, val target: String, val message: String) {
    fun line(): String = "[${AppLog.format(time)} ${level.label} $target] $message"
}

/**
 * Port of ios/uXueScript/Core/Logger.swift: an in-memory ring for the 日志 page plus an optional
 * file sink (set by the Android app). Every line goes through [Privacy.redact] first: phone
 * numbers, ID-card numbers and long digit runs (student / work numbers) never reach the log.
 */
object AppLog {
    private const val MAX_ENTRIES = 3000
    private val lock = Any()
    private var nextId = 0L
    private var minimum = LogLevel.INFO
    private val ring = ArrayDeque<LogEntry>()

    /** Called (on any thread) with each new entry; the app forwards it to the UI and the file. */
    @Volatile var sink: ((LogEntry) -> Unit)? = null

    fun setMinimumLevel(name: String) {
        synchronized(lock) { minimum = LogLevel.named(name) }
    }

    /** `webview` lines are always kept, like the desktop logger (webview target at Trace). */
    fun log(level: LogLevel, message: String, target: String = "uxs") {
        val entry: LogEntry
        synchronized(lock) {
            if (target != "webview" && level.raw < minimum.raw) return
            nextId += 1
            entry = LogEntry(nextId, System.currentTimeMillis(), level, target, Privacy.redact(message))
            ring.addLast(entry)
            while (ring.size > MAX_ENTRIES) ring.removeFirst()
        }
        sink?.invoke(entry)
    }

    fun snapshot(): List<LogEntry> = synchronized(lock) { ring.toList() }

    fun clear() = synchronized(lock) { ring.clear() }

    fun format(time: Long): String =
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.ROOT).format(Date(time))
}

fun logTrace(message: String) = AppLog.log(LogLevel.TRACE, message)
fun logDebug(message: String) = AppLog.log(LogLevel.DEBUG, message)
fun logInfo(message: String) = AppLog.log(LogLevel.INFO, message)
fun logWarn(message: String) = AppLog.log(LogLevel.WARN, message)
fun logError(message: String) = AppLog.log(LogLevel.ERROR, message)

/** Masks personal numbers before anything is logged or shown. */
object Privacy {
    private val idCard = Regex("(?<![0-9])[1-9][0-9]{16}[0-9Xx](?![0-9])")
    private val phone = Regex("(?<![0-9])1[3-9][0-9]{9}(?![0-9])")
    private val longDigits = Regex("(?<![0-9A-Za-z_\\-=/.])[0-9]{8,}(?![0-9])")
    private val sensitiveQuery = Regex("([?&](?:uname|phone|mobile|tel|name|realname|studentnum|stuno|sno|uid|userid|puid|_uid|fid)=)[^&#\\s]*", RegexOption.IGNORE_CASE)

    fun redact(text: String): String {
        if (text.isEmpty()) return text
        var out = sensitiveQuery.replace(text) { it.groupValues[1] + "***" }
        out = idCard.replace(out, "[已隐藏证件号]")
        out = phone.replace(out, "[已隐藏手机号]")
        out = longDigits.replace(out) { m -> "*".repeat(m.value.length.coerceAtMost(8)) }
        return out
    }
}
