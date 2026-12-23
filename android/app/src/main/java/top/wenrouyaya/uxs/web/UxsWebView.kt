package top.wenrouyaya.uxs.web

import android.content.Context
import android.view.View
import android.webkit.WebView

/**
 * WebView that can keep reporting its window as visible (「后台保活」, Android 1.0 (2)).
 *
 * When the Activity stops (app in background, screen off) Android tells every view its window is
 * GONE; Chromium then marks the page hidden: background timer throttling, paused requestAnimationFrame
 * and media that pauses when hidden. While [forceVisible] is on (an account runs and 后台保活 is on)
 * the WebView keeps getting VISIBLE instead, so the page keeps its foreground behaviour. Nothing else
 * changes: drawing simply has no surface while the window is gone. Turning it off replays the real
 * window visibility.
 */
class UxsWebView(context: Context) : WebView(context) {
    private var windowVisibility = View.GONE

    var forceVisible: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            if (isAttachedToWindow) {
                try {
                    super.onWindowVisibilityChanged(if (value) View.VISIBLE else windowVisibility)
                } catch (_: Exception) {
                }
            }
        }

    override fun onWindowVisibilityChanged(visibility: Int) {
        windowVisibility = visibility
        super.onWindowVisibilityChanged(if (forceVisible) View.VISIBLE else visibility)
    }
}
