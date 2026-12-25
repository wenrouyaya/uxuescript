package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.Motion

class MotionTest {
    @Test
    fun pageOffsetsFollowDirection() {
        assertEquals(16, Motion.pageEnterOffset(forward = true, distancePx = 16))
        assertEquals(-16, Motion.pageEnterOffset(forward = false, distancePx = 16))
        assertEquals(-4, Motion.pageExitOffset(forward = true, distancePx = 16))
        assertEquals(4, Motion.pageExitOffset(forward = false, distancePx = 16))
    }

    @Test
    fun tabSlideNeverNegative() {
        assertEquals(24, Motion.tabSlidePx(8f, 3f))
        assertEquals(0, Motion.tabSlidePx(-8f, 3f))
        assertEquals(0, Motion.tabSlidePx(8f, -3f))
    }

    @Test
    fun motionValuesStaySubtle() {
        assertTrue(Motion.TAB_ICON_PEAK in 1.05f..1.2f)
        assertTrue(Motion.DIALOG_START_SCALE in 0.9f..1f)
        assertTrue(Motion.DIALOG_EXIT_SCALE in 0.9f..1f)
        assertTrue(Motion.TAB_FADE_MS in 120..300)
        assertTrue(Motion.PAGE_FADE_MS in 120..300)
        assertTrue(Motion.DIALOG_FADE_MS in 80..240)
        assertTrue(Motion.DIALOG_OUT_MS <= Motion.DIALOG_FADE_MS)
        assertTrue(Motion.PAGE_BLUR_DP in 4f..16f)
        assertTrue(Motion.TITLE_BLUR_DP in 3f..12f)
        assertTrue(Motion.TAB_ITEM_PRESS_SCALE in 0.85f..0.99f)
    }
}
