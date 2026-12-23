package top.wenrouyaya.uxs.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.AppModelLimits
import top.wenrouyaya.uxs.core.CourseOptionStops
import kotlin.math.roundToInt

enum class SettingsPage(val title: String) {
    ROOT("设置"), ACCOUNTS("账号"), RUN("运行"), PRIVACY("隐私与数据"), ABOUT("关于"), DISCLAIMER("免责声明"), GUIDE("使用说明")
}

@Composable
fun SettingsScreen(model: AppModel, page: SettingsPage, onPage: (SettingsPage) -> Unit) {
    val parent = when (page) {
        SettingsPage.ROOT -> null
        SettingsPage.DISCLAIMER, SettingsPage.GUIDE -> SettingsPage.ABOUT
        else -> SettingsPage.ROOT
    }
    BackHandler(enabled = parent != null) { parent?.let(onPage) }
    Column(Modifier.fillMaxSize()) {
        if (parent != null) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 4.dp)) {
                IconButton(onClick = { onPage(parent) }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回") }
                Text(page.title, style = MaterialTheme.typography.titleLarge)
            }
        } else {
            PageTitle("设置")
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            when (page) {
                SettingsPage.ROOT -> RootPage(onPage)
                SettingsPage.ACCOUNTS -> AccountsPage(model)
                SettingsPage.RUN -> RunPage(model)
                SettingsPage.PRIVACY -> PrivacyPage(model)
                SettingsPage.ABOUT -> AboutPage(onPage)
                SettingsPage.DISCLAIMER -> DisclaimerBody()
                SettingsPage.GUIDE -> GuideBody()
            }
            Text("", Modifier.padding(bottom = 24.dp))
        }
    }
}

@Composable
private fun NavRow(title: String, subtitle: String? = null, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = subtitle?.let { { Text(it) } },
        trailingContent = { Text("›", style = MaterialTheme.typography.titleLarge) },
        modifier = Modifier.clickable(onClick = onClick),
    )
}

@Composable
private fun RootPage(onPage: (SettingsPage) -> Unit) {
    NavRow("账号", "添加、重命名、删除学习通账号") { onPage(SettingsPage.ACCOUNTS) }
    NavRow("运行", "倍速、等待时间、静音、屏幕常亮") { onPage(SettingsPage.RUN) }
    NavRow("隐私与数据", "清除网页数据、日志级别、恢复出厂设置") { onPage(SettingsPage.PRIVACY) }
    NavRow("关于", "版本、免责声明、使用说明") { onPage(SettingsPage.ABOUT) }
    Footnote("AI 相关设置在「AI 设置」页。")
}

@Composable
private fun AccountsPage(model: AppModel) {
    var renaming by remember { mutableStateOf<String?>(null) }
    var removing by remember { mutableStateOf<String?>(null) }
    var draft by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    if (!model.profilesSupported) {
        Footnote("当前设备的 Android System WebView 不支持多配置文件，各账号会共用登录状态。请在应用商店更新「Android System WebView」后重启本软件。")
    }
    for (tab in model.config.tabs) {
        ListItem(
            headlineContent = { Text(tab.name) },
            supportingContent = { Text(if (tab.id == model.config.active) "当前账号" else "轻点切换为当前账号") },
            leadingContent = { RadioButton(selected = tab.id == model.config.active, onClick = { model.select(tab.id) }) },
            trailingContent = {
                Row {
                    TextButton(onClick = {
                        draft = tab.name
                        renaming = tab.id
                    }) { Text("重命名") }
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
    Footnote("最多 ${AppModelLimits.ACCOUNT_LIMIT} 个账号，每个账号有自己的网页和登录状态（设备 WebView 支持时互相隔离）。账号名称只用用户自己起的名字，本软件不读取也不显示学习通里的姓名、手机号或学号。")

    renaming?.let { id ->
        OverlayDialog("重命名账号", onDismiss = { renaming = null }, buttons = {
            TextButton(onClick = { renaming = null }) { Text("取消") }
            TextButton(onClick = {
                model.rename(id, draft)
                renaming = null
            }) { Text("保存") }
        }) {
            OutlinedTextField(value = draft, onValueChange = { draft = it.take(20) }, singleLine = true, modifier = Modifier.fillMaxWidth())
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

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RunPage(model: AppModel) {
    val options = model.config.options
    SectionTitle("视频倍速")
    val speedIndex = CourseOptionStops.speedIndex(options.lockSpeed)
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        val count = CourseOptionStops.speeds.size
        for (index in 0 until count) {
            SegmentedButton(
                selected = index == speedIndex,
                onClick = { model.update { it.copy(options = it.options.copy(lockSpeed = CourseOptionStops.speed(index))) } },
                shape = SegmentedButtonDefaults.itemShape(index, count),
                icon = {},
            ) { Text(CourseOptionStops.speedLabel(index)) }
        }
    }
    Footnote("「不调整」按网页原来的速度。要求观看时长的任务点默认按原速播放（见 AI 设置 › 任务点与提交）。")

    SectionTitle("等待时间")
    val savedIndex = CourseOptionStops.waitIndex(options.switchingCd)
    var waitIndex by remember(savedIndex) { mutableFloatStateOf(savedIndex.toFloat()) }
    ValueRow("等待时间", CourseOptionStops.waitLabel(waitIndex.roundToInt()))
    Slider(
        value = waitIndex,
        onValueChange = { waitIndex = it },
        onValueChangeFinished = {
            val index = waitIndex.roundToInt()
            model.update { it.copy(options = it.options.copy(switchingCd = CourseOptionStops.wait(index))) }
        },
        valueRange = 0f..CourseOptionStops.waitMaxIndex.toFloat(),
        steps = CourseOptionStops.waitMaxIndex - 1,
        modifier = Modifier.padding(horizontal = 16.dp),
    )
    Footnote("每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。")

    SectionTitle("课程")
    SwitchRow("自动静音", options.muteWebview) { v -> model.update { it.copy(options = it.options.copy(muteWebview = v)) } }
    SwitchRow("跳过读秒", model.config.general.skipCountdown, "确认框的确认按钮立即可用，仍需用户选择") { v ->
        model.update { it.copy(general = it.general.copy(skipCountdown = v)) }
    }
    SwitchRow("使用旧版主页", model.config.general.oldHome, "下次点主页或重启后生效") { v -> model.update { it.copy(general = it.general.copy(oldHome = v)) } }
    SwitchRow("网页可滚动修复", model.config.device.pageScrollFix, "重启本软件后生效") { v -> model.update { it.copy(device = it.device.copy(pageScrollFix = v)) } }

    SectionTitle("运行")
    SwitchRow("运行时保持屏幕常亮", model.config.device.keepScreenOn) { v -> model.update { it.copy(device = it.device.copy(keepScreenOn = v)) } }
    Footnote("本软件只在前台运行，不使用前台服务，也不发送任何通知。运行课程时请保持本软件在前台、屏幕点亮；切到后台或锁屏后系统可能暂停网页。")
}

@Composable
private fun PrivacyPage(model: AppModel) {
    var clearing by remember { mutableStateOf(false) }
    var resetting by remember { mutableStateOf(false) }
    SectionTitle("日志级别")
    for (level in listOf("ERROR", "WARN", "INFO", "DEBUG", "TRACE")) {
        ListItem(
            headlineContent = { Text(level) },
            leadingContent = { RadioButton(selected = model.config.logLevel == level, onClick = { model.update { it.copy(logLevel = level) } }) },
            modifier = Modifier.clickable { model.update { it.copy(logLevel = level) } },
        )
    }
    Footnote("网页脚本的日志总会记录。日志只保存在本机，写入前会隐藏手机号、证件号和学号等数字。")
    SectionTitle("数据")
    ListItem(
        headlineContent = { Text("清除当前账号的网页数据") },
        supportingContent = { Text("退出登录并删除该账号的 Cookie、网页存储和缓存") },
        modifier = Modifier.clickable { clearing = true },
    )
    ListItem(
        headlineContent = { Text("恢复出厂设置", color = MaterialTheme.colorScheme.error) },
        supportingContent = { Text("删除全部账号、网页数据、API Key、答案缓存和设置") },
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
                model.factoryReset()
            }) { Text("恢复") }
        }) { Text("所有账号的网页数据、登录状态、API Key、答案缓存和设置都会删除，无法恢复。") }
    }
}

@Composable
private fun AboutPage(onPage: (SettingsPage) -> Unit) {
    val context = LocalContext.current
    ValueRow("版本", AppInfo.VERSION_NAME)
    ValueRow("脚本版本", AppInfo.CORE_VERSION)
    ValueRow("作者", "柔温温 · Hark")
    NavRow("免责声明") { onPage(SettingsPage.DISCLAIMER) }
    NavRow("使用说明") { onPage(SettingsPage.GUIDE) }
    NavRow("项目主页（GPL-3.0）", AppInfo.HOMEPAGE) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AppInfo.HOMEPAGE))) }
    }
    Footnote("本软件基于 unraous/uxuescript，GPL-3.0 协议；仅供自动化测试与学习交流，请遵守平台规定。")
}
