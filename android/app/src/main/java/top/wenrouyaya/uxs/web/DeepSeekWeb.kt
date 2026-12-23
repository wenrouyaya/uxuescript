package top.wenrouyaya.uxs.web

import android.content.Context
import android.graphics.Bitmap
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.DeepSeekAuth
import top.wenrouyaya.uxs.core.DeepSeekBridge
import top.wenrouyaya.uxs.core.DeepSeekFailure
import top.wenrouyaya.uxs.core.DeepSeekIdentity
import top.wenrouyaya.uxs.core.DeepSeekPoll
import top.wenrouyaya.uxs.core.DeepSeekSnapshot
import top.wenrouyaya.uxs.core.DeepSeekStartAck
import top.wenrouyaya.uxs.core.DeepSeekStatusText
import top.wenrouyaya.uxs.core.DeepSeekWebText
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.SolverMode
import top.wenrouyaya.uxs.core.logDebug
import top.wenrouyaya.uxs.core.logError
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.quiz.WebGenerator
import top.wenrouyaya.uxs.quiz.WebReply
import java.util.UUID
import kotlin.coroutines.resume

/** The hint for the last failed web batch (banner: 知道了 / 切回 API). */
data class DeepSeekNotice(val failure: DeepSeekFailure, val apiUsed: Boolean)

/**
 * Android 1.0 (4): the experimental 「DeepSeek 网页版」 page (port of ios DeepSeek/DeepSeekWeb.swift).
 * A WebView completely separate from the 学习通 accounts: its own androidx.webkit Profile
 * [PROFILE] (persistent login on this device; on WebViews without multi-profile it shares the cookie
 * jar, DeepSeek cookies only), desktop user agent, the adapter from injected/deepseek-web as a
 * document-start script for https://chat.deepseek.com only, the bootstrap evaluated after each load,
 * and the desktop handshake (request.rs): bind → snapshot → start → read … → ack, one request at a
 * time, 90 s per request. Every JavaScript call has its own timeout; [generate] returns exactly one
 * value on every path and never throws. Created lazily, never at launch. Main thread only.
 */
class DeepSeekWeb(private val app: AppModel, private val context: Context) : WebGenerator {
    companion object {
        /** Not "uxs-…": AppModel.cleanupProfiles deletes unknown uxs- profiles. */
        const val PROFILE = "deepseek-web"
        const val HOME = "https://chat.deepseek.com/"
        private const val PREFS = "uxs-deepseek"
        private const val KEY_PATH = "sessionPath"
    }

    var webView by mutableStateOf<UxsWebView?>(null); private set
    /** The DeepSeek page (UI) shows the WebView; otherwise it is parked behind the course pages. */
    var hosted by mutableStateOf(false)
    var loaded by mutableStateOf(false); private set
    var auth by mutableStateOf<DeepSeekAuth?>(null); private set
    var snapshot by mutableStateOf<DeepSeekSnapshot?>(null); private set
    /** The last batch may have reached DeepSeek without a result: no web request until 重新载入. */
    var paused by mutableStateOf(false); private set
    var working by mutableStateOf(false); private set
    var notice by mutableStateOf<DeepSeekNotice?>(null)

    private val mode: SolverMode get() = app.config.solverMode
    private val prefs get() = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private var epoch = 0
    private var boundEpoch = -1
    private val nonce = UUID.randomUUID().toString()
    private var counter = 0
    private var authId: Int? = null
    private var authRevision: Int? = null
    private var authPending = false
    private var loadedAt = 0L
    private var viewers = 0
    private var statusJob: Job? = null
    private var fallbackAdapter: String? = null
    private val gate = Mutex()

    /** The WebView while it is not shown on the DeepSeek page (kept in the window, behind everything). */
    val parkedView: UxsWebView? get() = if (hosted) null else webView

    val statusLine: String
        get() = if (webView == null) "未打开（点这里打开并登录）" else DeepSeekStatusText.line(auth, snapshot, loaded, paused)

    // MARK: Mode

    fun setMode(value: SolverMode) {
        if (value == mode) return
        app.update { it.copy(solverMode = value) }
        logInfo("答题方式：${value.title}")
        if (value == SolverMode.API) {
            notice = null
            teardown()
        }
    }

    // MARK: WebView

    private fun makeWebView(): UxsWebView {
        webView?.let { return it }
        val view = UxsWebView(app.webContext)
        if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            try {
                ProfileStore.getInstance().getOrCreateProfile(PROFILE)
                WebViewCompat.setProfile(view, PROFILE)
            } catch (e: Exception) {
                logWarn("DeepSeek 网页版：独立网页数据不可用（${e.javaClass.simpleName}），与系统 WebView 共用 Cookie")
            }
        }
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = true
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            displayZoomControls = false
            setSupportZoom(true)
            setSupportMultipleWindows(false)
            javaScriptCanOpenWindowsAutomatically = false
            textZoom = 100
            // Desktop layout, like the desktop host the adapter's selectors were written for.
            userAgentString = AppInfo.DESKTOP_USER_AGENT
        }
        val adapter = Resources.script("deepseek-web-adapter")
        if (adapter == null) {
            logError("DeepSeek 网页版：缺少 deepseek-web-adapter.js")
        } else if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(view, DeepSeekBridge.adapterScript(adapter), setOf(DeepSeekBridge.ORIGIN))
        } else {
            fallbackAdapter = DeepSeekBridge.adapterScript(adapter)
            logWarn("DeepSeek 网页版：系统 WebView 版本过低，适配脚本改为页面开始加载时注入，可能不稳定")
        }
        // Kept "visible" so Chromium does not throttle the page while it answers behind other pages.
        view.forceVisible = true
        view.webViewClient = Client()
        view.webChromeClient = WebChromeClient()
        webView = view
        logInfo("DeepSeek 网页版：已创建独立页面")
        return view
    }

    /** Opens the page (the remembered conversation, else the home page) if it is not open yet. */
    fun open() {
        val view = makeWebView()
        if (view.url == null) {
            val path = prefs.getString(KEY_PATH, null)
            val url = if (DeepSeekStatusText.isChatPath(path)) "${DeepSeekBridge.ORIGIN}$path" else HOME
            view.loadUrl(url)
        }
    }

    /** 「重新载入」: also lifts the pause (the user has looked at the page). */
    fun reload() {
        paused = false
        notice = null
        val view = webView
        if (view == null || view.url == null) open() else view.reload()
        logInfo("DeepSeek 网页版：重新载入页面")
    }

    private fun teardown() {
        statusJob?.cancel()
        statusJob = null
        epoch += 1
        webView?.let { view ->
            try {
                view.stopLoading()
                (view.parent as? ViewGroup)?.removeView(view)
                view.destroy()
            } catch (_: Exception) {
            }
        }
        webView = null
        loaded = false
        auth = null
        snapshot = null
        authId = null
        authRevision = null
        authPending = false
    }

    /** 「重新登录」 / 「退出登录」: clears the DeepSeek login on this device. 退出登录 also goes back to API. */
    fun signOut(thenOpen: Boolean) {
        teardown()
        paused = false
        notice = null
        prefs.edit().remove(KEY_PATH).apply()
        clearData()
        logInfo("DeepSeek 网页版：已清除本机登录状态")
        if (thenOpen) open() else setMode(SolverMode.API)
    }

    private fun clearData() {
        try {
            if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
                val store = ProfileStore.getInstance()
                if (PROFILE in store.allProfileNames) {
                    val profile = store.getProfile(PROFILE)
                    profile?.cookieManager?.removeAllCookies(null)
                    profile?.webStorage?.deleteAllData()
                }
            } else {
                // Shared cookie jar: expire only the DeepSeek cookies, keep the 学习通 logins.
                val manager = CookieManager.getInstance()
                val cookies = manager.getCookie(DeepSeekBridge.ORIGIN) ?: ""
                for (part in cookies.split(";")) {
                    val name = part.substringBefore("=").trim()
                    if (name.isEmpty()) continue
                    manager.setCookie(DeepSeekBridge.ORIGIN, "$name=; Max-Age=0; Path=/")
                    manager.setCookie(DeepSeekBridge.ORIGIN, "$name=; Max-Age=0; Path=/; Domain=.deepseek.com")
                }
                manager.flush()
                WebStorage.getInstance().deleteOrigin(DeepSeekBridge.ORIGIN)
            }
        } catch (e: Exception) {
            logWarn("DeepSeek 网页版：清除登录状态失败：${e.javaClass.simpleName}")
        }
    }

    /** 恢复出厂设置: login cleared (the config, with 答题方式, is reset by the caller). */
    fun resetForFactory() {
        teardown()
        paused = false
        notice = null
        prefs.edit().clear().apply()
        clearData()
    }

    // MARK: JavaScript (own timeout, resolves once, main thread)

    private suspend fun eval(script: String, timeoutMs: Long = 3000): String? {
        val view = webView ?: return null
        return withTimeoutOrNull(timeoutMs) {
            suspendCancellableCoroutine<String?> { cont ->
                try {
                    view.evaluateJavascript(script) { result ->
                        if (cont.isActive) cont.resume(AccountSession.unwrapJsString(result))
                    }
                } catch (_: Exception) {
                    if (cont.isActive) cont.resume(null)
                }
            }
        }
    }

    private fun token(epoch: Int) = "$nonce:document:$epoch"

    private suspend fun installBootstrap() {
        val source = Resources.script("deepseek-web-bootstrap")
        if (boundEpoch == epoch || source == null) return
        val current = epoch
        val installed = eval(DeepSeekBridge.bootstrapScript(source), 5000)
        if (current != epoch) return
        val bound = eval(DeepSeekBridge.bind(token(current)))
        if (current != epoch) return
        boundEpoch = current
        if (installed != "ok" || bound?.contains("\"bound\":true") != true) {
            logWarn("DeepSeek 网页版：适配脚本安装 ${installed ?: "无响应"}，绑定 ${bound ?: "无响应"}")
        }
    }

    /** Reads the snapshot and the login check once (also remembers the open conversation). */
    suspend fun refreshStatus() {
        val view = webView ?: return
        if (!loaded) return
        if (boundEpoch != epoch) installBootstrap()
        val next = DeepSeekSnapshot.parse(eval(DeepSeekBridge.snapshot))
        if (next != snapshot) snapshot = next
        val path = view.url?.let { runCatching { android.net.Uri.parse(it).path }.getOrNull() }
        if (DeepSeekStatusText.isChatPath(path) && prefs.getString(KEY_PATH, null) != path) {
            prefs.edit().putString(KEY_PATH, path).apply()
        }
        val id = authId
        if (next != null && (id == null || authRevision != next.authenticationRevision)) {
            authRevision = next.authenticationRevision
            authId = DeepSeekAuth.startedId(eval(DeepSeekBridge.startAuthentication))
            authPending = authId != null
            if (auth == null) auth = DeepSeekAuth.CHECKING
        } else if (id != null && authPending) {
            val value = DeepSeekAuth.parse(eval(DeepSeekBridge.readAuthentication(id)), id)
            if (value != null && value != DeepSeekAuth.CHECKING) {
                authPending = false
                if (value != auth) {
                    auth = value
                    logInfo("DeepSeek 网页版登录状态：${value.raw}")
                }
            }
        }
    }

    /** The DeepSeek page shows live status while it is open (1 s); nothing polls otherwise. */
    fun beginStatusUpdates() {
        viewers += 1
        if (statusJob != null) return
        statusJob = app.scope.launch {
            while (viewers > 0) {
                try {
                    refreshStatus()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    logDebug("DeepSeek 网页版状态读取失败：${e.javaClass.simpleName}")
                }
                delay(1000)
            }
        }
    }

    fun endStatusUpdates() {
        viewers = maxOf(0, viewers - 1)
        if (viewers == 0) {
            statusJob?.cancel()
            statusJob = null
        }
    }

    // MARK: Requests

    private suspend fun ensureReady(): Pair<DeepSeekSnapshot?, DeepSeekFailure?> {
        if (paused) return null to DeepSeekFailure.Quarantined
        open()
        val deadline = System.currentTimeMillis() + 25_000
        while (System.currentTimeMillis() < deadline) {
            refreshStatus()
            val current = snapshot
            if (current != null && current.ready) return current to null
            if (auth == DeepSeekAuth.UNAUTHENTICATED) return null to DeepSeekFailure.NotLoggedIn
            if (current != null && current.phase == "failed" && (current.errorCode != "PAGE_NOT_READY" || current.pageNotReadyTimedOut)) {
                return null to DeepSeekFailure.notReady(current, auth)
            }
            if (current != null && auth == DeepSeekAuth.AUTHENTICATED && !current.pathBindable &&
                loadedAt > 0 && System.currentTimeMillis() - loadedAt > 5000
            ) {
                return null to DeepSeekFailure.NoConversation
            }
            delay(500)
        }
        return null to DeepSeekFailure.notReady(snapshot, auth)
    }

    override suspend fun generate(text: String): WebReply = withContext(Dispatchers.Main) {
        try {
            if (mode != SolverMode.DEEPSEEK_WEB) return@withContext WebReply.Failed(DeepSeekFailure.Adapter("MODE_OFF"))
            val acquired = withTimeoutOrNull(DeepSeekWebText.QUEUE_WAIT_MS) { gate.lock() } != null
            if (!acquired) return@withContext WebReply.Failed(DeepSeekFailure.Busy)
            try {
                working = true
                run(text)
            } finally {
                working = false
                gate.unlock()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logError("DeepSeek 网页版出错：${e.javaClass.simpleName}")
            WebReply.Failed(DeepSeekFailure.Crashed)
        }
    }

    private suspend fun run(text: String): WebReply {
        val started = System.currentTimeMillis()
        val (ready, failure) = ensureReady()
        if (ready == null) return WebReply.Failed(failure ?: DeepSeekFailure.PageNotReady("未知"))
        val document = epoch
        counter += 1
        val identity = DeepSeekIdentity(token(document), ready.generation, "$nonce:request:$counter")
        val start = DeepSeekStartAck.parse(eval(DeepSeekBridge.call("start", identity.envelope(text, DeepSeekWebText.TIMEOUT_MS)), 5000))
        when (start) {
            is DeepSeekStartAck.Accepted -> if (start.identity != identity) {
                cancel(identity)
                paused = true
                return WebReply.Failed(DeepSeekFailure.Adapter("START_UNCONFIRMED"))
            }
            is DeepSeekStartAck.Rejected -> {
                // A synchronous rejection proves generate() was never called.
                if (start.code == "QUARANTINED") paused = true
                return WebReply.Failed(DeepSeekFailure.fromCode(start.code))
            }
            DeepSeekStartAck.Invalid -> {
                cancel(identity)
                paused = true
                return WebReply.Failed(DeepSeekFailure.Adapter("START_UNCONFIRMED"))
            }
        }
        logDebug("DeepSeek 网页版：已发送一批题（${text.length} 字）")
        val deadline = started + DeepSeekWebText.TIMEOUT_MS + DeepSeekWebText.HOST_GRACE_MS
        var silent = 0
        while (System.currentTimeMillis() < deadline) {
            if (epoch != document) {
                paused = true
                return WebReply.Failed(DeepSeekFailure.PageChanged)
            }
            when (val poll = DeepSeekPoll.parse(eval(DeepSeekBridge.call("read", identity.json())), identity)) {
                DeepSeekPoll.Pending -> silent = 0
                is DeepSeekPoll.Completed -> {
                    val confirmed = DeepSeekPoll.confirmed(eval(DeepSeekBridge.call("ack", identity.json())))
                    if (!confirmed || epoch != document) {
                        paused = true
                        return WebReply.Failed(DeepSeekFailure.PageChanged)
                    }
                    logDebug("DeepSeek 网页版：收到回答（${poll.content.length} 字，${(System.currentTimeMillis() - started) / 1000} 秒）")
                    return WebReply.Answer(poll.content)
                }
                is DeepSeekPoll.TerminalFailure -> {
                    eval(DeepSeekBridge.call("ack", identity.json()))
                    if (!poll.notSent || poll.status == "uncertain") paused = true
                    return WebReply.Failed(DeepSeekFailure.fromCode(poll.code))
                }
                is DeepSeekPoll.Interrupted -> {
                    eval(DeepSeekBridge.call("ack", identity.json()))
                    paused = true
                    return WebReply.Failed(DeepSeekFailure.fromCode(poll.code))
                }
                is DeepSeekPoll.Rejected -> {
                    paused = true
                    return WebReply.Failed(DeepSeekFailure.PageChanged)
                }
                DeepSeekPoll.Invalid -> {
                    silent += 1
                    if (silent >= 8) {
                        cancel(identity)
                        paused = true
                        return WebReply.Failed(DeepSeekFailure.PageChanged)
                    }
                }
            }
            delay(500)
        }
        cancel(identity)
        paused = true
        return WebReply.Failed(DeepSeekFailure.Timeout)
    }

    private suspend fun cancel(identity: DeepSeekIdentity) {
        eval(DeepSeekBridge.call("cancel", identity.json()))
    }

    /** Shows the hint (banner over the workspace, no animation) while web mode is still on. Any thread. */
    fun post(failure: DeepSeekFailure, apiUsed: Boolean) {
        app.runOnMain {
            if (mode == SolverMode.DEEPSEEK_WEB) notice = DeepSeekNotice(failure, apiUsed)
        }
    }

    // MARK: Navigation

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val scheme = request.url.scheme?.lowercase() ?: ""
            // Web pages only: no app links / other URL schemes are ever opened from here.
            return scheme !in setOf("https", "http", "about", "blob", "data")
        }

        override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
            if (view !== webView) return
            epoch += 1
            loaded = false
            snapshot = null
            authId = null
            authRevision = null
            authPending = false
            fallbackAdapter?.let { view.evaluateJavascript(it, null) }
        }

        override fun onPageFinished(view: WebView, url: String?) {
            if (view !== webView) return
            loaded = true
            loadedAt = System.currentTimeMillis()
            app.scope.launch {
                try {
                    refreshStatus()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                }
            }
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (view !== webView || !request.isForMainFrame) return
            loaded = true
            logWarn("DeepSeek 网页版打开失败：${error.description}")
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            if (view !== webView) return true
            logWarn("DeepSeek 网页版页面进程已结束，重新创建页面")
            teardown()
            paused = paused || working
            open()
            return true
        }
    }
}
