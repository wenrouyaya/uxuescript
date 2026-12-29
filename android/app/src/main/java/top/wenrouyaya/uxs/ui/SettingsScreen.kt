package top.wenrouyaya.uxs.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AccountTab
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.WaitTime
import top.wenrouyaya.uxs.core.AppModelLimits
import top.wenrouyaya.uxs.core.Motion
import top.wenrouyaya.uxs.core.PlaybackSpeed

enum class SettingsPage(val title: String) {
    ROOT("设置"), ACCOUNTS("账号"), RUN("运行"), PRIVACY("隐私与数据"), ABOUT("关于"), DISCLAIMER("免责声明"), GUIDE("使用说明"),
    FEATURES("功能介绍")
}

private fun SettingsPage.parent(): SettingsPage? = when (this) {
    SettingsPage.ROOT -> null
    SettingsPage.DISCLAIMER, SettingsPage.GUIDE, SettingsPage.FEATURES -> SettingsPage.ABOUT
    else -> SettingsPage.ROOT
}

private fun SettingsPage.depth(): Int = when (this) {
    SettingsPage.ROOT -> 0
    SettingsPage.ACCOUNTS, SettingsPage.RUN, SettingsPage.PRIVACY, SettingsPage.ABOUT -> 1
    SettingsPage.DISCLAIMER, SettingsPage.GUIDE, SettingsPage.FEATURES -> 2
}

@Composable
fun SettingsScreen(model: AppModel, page: SettingsPage, onPage: (SettingsPage) -> Unit) {
    val parent = page.parent()
    BackHandler(enabled = parent != null) { parent?.let(onPage) }
    val pageSlide = with(LocalDensity.current) { Motion.PAGE_SLIDE_DP.dp.roundToPx() }
    val blurPx = with(LocalDensity.current) { Motion.PAGE_BLUR_DP.dp.toPx() }
    val pageBlur = remember(page) { Animatable(if (page == SettingsPage.ROOT) 0f else Motion.PAGE_BLUR_DP) }
    LaunchedEffect(page) {
        if (page != SettingsPage.ROOT) pageBlur.animateTo(0f, tween(Motion.PAGE_FADE_MS))
    }
    // 1.0 Alpha 3: root <-> sub page slides with a soft scale and clears from blur; back plays in reverse.
    AnimatedContent(
        targetState = page,
        transitionSpec = {
            val forward = targetState.depth() >= initialState.depth()
            val enter = fadeIn(tween(Motion.PAGE_FADE_MS)) +
                slideInHorizontally(spring(dampingRatio = 0.86f, stiffness = 340f)) { _ -> Motion.pageEnterOffset(forward, pageSlide) } +
                scaleIn(initialScale = 0.985f, animationSpec = spring(dampingRatio = 0.86f, stiffness = 340f))
            val exit = fadeOut(tween(Motion.PAGE_EXIT_MS)) +
                slideOutHorizontally(tween(Motion.PAGE_EXIT_MS)) { _ -> Motion.pageExitOffset(forward, pageSlide) } +
                scaleOut(targetScale = 0.992f, animationSpec = tween(Motion.PAGE_EXIT_MS))
            enter togetherWith exit
        },
        modifier = Modifier.fillMaxSize().uxsBlurLayer { pageBlur.value * blurPx },
        label = "settingsPage",
    ) { target ->
        SettingsPageContent(model, target, onPage)
    }
}

@Composable
private fun SettingsPageContent(model: AppModel, page: SettingsPage, onPage: (SettingsPage) -> Unit) {
    val parent = page.parent()
    Column(Modifier.fillMaxSize()) {
        if (parent != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.padding(start = 12.dp, end = 16.dp, top = 10.dp, bottom = 2.dp),
            ) {
                UxsBackButton { onPage(parent) }
                Text(page.title, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = 12.dp))
            }
        } else {
            PageTitle("设置")
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            when (page) {
                SettingsPage.ROOT -> RootPage(model, onPage)
                SettingsPage.ACCOUNTS -> AccountsPage(model)
                SettingsPage.RUN -> RunPage(model)
                SettingsPage.PRIVACY -> PrivacyPage(model)
                SettingsPage.ABOUT -> AboutPage(onPage)
                SettingsPage.FEATURES -> FeaturesBody()
                SettingsPage.DISCLAIMER -> DisclaimerBody()
                SettingsPage.GUIDE -> GuideBody()
            }
            Text("", Modifier.padding(bottom = 24.dp))
        }
    }
}

@Composable
private fun NavRow(title: String, subtitle: String? = null, onClick: () -> Unit) {
    val tint = when {
        title.contains("账号") -> MaterialTheme.colorScheme.primary
        title.contains("运行") || title.contains("使用") || title.contains("功能") -> MaterialTheme.colorScheme.secondary
        title.contains("隐私") || title.contains("免责") -> MaterialTheme.colorScheme.tertiary
        else -> MaterialTheme.colorScheme.primary
    }
    UxsListItem(
        headlineContent = { Text(title) },
        supportingContent = subtitle?.let { { Text(it) } },
        leadingContent = { UxsGlyphBadge(title, tint) },
        trailingContent = { Text("›", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.onSurfaceVariant) },
        modifier = Modifier.clickable(onClick = onClick),
    )
}

@Composable
private fun RootPage(model: AppModel, onPage: (SettingsPage) -> Unit) {
    if (model.configDamaged) {
        Footnote("设置文件 config.json 无法解析：本次运行使用默认设置，并且暂停保存，原文件不会被覆盖。需要重新开始时，可在「隐私与数据」恢复出厂设置。")
    }
    NavRow("账号", "添加、重命名、删除学习通账号") { onPage(SettingsPage.ACCOUNTS) }
    NavRow("运行", "倍速、等待时间、静音、学习总览、屏幕常亮、后台保活") { onPage(SettingsPage.RUN) }
    NavRow("隐私与数据", "清除网页数据、日志级别、恢复出厂设置") { onPage(SettingsPage.PRIVACY) }
    NavRow("关于", "版本、免责声明、使用说明") { onPage(SettingsPage.ABOUT) }
    Footnote("AI 相关设置在「AI 设置」页。")
}

@Composable
private fun AccountsPage(model: AppModel) {
    var renaming by remember { mutableStateOf<String?>(null) }
    var noting by remember { mutableStateOf<String?>(null) }
    var removing by remember { mutableStateOf<String?>(null) }
    var draft by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    if (!model.profilesSupported) {
        Footnote("当前设备的 Android System WebView 不支持多配置文件，各账号会共用登录状态。请在应用商店更新「Android System WebView」后重启本软件。")
    }
    for (tab in model.config.tabs) {
        UxsListItem(
            headlineContent = { Text(tab.name) },
            supportingContent = {
                val state = if (tab.id == model.config.active) "当前账号" else "轻点切换为当前账号"
                Text(if (tab.note.isNotEmpty()) "${tab.note} · $state" else state)
            },
            leadingContent = { RadioButton(selected = tab.id == model.config.active, onClick = { model.select(tab.id) }) },
            trailingContent = {
                Row {
                    TextButton(onClick = {
                        draft = tab.name
                        renaming = tab.id
                    }) { Text("重命名") }
                    TextButton(onClick = {
                        draft = tab.note
                        noting = tab.id
                    }) { Text("备注") }
                    TextButton(onClick = { removing = tab.id }, enabled = model.config.tabs.size > 1) { Text("删除") }
                }
            },
            modifier = Modifier.clickable { model.select(tab.id) },
        )
    }
    OutlinedButton(
        onClick = {
            message = try {
                model.addAccount("")
                null
            } catch (e: Exception) {
                e.message
            }
        },
        enabled = model.config.tabs.size < AppModelLimits.ACCOUNT_LIMIT,
        modifier = Modifier.padding(16.dp),
    ) { Text("添加账号") }
    message?.let { Footnote(it) }
    Footnote("账号可以写备注（例如用途），只存在本机。最多 ${AppModelLimits.ACCOUNT_LIMIT} 个账号，每个账号有自己的网页和登录状态（设备 WebView 支持时互相隔离）。账号名称只用用户自己起的名字，本软件不读取也不显示学习通里的姓名、手机号或学号。")

    renaming?.let { id ->
        OverlayDialog("重命名账号", onDismiss = { renaming = null }, buttons = {
            TextButton(onClick = { renaming = null }) { Text("取消") }
            TextButton(onClick = {
                model.rename(id, draft)
                renaming = null
            }) { Text("保存") }
        }) {
            OutlinedTextField(value = draft, onValueChange = { draft = it.take(AccountTab.NAME_LIMIT) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
    }
    noting?.let { id ->
        OverlayDialog("「${model.accountLabel(id)}」的备注", onDismiss = { noting = null }, buttons = {
            TextButton(onClick = { noting = null }) { Text("取消") }
            TextButton(onClick = {
                model.setNote(id, draft)
                noting = null
            }) { Text("保存") }
        }) {
            OutlinedTextField(value = draft, onValueChange = { draft = it.take(AccountTab.NOTE_LIMIT) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            Footnote("备注只存在本机，显示在账号列表、切换账号和「进度」页；留空即删除。")
        }
    }
    removing?.let { id ->
        OverlayDialog("删除「${model.accountLabel(id)}」？", onDismiss = { removing = null }, buttons = {
            TextButton(onClick = { removing = null }) { Text("取消") }
            TextButton(onClick = {
                message = try {
                    model.removeAccount(id)
                    null
                } catch (e: Exception) {
                    e.message
                }
                removing = null
            }) { Text("删除") }
        }) { Text("该账号的网页、登录状态和正在运行的任务都会被删除。") }
    }
}

/**
 * 视频倍速 (1.0 (3)): 「不调整」 or a free number typed with the decimal keyboard. The number is rounded to a
 * multiple of 0.5 (PlaybackSpeed) and saved while typing; on 完成 / leaving the field it is written back
 * normalized (2.3 → 2.5). No upper limit here; the page player is capped at 16x when it is applied.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SpeedSetting(model: AppModel, lockSpeed: Double?) {
    var draft by remember { mutableStateOf(PlaybackSpeed.format(lockSpeed ?: PlaybackSpeed.DEFAULT)) }
    var hint by remember { mutableStateOf<String?>(null) }
    var focused by remember { mutableStateOf(false) }
    val focusManager = LocalFocusManager.current
    fun save(value: Double?) {
        if (value != model.config.options.lockSpeed) model.update { it.copy(options = it.options.copy(lockSpeed = value)) }
    }
    fun commit() {
        if (!PlaybackSpeed.isValid(draft)) hint = "「${draft.trim().take(12)}」不是有效倍速，已按最小 0.5x"
        val value = PlaybackSpeed.normalize(draft)
        draft = PlaybackSpeed.format(value)
        save(value)
    }
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        SegmentedButton(
            selected = lockSpeed == null,
            onClick = { save(null) },
            shape = SegmentedButtonDefaults.itemShape(0, 2),
            icon = {},
        ) { Text("不调整") }
        SegmentedButton(
            selected = lockSpeed != null,
            onClick = { if (lockSpeed == null) commit() },
            shape = SegmentedButtonDefaults.itemShape(1, 2),
            icon = {},
        ) { Text("指定倍速") }
    }
    if (lockSpeed != null) {
        OutlinedTextField(
            value = draft,
            onValueChange = { text ->
                draft = text.take(24)
                hint = null
                if (PlaybackSpeed.isValid(draft)) save(PlaybackSpeed.normalize(draft))
            },
            singleLine = true,
            suffix = { Text("x") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = {
                commit()
                focusManager.clearFocus()
            }),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp)
                .onFocusChanged { state ->
                    if (focused && !state.isFocused) commit()
                    focused = state.isFocused
                },
        )
        val now = if (PlaybackSpeed.isValid(draft)) PlaybackSpeed.normalize(draft) else lockSpeed
        Footnote(
            hint ?: if (PlaybackSpeed.exceedsBrowser(now)) "当前 ${PlaybackSpeed.label(now)}，超过浏览器上限 16x，实际按 16x 播放"
            else "当前 ${PlaybackSpeed.label(now)}",
        )
    }
    Footnote("可输入任意数字，按 0.5 四舍五入（如 2.3 → 2.5、0.74 → 0.5），最小 0.5x，不限上限。")
    Footnote("「不调整」按网页原来的速度。要求观看时长的任务点默认按原速播放（见 AI 设置 › 任务点与提交）。")
}

/** 等待时间 (1.0 (4)): −/+ 0.5 s, typed seconds, presets; no slider (it could not be dragged). */
@Composable
private fun WaitSetting(model: AppModel, stored: Double?) {
    val seconds = WaitTime.seconds(stored)
    StepperSetting(
        value = seconds,
        display = { WaitTime.format(it) },
        parse = { WaitTime.parse(it) },
        onChange = { v -> model.update { it.copy(options = it.options.copy(switchingCd = WaitTime.stored(v))) } },
        onMinus = { model.update { it.copy(options = it.options.copy(switchingCd = WaitTime.step(it.options.switchingCd, up = false))) } },
        onPlus = { model.update { it.copy(options = it.options.copy(switchingCd = WaitTime.step(it.options.switchingCd, up = true))) } },
        minusEnabled = seconds > WaitTime.MIN,
        plusEnabled = seconds < WaitTime.MAX,
        suffix = "秒",
        decimal = true,
        presets = WaitTime.presets.map { WaitTime.label(WaitTime.stored(it)) to it },
    )
    ValueRow("当前", WaitTime.label(stored))
}

@Composable
private fun RunPage(model: AppModel) {
    val options = model.config.options
    SectionTitle("视频倍速")
    SpeedSetting(model, options.lockSpeed)

    SectionTitle("等待时间")
    WaitSetting(model, options.switchingCd)
    Footnote("每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。点 −/+ 每次 0.5 秒，也可以直接输入或点常用值。")

    SectionTitle("课程")
    SwitchRow("自动静音", options.muteWebview) { v -> model.update { it.copy(options = it.options.copy(muteWebview = v)) } }
    SwitchRow("自动确认", model.config.general.autoConfirm, "课程、作业、考试的开始与提示确认框立即选「确定」，不等待、不读秒") { v ->
        model.update { it.copy(general = it.general.copy(autoConfirm = v)) }
    }
    SwitchRow("跳过读秒", model.config.general.skipCountdown, "仍需显示的确认框（如提交前复核）按钮立即可用") { v ->
        model.update { it.copy(general = it.general.copy(skipCountdown = v)) }
    }
    SwitchRow("使用旧版主页", model.config.general.oldHome, "下次点主页或重启后生效") { v -> model.update { it.copy(general = it.general.copy(oldHome = v)) } }
    SwitchRow("网页可滚动修复", model.config.device.pageScrollFix, "重启本软件后生效") { v -> model.update { it.copy(device = it.device.copy(pageScrollFix = v)) } }
    SwitchRow("学习总览（实验）", model.config.studyOverview, "「进度」页多一张卡片，列出未完成的课程、作业和考试") { v -> model.update { it.copy(studyOverview = v) } }
    Footnote("学习总览默认关闭；只在用户点「刷新」时用单独的隐藏网页读取一次，不碰课程网页，数据只存在本机。")

    SectionTitle("运行")
    SwitchRow("自动答题过程显示", model.config.general.autoSolveStatus, "所有 AI 调用在屏幕底部显示当前阶段、题数与耗时") { v ->
        model.update { it.copy(general = it.general.copy(autoSolveStatus = v)) }
    }
    SwitchRow("自动答题思考过程", model.config.general.autoSolveReasoning, "流式显示模型思考内容；关闭后只显示阶段与进度") { v ->
        model.update { it.copy(general = it.general.copy(autoSolveReasoning = v)) }
    }
    SwitchRow("详细思考流", model.config.general.detailedReasoning, "展开长思考与 reasoning_details 明细") { v ->
        model.update { it.copy(general = it.general.copy(detailedReasoning = v)) }
    }
    SwitchRow("运行时保持屏幕常亮", model.config.device.keepScreenOn) { v -> model.update { it.copy(device = it.device.copy(keepScreenOn = v)) } }
    SwitchRow("后台保活", model.config.device.backgroundKeepAlive, if (model.keepAliveOn) "正在后台保活" else "运行课程时自动开启") { v ->
        model.update { it.copy(device = it.device.copy(backgroundKeepAlive = v)) }
    }
    Footnote("开启后，有账号运行时显示常驻通知「uXueScript 正在后台运行」，并保持 CPU 和网页运行，切到后台或锁屏也继续；全部运行结束 15 秒后自动关闭。")
    val context = LocalContext.current
    NavRow("通知权限", if (BackgroundSetup.notificationsGranted(context)) "已允许" else "未允许，点此打开") {
        BackgroundSetup.openNotificationSettings(context)
    }
    NavRow("忽略电池优化", if (BackgroundSetup.ignoringBatteryOptimizations(context)) "已允许" else "未允许，点此设置") {
        BackgroundSetup.openBatteryPrompt(context)
    }
    NavRow("自启动与后台运行（系统设置）", "小米 / OPPO / vivo / 华为 / 荣耀 / 三星等") {
        BackgroundSetup.openOemSettings(context)
    }
    Footnote("通知或电池优化未允许时仍可运行，但后台可能被系统暂停。部分手机还需在最近任务里锁定本软件。")
}

/** One-time guide after the first run start (「后台保活」). */
@Composable
fun BackgroundGuide(onDismiss: () -> Unit) {
    val context = LocalContext.current
    OverlayDialog("让课程在后台继续运行", onDismiss = onDismiss, buttons = {
        TextButton(onClick = onDismiss) { Text("知道了") }
        TextButton(onClick = {
            onDismiss()
            BackgroundSetup.openOemSettings(context)
        }) { Text("去设置") }
    }) {
        Text(
            "已开启后台保活：运行时会显示常驻通知，锁屏或切到后台也继续。\n\n" +
                "部分手机还会限制后台应用，建议在系统设置里为 uXueScript：\n" +
                "• 允许自启动 / 后台运行，电池设为「无限制」\n" +
                "• 在最近任务里锁定本软件\n\n" +
                "以后可在「设置 › 运行」再次打开这些设置。",
        )
    }
}

@Composable
private fun PrivacyPage(model: AppModel) {
    var clearing by remember { mutableStateOf(false) }
    var resetting by remember { mutableStateOf(false) }
    var resettingAgain by remember { mutableStateOf(false) }
    SectionTitle("日志级别")
    for (level in listOf("ERROR", "WARN", "INFO", "DEBUG", "TRACE")) {
        UxsListItem(
            headlineContent = { Text(level) },
            leadingContent = { RadioButton(selected = model.config.logLevel == level, onClick = { model.update { it.copy(logLevel = level) } }) },
            modifier = Modifier.clickable { model.update { it.copy(logLevel = level) } },
        )
    }
    Footnote("网页脚本的日志总会记录。日志只保存在本机，写入前会隐藏手机号、证件号和学号等数字。")
    SectionTitle("数据")
    UxsListItem(
        headlineContent = { Text("清除当前账号的网页数据") },
        supportingContent = { Text("退出登录并删除该账号的 Cookie、网页存储和缓存") },
        modifier = Modifier.clickable { clearing = true },
    )
    UxsListItem(
        headlineContent = { Text("恢复出厂设置", color = MaterialTheme.colorScheme.error) },
        supportingContent = { Text("删除全部账号、网页数据、API Key、答案缓存和设置；要确认两次") },
        modifier = Modifier.clickable { resetting = true },
    )
    if (clearing) {
        OverlayDialog("清除网页数据？", onDismiss = { clearing = false }, buttons = {
            TextButton(onClick = { clearing = false }) { Text("取消") }
            TextButton(onClick = {
                model.activeSession?.let { model.clearWebData(it.id) }
                clearing = false
            }) { Text("清除") }
        }) { Text("「${model.activeSession?.let { model.accountLabel(it.id) } ?: "当前账号"}」需要重新登录学习通。") }
    }
    if (resetting) {
        OverlayDialog("恢复出厂设置？", onDismiss = { resetting = false }, buttons = {
            TextButton(onClick = { resetting = false }) { Text("取消") }
            TextButton(onClick = {
                resetting = false
                resettingAgain = true
            }) { Text("继续") }
        }) { Text("所有账号的网页数据、登录状态、API Key、答案缓存、今日学习、学习总览、DeepSeek 网页版登录和设置都会删除，答题方式回到 API，免责声明需要重新同意。") }
    }
    if (resettingAgain) {
        OverlayDialog("再次确认：恢复出厂设置", onDismiss = { resettingAgain = false }, buttons = {
            TextButton(onClick = { resettingAgain = false }) { Text("取消") }
            TextButton(onClick = {
                resettingAgain = false
                model.factoryReset()
            }) { Text("恢复出厂设置", color = MaterialTheme.colorScheme.error) }
        }) { Text("此操作无法撤销。确定要删除全部数据吗？") }
    }
}

@Composable
private fun AboutPage(onPage: (SettingsPage) -> Unit) {
    val context = LocalContext.current
    val commit = remember { AppInfo.buildCommit(context) }
    ValueRow("版本", AppInfo.VERSION_NAME)
    if (commit.isNotEmpty()) ValueRow("构建提交", commit)
    ValueRow("脚本版本", AppInfo.CORE_VERSION)
    ValueRow("作者", "wenrouyaya")
    NavRow("免责声明") { onPage(SettingsPage.DISCLAIMER) }
    NavRow("使用说明", "各项功能的详细说明") { onPage(SettingsPage.GUIDE) }
    NavRow("功能介绍") { onPage(SettingsPage.FEATURES) }
    NavRow("项目主页（GPL-3.0）", AppInfo.HOMEPAGE) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AppInfo.HOMEPAGE))) }
    }
    Footnote("本软件基于 unraous/uxuescript，GPL-3.0 协议；仅供自动化测试与学习交流，请遵守平台规定。")
    SectionTitle("更新记录")
    for ((version, text) in Changelog.entries) Footnote("$version　$text")
}
