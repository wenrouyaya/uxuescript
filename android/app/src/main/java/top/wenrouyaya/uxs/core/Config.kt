package top.wenrouyaya.uxs.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.UUID
import kotlin.math.roundToInt

/** Course options passed to the page scripts (`options` command), as OptionsConfig on iOS. */
data class OptionsConfig(
    val muteWebview: Boolean = true,
    val lockSpeed: Double? = null,
    val switchingCd: Double? = 1.0,
    val autoDiscuss: Boolean = false,
    val keepSpeedOnWatchDuration: Boolean = false,
    /** Android 1.0 (2): default ON (作业全部作答后自动提交), as in the user's iOS setup. */
    val autoSubmitWork: Boolean = true,
    /** Android 1.0 (5): 「是否询问我提交」 (原提交前复核), default ON; chapter quizzes never ask. */
    val reviewBeforeSubmit: Boolean = true,
    /** Android 1.0 (5): 「考试自动交卷」, default OFF; off asks 是否提交 first. */
    val autoSubmitExam: Boolean = false,
    /** Android 1.0 (5): 「检测到题目先提示」, default ON. */
    val promptOnDetectedQuestions: Boolean = true,
    val answerUnmarkedQuiz: Boolean = false,
    /** Android 1.0 (5): 「其他任务点里的题也作答（实验）」, default OFF. */
    val answerOtherTasks: Boolean = false,
)

data class GeneralConfig(
    val oldHome: Boolean = false,
    /** Android 1.0 (2): default ON — a shown confirm has no reading countdown. */
    val skipCountdown: Boolean = true,
    /** Android 1.0 (2) 「自动确认」, default ON: the scripts' confirms are answered 确定 at once (ConfirmPolicy). */
    val autoConfirm: Boolean = true,
    val concurrency: Int = 10,
    val batchSize: Int = 5,
    /** Android 1.0 Alpha 4: 自动答题过程显示 (default ON). */
    val autoSolveStatus: Boolean = true,
    /** Android 1.0 Alpha 4: 自动答题思考过程 (default ON). */
    val autoSolveReasoning: Boolean = true,
    /** Android 1.0 Alpha 4: 详细思考流 (default ON). */
    val detailedReasoning: Boolean = true,
)

data class DeviceConfig(
    val keepScreenOn: Boolean = true,
    val pageScrollFix: Boolean = true,
    /** Android 1.0 (2) 「后台保活」, default ON: foreground service + wake lock while an account runs. */
    val backgroundKeepAlive: Boolean = true,
)

/** [note]: 备注 (Android 1.0 (4), optional, the user's own words, this device only). */
data class AccountTab(val id: String, val name: String, val note: String = "") {
    companion object {
        const val NAME_LIMIT = 20
        const val NOTE_LIMIT = 40
    }
}

/** DeepSeek only (user, 2026-12-23). Preset from providers.default.json "deepseek". */
data class DeepSeekConfig(
    val baseUrl: String = DEFAULT_BASE_URL,
    val models: List<String> = DEFAULT_MODELS,
    val model: String = DEFAULT_MODELS.first(),
    val extraBody: JsonElement? = null,
) {
    companion object {
        const val PROVIDER_ID = "deepseek"
        const val NAME = "DeepSeek"
        const val DEFAULT_BASE_URL = "https://api.deepseek.com/chat/completions"
        val DEFAULT_MODELS = listOf("deepseek-flash", "deepseek-v4-pro")
    }
}

data class AppConfig(
    val version: String = AppInfo.CORE_VERSION,
    val tabs: List<AccountTab> = listOf(AccountTab(UUID.randomUUID().toString(), "账号 1")),
    val active: String = tabs.first().id,
    val logLevel: String = "INFO",
    val options: OptionsConfig = OptionsConfig(),
    val general: GeneralConfig = GeneralConfig(),
    val device: DeviceConfig = DeviceConfig(),
    val deepseek: DeepSeekConfig = DeepSeekConfig(),
    val answerCache: Boolean = true,
    /** Android 1.0 (4): 答题方式 (default API). */
    val solverMode: SolverMode = SolverMode.API,
    /** Android 1.0 (4): 「学习总览」 (default off, like iOS). */
    val studyOverview: Boolean = false,
    val disclaimerAccepted: Boolean = false,
    /** Revision of the Android defaults this config was written with (1.0 (1) wrote none → 1). */
    val defaultsRevision: Int = ConfigCodec.DEFAULTS_REVISION,
)

/** Slider stops of 等待时间 and AI limits (ios Welcome/AppLayer.swift CourseOptionStops); 倍速 is PlaybackSpeed. */
object CourseOptionStops {
    const val WAIT_MAX = 10.0
    const val WAIT_STEP = 0.5
    const val WAIT_DEFAULT = 1.0

    fun waitPosition(value: Double?): Double {
        if (value == null || !value.isFinite() || value <= 0) return 0.0
        val clamped = minOf(WAIT_MAX, value)
        val stepped = Math.round(clamped / WAIT_STEP) * WAIT_STEP
        return if (stepped > 0) stepped else WAIT_STEP
    }

    fun clampedWait(value: Double?): Double? {
        if (value == null || !value.isFinite()) return null
        if (value <= 0) return null
        return if (value > WAIT_MAX) WAIT_MAX else value
    }

    val waitMaxIndex: Int get() = (WAIT_MAX / WAIT_STEP).roundToInt()
    fun waitIndex(value: Double?): Int = (waitPosition(value) / WAIT_STEP).roundToInt()
    fun wait(atIndex: Int): Double? {
        val index = atIndex.coerceIn(0, waitMaxIndex)
        return if (index == 0) null else index * WAIT_STEP
    }
    fun waitLabel(atIndex: Int): String {
        val value = wait(atIndex) ?: return "不等待"
        return if (value == Math.floor(value)) "${value.toInt()} 秒" else "$value 秒"
    }

    /** Concurrency 1…50, batch 1…50 (non-zero like NonZeroU32; 0 / garbage → default). */
    fun clampedConcurrency(value: Int?): Int = if (value == null || value <= 0) 10 else value.coerceAtMost(50)
    fun clampedBatch(value: Int?): Int = if (value == null || value <= 0) 5 else value.coerceAtMost(50)
}

/** JSON (de)serialization of [AppConfig]; missing / malformed fields fall back to defaults. */
object ConfigCodec {
    /**
     * 2 = Android 1.0 (2): 跳过读秒, 自动确认, 作业自动提交 and 后台保活 default ON.
     * 3 = Android 1.0 (5): 「是否询问我提交」 (reviewBeforeSubmit) default ON once; other v2 defaults unchanged.
     * 4 = Android 1.0 Alpha 4: AI 过程与思考流三个开关 default ON; older configs missing them get defaults.
     */
    const val DEFAULTS_REVISION = 4

    fun encode(c: AppConfig): String {
        val o = c.options
        val g = c.general
        val d = c.device
        val ds = c.deepseek
        fun num(v: Double?): JsonElement = v?.let { JsonPrimitive(it) } ?: JsonNull
        val json = Js.obj(
            "version" to JsonPrimitive(c.version),
            "tabs" to Js.arr(c.tabs.map { Js.obj("id" to JsonPrimitive(it.id), "name" to JsonPrimitive(it.name), "note" to JsonPrimitive(it.note)) }),
            "active" to JsonPrimitive(c.active),
            "logLevel" to JsonPrimitive(c.logLevel),
            "options" to Js.obj(
                "muteWebview" to JsonPrimitive(o.muteWebview),
                "lockSpeed" to num(o.lockSpeed),
                "switchingCd" to num(o.switchingCd),
                "autoDiscuss" to JsonPrimitive(o.autoDiscuss),
                "keepSpeedOnWatchDuration" to JsonPrimitive(o.keepSpeedOnWatchDuration),
                "autoSubmitWork" to JsonPrimitive(o.autoSubmitWork),
                "reviewBeforeSubmit" to JsonPrimitive(o.reviewBeforeSubmit),
                "autoSubmitExam" to JsonPrimitive(o.autoSubmitExam),
                "promptOnDetectedQuestions" to JsonPrimitive(o.promptOnDetectedQuestions),
                "answerUnmarkedQuiz" to JsonPrimitive(o.answerUnmarkedQuiz),
                "answerOtherTasks" to JsonPrimitive(o.answerOtherTasks),
            ),
            "general" to Js.obj(
                "oldHome" to JsonPrimitive(g.oldHome),
                "skipCountdown" to JsonPrimitive(g.skipCountdown),
                "autoConfirm" to JsonPrimitive(g.autoConfirm),
                "concurrency" to JsonPrimitive(g.concurrency),
                "batchSize" to JsonPrimitive(g.batchSize),
                "autoSolveStatus" to JsonPrimitive(g.autoSolveStatus),
                "autoSolveReasoning" to JsonPrimitive(g.autoSolveReasoning),
                "detailedReasoning" to JsonPrimitive(g.detailedReasoning),
            ),
            "device" to Js.obj(
                "keepScreenOn" to JsonPrimitive(d.keepScreenOn),
                "pageScrollFix" to JsonPrimitive(d.pageScrollFix),
                "backgroundKeepAlive" to JsonPrimitive(d.backgroundKeepAlive),
            ),
            "deepseek" to Js.obj(
                "baseUrl" to JsonPrimitive(ds.baseUrl),
                "models" to Js.arr(ds.models.map { JsonPrimitive(it) }),
                "model" to JsonPrimitive(ds.model),
                "extraBody" to (ds.extraBody ?: JsonNull),
            ),
            "answerCache" to JsonPrimitive(c.answerCache),
            "solverMode" to JsonPrimitive(c.solverMode.raw),
            "studyOverview" to JsonPrimitive(c.studyOverview),
            "disclaimerAccepted" to JsonPrimitive(c.disclaimerAccepted),
            "defaultsRevision" to JsonPrimitive(c.defaultsRevision),
        )
        return json.toString()
    }

    /**
     * Android 1.0 (4): a config file that exists but is not a JSON object (damaged). The app then
     * runs with defaults and does NOT save over it (iOS ConfigStore: 暂停保存), so accounts are not lost.
     */
    fun isDamaged(text: String?): Boolean {
        if (text.isNullOrBlank()) return false
        return try { Js.parse(text) !is JsonObject } catch (_: Exception) { true }
    }

    /** [preset] is the "deepseek" entry of providers.default.json (models refresh on version change). */
    fun decode(text: String?, preset: DeepSeekConfig = DeepSeekConfig()): AppConfig {
        val fresh = AppConfig(deepseek = preset)
        if (text.isNullOrBlank()) return fresh
        val root = try { Js.parse(text) as? JsonObject } catch (_: Exception) { null } ?: return fresh
        val defaults = OptionsConfig()
        val generalDefaults = GeneralConfig()
        val deviceDefaults = DeviceConfig()
        val savedRevision = root["defaultsRevision"].intValue ?: 1
        // Saved before revision 2: the 1.0 (2) ON defaults replace the old saved OFF values once.
        val upgradeV2 = savedRevision < 2
        // Saved before revision 3: 「是否询问我提交」 moves to ON once, without touching other choices.
        val upgradeV3 = savedRevision < 3
        fun upgraded(saved: Boolean?, fallback: Boolean): Boolean = if (upgradeV2) fallback else saved ?: fallback
        val o = root["options"]
        fun optDouble(e: JsonElement?, key: String, fallback: Double?): Double? {
            val obj = e as? JsonObject ?: return fallback
            if (!obj.containsKey(key)) return fallback
            return obj[key].doubleValue
        }
        val options = OptionsConfig(
            muteWebview = o["muteWebview"].boolValue ?: defaults.muteWebview,
            lockSpeed = PlaybackSpeed.loaded(optDouble(o, "lockSpeed", null)),
            switchingCd = CourseOptionStops.clampedWait(optDouble(o, "switchingCd", defaults.switchingCd)),
            autoDiscuss = o["autoDiscuss"].boolValue ?: false,
            keepSpeedOnWatchDuration = o["keepSpeedOnWatchDuration"].boolValue ?: false,
            autoSubmitWork = upgraded(o["autoSubmitWork"].boolValue, defaults.autoSubmitWork),
            reviewBeforeSubmit = if (upgradeV3) defaults.reviewBeforeSubmit else o["reviewBeforeSubmit"].boolValue ?: defaults.reviewBeforeSubmit,
            autoSubmitExam = o["autoSubmitExam"].boolValue ?: defaults.autoSubmitExam,
            promptOnDetectedQuestions = o["promptOnDetectedQuestions"].boolValue ?: defaults.promptOnDetectedQuestions,
            answerUnmarkedQuiz = o["answerUnmarkedQuiz"].boolValue ?: defaults.answerUnmarkedQuiz,
            answerOtherTasks = o["answerOtherTasks"].boolValue ?: defaults.answerOtherTasks,
        )
        val g = root["general"]
        val general = GeneralConfig(
            oldHome = g["oldHome"].boolValue ?: false,
            skipCountdown = upgraded(g["skipCountdown"].boolValue, generalDefaults.skipCountdown),
            autoConfirm = upgraded(g["autoConfirm"].boolValue, generalDefaults.autoConfirm),
            concurrency = CourseOptionStops.clampedConcurrency(g["concurrency"].intValue),
            batchSize = CourseOptionStops.clampedBatch(g["batchSize"].intValue),
            autoSolveStatus = g["autoSolveStatus"].boolValue ?: generalDefaults.autoSolveStatus,
            autoSolveReasoning = g["autoSolveReasoning"].boolValue ?: generalDefaults.autoSolveReasoning,
            detailedReasoning = g["detailedReasoning"].boolValue ?: generalDefaults.detailedReasoning,
        )
        val d = root["device"]
        val device = DeviceConfig(
            keepScreenOn = d["keepScreenOn"].boolValue ?: true,
            pageScrollFix = d["pageScrollFix"].boolValue ?: true,
            backgroundKeepAlive = upgraded(d["backgroundKeepAlive"].boolValue, deviceDefaults.backgroundKeepAlive),
        )
        val seen = HashSet<String>()
        val tabs = (root["tabs"].arrayValue ?: emptyList()).mapNotNull { item ->
            val id = item["id"].stringValue ?: return@mapNotNull null
            val name = item["name"].stringValue ?: "账号"
            val note = (item["note"].stringValue ?: "").take(AccountTab.NOTE_LIMIT)
            if (seen.add(id)) AccountTab(id, name, note) else null
        }.take(AppModelLimits.ACCOUNT_LIMIT)
        val ds = root["deepseek"]
        val version = root["version"].stringValue ?: ""
        val savedModels = ds["models"].arrayValue?.mapNotNull { it.stringValue }?.filter { it.isNotBlank() }
        // On a script-version change the built-in model list is refreshed (Config::parse).
        val models = if (version != AppInfo.CORE_VERSION || savedModels.isNullOrEmpty()) preset.models else savedModels
        val model = ds["model"].stringValue?.takeIf { it.isNotBlank() } ?: preset.model
        val deepseek = DeepSeekConfig(
            baseUrl = ds["baseUrl"].stringValue?.takeIf { it.isNotBlank() } ?: preset.baseUrl,
            models = models,
            model = model,
            extraBody = if ((ds as? JsonObject)?.containsKey("extraBody") == true) ds["extraBody"].takeIf { !it.isNull } else preset.extraBody,
        )
        val finalTabs = tabs.ifEmpty { fresh.tabs }
        val active = root["active"].stringValue?.takeIf { id -> finalTabs.any { it.id == id } } ?: finalTabs.first().id
        return AppConfig(
            version = AppInfo.CORE_VERSION,
            tabs = finalTabs,
            active = active,
            logLevel = root["logLevel"].stringValue ?: "INFO",
            options = options,
            general = general,
            device = device,
            deepseek = deepseek,
            answerCache = root["answerCache"].boolValue ?: true,
            solverMode = SolverMode.decode(root["solverMode"].stringValue),
            studyOverview = root["studyOverview"].boolValue ?: false,
            disclaimerAccepted = root["disclaimerAccepted"].boolValue ?: false,
            defaultsRevision = DEFAULTS_REVISION,
        )
    }

    /** The "deepseek" entry of providers.default.json, or the compiled-in defaults. */
    fun preset(providersJson: String?): DeepSeekConfig {
        val entry = try { providersJson?.let { Js.parse(it) }?.get("deepseek") } catch (_: Exception) { null }
            ?: return DeepSeekConfig()
        val models = entry["models"].arrayValue?.mapNotNull { it.stringValue }?.ifEmpty { null } ?: DeepSeekConfig.DEFAULT_MODELS
        val chosen = entry["chosenModel"].intValue?.takeIf { it in models.indices } ?: 0
        return DeepSeekConfig(
            baseUrl = entry["baseUrl"].stringValue ?: DeepSeekConfig.DEFAULT_BASE_URL,
            models = models,
            model = models[chosen],
            extraBody = entry["extraBody"].takeIf { !it.isNull },
        )
    }
}

object AppModelLimits {
    const val ACCOUNT_LIMIT = 10
}
