package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.PlaybackSpeed

class PlaybackSpeedTest {
    private fun check(expected: Double, text: String) =
        assertEquals("input 「$text」", expected, PlaybackSpeed.normalize(text), 0.0)

    @Test
    fun roundsToHalfStepsHalfUp() {
        check(0.5, "0.51")
        check(0.5, "0.74")
        check(1.0, "0.75")
        check(1.0, "1.24")
        check(1.5, "1.25")
        check(2.5, "2.3")
        check(8.0, "7.8")
        check(100.5, "100.26")
        check(16.0, "16.0")
        check(1_000_000.0, "1e6")
        check(1_000_000.0, "1000000")
        check(1.5, "1.5")
        check(2.0, "2")
        check(2.5, "2.25")
    }

    @Test
    fun minimumAndInvalidGiveHalf() {
        check(0.5, "0")
        check(0.5, "-1")
        check(0.5, "abc")
        check(0.5, "")
        check(0.5, "   ")
        check(0.5, "0.1")
        check(0.5, "0.24")
        check(0.5, "1e400")
        check(0.5, "NaN")
        assertEquals(0.5, PlaybackSpeed.normalize(null as String?), 0.0)
        assertEquals(0.5, PlaybackSpeed.normalize(Double.NaN), 0.0)
        assertEquals(0.5, PlaybackSpeed.normalize(Double.POSITIVE_INFINITY), 0.0)
        assertEquals(0.5, PlaybackSpeed.normalize(-3.0), 0.0)
        assertFalse(PlaybackSpeed.isValid("abc"))
        assertFalse(PlaybackSpeed.isValid("0"))
        assertFalse(PlaybackSpeed.isValid("-1"))
        assertFalse(PlaybackSpeed.isValid(""))
        assertTrue(PlaybackSpeed.isValid("0.1"))
        assertTrue(PlaybackSpeed.isValid("2."))
    }

    @Test
    fun numbersAndLooseText() {
        assertEquals(2.5, PlaybackSpeed.normalize(2.3), 0.0)
        assertEquals(1.0, PlaybackSpeed.normalize(0.75), 0.0)
        assertEquals(0.5, PlaybackSpeed.normalize(0.74), 0.0)
        assertEquals(1_000_000.0, PlaybackSpeed.normalize(1e6), 0.0)
        check(2.5, "2,3")
        check(2.5, "2.3x")
        check(2.5, " 2.3× ")
        check(2.5, "２．３")
    }

    @Test
    fun formatAndLabel() {
        assertEquals("2.5", PlaybackSpeed.format(2.5))
        assertEquals("8.0", PlaybackSpeed.format(8.0))
        assertEquals("1000000.0", PlaybackSpeed.format(1e6))
        assertEquals("2.5x", PlaybackSpeed.label(2.5))
        assertEquals("不调整", PlaybackSpeed.label(null))
    }

    @Test
    fun browserCeilingIsSixteen() {
        assertEquals(16.0, PlaybackSpeed.BROWSER_MAX, 0.0)
        assertEquals(16.0, PlaybackSpeed.effective(100.5)!!, 0.0)
        assertEquals(16.0, PlaybackSpeed.effective(16.0)!!, 0.0)
        assertEquals(8.0, PlaybackSpeed.effective(8.0)!!, 0.0)
        assertNull(PlaybackSpeed.effective(null))
        assertTrue(PlaybackSpeed.exceedsBrowser(16.5))
        assertFalse(PlaybackSpeed.exceedsBrowser(16.0))
        assertFalse(PlaybackSpeed.exceedsBrowser(null))
        assertEquals("倍速超过浏览器上限 16x，实际按 16x 播放", PlaybackSpeed.OVER_LIMIT_LOG)
    }

    @Test
    fun configMigrationKeepsOldValues() {
        fun load(raw: String): Double? = ConfigCodec.decode("""{"options":{"lockSpeed":$raw}}""").options.lockSpeed
        assertNull(ConfigCodec.decode("""{"options":{}}""").options.lockSpeed)
        assertNull(load("null"))
        assertEquals(1.0, load("1.0")!!, 0.0)
        assertEquals(1.5, load("1.5")!!, 0.0)
        assertEquals(2.0, load("2.0")!!, 0.0)
        assertEquals(2.5, load("2.3")!!, 0.0)
        assertEquals(100.5, load("100.5")!!, 0.0)
        assertEquals(0.5, load("0")!!, 0.0)
        // large values survive a save/load round trip (no upper limit in the setting)
        val saved = ConfigCodec.decode("""{"options":{"lockSpeed":1000000}}""")
        assertEquals(1e6, ConfigCodec.decode(ConfigCodec.encode(saved)).options.lockSpeed!!, 0.0)
    }
}
