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
import top.wenrouyaya.uxs.core.AccountTab
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.AppLog
import top.wenrouyaya.uxs.core.AppModelLimits
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.DeepSeekConfig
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
 * Main thread only. Foreground only: no service, no notifications, nothing kept alive.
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
        config = ConfigCodec.decode(if (configFile.exists()) configFile.readText() else null, preset)
        AppLog.setMinimumLevel(config.logLevel)
        AnswerCache.shared = AnswerCache(File(appContext.filesDir, "answer-cache.json")).also { it.enabled = config.answerCache }
        logInfo("uXueScript Android ${AppInfo.VERSION_NAME}（脚本 ${AppInfo.CORE_VERSION}）启动，恢复 ${config.tabs.size} 个账号")
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            logWarn("系统 WebView 不支持多配置文件（MULTI_PROFILE），多个账号将共用登录状态；请更新 Android System WebView")
        }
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
        update { c -> c.copy(tabs = c.tabs.map { if (it.id == id) it.copy(name = trimmed) else it }) }
    }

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

    // MARK: Running state (keep screen on while something runs, foreground only)

    var onRunningChanged: ((Boolean) -> Unit)? = null

    fun refreshRunningState() {
        val running = sessions.any { it.running }
        if (running != anyRunning) {
            anyRunning = running
            onRunningChanged?.invoke(running)
        }
    }

    /** Every 2 s while the Activity is shown: catalog + media position of running course pages. */
    fun tick() {
        for (session in sessions) {
            session.probeCatalog()
            session.probeMedia()
        }
        refreshRunningState()
    }
}
