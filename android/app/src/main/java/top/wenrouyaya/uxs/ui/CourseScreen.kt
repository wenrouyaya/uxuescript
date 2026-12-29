package top.wenrouyaya.uxs.ui

import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.web.AccountSession
import top.wenrouyaya.uxs.web.PagePanel
import top.wenrouyaya.uxs.web.PromptRequest
import top.wenrouyaya.uxs.core.ConfirmPolicy
import top.wenrouyaya.uxs.core.PlaybackSpeed
import androidx.compose.foundation.text.selection.SelectionContainer

/** 课程: toolbar + the web stage (every account's WebView stays attached; the active one on top). */
@Composable
fun CourseScreen(model: AppModel) {
    val active = model.activeSession
    var picking by remember { mutableStateOf(false) }
    var speedOpen by remember { mutableStateOf(false) }
    var pendingNav by remember { mutableStateOf<(() -> Unit)?>(null) }

    fun guarded(action: () -> Unit) {
        if (active?.running == true) pendingNav = action else action()
    }

    Column(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxWidth().padding(start = 12.dp, end = 12.dp, top = 10.dp, bottom = 6.dp)) {
            Surface(
                shape = RoundedCornerShape(24.dp),
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 7.dp,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier.fillMaxWidth(),
            ) {
            Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Row(
                        Modifier.clip(RoundedCornerShape(999.dp))
                            .background(MaterialTheme.colorScheme.primaryContainer)
                            .clickable { picking = true }
                            .padding(horizontal = 10.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            Modifier.size(24.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                (active?.let { model.accountLabel(it.id) } ?: "账号").take(1),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onPrimary,
                            )
                        }
                        Spacer(Modifier.width(7.dp))
                        Text(
                            active?.let { model.accountLabel(it.id) } ?: "账号",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onPrimaryContainer,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    val status = when {
                        active == null -> ""
                        active.running -> "运行中"
                        active.isLoading -> "加载中"
                        else -> ""
                    }
                    if (status.isNotEmpty()) {
                        Row(
                            Modifier.clip(RoundedCornerShape(999.dp))
                                .background(MaterialTheme.colorScheme.secondaryContainer)
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(Modifier.size(7.dp).clip(CircleShape).background(MaterialTheme.colorScheme.secondary))
                            Spacer(Modifier.width(5.dp))
                            Text(status, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSecondaryContainer)
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    Text(
                        model.config.options.lockSpeed?.let { PlaybackSpeed.label(it) } ?: "倍速",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.clip(RoundedCornerShape(13.dp))
                            .background(MaterialTheme.colorScheme.surfaceVariant)
                            .clickable { speedOpen = true }
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                    )
                }
                Spacer(Modifier.size(9.dp))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (model.config.options.answerOtherTasks) {
                        Row(
                            Modifier.weight(1f).clip(RoundedCornerShape(14.dp))
                                .background(
                                    if (active != null && !active.running) MaterialTheme.colorScheme.primary
                                    else MaterialTheme.colorScheme.surfaceVariant
                                )
                                .clickable(enabled = active != null && !active.running) { active?.runManualAnswer() }
                                .padding(horizontal = 10.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center,
                        ) {
                            Icon(
                                Icons.Filled.Search,
                                contentDescription = "识别本页题目并作答",
                                tint = if (active != null && !active.running) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(17.dp),
                            )
                            Spacer(Modifier.width(5.dp))
                            Text(
                                "识别本页题目并作答",
                                style = MaterialTheme.typography.labelMedium,
                                color = if (active != null && !active.running) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    } else {
                        Spacer(Modifier.weight(1f))
                    }
                    Spacer(Modifier.width(6.dp))
                    @Composable fun tool(icon: @Composable () -> Unit, enabled: Boolean, onClick: () -> Unit) {
                        Box(
                            Modifier.size(38.dp).clip(RoundedCornerShape(13.dp))
                                .background(MaterialTheme.colorScheme.surfaceVariant)
                                .clickable(enabled = enabled, onClick = onClick),
                            contentAlignment = Alignment.Center,
                        ) { icon() }
                    }
                    tool({ Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "后退", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(19.dp)) }, active?.canBack == true) { guarded { active?.goBack() } }
                    Spacer(Modifier.width(5.dp))
                    tool({ Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = "前进", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(19.dp)) }, active?.canForward == true) { guarded { active?.goForward() } }
                    Spacer(Modifier.width(5.dp))
                    tool({ Icon(Icons.Filled.Home, contentDescription = "学习通首页", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(19.dp)) }, active != null) { guarded { active?.goHome(model.homeUrl) } }
                    Spacer(Modifier.width(5.dp))
                    tool({ Icon(Icons.Filled.Refresh, contentDescription = "刷新网页", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(19.dp)) }, active != null) { guarded { active?.reload() } }
                }
                val waiting = model.sessions.filter { it !== active && it.prompt != null }
                if (waiting.isNotEmpty()) {
                    Text(
                        "${waiting.joinToString("、") { model.accountLabel(it.id) }} 有待确认的提示，轻点切换",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(top = 8.dp).fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .clickable { model.select(waiting.first().id) }
                            .padding(horizontal = 4.dp, vertical = 5.dp),
                    )
                }
            }
        }
        }
        WebStage(model, Modifier.fillMaxWidth().weight(1f))
    }

    if (picking) {
        OverlayDialog("切换账号", onDismiss = { picking = false }, buttons = {
            TextButton(onClick = { picking = false }) { Text("关闭") }
        }) {
            for (tab in model.config.tabs) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    RadioButton(selected = tab.id == model.config.active, onClick = {
                        model.select(tab.id)
                        picking = false
                    })
                    val session = model.session(tab.id)
                    Column {
                        Text(tab.name + if (session?.running == true) "（运行中）" else "")
                        if (tab.note.isNotEmpty()) Text(tab.note, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            Footnote("在「设置 › 账号」中添加、重命名或删除账号。")
        }
    }

    if (speedOpen) {
        OverlayDialog("视频倍速", onDismiss = { speedOpen = false }, buttons = {
            TextButton(onClick = { speedOpen = false }) { Text("完成") }
        }) {
            SpeedSetting(model, model.config.options.lockSpeed)
            Footnote("下次打开课程页面时生效；更多设置在「设置 › 运行」。")
        }
    }

    pendingNav?.let { action ->
        OverlayDialog("停止当前任务？", onDismiss = { pendingNav = null }, buttons = {
            TextButton(onClick = { pendingNav = null }) { Text("取消") }
            TextButton(onClick = {
                pendingNav = null
                action()
            }) { Text("停止并继续") }
        }) {
            Text("该账号正在运行，继续操作会停止当前任务。")
        }
    }
}

@Composable
private fun WebStage(model: AppModel, modifier: Modifier) {
    AndroidView(
        modifier = modifier,
        factory = { context -> FrameLayout(context) },
        update = { frame ->
            val sessions = model.sessions.toList()
            // Reading the generations re-runs this block when a WebView instance was replaced.
            frame.tag = sessions.sumOf { it.webViewGeneration }
            // 1.0 (4): the DeepSeek page's WebView is parked behind the course pages while it is not shown
            // (it must stay in the window, otherwise Chromium throttles it while it answers).
            val parked = model.deepSeekParked
            val wanted = sessions.map { it.webView } + listOfNotNull(parked)
            for (index in frame.childCount - 1 downTo 0) {
                if (frame.getChildAt(index) !in wanted) frame.removeViewAt(index)
            }
            if (parked != null && parked.parent !== frame) {
                (parked.parent as? ViewGroup)?.removeView(parked)
                frame.addView(parked, 0, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            }
            for (view in wanted) {
                if (view.parent !== frame) {
                    (view.parent as? ViewGroup)?.removeView(view)
                    frame.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                }
            }
            val front = model.activeSession?.webView
            if (front != null && frame.indexOfChild(front) != frame.childCount - 1) front.bringToFront()
        },
    )
}

/** The course confirm of the active account (replaces the desktop chaoxing-mask window). */
@Composable
fun PromptOverlay(model: AppModel, session: AccountSession, prompt: PromptRequest) {
    var remaining by remember(prompt) { mutableIntStateOf(ConfirmPolicy.readSeconds(prompt.readSeconds, model.config.general.skipCountdown)) }
    LaunchedEffect(prompt) {
        while (remaining > 0) {
            delay(1000)
            remaining -= 1
        }
    }
    OverlayDialog(
        title = prompt.title ?: "${model.accountLabel(session.id)} · 确认",
        onDismiss = null,
        buttons = {
            val review = prompt.title == ConfirmPolicy.REVIEW_TITLE
            val cancel = when {
                prompt.cancelLabel != "No" -> prompt.cancelLabel
                review -> "暂不提交"
                else -> "取消"
            }
            val confirm = when {
                prompt.confirmLabel != "Yes" -> prompt.confirmLabel
                review -> "确认提交"
                else -> "确定"
            }
            TextButton(onClick = { session.answerPrompt(false) }) { Text(cancel) }
            TextButton(onClick = { session.answerPrompt(true) }, enabled = remaining <= 0) {
                Text(if (remaining > 0) "$confirm（$remaining）" else confirm)
            }
        },
    ) {
        if (prompt.title == ConfirmPolicy.REVIEW_TITLE) ReviewBody(prompt.message) else Text(prompt.message)
    }
}

/**
 * 提交前复核 (1.0 (4), iOS SubmitReviewView): the first lines say what happens, the rest lists one
 * filled answer per line (selectable). Buttons read 确认提交 / 暂不提交.
 */
@Composable
private fun ReviewBody(message: String) {
    val lines = message.split("\n")
    val intro = lines.takeWhile { it.isNotEmpty() }
    val answers = lines.dropWhile { it.isNotEmpty() }.filter { it.isNotEmpty() }
    Column {
        for (line in intro) Text(line, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (answers.isNotEmpty()) {
            Text("本软件填写的答案", style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 12.dp, bottom = 4.dp))
            SelectionContainer {
                Column {
                    for (line in answers) Text(line, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(vertical = 2.dp))
                }
            }
            Text("取消后不会提交，网页上的答案会保留，用户可以逐题核对后自己提交。", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
        }
    }
}

/** The page's own alert / confirm / prompt. */
@Composable
fun PagePanelOverlay(session: AccountSession, panel: PagePanel) {
    var text by remember(panel) { mutableStateOf(panel.defaultText ?: "") }
    OverlayDialog(
        title = "网页消息",
        onDismiss = { session.answerPanel(false, null) },
        buttons = {
            if (panel.kind != PagePanel.Kind.ALERT) TextButton(onClick = { session.answerPanel(false, null) }) { Text("取消") }
            TextButton(onClick = { session.answerPanel(true, text) }) { Text("确定") }
        },
    ) {
        Text(panel.message)
        if (panel.kind == PagePanel.Kind.PROMPT) {
            OutlinedTextField(value = text, onValueChange = { text = it }, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
        }
    }
}
