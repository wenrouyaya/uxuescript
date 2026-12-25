package top.wenrouyaya.uxs.core

/**
 * Android 1.0 阿尔法测试版: timing and small displacement constants for the native UI motion.
 *
 * Only native Compose screens and dialogs use these. The course WebView and the injected page scripts
 * never animate. Compose animations follow the system animator duration scale, so with animations
 * turned off they go straight to their final state.
 */
object Motion {
    /** Bottom bar: selected icon pops a little, then springs back. */
    const val TAB_ICON_PEAK = 1.16f
    const val TAB_ICON_SETTLE_MS = 120
    const val TAB_ICON_ROTATION_DEG = 9f
    const val TAB_ITEM_PRESS_SCALE = 0.92f
    const val TAB_INDICATOR_MS = 320

    /** Tab page switch: light fade and a small rise. */
    const val TAB_FADE_MS = 180
    const val TAB_EXIT_MS = 120
    const val TAB_SLIDE_DP = 8f
    const val PAGE_BLUR_DP = 9f
    const val PAGE_ENTER_SCALE = 0.97f

    /** Settings root <-> sub page: fade plus a short horizontal slide. */
    const val PAGE_FADE_MS = 200
    const val PAGE_EXIT_MS = 120
    const val PAGE_SLIDE_DP = 16f

    /** Dialogs and confirm cards: scrim fade, card scales in on a spring; fades out quickly. */
    const val DIALOG_FADE_MS = 150
    const val DIALOG_OUT_MS = 120
    const val DIALOG_START_SCALE = 0.96f
    const val DIALOG_EXIT_SCALE = 0.98f

    /** First-screen page title: fade plus a small rise, played once. */
    const val TITLE_FADE_MS = 220
    const val TITLE_RISE_DP = 6f
    const val TITLE_BLUR_DP = 7f
    const val DIALOG_BLUR_DP = 10f

    /** +distance when entering a deeper page, -distance when going back. */
    fun pageEnterOffset(forward: Boolean, distancePx: Int): Int = if (forward) distancePx else -distancePx

    /** The leaving page moves a quarter of the distance the other way. */
    fun pageExitOffset(forward: Boolean, distancePx: Int): Int {
        val short = distancePx / 4
        return if (forward) -short else short
    }

    /** Slide-up distance in pixels for the tab page enter; junk values never become negative. */
    fun tabSlidePx(dp: Float, density: Float): Int = (maxOf(0f, dp) * maxOf(0f, density)).toInt()
}
