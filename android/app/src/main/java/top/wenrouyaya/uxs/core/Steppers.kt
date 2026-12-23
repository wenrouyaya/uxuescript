package top.wenrouyaya.uxs.core

import java.math.BigDecimal
import java.math.RoundingMode

/**
 * Android 1.0 (4): the value logic behind the stepper controls that replace the sliders (user: the
 * 「等待时间」 slider was laggy and 「根本滑不动」). Pure, unit-tested.
 */
object WaitTime {
    const val MIN = 0.0
    const val MAX = CourseOptionStops.WAIT_MAX
    const val STEP = CourseOptionStops.WAIT_STEP

    /** Preset chips: 不等待 / 1 / 2 / 3 / 5 秒. */
    val presets: List<Double> = listOf(0.0, 1.0, 2.0, 3.0, 5.0)

    /** Seconds as stored (`switchingCd`): null = 不等待. */
    fun seconds(stored: Double?): Double = CourseOptionStops.waitPosition(stored)

    /** Any number → 0…10 in 0.5 steps (half up); non-finite → 0. */
    fun clamp(value: Double): Double {
        if (!value.isFinite() || value <= MIN) return MIN
        if (value >= MAX) return MAX
        val doubled = BigDecimal.valueOf(value).multiply(BigDecimal(2)).setScale(0, RoundingMode.HALF_UP)
        return doubled.toDouble() / 2.0
    }

    /** Seconds → the stored value (0 → null = 不等待). */
    fun stored(seconds: Double): Double? = clamp(seconds).takeIf { it > 0 }

    fun step(current: Double?, up: Boolean): Double? = stored(seconds(current) + if (up) STEP else -STEP)

    /** Typed text (「1.5」「2,5」「３」「1.5秒」) → seconds, or null when it is not a number. */
    fun parse(text: String): Double? {
        val normalized = text.trim().map { c -> if (c in '０'..'９') '0' + (c - '０') else c }.joinToString("")
            .replace('，', '.').replace(',', '.').replace('。', '.').replace("秒", "").replace("s", "").trim()
        if (normalized.isEmpty()) return null
        val value = normalized.toDoubleOrNull() ?: return null
        return if (value.isFinite()) clamp(value) else null
    }

    fun label(stored: Double?): String {
        val s = seconds(stored)
        if (s <= 0) return "不等待"
        return "${format(s)} 秒"
    }

    fun format(seconds: Double): String =
        if (seconds == Math.floor(seconds)) seconds.toInt().toString() else seconds.toString()
}

/** Integer steppers (请求并发数 / 每批题数): 1…[max], garbage → [fallback]. */
object IntStepper {
    fun clamp(value: Int?, max: Int, fallback: Int): Int = when {
        value == null || value <= 0 -> fallback.coerceIn(1, max)
        else -> value.coerceAtMost(max)
    }

    fun step(current: Int, up: Boolean, max: Int): Int = (current + if (up) 1 else -1).coerceIn(1, max)

    /** Typed digits (full-width allowed) → number, null when empty / not digits. */
    fun parse(text: String): Int? {
        val digits = text.trim().map { c -> if (c in '０'..'９') '0' + (c - '０') else c }.joinToString("")
        if (digits.isEmpty() || !digits.all { it.isDigit() } || digits.length > 6) return null
        return digits.toIntOrNull()
    }
}
