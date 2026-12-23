package top.wenrouyaya.uxs.app

import android.content.Context
import android.content.MutableContextWrapper
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebStorage
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import top.wenrouyaya.uxs.core.AccountDailyStats
import top.wenrouyaya.uxs.core.AccountTab
import top.wenrouyaya.uxs.core.DailyStatsCodec
import top.wenrouyaya.uxs.core.LogLevel
import top.wenrouyaya.uxs.core.OverviewSnapshot
import top.wenrouyaya.uxs.core.StudyOverviewCodec
import top.wenrouyaya.uxs.core.logError
import top.wenrouyaya.uxs.web.DeepSeekWeb
import top.wenrouyaya.uxs.web.StudyOverviewReader
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.AppLog
import top.wenrouyaya.uxs.core.AppModelLimits
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.DeepSeekConfig
import top.wenrouyaya.uxs.core.KeepAlivePolicy
import top.wenrouyaya.uxs.core.LogEntry
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.quiz.AnswerCache
import top.wenrouyaya.uxs.quiz.ProviderSnapshot
import top.wenrouyaya.uxs.quiz.QuizError
import top.wenrouyaya.uxs.web.AccountSession
import java.io.File
import java.util.UUID

/**
 * Host state (ios App/AppModel.swift): configuration, accounts and their sessions, logs.
 * Main thread only. While an account runs and 「后台保活」 is on, [KeepAliveService] keeps the process,
 * the CPU and the WebViews running in the background (Android 1.0 (2)).
 */
class AppModel private constructor(private val appContext: Context) {
    companion object {
        @Volatile private var instance: AppModel? = null

        fun get(context: Context): AppModel = instance ?: synchronized(this) {
            instance ?: AppModel(context.applicationContext).also { instance = it }
        }
    }

    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val main = Handler(Looper.getMainLooper())
    private val configFile = File(appContext.filesDir, "config.json")
    val keys = KeyStore(appContext)
    private val logFile = LogFile(appContext)
    private val preset: DeepSeekConfig

    /** Context the WebViews are created with; its base is the Activity while one is shown. */
    val webContext = MutableContextWrapper(appContext)

    var config by mutableStateOf(AppConfig()); private set
    val sessions = mutableStateListOf<AccountSession>()
    val logs = mutableStateListOf<LogEntry>()
    var anyRunning by mutableStateOf(false); private set
    var keyRevision by mutableIntStateOf(0); private set
    var started = false; private set
    /** config.json exists but could not be parsed: run with defaults, never save over it (1.0 (4)). */
    var configDamaged = false; private set
    /** 「DeepSeek 网页版」 (Android 1.0 (4)); the object is cheap, its WebView is created on first use. */
    val deepSeek: DeepSeekWeb by lazy { DeepSeekWeb(this, appContext) }
    /** The DeepSeek WebView while it is parked in the course web stage (not on the DeepSeek page). */
    val deepSeekParked: top.wenrouyaya.uxs.web.UxsWebView? get() = deepSeek.parkedView

    private val dailyFile = File(appContext.filesDir, "daily-stats.json")
    private val overviewFile = File(appContext.filesDir, "study-overview.json")
    /** 「今日学习」 per account id (Android 1.0 (4)). */
    var dailyStats by mutableStateOf<Map<String, AccountDailyStats>>(emptyMap()); private set
    /** 「学习总览」 per account id (Android 1.0 (4)). */
    var overview by mutableStateOf<Map<String, OverviewSnapshot>>(emptyMap()); private set
    /** Account whose 学习总览 is being read (one at a time). */
    var overviewReading by mutableStateOf<String?>(null); private set
    var overviewMessage by mutableStateOf<String?>(null); private set

    fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else main.post(block)
    }

    init {
        Resources.reader = { rel ->
            try { appContext.assets.open("bundled/$rel").bufferedReader().use { it.readText() } } catch (_: Exception) { null }
        }
        AppLog.sink = { entry ->
            logFile.write(entry)
            main.post {
                logs.add(entry)
                if (logs.size > 3000) logs.removeRange(0, logs.size - 3000)
            }
        }
        preset = ConfigCodec.preset(Resources.text("Data/providers.default.json"))
        val exists = configFile.exists()
        val saved = if (exists) runCatching { configFile.readText() }.getOrNull() else null
        configDamaged = (exists && saved == null) || ConfigCodec.isDamaged(saved)
        config = ConfigCodec.decode(saved, preset)
        dailyStats = DailyStatsCodec.decode(runCatching { dailyFile.readText() }.getOrNull())
        overview = StudyOverviewCodec.decode(runCatching { overviewFile.readText() }.getOrNull())
        AppLog.setMinimumLevel(config.logLevel)
        AnswerCache.shared = AnswerCache(File(appContext.filesDir, "answer-cache.json")).also { it.enabled = config.answerCache }
        logInfo("uXueScript Android ${AppInfo.VERSION_NAME}（脚本 ${AppInfo.CORE_VERSION}）启动，恢复 ${config.tabs.size} 个账号")
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            logWarn("系统 WebView 不支持多配置文件（MULTI_PROFILE），多个账号将共用登录状态；请更新 Android System WebView")
        }
        if (configDamaged) logError("config.json 无法解析，本次运行使用默认设置且暂停保存，账号和设置文件不会被覆盖；可在「设置 › 隐私与数据」恢复出厂设置后重新保存")
        save()
    }

    val profilesSupported: Boolean get() = WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)

    /** Creates the sessions and loads every account's home (after the disclaimer was accepted). */
    fun start() {
        if (started) return
        started = true
        for (tab in config.tabs) sessions.add(AccountSession(tab.id, this, webContext))
        sessions.forEach { it.load(homeUrl) }
        cleanupProfiles()
    }

    // MARK: Persistence

    private fun save() {
        if (configDamaged) return
        try {
            val tmp = File(configFile.path + ".tmp")
            tmp.writeText(ConfigCodec.encode(config))
            if (!tmp.renameTo(configFile)) configFile.writeText(ConfigCodec.encode(config))
        } catch (e: Exception) {
            logWarn("保存配置失败: ${e.javaClass.simpleName}")
        }
    }

    fun update(change: (AppConfig) -> AppConfig) {
        val next = change(config)
        if (next == config) return
        config = next
        AppLog.setMinimumLevel(next.logLevel)
        AnswerCache.shared.enabled = next.answerCache
        save()
        refreshRunningState()
    }

    // MARK: Accounts

    val homeUrl: String get() = if (config.general.oldHome) "https://i.mooc.chaoxing.com/" else "https://i.chaoxing.com/"

    val activeSession: AccountSession? get() = sessions.firstOrNull { it.id == config.active } ?: sessions.firstOrNull()

    fun session(id: String): AccountSession? = sessions.firstOrNull { it.id == id }

    /** 「账号 N」 by position, or the user's own name for the tab. Never anything read from the page. */
    fun accountLabel(id: String): String {
        val index = config.tabs.indexOfFirst { it.id == id }
        return if (index >= 0) config.tabs[index].name else "账号"
    }

    fun select(id: String) {
        if (session(id) == null || config.active == id) return
        update { it.copy(active = id) }
    }

    fun nextAccountName(): String {
        val names = config.tabs.map { it.name }.toSet()
        var serial = 1
        while ("账号 $serial" in names) serial++
        return "账号 $serial"
    }

    fun addAccount(name: String) {
        if (config.tabs.size >= AppModelLimits.ACCOUNT_LIMIT) throw QuizError("最多添加 ${AppModelLimits.ACCOUNT_LIMIT} 个账号")
        val id = UUID.randomUUID().toString()
        val tab = AccountTab(id, name.trim().ifEmpty { nextAccountName() })
        update { it.copy(tabs = it.tabs + tab, active = id) }
        val session = AccountSession(id, this, webContext)
        sessions.add(session)
        session.load(homeUrl)
        logInfo("已新建账号 [${tab.name}]，当前共 ${config.tabs.size} 个账号")
    }

    fun rename(id: String, name: String) {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) return
        update { c -> c.copy(tabs = c.tabs.map { if (it.id == id) it.copy(name = trimmed.take(AccountTab.NAME_LIMIT)) else it }) }
    }

    /** 备注 (Android 1.0 (4)); blank clears it. */
    fun setNote(id: String, note: String) {
        val trimmed = note.trim().take(AccountTab.NOTE_LIMIT)
        update { c -> c.copy(tabs = c.tabs.map { if (it.id == id) it.copy(note = trimmed) else it }) }
    }

    fun accountNote(id: String): String = config.tabs.firstOrNull { it.id == id }?.note ?: ""

    fun removeAccount(id: String) {
        val index = config.tabs.indexOfFirst { it.id == id }
        if (index < 0) return
        if (config.tabs.size <= 1) throw QuizError("不能删除最后一个账号")
        val next = if (config.active != id) config.active else (config.tabs.getOrNull(index + 1) ?: config.tabs[index - 1]).id
        val session = session(id)
        val profile = session?.profileName
        session?.destroy()
        sessions.removeAll { it.id == id }
        update { c -> c.copy(tabs = c.tabs.filter { it.id != id }, active = next) }
        profile?.let { deleteProfileLater(it) }
        if (id in dailyStats) {
            dailyStats = dailyStats - id
            scheduleDailySave()
        }
        if (id in overview) {
            overview = overview - id
            saveOverview()
        }
        logInfo("已删除账号，剩余 ${config.tabs.size} 个账号")
    }

    private fun deleteProfileLater(name: String) {
        if (!profilesSupported) return
        main.postDelayed({
            try {
                ProfileStore.getInstance().deleteProfile(name)
            } catch (e: Exception) {
                logWarn("[profiles] 网页数据暂时无法删除，下次启动时再清理：${e.javaClass.simpleName}")
            }
        }, 1000)
    }

    /** Removes the profiles of accounts that no longer exist. */
    private fun cleanupProfiles() {
        if (!profilesSupported) return
        try {
            val store = ProfileStore.getInstance()
            val keep = config.tabs.map { AccountSession.PROFILE_PREFIX + it.id }.toSet()
            var removed = 0
            for (name in store.allProfileNames) {
                if (name.startsWith(AccountSession.PROFILE_PREFIX) && name !in keep) {
                    if (runCatching { store.deleteProfile(name) }.getOrDefault(false)) removed++
                }
            }
            logInfo("[profiles] 配置账号 ${keep.size}，已清理 $removed")
        } catch (e: Exception) {
            logWarn("[profiles] 清理失败：${e.javaClass.simpleName}")
        }
    }

    /** 清除网页数据 of one account: cookies, storage and cache; then back to the home page. */
    fun clearWebData(id: String) {
        val session = session(id) ?: return
        session.cancelPrompt()
        session.webView.clearCache(true)
        session.webView.clearHistory()
        if (session.isolated) {
            try {
                val profile = ProfileStore.getInstance().getProfile(session.profileName)
                profile?.cookieManager?.removeAllCookies(null)
                profile?.webStorage?.deleteAllData()
            } catch (e: Exception) {
                logWarn("清除网页数据失败：${e.javaClass.simpleName}")
            }
        } else {
            CookieManager.getInstance().removeAllCookies(null)
            WebStorage.getInstance().deleteAllData()
        }
        session.goHome(homeUrl)
        logInfo("已清除 [${accountLabel(id)}] 的网页数据")
    }

    /** 恢复出厂设置: every account, its web data, the API key, the answer cache and all settings. */
    fun factoryReset() {
        val old = sessions.toList()
        sessions.clear()
        old.forEach { it.destroy() }
        keys.removeAll()
        AnswerCache.shared.clear()
        deepSeek.resetForFactory()
        dailyStats = emptyMap()
        runCatching { dailyFile.delete() }
        overview = emptyMap()
        runCatching { overviewFile.delete() }
        studyMarks.clear()
        configDamaged = false
        if (!profilesSupported) {
            CookieManager.getInstance().removeAllCookies(null)
            WebStorage.getInstance().deleteAllData()
        }
        config = AppConfig(deepseek = preset)
        save()
        keyRevision++
        old.forEach { deleteProfileLater(it.profileName) }
        started = false
        refreshRunningState()
        logInfo("已恢复出厂设置")
    }

    // MARK: AI

    fun apiKey(): String? = keys.get(DeepSeekConfig.PROVIDER_ID)

    fun setApiKey(raw: String) {
        val value = KeyStore.validate(raw)
        keys.set(DeepSeekConfig.PROVIDER_ID, value)
        keyRevision++
        logInfo("已更新 DeepSeek 的 API Key 配置，已配置: ${value != null}")
    }

    fun providerSnapshot(): ProviderSnapshot {
        val key = apiKey()
        if (key == null) logWarn("DeepSeek 未配置 API Key，请求将不带身份验证")
        return ProviderSnapshot(config.deepseek, key)
    }

    val defaultModels: List<String> get() = preset.models
    val defaultBaseUrl: String get() = preset.baseUrl

    // MARK: Running state (keep screen on, background keep-alive)

    var onRunningChanged: ((Boolean) -> Unit)? = null
    /** Called once per run start (not running → running) while 后台保活 is on: permission prompts. */
    var onRunStarted: (() -> Unit)? = null

    /** The Activity is started (visible); the 2 s ticker runs there, the background ticker otherwise. */
    var activityVisible = false
        set(value) {
            if (field == value) return
            field = value
            if (!value) scheduleBackgroundTick()
        }

    /** KeepAliveService was started by us and not stopped yet. */
    var keepAliveOn by mutableStateOf(false); private set
    private var idleSince: Long? = null
    /** A refused start (system says no, e.g. from the background) is retried at most once a minute. */
    private var lastStartFailure = 0L
    private val keepAliveRecheck = Runnable { refreshRunningState() }

    fun refreshRunningState() {
        for (session in sessions) session.noteRunning(session.running)
        sampleStudy(force = false)
        val running = sessions.any { it.running }
        if (running != anyRunning) {
            anyRunning = running
            idleSince = if (running) null else System.currentTimeMillis()
            onRunningChanged?.invoke(running)
            if (running && config.device.backgroundKeepAlive) onRunStarted?.invoke()
        }
        updateKeepAlive()
    }

    private fun updateKeepAlive() {
        val enabled = config.device.backgroundKeepAlive
        val now = System.currentTimeMillis()
        when (KeepAlivePolicy.decide(enabled, anyRunning, keepAliveOn, idleSince, now)) {
            KeepAlivePolicy.Action.START -> if (now - lastStartFailure >= 60_000L) {
                keepAliveOn = KeepAliveService.start(appContext, notificationText())
                if (!keepAliveOn) lastStartFailure = now
                if (keepAliveOn && !activityVisible) scheduleBackgroundTick()
            }
            KeepAlivePolicy.Action.STOP -> {
                KeepAliveService.stop(appContext)
                keepAliveOn = false
            }
            KeepAlivePolicy.Action.NONE -> {}
        }
        for (session in sessions) session.setKeepAlive(keepAliveOn, audio = keepAliveOn && session.running)
        if (keepAliveOn) KeepAliveService.update(appContext, notificationText())
        main.removeCallbacks(keepAliveRecheck)
        KeepAlivePolicy.recheckIn(enabled, anyRunning, keepAliveOn, idleSince, now)?.let { main.postDelayed(keepAliveRecheck, it + 250) }
    }

    private fun notificationText(): String =
        KeepAlivePolicy.notificationText(sessions.filter { it.running }.map { it.statusLine() })

    /** While the Activity is not visible and keep-alive runs: the same tick every 3 s from here. */
    private val backgroundTick = object : Runnable {
        override fun run() {
            if (activityVisible || !keepAliveOn) return
            tick()
            main.postDelayed(this, 3000)
        }
    }

    private fun scheduleBackgroundTick() {
        main.removeCallbacks(backgroundTick)
        if (!activityVisible && keepAliveOn) main.postDelayed(backgroundTick, 3000)
    }

    /** Every 2 s while the Activity is shown: catalog + media position of running course pages. */
    fun tick() {
        for (session in sessions) {
            session.probeCatalog()
            session.probeMedia()
        }
        refreshRunningState()
        sampleStudy(force = true)
        heartbeat()
    }

    // MARK: 保活心跳 (Android 1.0 (4)): one keepalive log line every 10 s while an account runs

    private var lastBeat = 0L

    private fun heartbeat() {
        val running = sessions.filter { it.running }
        val now = System.currentTimeMillis()
        if (running.isEmpty() || now - lastBeat < 10_000) return
        lastBeat = now
        val state = if (activityVisible) "前台" else "后台"
        AppLog.log(LogLevel.INFO, "保活心跳（$state${if (keepAliveOn) "，后台保活开" else ""}）：" + running.joinToString("；") { it.statusLine() }, "keepalive")
    }

    // MARK: 今日学习 (Android 1.0 (4), port of ios DailyStatsStore)

    private val studyMarks = HashMap<String, Long>()
    private val dailySave = Runnable { saveDaily() }

    /** Adds the time since the previous sample to each account that was 运行中 then. */
    private fun sampleStudy(force: Boolean) {
        val now = System.currentTimeMillis()
        val running = sessions.filter { it.running }.map { it.id }.toSet()
        if (!force && running == studyMarks.keys) return
        for ((id, mark) in studyMarks) {
            if (session(id) != null) updateDaily(id, now) { it.addStudy(mark, now) }
        }
        studyMarks.clear()
        for (id in running) studyMarks[id] = now
    }

    fun today(id: String, nowMs: Long = System.currentTimeMillis()): AccountDailyStats =
        (dailyStats[id] ?: AccountDailyStats(AccountDailyStats.dayKey(nowMs))).current(nowMs)

    private fun updateDaily(id: String, nowMs: Long, change: (AccountDailyStats) -> AccountDailyStats) {
        val old = dailyStats[id] ?: AccountDailyStats(AccountDailyStats.dayKey(nowMs))
        val next = change(old.current(nowMs))
        if (next == dailyStats[id]) return
        dailyStats = dailyStats + (id to next)
        scheduleDailySave()
    }

    fun addChapters(id: String, count: Int) {
        if (count > 0) updateDaily(id, System.currentTimeMillis()) { it.addChapters(count, System.currentTimeMillis()) }
    }

    fun addQuestions(id: String, count: Int) {
        if (count > 0) updateDaily(id, System.currentTimeMillis()) { it.addQuestions(count, System.currentTimeMillis()) }
    }

    fun setLast(id: String, course: String?, chapterTitle: String, completed: Int, total: Int) {
        val now = System.currentTimeMillis()
        updateDaily(id, now) { it.withLast(course, chapterTitle, completed, total, now) }
    }

    private var dailySavePending = false

    /** At most one write every 5 s (not reset by later changes, so a long run still saves). */
    private fun scheduleDailySave() {
        if (dailySavePending) return
        dailySavePending = true
        main.postDelayed(dailySave, 5000)
    }

    private fun saveDaily() {
        dailySavePending = false
        try {
            dailyFile.writeText(DailyStatsCodec.encode(dailyStats))
        } catch (e: Exception) {
            logWarn("今日统计保存失败：${e.javaClass.simpleName}")
        }
    }

    // MARK: 学习总览 (Android 1.0 (4), port of ios StudyOverviewReader)

    fun refreshOverview(id: String) {
        val session = session(id) ?: return
        if (overviewReading != null) return
        overviewReading = id
        overviewMessage = null
        val reader = StudyOverviewReader(webContext, session.profileName.takeIf { session.isolated })
        scope.launch {
            val result = try {
                reader.read()
            } catch (e: Exception) {
                logWarn("[学习总览] 读取出错：${e.javaClass.simpleName}")
                null
            } finally {
                reader.release()
            }
            val snapshot = result?.snapshot
            if (snapshot != null && session(id) != null) {
                overview = overview + (id to snapshot)
                saveOverview()
            } else {
                overviewMessage = result?.error ?: StudyOverviewReader.FAILED
            }
            overviewReading = null
        }
    }

    private fun saveOverview() {
        try {
            overviewFile.writeText(StudyOverviewCodec.encode(overview))
        } catch (e: Exception) {
            logWarn("学习总览保存失败：${e.javaClass.simpleName}")
        }
    }
}
