package top.wenrouyaya.uxs.core

/**
 * Android 1.0 Alpha 4: one live AI run shown in the native 「AI 进行中」 panel.
 * Every AI call (章节测验 / 作业 / 考试 / 讨论 / 手动作答 / DeepSeek 网页版) keeps its own trace on
 * its account session, so switching accounts never mixes thinking text or progress.
 */
data class AiTrace(
    val active: Boolean = false,
    val manual: Boolean = false,
    val scope: String = "",
    val stage: String = "",
    val source: String = "",
    val current: Int = 0,
    val total: Int = 0,
    val batchesTotal: Int = 0,
    val batchesDone: Int = 0,
    val filled: Int = 0,
    val skipped: Int = 0,
    val reasoning: String = "",
    val message: String = "",
    val startedAt: Long = 0L,
    val pageGeneration: Int = 0,
    val expanded: Boolean = true,
) {
    fun elapsedMs(now: Long = System.currentTimeMillis()): Long =
        if (startedAt <= 0L) 0L else maxOf(0L, now - startedAt)

    companion object {
        const val REASONING_LIMIT = 16000

        fun appendReasoning(old: String, delta: String): String {
            if (delta.isEmpty()) return old
            val next = old + delta
            return if (next.length > REASONING_LIMIT) next.substring(next.length - REASONING_LIMIT) else next
        }

        fun stageLabel(stage: String): String = stage.ifEmpty { "准备中" }
    }
}

/** Updating helpers kept pure so the trace logic is unit-tested without Android classes. */
object AiTraceUpdate {
    fun start(scope: String, total: Int, batches: Int, manual: Boolean, pageGeneration: Int, now: Long): AiTrace =
        AiTrace(
            active = true, manual = manual, scope = scope, stage = "整理题目",
            total = total, batchesTotal = batches, startedAt = now, pageGeneration = pageGeneration,
        )

    fun stage(trace: AiTrace, stage: String, message: String = trace.message): AiTrace =
        if (!trace.active) trace else trace.copy(stage = stage, message = message)

    fun reasoning(trace: AiTrace, source: String, delta: String): AiTrace =
        if (!trace.active) trace else trace.copy(
            source = source.ifEmpty { trace.source },
            reasoning = AiTrace.appendReasoning(trace.reasoning, delta),
        )

    fun batchDone(trace: AiTrace, answered: Int, failed: Boolean): AiTrace =
        if (!trace.active) trace else trace.copy(
            batchesDone = minOf(trace.batchesTotal.coerceAtLeast(0), trace.batchesDone + 1),
            filled = trace.filled + maxOf(0, answered),
            stage = if (failed) "批次失败，继续" else "填写答案",
        )

    fun finish(trace: AiTrace, stage: String, message: String = ""): AiTrace =
        trace.copy(active = false, stage = stage, message = message)
}
