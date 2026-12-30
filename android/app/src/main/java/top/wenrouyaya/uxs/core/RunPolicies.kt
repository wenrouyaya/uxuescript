package top.wenrouyaya.uxs.core

/**
 * How the scripts' confirms are answered (Android 1.0 (2)).
 *
 * The injected scripts ask through the bridge `confirm` command (course start 「课程开始」 with
 * readSeconds 5, 作业 / 考试 start, mid-run and result notices, 提交前复核). With 「自动确认」 on they are
 * answered `true` at once, without a dialog and without any reading countdown, so a run never waits
 * for a tap (also with the screen off). Exceptions are confirms that exist only to let the user decide:
 * 「提交前复核」 (when 「是否询问我提交」 is on), and since Android 1.0 (5) 「是否提交」 (考试自动交卷
 * off) and 「检测到题目」 (检测到题目先提示 on); those are always shown (with 跳过读秒 usable at once).
 */
object ConfirmPolicy {
    /** injected/chaoxing/questions/review.js REVIEW_TITLE. */
    const val REVIEW_TITLE = "提交前复核"

    /** injected/chaoxing/exam/submit.js confirmExamSubmit: 考试自动交卷 off asks the user (Android 1.0 (5)). */
    const val EXAM_SUBMIT_TITLE = "是否提交"

    /** injected/chaoxing/course/chapter/tasks/other.js 检测到题目先提示: asks the user (Android 1.0 (5)). */
    const val DETECTED_TITLE = "检测到题目"

    fun autoAccept(config: AppConfig, title: String?): Boolean {
        if (!config.general.autoConfirm) return false
        if (title == REVIEW_TITLE && config.options.reviewBeforeSubmit) return false
        // These two always need the user's choice; 自动确认 only answers the page's own routine dialogs.
        if (title == EXAM_SUBMIT_TITLE || title == DETECTED_TITLE) return false
        return true
    }

    /** Reading countdown of a confirm that is shown: 0 with 「跳过读秒」 (iOS RunNotices.readSeconds). */
    fun readSeconds(requested: Int, skipCountdown: Boolean): Int = if (skipCountdown) 0 else maxOf(0, requested)

    /**
     * The page's own window.alert / window.confirm (WebChromeClient): accepted at once while this
     * account runs and 「自动确认」 is on (nobody may be looking, e.g. screen off); otherwise shown.
     */
    fun autoAcceptPageDialog(config: AppConfig, running: Boolean): Boolean = config.general.autoConfirm && running
}

/**
 * When the background keep-alive (foreground service + wake lock) runs (Android 1.0 (2)).
 * On while 「后台保活」 is on and any account runs; off when the setting is turned off, or after
 * [GRACE_MS] without any running account (the page reload between two steps of one run reads as
 * "not running" for a moment, and a foreground service cannot be restarted from the background).
 */
object KeepAlivePolicy {
    const val GRACE_MS = 15_000L

    enum class Action { START, STOP, NONE }

    /** [idleSinceMs]: when the last running account stopped (null while something runs). */
    fun decide(enabled: Boolean, running: Boolean, serviceOn: Boolean, idleSinceMs: Long?, nowMs: Long): Action {
        if (enabled && running) return if (serviceOn) Action.NONE else Action.START
        if (!serviceOn) return Action.NONE
        if (!enabled) return Action.STOP
        val since = idleSinceMs ?: return Action.STOP
        return if (nowMs - since >= GRACE_MS) Action.STOP else Action.NONE
    }

    /** Milliseconds until a pending stop is due (for a re-check), or null. */
    fun recheckIn(enabled: Boolean, running: Boolean, serviceOn: Boolean, idleSinceMs: Long?, nowMs: Long): Long? {
        if (!enabled || running || !serviceOn || idleSinceMs == null) return null
        return maxOf(0L, GRACE_MS - (nowMs - idleSinceMs))
    }

    const val TITLE = "uXueScript 正在后台运行"

    /** Notification text: one line per running account, e.g. 「账号 1 · 运行中 · 视频」. */
    fun notificationText(lines: List<String>): String = when {
        lines.isEmpty() -> "等待下一步…"
        lines.size == 1 -> lines.first()
        else -> "${lines.size} 个账号运行中：" + lines.joinToString("；")
    }
}

/**
 * OEM background / autostart settings pages (one-time guide). Tried in order; the app-details page is
 * the last resort. Component names are the commonly documented ones and may move between OS versions.
 */
object OemSettings {
    data class Target(val pkg: String, val cls: String)

    private val xiaomi = listOf(
        Target("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
        Target("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"),
    )
    private val oppo = listOf(
        Target("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
        Target("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
        Target("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
        Target("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"),
    )
    private val vivo = listOf(
        Target("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
        Target("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
        Target("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"),
    )
    private val huawei = listOf(
        Target("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
        Target("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"),
        Target("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
    )
    private val samsung = listOf(
        Target("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity"),
        Target("com.samsung.android.sm_cn", "com.samsung.android.sm.ui.ram.AutoRunActivity"),
    )

    /** Candidates for this device (its own maker first, then the others), without duplicates. */
    fun candidates(manufacturer: String?, brand: String?): List<Target> {
        val text = "${manufacturer ?: ""} ${brand ?: ""}".lowercase()
        val own = when {
            listOf("xiaomi", "redmi", "poco").any { it in text } -> xiaomi
            listOf("oppo", "realme", "oneplus").any { it in text } -> oppo
            listOf("vivo", "iqoo").any { it in text } -> vivo
            listOf("huawei", "honor").any { it in text } -> huawei
            "samsung" in text -> samsung
            else -> emptyList()
        }
        return (own + xiaomi + oppo + vivo + huawei + samsung).distinct()
    }
}

/**
 * Android 1.0 Alpha 5: 同一份文档只注入一次页面入口脚本。
 *
 * Android WebView 的 onPageFinished 在重定向 / 子框架加载时可能对同一文档回调多次；Alpha 4
 * 去掉旧的 window.__uxsEntry 标记后，多份 core.js 同时运行，自动确认时会并发点击章节导致反复
 * 刷新，关闭自动确认时又会为同一「课程开始」反复弹窗。按 pageGeneration（onPageStarted 自增）
 * 去重：同一代文档只放行一次，真实刷新/跳转进入新代文档后照常注入。
 */
class PageInjectionGate {
    private var lastGeneration: Int = Int.MIN_VALUE

    fun shouldInject(generation: Int): Boolean {
        if (generation == lastGeneration) return false
        lastGeneration = generation
        return true
    }

    fun reset() {
        lastGeneration = Int.MIN_VALUE
    }
}
