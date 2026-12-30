package top.wenrouyaya.uxs.web

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.bridge.BridgeMessage
import top.wenrouyaya.uxs.bridge.BridgeProtocol
import top.wenrouyaya.uxs.core.AiTrace
import top.wenrouyaya.uxs.core.AiTraceUpdate
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.AppLog
import top.wenrouyaya.uxs.core.ConfirmPolicy
import top.wenrouyaya.uxs.core.AccountDailyStats
import top.wenrouyaya.uxs.core.DeepSeekRouting
import top.wenrouyaya.uxs.core.FillProgress
import top.wenrouyaya.uxs.core.KeepAlivePolicy
import top.wenrouyaya.uxs.core.RunTally
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.LogLevel
import top.wenrouyaya.uxs.core.PageFlags
import top.wenrouyaya.uxs.core.PageInjectionGate
import top.wenrouyaya.uxs.core.PageType
import top.wenrouyaya.uxs.core.PlaybackSpeed
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.UrlClassifier
import top.wenrouyaya.uxs.core.arrayValue
import top.wenrouyaya.uxs.core.boolValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.intValue
import top.wenrouyaya.uxs.core.isNull
import top.wenrouyaya.uxs.core.logDebug
import top.wenrouyaya.uxs.core.logError
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logTrace
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.core.stringValue
import top.wenrouyaya.uxs.quiz.FolioDecoder
import top.wenrouyaya.uxs.quiz.QuizError
import top.wenrouyaya.uxs.quiz.SolveObserver
import top.wenrouyaya.uxs.quiz.Solver

// Runtime state ported from ios/uXueScript/Web/AccountSession.swift.

data class CourseMetadata(val title: String, val cover: String) {
    fun json(): JsonElement = Js.obj("title" to JsonPrimitive(title), "cover" to JsonPrimitive(cover))
}

enum class CoursePhase { LOADING, EXECUTING, FINISHED }

data class TabProgress(val total: Int = 0, val index: Int = 0)
data class TaskProgress(val index: Int = 0, val category: String = "")

data class CourseProgress(
    val state: CoursePhase = CoursePhase.LOADING,
    val metadata: CourseMetadata? = null,
    val tab: TabProgress = TabProgress(),
    val task: TaskProgress = TaskProgress(),
)

/** Video / audio position read from the course page (进度 page). */
data class MediaState(val count: Int, val playing: Int, val current: Int, val duration: Int, val paused: Boolean, val rate: Double)

object TaskCategory {
    fun name(category: String): String = when (category) {
        "Video" -> "视频"
        "Audio" -> "音频"
        "PDF" -> "文档"
        "Quiz" -> "章节测验"
        "Classroom" -> "课堂回看"
        "Discuss" -> "讨论"
        "Work" -> "作业"
        else -> category
    }
}

/** The desktop keeps its own history of finished page loads for back / forward. */
class UrlStack {
    private val urls = ArrayList<String>()
    var index = 0; private set
    val current: String? get() = urls.getOrNull(index)
    val canBack: Boolean get() = index > 0
    val canForward: Boolean get() = index + 1 < urls.size

    fun push(url: String) {
        if (url == "about:blank" || current == url) return
        while (urls.size > index + 1) urls.removeAt(urls.size - 1)
        index = urls.size
        urls.add(url)
    }

    fun back(): String? = if (canBack) urls[--index] else null
    fun forward(): String? = if (canForward) urls[++index] else null
}

/** TaskSession: kept across page loads of one account, cleared by toolbar navigation. */
class TaskSession {
    var courseActive = false
    var returnTrip: Pair<String, String>? = null
    var completedTask: String? = null
    var resume = false
    var exam: Pair<String, JsonElement>? = null

    fun clear() {
        courseActive = false
        returnTrip = null
        completedTask = null
        resume = false
        exam = null
    }

    fun resumeCourse(): Boolean {
        val result = resume && courseActive
        resume = false
        courseActive = result
        if (!result) completedTask = null
        return result
    }
}

/** A pending course confirmation shown over the course page. */
class PromptRequest(
    val message: String,
    val title: String?,
    val readSeconds: Int,
    val confirmLabel: String,
    val cancelLabel: String,
    completion: (Boolean) -> Unit,
) {
    private val completions = mutableListOf(completion)
    val isOpen: Boolean get() = completions.isNotEmpty()

    /** Android 1.0 Alpha 5: 同一提示的重复请求合并，一次回答同时回应，不再用取消打断脚本。 */
    fun merge(message: String, title: String?, completion: (Boolean) -> Unit): Boolean {
        if (!isOpen || this.message != message || this.title != title) return false
        completions.add(completion)
        return true
    }

    fun finish(value: Boolean) {
        val pending = completions.toList()
        completions.clear()
        for (c in pending) c(value)
    }
}

/** The page's own alert / confirm / prompt (WebChromeClient). */
class PagePanel(val kind: Kind, val message: String, val defaultText: String?, private var done: ((Boolean, String?) -> Unit)?) {
    enum class Kind { ALERT, CONFIRM, PROMPT }

    fun finish(ok: Boolean, text: String?) {
        val d = done
        done = null
        d?.invoke(ok, text)
    }
}

/**
 * One 学习通 account: its WebView (own androidx.webkit Profile = own cookies / storage when the
 * device's WebView supports MULTI_PROFILE), script injection, bridge and course runtime.
 * All methods run on the main thread.
 */
@SuppressLint("SetJavaScriptEnabled")
class AccountSession(val id: String, private val app: AppModel, private val context: Context) {
    val label: String get() = "third-party-$id"
    val profileName: String get() = PROFILE_PREFIX + id
    private val main = Handler(Looper.getMainLooper())

    /** Whether this account has its own androidx.webkit Profile (cookie / storage isolation). */
    var isolated: Boolean = false; private set
    private var documentStartScripts: List<String>? = null

    lateinit var webView: UxsWebView; private set
    /** Bumped when the WebView instance is replaced (render process gone). */
    var webViewGeneration by mutableIntStateOf(0); private set

    var progress by mutableStateOf(CourseProgress()); private set
    var chapter by mutableStateOf(ChapterProgress()); private set
    var media by mutableStateOf<MediaState?>(null); private set
    var prompt by mutableStateOf<PromptRequest?>(null); private set
    var panel by mutableStateOf<PagePanel?>(null); private set
    var currentUrl by mutableStateOf<String?>(null); private set
    var isLoading by mutableStateOf(false); private set
    var canBack by mutableStateOf(false); private set
    var canForward by mutableStateOf(false); private set
    var solvingCount by mutableIntStateOf(0); private set
    var pageRun by mutableStateOf<String?>(null); private set
    var lastSolve by mutableStateOf<String?>(null); private set
    /** 作业 fill count of the current page (work.js `[uxs:fillProgress]`, Android 1.0 (4)). */
    var fill by mutableStateOf<FillProgress?>(null); private set
    /** 运行小结 of the last finished run (Android 1.0 (4)). */
    var lastRun by mutableStateOf<String?>(null); private set
    /** Android 1.0 Alpha 4: live AI run shown in the native「AI 进行中」panel. */
    var aiTrace by mutableStateOf(AiTrace()); private set
    /** Bumped on every main-frame navigation; stale solve results from an older page are discarded. */
    var pageGeneration by mutableIntStateOf(0); private set
    private val pageInjection = PageInjectionGate()
    private var manualToken = ""
    private var manualAwaitingSubmit = false
    private var manualSubmitted = false

    private val tracker = ChapterTracker()
    private var courseResuming = false
    private var chapterCourseKey: String? = null
    private var lastCatalogProbe = 0L
    private val history = UrlStack()
    val task = TaskSession()
    private val metadata = HashMap<String, CourseMetadata>()
    var destroyed = false; private set

    init {
        webView = createWebView()
    }

    val running: Boolean
        get() = progress.state == CoursePhase.EXECUTING || task.returnTrip != null || (task.courseActive && task.resume) ||
            task.exam != null || pageRun != null || solvingCount > 0

    val pageType: PageType get() = UrlClassifier.classify(currentUrl)

    // MARK: WebView

    private fun createWebView(): UxsWebView {
        val view = UxsWebView(context)
        // A profile must be set before anything else touches the WebView.
        isolated = false
        if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            try {
                ProfileStore.getInstance().getOrCreateProfile(profileName)
                WebViewCompat.setProfile(view, profileName)
                isolated = true
            } catch (e: Exception) {
                logWarn("账号网页数据隔离不可用：${e.javaClass.simpleName}")
            }
        }
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            displayZoomControls = false
            setSupportZoom(true)
            javaScriptCanOpenWindowsAutomatically = true
            setSupportMultipleWindows(false)
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            textZoom = 100
            userAgentString = AppInfo.DESKTOP_USER_AGENT
        }
        cookieManager()?.setAcceptThirdPartyCookies(view, true)
        // 后台保活: the renderer keeps its importance when the app is not visible (less likely killed).
        try {
            view.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false)
        } catch (_: Exception) {
        }
        view.forceVisible = keepAlive
        view.addJavascriptInterface(BridgePort(this), BridgeProtocol.INTERFACE_NAME)
        installScripts(view)
        view.webViewClient = Client()
        view.webChromeClient = Chrome()
        return view
    }

    /** Cookie store of this account (its profile's, else the shared one). */
    fun cookieManager(): CookieManager? = try {
        if (isolated) ProfileStore.getInstance().getProfile(profileName)?.cookieManager else CookieManager.getInstance()
    } catch (_: Exception) {
        null
    }

    /**
     * Same order as iOS installScripts (keep-alive and the iOS media volume adapter are not needed on
     * Android): bridge (main frame), console forwarding (main frame), desktop frame.js (all frames),
     * then the separate scroll fix. One document-start script each, so one failing does not stop the
     * next.
     */
    private fun installScripts(view: WebView) {
        val pieces = mutableListOf(BridgeProtocol.tauriBridge(label))
        Resources.script("webview-log")?.let { pieces.add(BridgeProtocol.mainFrameOnly(it)) }
        Resources.script("frame")?.let { pieces.add(it) } ?: logError("缺少内置脚本 frame.js")
        if (app.config.device.pageScrollFix) Resources.script("scroll-fix")?.let { pieces.add(it) }
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            for (source in pieces) WebViewCompat.addDocumentStartJavaScript(view, source, setOf("*"))
            documentStartScripts = null
        } else {
            logWarn("系统 WebView 版本过低，不支持文档开始脚本，改为页面开始加载时注入（子框架脚本可能缺失）")
            documentStartScripts = pieces
        }
    }

    fun load(url: String) {
        if (!destroyed) webView.loadUrl(url)
    }

    fun destroy() {
        destroyed = true
        main.removeCallbacks(endRunSummary)
        cancelPrompt()
        panel?.finish(false, null)
        panel = null
        webView.stopLoading()
        (webView.parent as? android.view.ViewGroup)?.removeView(webView)
        webView.destroy()
    }

    // MARK: Toolbar navigation: clears the task session.

    fun goHome(url: String) {
        endRun()
        load(url)
    }

    fun reload() {
        endRun()
        val current = history.current
        if (webView.url == null && current != null) load(current) else webView.reload()
    }

    fun goBack() {
        endRun()
        history.back()?.let { load(it) }
        syncHistory()
    }

    fun goForward() {
        endRun()
        history.forward()?.let { load(it) }
        syncHistory()
    }

    private fun endRun() {
        task.clear()
        pageRun = null
        progress = CourseProgress()
        media = null
        app.refreshRunningState()
    }

    private fun syncHistory() {
        canBack = history.canBack
        canForward = history.canForward
    }

    // MARK: Prompts

    private fun requestConfirm(message: String, options: JsonElement?, completion: (Boolean) -> Unit) {
        noteResultConfirm(message)
        val title = options["title"].stringValue
        // 「自动确认」: answered 确定 at once — no dialog, no reading countdown (ConfirmPolicy).
        if (ConfirmPolicy.autoAccept(app.config, title)) {
            logInfo("[${app.accountLabel(id)}] 已自动确认：${title ?: message.lineSequence().firstOrNull { it.isNotBlank() }?.take(40) ?: "确认"}")
            completion(true)
            app.refreshRunningState()
            return
        }
        val currentPrompt = prompt
        if (currentPrompt?.isOpen == true) {
            if (currentPrompt.merge(message, title, completion)) {
                logDebug("账号 [${app.accountLabel(id)}] 的重复课程确认请求已合并到同一提示")
                return
            }
            logDebug("账号 [${app.accountLabel(id)}] 正在显示其他确认，忽略新的确认请求")
            completion(false)
            return
        }
        lateinit var request: PromptRequest
        request = PromptRequest(
            message = message,
            title = title,
            readSeconds = maxOf(0, options["readSeconds"].intValue ?: 0),
            confirmLabel = options["confirmLabel"].stringValue ?: "Yes",
            cancelLabel = options["cancelLabel"].stringValue ?: "No",
        ) { value ->
            completion(value)
            if (prompt === request) prompt = null
        }
        prompt = request
    }

    fun answerPrompt(value: Boolean) {
        prompt?.finish(value)
        prompt = null
    }

    fun cancelPrompt() {
        val p = prompt ?: return
        prompt = null
        p.finish(false)
    }

    fun answerPanel(ok: Boolean, text: String?) {
        val p = panel ?: return
        panel = null
        p.finish(ok, text)
    }

    /** The result confirm of work.js / exam.js ends that answering run. */
    private fun noteResultConfirm(message: String) {
        val type = UrlClassifier.classify(webView.url)
        if (type != PageType.WORK && type != PageType.EXAM) return
        // Android 1.0 (5): 「是否提交」 is an open question; the run ends only after the user's answer.
        if (message.startsWith("答案已填写，是否提交？")) return
        if (message.startsWith("答案已填写") || message.startsWith("作业处理失败") || message.startsWith("考试处理失败")) {
            pageRun = null
            app.refreshRunningState()
        }
    }

    // MARK: Background keep-alive (Android 1.0 (2))

    /** 后台保活 is active for the app (service on): the WebView keeps reporting itself visible. */
    var keepAlive = false; private set
    /** The silent in-page AudioContext is on (this account runs while 后台保活 is active). */
    private var pageAudio = false

    fun setKeepAlive(active: Boolean, audio: Boolean) {
        if (destroyed) return
        if (active != keepAlive) {
            keepAlive = active
            webView.forceVisible = active
        }
        if (active) {
            // Never paused while a run is on: undo anything that paused the WebView or its timers.
            webView.onResume()
            webView.resumeTimers()
        }
        val wantAudio = active && audio
        if (wantAudio != pageAudio) {
            pageAudio = wantAudio
            webView.evaluateJavascript(KeepAliveScript.command(wantAudio)) { result ->
                logDebug("[keepalive] [${app.accountLabel(id)}] 页面静音保活 ${unwrapJsString(result) ?: result}")
            }
        }
    }

    /** One line for the 后台运行 notification. */
    fun statusLine(): String {
        val name = app.accountLabel(id)
        val state = when {
            solvingCount > 0 -> "AI 答题中"
            pageRun != null -> "${pageRun}运行中"
            progress.state == CoursePhase.EXECUTING -> {
                val task = progress.task.category.takeIf { it.isNotEmpty() }?.let { " · " + TaskCategory.name(it) } ?: ""
                val chapterText = if (chapter.total > 0) " · 章节 ${chapter.completed}/${chapter.total}" else ""
                "运行中$chapterText$task"
            }
            else -> "运行中"
        }
        return "$name · $state"
    }

    // MARK: Run summary (运行小结, Android 1.0 (4))

    private var runStartedAt: Long? = null
    private var tally = RunTally()
    private var wasRunning = false
    private val endRunSummary = Runnable { finishRunSummary() }

    /** Called by AppModel on every running-state refresh. A stop shorter than 15 s is the same run. */
    fun noteRunning(now: Boolean) {
        if (now == wasRunning) return
        wasRunning = now
        if (now) {
            main.removeCallbacks(endRunSummary)
            if (runStartedAt == null) {
                runStartedAt = System.currentTimeMillis()
                tally = RunTally()
            }
        } else if (runStartedAt != null) {
            main.removeCallbacks(endRunSummary)
            main.postDelayed(endRunSummary, KeepAlivePolicy.GRACE_MS)
        }
    }

    private fun finishRunSummary() {
        val started = runStartedAt ?: return
        if (running) return
        runStartedAt = null
        val ending = if (progress.state == CoursePhase.FINISHED) "已完成" else "已结束"
        val text = tally.summary(ending, System.currentTimeMillis() - started)
        lastRun = text
        logInfo("[${app.accountLabel(id)}] 运行小结：$text")
    }

    // MARK: Chapter

    private fun setChapter(changed: Boolean) {
        val old = chapter
        val next = tracker.chapter
        chapter = next
        val delta = AccountDailyStats.chapterDelta(old.completed, old.total, next.completed, next.total)
        if (delta > 0) {
            app.addChapters(id, delta)
            if (runStartedAt != null) tally = tally.copy(chapters = tally.chapters + delta)
        }
        if (changed) {
            app.setLast(id, progress.metadata?.title, next.title, next.completed, next.total)
            logInfo("[${app.accountLabel(id)}] 章节 → ${tracker.logText}（来源：${tracker.source?.label ?: "?"}）")
        }
    }

    /** Re-reads the course catalog of the running course page (after tab / task events and every tick). */
    fun probeCatalog(force: Boolean = false) {
        if (progress.state != CoursePhase.EXECUTING || UrlClassifier.classify(webView.url) != PageType.COURSE) return
        val now = System.currentTimeMillis()
        if (!force && now - lastCatalogProbe < 2000) return
        lastCatalogProbe = now
        webView.evaluateJavascript(ChapterTracker.CATALOG_PROBE) { result ->
            if (progress.state != CoursePhase.EXECUTING) return@evaluateJavascript
            val catalog = ChapterCatalog.parse(unwrapJsString(result)) ?: return@evaluateJavascript
            setChapter(tracker.applyCatalog(catalog))
        }
    }

    /** Video / audio position (进度 page); only while the course runs. */
    fun probeMedia() {
        if (progress.state != CoursePhase.EXECUTING) {
            if (media != null) media = null
            return
        }
        webView.evaluateJavascript(BridgeProtocol.MEDIA_PROBE) { result ->
            val obj = unwrapJsString(result)?.let { runCatching { Js.parse(it) }.getOrNull() }
            val first = obj["first"]
            media = if (obj == null || first.isNull) null else MediaState(
                count = obj["count"].intValue ?: 0,
                playing = obj["playing"].intValue ?: 0,
                current = first["t"].intValue ?: 0,
                duration = first["d"].intValue ?: 0,
                paused = first["paused"].boolValue ?: true,
                rate = (first["rate"] as? JsonPrimitive)?.content?.toDoubleOrNull() ?: 1.0,
            )
        }
    }

    /** Android 1.0 (5) 「识别本页题目并作答」: runs manual-answer once in the course page. */
    fun runManualAnswer() {
        if (running) {
            logWarn("[识别本页题目] 运行中不能手动识别")
            return
        }
        val source = Resources.script("manual-answer")
        if (source == null) {
            logError("缺少内置脚本 manual-answer.js")
            return
        }
        val token = System.currentTimeMillis().toString(36) + "-" + pageGeneration
        manualToken = token
        manualAwaitingSubmit = false
        manualSubmitted = false
        aiTrace = AiTrace(active = true, manual = true, scope = "识别本页题目", stage = "识别题目", startedAt = System.currentTimeMillis(), pageGeneration = pageGeneration)
        logInfo("[识别本页题目] 用户点按「识别本页题目并作答」")
        val prefix = "window.__uxsManualAnswerToken = ${Js.literal(token)}; window.__uxsManualAnswerSubmit = null;\n"
        webView.evaluateJavascript(prefix + source + "\n;undefined;", null)
    }

    /** Android 1.0 Alpha 4: manual-answer.js reports 识别 / 填写 / 部分完成 / 完成 / 失败 here. */
    private fun handleManualStatus(args: JsonElement) {
        val token = args["token"].stringValue ?: ""
        if (token != manualToken) return
        val event = args["event"].stringValue ?: return
        val total = args["total"].intValue ?: 0
        val filled = args["filled"].intValue ?: aiTrace.filled
        val skipped = args["skipped"].arrayValue?.size ?: 0
        val now = System.currentTimeMillis()
        when (event) {
            "identified" -> {
                aiTrace = aiTrace.copy(total = total, stage = "思考中", message = "已识别 $total 道题", startedAt = aiTrace.startedAt.takeIf { it > 0 } ?: now)
                logInfo("[识别本页题目] 识别到 $total 道题，开始作答")
            }
            "filling" -> aiTrace = aiTrace.copy(active = true, total = total, filled = filled, stage = "填写答案", message = "已填写 $filled / $total 题")
            "partial" -> {
                val failed = args["failed"].stringValue ?: ""
                aiTrace = AiTraceUpdate.finish(aiTrace, "等待人工", "${filled} 题已填 · $skipped 题需人工处理${if (failed.isNotEmpty()) " · $failed" else ""}")
                logWarn("[识别本页题目] 已填 $filled 题，$skipped 题需人工处理${if (failed.isNotEmpty()) "：$failed" else ""}")
            }
            "completed" -> {
                if (manualSubmitted) {
                    manualAwaitingSubmit = false
                    aiTrace = AiTraceUpdate.finish(aiTrace, "完成", "已填写 $filled / $total 题")
                    logInfo("[识别本页题目] 已填写 $filled / $total 题")
                } else if (!manualAwaitingSubmit) {
                    manualAwaitingSubmit = true
                    aiTrace = AiTraceUpdate.finish(aiTrace, "填写完成", "已填写 $filled / $total 题，等待确认提交")
                    requestManualSubmit(filled, total)
                }
            }
            "failed" -> {
                val message = args["message"].stringValue ?: "作答失败"
                aiTrace = AiTraceUpdate.finish(aiTrace, "失败", message)
                logError("[识别本页题目] $message")
            }
            "no_questions" -> aiTrace = AiTraceUpdate.finish(aiTrace, "未识别到题目", "本页没有识别到可作答的题目")
        }
    }

    private fun requestManualSubmit(filled: Int, total: Int) {
        if (prompt?.isOpen == true) {
            logDebug("[识别本页题目] 已有确认框，跳过重复提交询问")
            return
        }
        lateinit var request: PromptRequest
        request = PromptRequest(
            message = "已填写 $filled / $total 题，是否提交本页题目？",
            title = "识别本页题目",
            readSeconds = 0,
            confirmLabel = "提交",
            cancelLabel = "暂不提交",
        ) { ok ->
            if (manualAwaitingSubmit) {
                manualAwaitingSubmit = false
                if (ok) {
                    manualSubmitted = true
                    aiTrace = aiTrace.copy(active = true, stage = "提交中", message = "正在提交本页题目")
                    logInfo("[识别本页题目] 用户确认提交")
                    webView.evaluateJavascript("if (window.__uxsManualAnswerSubmit) window.__uxsManualAnswerSubmit(); undefined;", null)
                } else {
                    manualSubmitted = false
                    aiTrace = AiTraceUpdate.finish(aiTrace, "已保留答案", "已填写的答案保留在页面上，请逐题核对后自行提交")
                    logInfo("[识别本页题目] 用户选择暂不提交，答案已保留")
                }
            }
            if (prompt === request) prompt = null
        }
        prompt = request
    }

    /** Android 1.0 (5): answer the course script's `[uxs:flags?]` request with current switches. */
    private fun answerPageFlags() {
        val o = app.config.options
        webView.evaluateJavascript(PageFlags.script(o.answerOtherTasks, o.autoSubmitExam, o.promptOnDetectedQuestions), null)
    }

    // MARK: Status (CourseRuntime::apply_status)

    private fun applyStatus(status: JsonElement?) {
        val kind = status["kind"].stringValue ?: throw QuizError("无效的课程状态")
        val payload = status["payload"]
        when (kind) {
            "waiting" -> {
                progress = CourseProgress()
                resetChapterIfOtherCourse()
            }
            "start" -> {
                logInfo("账号 [${app.accountLabel(id)}] 课程任务开始")
                task.courseActive = true
                val courseId = UrlClassifier.queryItem(history.current, "courseId")
                progress = CourseProgress(state = CoursePhase.EXECUTING, metadata = courseId?.let { metadata[it] })
                if (!courseResuming) resetChapterIfOtherCourse()
                courseResuming = false
                chapterCourseKey = currentCourseKey()
                chapter = tracker.chapter
            }
            "chapter" -> {
                val changed = tracker.applyEvent(
                    payload["title"].stringValue ?: "",
                    payload["index"].intValue ?: 0,
                    payload["completed"].intValue ?: 0,
                    payload["total"].intValue ?: 0,
                )
                setChapter(changed)
            }
            "tab" -> {
                progress = progress.copy(tab = TabProgress(payload["total"].intValue ?: 0, payload["index"].intValue ?: 0))
                logTrace("账号 [${app.accountLabel(id)}] 章节页索引 ${progress.tab.index}，共 ${progress.tab.total} 页")
                probeCatalog()
            }
            "task" -> {
                progress = progress.copy(task = TaskProgress(payload["index"].intValue ?: 0, payload["category"].stringValue ?: ""))
                logTrace("账号 [${app.accountLabel(id)}] 任务点索引 ${progress.task.index}")
                probeCatalog()
            }
            "cancel" -> {
                logInfo("账号 [${app.accountLabel(id)}] 课程任务取消")
                task.clear()
                progress = CourseProgress()
                tracker.reset()
                chapter = tracker.chapter
                chapterCourseKey = null
                media = null
            }
            "finish" -> {
                logInfo("账号 [${app.accountLabel(id)}] 课程任务完成")
                task.clear()
                progress = progress.copy(state = CoursePhase.FINISHED)
                val last = tracker.finalChapter()
                val delta = last.completed - chapter.completed
                if (delta > 0 && last.total == chapter.total) {
                    app.addChapters(id, delta)
                    if (runStartedAt != null) tally = tally.copy(chapters = tally.chapters + delta)
                }
                app.setLast(id, progress.metadata?.title, last.title, last.completed, last.total)
                chapter = last
                media = null
            }
            else -> throw QuizError("未知的课程状态 $kind")
        }
        app.refreshRunningState()
    }

    private fun currentCourseKey(): String? = UrlClassifier.queryItem(history.current ?: webView.url, "courseId")

    private fun resetChapterIfOtherCourse() {
        val key = currentCourseKey()
        if (key != null && key == chapterCourseKey) return
        tracker.reset()
        chapter = tracker.chapter
        chapterCourseKey = null
    }

    // MARK: Script injection after load (core/script.rs load_on)

    private fun pageFinished(url: String?) {
        if (url == null) return
        if (pageAudio) webView.evaluateJavascript(KeepAliveScript.command(true), null)
        history.push(url)
        syncHistory()
        progress = CourseProgress()
        media = null
        currentUrl = url
        app.refreshRunningState()
        val type = UrlClassifier.classify(url)
        val entry = when (type) {
            PageType.COURSE -> "core"
            PageType.WORK -> "work"
            PageType.EXAM -> "exam"
            PageType.LOGIN -> "click-auto-login"
            else -> null
        }
        val who = app.accountLabel(id)
        if (entry == null) {
            logDebug("账号 [$who] 的 ${type.raw} 页面加载完成，${if (type == PageType.OTHER) "未匹配页面规则" else "无专用脚本"}")
            return
        }
        val source = Resources.script(entry)
        if (source == null) {
            logError("账号 [$who] 的 ${type.raw} 页面加载完成，脚本注入失败：缺少 $entry.js")
            return
        }
        // Android 1.0 Alpha 5: onPageFinished can fire more than once for one document (redirects /
        // sub-frame loads). Inject the entry script once per pageGeneration so duplicate instances
        // never race to confirm or click chapters; a real reload / redirect is a new generation.
        if (!pageInjection.shouldInject(pageGeneration)) {
            logDebug("账号 [$who] 的本文档已注入过 $entry.js，跳过重复注入")
            return
        }
        webView.evaluateJavascript(source + "\n;undefined;", null)
        logDebug("账号 [$who] 的 ${type.raw} 页面加载完成，已提交脚本 $entry.js")
    }

    // MARK: Bridge commands (the `webview = "chaoxing"` command set)

    /** Called by [BridgePort] on the JavaBridge thread; everything else happens on the main thread. */
    internal fun post(raw: String) {
        main.post { if (!destroyed) receive(raw) }
    }

    private fun receive(raw: String) {
        val message = BridgeProtocol.parse(raw) ?: return
        // The interface object exists in every frame; only answer while the main document is 学习通.
        if (UrlClassifier.classify(webView.url) == PageType.UNKNOWN) {
            reply(message.id, error = "此 Webview 不能调用命令 ${message.cmd}")
            return
        }
        val generation = webViewGeneration
        handle(message) { result ->
            if (generation != webViewGeneration || destroyed) return@handle
            result.fold({ reply(message.id, value = it) }, { reply(message.id, error = Solver.describe(it)) })
        }
    }

    private fun reply(id: String, value: JsonElement? = null, error: String? = null) {
        val envelope = if (error != null) BridgeProtocol.errorEnvelope(error) else BridgeProtocol.okEnvelope(value ?: JsonNull)
        val script = BridgeProtocol.replyScript(id, envelope) ?: return
        webView.evaluateJavascript(script, null)
    }

    private fun handle(message: BridgeMessage, done: (Result<JsonElement>) -> Unit) {
        val args = message.args
        val config = app.config
        when (message.cmd) {
            "options" -> {
                val o = config.options
                // 1.0 (3): the setting has no upper limit, but Chromium throws above 16x, so the scripts get ≤ 16.
                if (PlaybackSpeed.exceedsBrowser(o.lockSpeed) && warnedSpeed != o.lockSpeed) {
                    warnedSpeed = o.lockSpeed
                    logWarn(PlaybackSpeed.OVER_LIMIT_LOG)
                }
                done(Result.success(Js.obj(
                    "muteWebview" to JsonPrimitive(o.muteWebview),
                    "lockSpeed" to (PlaybackSpeed.effective(o.lockSpeed)?.let { JsonPrimitive(it) } ?: JsonNull),
                    "switchingCd" to (o.switchingCd?.let { JsonPrimitive(it) } ?: JsonNull),
                    "autoDiscuss" to JsonPrimitive(o.autoDiscuss),
                    "keepSpeedOnWatchDuration" to JsonPrimitive(o.keepSpeedOnWatchDuration),
                    "autoSubmitWork" to JsonPrimitive(o.autoSubmitWork),
                    "reviewBeforeSubmit" to JsonPrimitive(o.reviewBeforeSubmit),
                    "answerUnmarkedQuiz" to JsonPrimitive(o.answerUnmarkedQuiz),
                )))
            }
            "platform" -> done(Result.success(JsonPrimitive("android")))
            "plugin:log|log" -> {
                val level = LogLevel.of(args["level"].intValue ?: 3)
                val text = args["message"].stringValue ?: ""
                if (text.startsWith("[uxs:flags?]")) answerPageFlags()
                AppLog.log(level, text, "webview")
                FillProgress.parse(text, label)?.let { fill = FillProgress.merge(fill, it) }
                if (level == LogLevel.ERROR && runStartedAt != null) tally = tally.noting(text)
                done(Result.success(JsonNull))
            }
            "confirm" -> {
                val options = args["options"].takeIf { !it.isNull }
                requestConfirm(args["message"].stringValue ?: "", options) { done(Result.success(JsonPrimitive(it))) }
            }
            "send_status" -> done(runCatching { applyStatus(args["status"]); JsonNull })
            "insert_course_meta_map" -> {
                val courseId = args["courseId"].stringValue
                val title = args["metadata"]["title"].stringValue
                val cover = args["metadata"]["cover"].stringValue
                if (courseId == null || title == null || cover == null) {
                    done(Result.failure(QuizError("invalid args for command insert_course_meta_map")))
                } else {
                    metadata[courseId] = CourseMetadata(title, cover)
                    done(Result.success(JsonNull))
                }
            }
            "query_course_meta" -> done(Result.success(metadata[args["courseId"].stringValue ?: ""]?.json() ?: JsonNull))
            "course_automation" -> {
                val resume = task.resumeCourse()
                courseResuming = resume
                if (resume) logDebug("[${app.accountLabel(id)}] 已恢复上次课程任务")
                done(Result.success(JsonPrimitive(resume)))
            }
            "navigate_to_task" -> {
                val url = args["url"].stringValue
                val back = webView.url
                when {
                    url == null || !url.contains("://") -> done(Result.failure(QuizError("relative URL without a base")))
                    UrlClassifier.classify(url) == PageType.UNKNOWN -> done(Result.failure(QuizError("不支持的任务地址: $url")))
                    back == null -> done(Result.failure(QuizError("无法读取当前页面地址")))
                    else -> {
                        task.returnTrip = back to url
                        task.completedTask = null
                        task.resume = false
                        task.exam = null
                        load(url)
                        done(Result.success(JsonNull))
                    }
                }
            }
            "return_from_task" -> {
                val trip = task.returnTrip
                if (trip == null) {
                    done(Result.failure(QuizError("当前没有需要返回的任务")))
                } else {
                    task.returnTrip = null
                    task.resume = true
                    task.completedTask = trip.second
                    load(trip.first)
                    done(Result.success(JsonNull))
                }
            }
            "take_completed_task" -> {
                val url = args["url"].stringValue
                if (url == null) {
                    done(Result.failure(QuizError("relative URL without a base")))
                } else if (task.completedTask == url) {
                    task.completedTask = null
                    done(Result.success(JsonPrimitive(true)))
                } else {
                    done(Result.success(JsonPrimitive(false)))
                }
            }
            "save_exam_state" -> {
                val key = args["key"].stringValue
                val value = args["value"]
                if (key == null || value.isNull) {
                    done(Result.failure(QuizError("invalid args for command save_exam_state")))
                } else {
                    task.exam = key to value!!
                    app.refreshRunningState()
                    done(Result.success(JsonNull))
                }
            }
            "read_exam_state" -> {
                val key = args["key"].stringValue ?: ""
                val exam = task.exam
                done(Result.success(if (exam != null && exam.first == key) exam.second else JsonNull))
            }
            "clear_exam_state" -> {
                val key = args["key"].stringValue ?: ""
                if (task.exam?.first == key) task.exam = null
                app.refreshRunningState()
                done(Result.success(JsonNull))
            }
            "manual_answer_status" -> {
                handleManualStatus(args)
                done(Result.success(JsonNull))
            }
            "solve_questions" -> solveQuestions(args, done)
            else -> done(Result.failure(QuizError("command ${message.cmd} not found")))
        }
    }

    private fun solveQuestions(args: JsonElement, done: (Result<JsonElement>) -> Unit) {
        val allowPartial = args["allowPartial"].boolValue ?: false
        val folio = try {
            FolioDecoder.decodeFolio(args["payload"])
        } catch (e: Exception) {
            done(Result.failure(e))
            return
        }
        val type = UrlClassifier.classify(webView.url)
        if (type == PageType.COURSE && running) setChapter(tracker.applyQuizContext(folio.context.chapter))
        when (type) {
            PageType.WORK -> pageRun = "作业"
            PageType.EXAM -> pageRun = "考试"
            else -> {}
        }
        val snapshot = app.providerSnapshot()
        val general = app.config.general
        val mode = app.config.solverMode
        DeepSeekRouting.apiReason(mode, type)?.let { logInfo("答题方式为 DeepSeek 网页版，但$it") }
        val web = if (DeepSeekRouting.usesWeb(mode, type)) app.deepSeek else null
        val deepSeek = app.deepSeek.takeIf { web != null }
        val started = System.currentTimeMillis()
        val generation = pageGeneration
        // 手动作答脚本内部也调用 solve_questions：沿用「识别本页题目」轨迹，不另起一个自动任务面板。
        val manualContext = aiTrace.active && aiTrace.manual && manualToken.isNotEmpty()
        val traceEnabled = general.autoSolveStatus || manualContext
        val scopeName = when (type) {
            PageType.WORK -> "作业"
            PageType.EXAM -> "考试"
            PageType.COURSE -> "章节测验"
            else -> "自动答题"
        }
        if (traceEnabled) {
            aiTrace = if (manualContext) {
                aiTrace.copy(
                    active = true,
                    stage = if (web != null) "网页版思考中" else "思考中",
                    message = "已识别 ${folio.questionCount} 道题，正在作答",
                    reasoning = "",
                    source = "",
                )
            } else {
                AiTraceUpdate.start(scopeName, folio.questionCount, 0, manual = false, pageGeneration = generation, now = started)
                    .copy(stage = if (web != null) "网页版思考中" else "整理题目")
            }
        }
        val observer = if (!traceEnabled) null else SolveObserver(
            stream = general.autoSolveReasoning && web == null,
            detailedReasoning = general.detailedReasoning,
            onStarted = { questions, batches ->
                app.runOnMain {
                    if (generation == pageGeneration && aiTrace.active) {
                        aiTrace = aiTrace.copy(
                            total = questions,
                            batchesTotal = batches,
                            stage = if (web != null) "网页版思考中" else "思考中",
                        )
                    }
                }
            },
            onReasoning = { source, delta ->
                app.runOnMain {
                    if (generation == pageGeneration && aiTrace.active) {
                        aiTrace = AiTraceUpdate.reasoning(aiTrace.copy(stage = "思考中"), source, delta)
                    }
                }
            },
            onContentStarted = { source ->
                app.runOnMain {
                    if (generation == pageGeneration && aiTrace.active) {
                        aiTrace = AiTraceUpdate.stage(aiTrace.copy(source = source), "生成答案")
                    }
                }
            },
            onBatchAnswers = { source, answers ->
                app.runOnMain {
                    if (generation == pageGeneration && aiTrace.active) {
                        val lines = answers.joinToString("\n") { "${it.index}. ${it.content.take(120)}" }
                        aiTrace = AiTraceUpdate.reasoning(
                            aiTrace.copy(stage = "填写答案", source = source),
                            source,
                            "\n\n【$source】\n$lines",
                        )
                    }
                }
            },
            onBatchFinished = { answered, failed ->
                app.runOnMain {
                    if (generation == pageGeneration && aiTrace.active) aiTrace = AiTraceUpdate.batchDone(aiTrace, answered, failed)
                }
            },
        )
        solvingCount += 1
        lastSolve = "AI 答题中（${folio.questionCount} 题）"
        app.refreshRunningState()
        app.scope.launch {
            val result = runCatching {
                withContext(Dispatchers.Default) {
                    Solver.solve(snapshot, folio, general, allowPartial, web = web, onWebFailure = { failure, apiUsed ->
                        deepSeek?.post(failure, apiUsed)
                    }, observer = observer)
                }
            }
            val ms = System.currentTimeMillis() - started
            solvingCount = maxOf(0, solvingCount - 1)
            val stale = generation != pageGeneration
            if (traceEnabled) {
                aiTrace = when {
                    stale -> AiTraceUpdate.finish(aiTrace, "已丢弃", "页面已切换，旧结果未写入")
                    manualContext && result.isSuccess -> aiTrace.copy(
                        active = true,
                        stage = "填写答案",
                        message = "返回 ${result.getOrNull()?.size ?: 0} 条答案 · 耗时 $ms ms",
                    )
                    manualContext -> aiTrace.copy(active = true, stage = "思考中", message = Solver.describe(result.exceptionOrNull() ?: QuizError("未知错误")))
                    result.isSuccess -> AiTraceUpdate.finish(
                        aiTrace.copy(filled = maxOf(aiTrace.filled, result.getOrNull()?.size ?: 0)),
                        "完成",
                        "返回 ${result.getOrNull()?.size ?: 0} 条答案 · 耗时 ${ms} ms",
                    )
                    else -> AiTraceUpdate.finish(aiTrace, "失败", Solver.describe(result.exceptionOrNull() ?: QuizError("未知错误")))
                }
            }
            if (stale) {
                logInfo("页面已切换，丢弃旧页面的求解结果（${result.getOrNull()?.size ?: 0} 条）")
                done(Result.failure(QuizError("页面已切换，已丢弃旧求解结果")))
            } else result.fold({ answers ->
                logInfo("求解返回 ${answers.size} 条答案，耗时 $ms ms")
                lastSolve = "上次 AI 答题：返回 ${answers.size} 条答案${if (web != null) "（DeepSeek 网页版）" else ""}"
                app.addQuestions(id, answers.size)
                if (runStartedAt != null) tally = tally.copy(questions = tally.questions + answers.size)
                done(Result.success(Js.arr(answers.map { it.json() })))
            }, { error ->
                logError("求解失败，耗时 $ms ms: ${Solver.describe(error)}")
                lastSolve = "上次 AI 答题失败"
                done(Result.failure(error))
            })
            app.refreshRunningState()
        }
    }

    // MARK: Clients

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            if (!request.isForMainFrame) return false
            val url = request.url.toString()
            val scheme = request.url.scheme?.lowercase() ?: ""
            if (scheme in setOf("about", "blob", "data", "javascript")) return false
            val type = UrlClassifier.classify(url)
            val allowed = type != PageType.UNKNOWN
            logDebug("账号 [${app.accountLabel(id)}] ${if (allowed) "放行" else "拦截"}了 ${type.raw} 页面的导航请求：${UrlClassifier.host(url)}")
            return !allowed
        }

        override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
            if (view !== webView) return
            isLoading = true
            // A new document replaces the page: its confirmation and answering run end.
            pageGeneration += 1
            pageRun = null
            fill = null
            manualToken = ""
            manualAwaitingSubmit = false
            manualSubmitted = false
            if (aiTrace.active) {
                aiTrace = aiTrace.copy(active = false, stage = "已取消", message = "页面已刷新，旧页面的 AI 任务已丢弃")
            }
            cancelPrompt()
            documentStartScripts?.forEach { view.evaluateJavascript(it, null) }
        }

        override fun onPageFinished(view: WebView, url: String?) {
            if (view !== webView) return
            isLoading = false
            pageFinished(url)
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (view !== webView || !request.isForMainFrame) return
            isLoading = false
            logWarn("账号 [${app.accountLabel(id)}] 页面加载失败：${error.description}")
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            if (view !== webView) return true
            logError("账号 [${app.accountLabel(id)}] 的网页进程被系统终止（可能内存不足），正在重新加载")
            recreateWebView()
            return true
        }
    }

    private fun recreateWebView() {
        cancelPrompt()
        panel?.finish(false, null)
        panel = null
        val old = webView
        (old.parent as? android.view.ViewGroup)?.removeView(old)
        old.destroy()
        endRun()
        webView = createWebView()
        webViewGeneration += 1
        pageInjection.reset()
        history.current?.let { load(it) } ?: load(app.homeUrl)
    }

    private inner class Chrome : WebChromeClient() {
        override fun onJsAlert(view: WebView, url: String?, message: String?, result: JsResult): Boolean {
            if (ConfirmPolicy.autoAcceptPageDialog(app.config, running)) {
                logInfo("[${app.accountLabel(id)}] 运行中已自动关闭网页提示：${(message ?: "").take(60)}")
                result.confirm()
                return true
            }
            showPanel(PagePanel.Kind.ALERT, message ?: "", null) { _, _ -> result.confirm() }
            return true
        }

        override fun onJsConfirm(view: WebView, url: String?, message: String?, result: JsResult): Boolean {
            if (ConfirmPolicy.autoAcceptPageDialog(app.config, running)) {
                logInfo("[${app.accountLabel(id)}] 运行中已自动确认网页确认框：${(message ?: "").take(60)}")
                result.confirm()
                return true
            }
            showPanel(PagePanel.Kind.CONFIRM, message ?: "", null) { ok, _ -> if (ok) result.confirm() else result.cancel() }
            return true
        }

        override fun onJsPrompt(view: WebView, url: String?, message: String?, defaultValue: String?, result: JsPromptResult): Boolean {
            showPanel(PagePanel.Kind.PROMPT, message ?: "", defaultValue) { ok, text -> if (ok) result.confirm(text ?: "") else result.cancel() }
            return true
        }

        override fun onPermissionRequest(request: PermissionRequest) {
            request.deny()
        }
    }

    private fun showPanel(kind: PagePanel.Kind, message: String, defaultText: String?, done: (Boolean, String?) -> Unit) {
        panel?.finish(false, null)
        panel = PagePanel(kind, message, defaultText, done)
    }

    /** `addJavascriptInterface` object: the Android end of the iOS `uxs` message handler. */
    private class BridgePort(private val session: AccountSession) {
        @JavascriptInterface
        fun postMessage(message: String?) {
            if (message != null && message.length <= MAX_MESSAGE) session.post(message)
        }
    }

    companion object {
        const val PROFILE_PREFIX = "uxs-"
        private const val MAX_MESSAGE = 32 * 1024 * 1024
        /** 倍速 value the 16x notice was last logged for (once per value per app run, main thread only). */
        private var warnedSpeed: Double? = null

        /** evaluateJavascript hands back a JSON literal; a returned string comes JSON-quoted. */
        fun unwrapJsString(result: String?): String? {
            if (result == null || result == "null") return null
            return try { Js.parse(result).stringValue } catch (_: Exception) { null }
        }
    }
}
