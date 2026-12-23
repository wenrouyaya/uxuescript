package top.wenrouyaya.uxs.core

import java.math.BigDecimal
import java.math.RoundingMode

/**
 * 视频倍速 (Android 1.0 (3)): a free number, no upper limit set by the app. The value is rounded to the
 * nearest multiple of 0.5 (half up: 0.75 → 1.0, 1.24 → 1.0, 2.3 → 2.5) with a minimum of 0.5
 * (0, negative, empty, invalid → 0.5). `null` in the config still means 「不调整」.
 *
 * Chromium's HTMLMediaElement accepts playbackRate 0.0625–16 only (kMaxPlaybackRate = 16; other values
 * throw NotSupportedError, which would abort the script's applySpeed), so the page scripts get
 * [effective] (at most 16) while the setting keeps the larger number.
 */
object PlaybackSpeed {
    const val STEP = 0.5
    const val MIN = 0.5
    /** Chromium (WebView) HTMLMediaElement::kMaxPlaybackRate. */
    const val BROWSER_MAX = 16.0
    const val DEFAULT = 1.0
    const val OVER_LIMIT_LOG = "倍速超过浏览器上限 16x，实际按 16x 播放"

    private val TWO = BigDecimal(2)

    /** Rounds a typed text; empty / not a number / ≤ 0 → 0.5. Accepts 「2,5」「2.5x」「２.５×」. */
    fun normalize(text: String?): Double = parse(text)?.let { round(it) } ?: MIN

    /** Rounds a number; NaN / infinite / ≤ 0 → 0.5. */
    fun normalize(value: Double): Double {
        if (!value.isFinite()) return MIN
        return round(BigDecimal.valueOf(value))
    }

    /** True when [text] is a usable number (finite, > 0) — used for the input hint only. */
    fun isValid(text: String?): Boolean = parse(text)?.let { it.signum() > 0 } == true

    /** Config value on load: null stays 「不调整」, any number goes through [normalize] (1.0/1.5/2.0 unchanged). */
    fun loaded(value: Double?): Double? = value?.let { normalize(it) }

    /** Rate handed to the page scripts: min(value, 16). */
    fun effective(value: Double?): Double? = value?.let { if (it > BROWSER_MAX) BROWSER_MAX else it }

    fun exceedsBrowser(value: Double?): Boolean = value != null && value > BROWSER_MAX

    /** One decimal, no exponent: 2.5 → 「2.5」, 8 → 「8.0」, 1e6 → 「1000000.0」. */
    fun format(value: Double): String = BigDecimal.valueOf(value).setScale(1, RoundingMode.HALF_UP).toPlainString()

    fun label(value: Double?): String = value?.let { "${format(it)}x" } ?: "不调整"

    private fun parse(text: String?): BigDecimal? {
        if (text == null) return null
        val cleaned = buildString {
            for (c in text.trim()) {
                when (c) {
                    in '０'..'９' -> append('0' + (c - '０'))
                    '．', '。', ',', '，' -> append('.')
                    else -> append(c)
                }
            }
        }.trimEnd('x', 'X', '×', ' ').trim()
        if (cleaned.isEmpty() || cleaned.length > 64) return null
        val number = try { BigDecimal(cleaned) } catch (_: NumberFormatException) { return null }
        val asDouble = number.toDouble()
        return if (asDouble.isFinite()) number else null
    }

    private fun round(number: BigDecimal): Double {
        if (number.signum() <= 0) return MIN
        val steps = number.multiply(TWO).setScale(0, RoundingMode.HALF_UP)
        val rounded = steps.divide(TWO).toDouble()
        return if (rounded < MIN) MIN else rounded
    }
}
