package top.wenrouyaya.uxs.web

import android.content.Context
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewCompat
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.OverviewItem
import top.wenrouyaya.uxs.core.OverviewKind
import top.wenrouyaya.uxs.core.OverviewSnapshot
import top.wenrouyaya.uxs.core.StudyOverviewParse
import top.wenrouyaya.uxs.core.StudyOverviewScripts
import top.wenrouyaya.uxs.core.boolValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.core.stringValue
import kotlin.coroutines.resume

/**
 * Android 1.0 (4): reads 「学习总览」 once per tap of 「刷新」 with its OWN hidden WebView (port of ios
 * App/StudyOverviewReader.swift), created on demand and released afterwards. It uses the account's
 * profile ([profile], its cookies) but never touches the course WebView. Every page is a top-level
 * read-only load with a 15 s timeout; every script is wrapped in try/catch and only reads list rows;
 * the read gives up on the first failure of the course list (the previous result stays).
 * Main thread only.
 */
class StudyOverviewReader(context: Context, profile: String?) {
    companion object {
        const val FAILED = "这次没有读取成功，已放弃；之前的结果保持不变。学习通改版或登录过期时可能读不到。"
        const val NOT_LOGGED_IN = "没有读到课程列表，可能还没有登录学习通，或登录已过期。"
        private const val PAGE_TIMEOUT_MS = 15_000L
        private const val PAUSE_MS = 500L
    }

    data class Result(val snapshot: OverviewSnapshot?, val error: String?)

    private var view: WebView? = WebView(context)
    private var pending: CancellableContinuation<Boolean>? = null

    init {
        val webView = view!!
        if (profile != null) {
            try {
                WebViewCompat.setProfile(webView, profile)
            } catch (e: Exception) {
                logWarn("[学习总览] 无法使用账号的网页数据：${e.javaClass.simpleName}")
            }
        }
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = true
            blockNetworkImage = true
            userAgentString = AppInfo.DESKTOP_USER_AGENT
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val scheme = request.url.scheme?.lowercase() ?: ""
                return scheme !in setOf("https", "http", "about")
            }

            override fun onPageFinished(view: WebView, url: String?) = finish(true)

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) finish(false)
            }
        }
    }

    private fun finish(ok: Boolean) {
        val cont = pending ?: return
        pending = null
        if (cont.isActive) cont.resume(ok)
    }

    fun release() {
        finish(false)
        view?.let {
            try {
                it.stopLoading()
                it.destroy()
            } catch (_: Exception) {
            }
        }
        view = null
    }

    private suspend fun load(url: String): Boolean {
        val webView = view ?: return false
        finish(false)
        val result = withTimeoutOrNull(PAGE_TIMEOUT_MS) {
            suspendCancellableCoroutine<Boolean> { cont ->
                pending = cont
                webView.loadUrl(url)
            }
        }
        if (result == null) {
            pending = null
            webView.stopLoading()
        }
        return result == true
    }

    private suspend fun evaluate(script: String): String? {
        val webView = view ?: return null
        return withTimeoutOrNull(5000) {
            suspendCancellableCoroutine<String?> { cont ->
                try {
                    webView.evaluateJavascript(script) { value -> if (cont.isActive) cont.resume(AccountSession.unwrapJsString(value)) }
                } catch (_: Exception) {
                    if (cont.isActive) cont.resume(null)
                }
            }
        }
    }

    suspend fun read(): Result {
        logInfo("[学习总览] 开始读取（单独的隐藏网页，不影响课程页）")
        if (!load(StudyOverviewScripts.COURSES_URL)) return Result(null, FAILED)
        val text = evaluate(StudyOverviewScripts.BODY) ?: return Result(null, FAILED)
        val courses = StudyOverviewParse.courses(text)
        if (courses.isEmpty()) return Result(null, if (text.contains("channelList")) FAILED else NOT_LOGGED_IN)
        val items = mutableListOf<OverviewItem>()
        var skipped = 0
        for (course in courses) {
            delay(PAUSE_MS)
            val raw = if (load(StudyOverviewScripts.middleUrl(course))) evaluate(StudyOverviewScripts.MIDDLE) else null
            val tokens = raw?.let { runCatching { Js.parse(it) }.getOrNull() }
            if (tokens == null || tokens["ok"].boolValue != true) {
                skipped += 1
                continue
            }
            val progress = StudyOverviewParse.progress(tokens["text"].stringValue ?: "")
            items.add(OverviewItem(OverviewKind.COURSE, course.name, null, progress, null,
                progress?.let { if (it >= 1) "已完成" else "进行中" } ?: "进度未读到"))
            val workEnc = tokens["workEnc"].stringValue ?: ""
            val examEnc = tokens["examEnc"].stringValue ?: ""
            if (workEnc.isNotEmpty()) {
                delay(PAUSE_MS)
                val rows = if (load(StudyOverviewScripts.workUrl(course, workEnc))) evaluate(StudyOverviewScripts.WORK) else null
                val parsed = rows?.let { StudyOverviewParse.rows(it, OverviewKind.HOMEWORK, course.name) }
                if (parsed != null) items += parsed else skipped += 1
            }
            if (examEnc.isNotEmpty()) {
                delay(PAUSE_MS)
                val rows = if (load(StudyOverviewScripts.examUrl(course, examEnc))) evaluate(StudyOverviewScripts.EXAM) else null
                val parsed = rows?.let { StudyOverviewParse.rows(it, OverviewKind.EXAM, course.name) }
                if (parsed != null) items += parsed else skipped += 1
            }
        }
        val courseItems = items.filter { it.kind == OverviewKind.COURSE }
        if (courseItems.isEmpty()) return Result(null, FAILED)
        val open = items.filter { it.kind != OverviewKind.COURSE || (it.progress ?: 0.0) < 1 }
        logInfo(
            "[学习总览] 读取完成：课程 ${courseItems.size} 门，未完成作业 ${open.count { it.kind == OverviewKind.HOMEWORK }} 项、" +
                "考试 ${open.count { it.kind == OverviewKind.EXAM }} 项${if (skipped > 0) "，$skipped 个列表未读到" else ""}",
        )
        return Result(OverviewSnapshot(open, System.currentTimeMillis(), skipped), null)
    }
}
