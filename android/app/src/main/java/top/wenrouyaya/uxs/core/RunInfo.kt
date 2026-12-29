package top.wenrouyaya.uxs.core

/**
 * Android 1.0 (4): small pure pieces of the run information shown on 「进度」 and in the log.
 */

/** 作业 「已答 n 题 · 还差 m 题」 from work.js's `[uxs:fillProgress] {type, filled, total, webview}` log line. */
data class FillProgress(val filled: Int, val total: Int) {
    val text: String
        get() = if (total > 0) "已答 $filled 题 · 还差 ${maxOf(0, total - filled)} 题" else "已答 $filled 题"

    companion object {
        const val PREFIX = "[uxs:fillProgress]"
        /** Android 1.0 Alpha 4: chapter / other task page fill progress from questions/page.js. */
        const val AUTO_PREFIX = "[uxs:autoFill]"

        /** Parses the line; [label] must match the webview label when the line names one. */
        fun parse(message: String, label: String?): FillProgress? {
            val prefix: String
            val kind: String
            when {
                message.startsWith(PREFIX) -> { prefix = PREFIX; kind = "fillProgress" }
                message.startsWith(AUTO_PREFIX) -> { prefix = AUTO_PREFIX; kind = "autoFill" }
                else -> return null
            }
            val json = try { Js.parse(message.removePrefix(prefix).trim()) } catch (_: Exception) { return null }
            if (json["type"].stringValue != kind) return null
            val webview = json["webview"].stringValue
            if (label != null && !webview.isNullOrEmpty() && webview != label) return null
            val filled = json["filled"].intValue ?: return null
            val total = json["total"].intValue ?: 0
            if (filled < 0 || total < 0) return null
            return FillProgress(if (total > 0) minOf(filled, total) else filled, total)
        }

        /** Monotonic within one page: a smaller count of the same page is ignored. */
        fun merge(old: FillProgress?, next: FillProgress): FillProgress =
            if (old != null && old.total == next.total && next.filled < old.filled) old else next
    }
}

/**
 * 运行小结 (iOS Welcome/RunSummary.swift, simplified): what one run did, from the app's own counts.
 * `skips` = webview ERROR lines with 「自动跳过」 during the run (stuck = the ones with 「超时」).
 */
data class RunTally(val chapters: Int = 0, val questions: Int = 0, val skips: Int = 0, val stuck: Int = 0) {
    enum class Kind { ERROR, STUCK }

    companion object {
        fun classify(message: String): Kind? {
            if (!message.contains("自动跳过")) return null
            return if (message.contains("超时")) Kind.STUCK else Kind.ERROR
        }
    }

    fun noting(message: String): RunTally = when (classify(message)) {
        Kind.ERROR -> copy(skips = skips + 1)
        Kind.STUCK -> copy(stuck = stuck + 1)
        null -> this
    }

    /** 「完成 · 用时 12 分 · 完成 3 章 · 自动答题 20 道 · 跳过 1 处」. */
    fun summary(ending: String, durationMs: Long): String {
        val parts = mutableListOf(ending, "用时 ${AccountDailyStats.durationText(durationMs / 1000.0)}")
        if (chapters > 0) parts.add("完成 $chapters 章")
        if (questions > 0) parts.add("自动答题 $questions 道")
        if (skips > 0) parts.add("跳过 $skips 处")
        if (stuck > 0) parts.add("卡住跳过 $stuck 处")
        return parts.joinToString(" · ")
    }
}

/** 视频 「约 N 分钟看完」 at the current 倍速. */
object VideoText {
    fun remaining(current: Int, duration: Int, rate: Double): String? {
        if (duration <= 0 || current >= duration) return null
        val r = if (rate.isFinite() && rate > 0) rate else 1.0
        val seconds = (duration - current) / r
        val minutes = Math.ceil(seconds / 60.0).toInt()
        return if (minutes <= 1) "约 1 分钟看完" else "约 $minutes 分钟看完"
    }
}
