package top.wenrouyaya.uxs.ui

import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Refresh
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.web.AccountSession
import top.wenrouyaya.uxs.web.PagePanel
import top.wenrouyaya.uxs.web.PromptRequest
import top.wenrouyaya.uxs.core.ConfirmPolicy

/** 课程: toolbar + the web stage (every account's WebView stays attached; the active one on top). */
@Composable
fun CourseScreen(model: AppModel) {
    val active = model.activeSession
    var picking by remember { mutableStateOf(false) }
    var pendingNav by remember { mutableStateOf<(() -> Unit)?>(null) }

    fun guarded(action: () -> Unit) {
        if (active?.running == true) pendingNav = action else action()
    }

    Column(Modifier.fillMaxSize()) {
        Surface(tonalElevation = 2.dp) {
            Column {
                Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = { picking = true }) {
                        Text(active?.let { model.accountLabel(it.id) } ?: "账号", maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Text(
                        when {
                            active == null -> ""
                            active.running -> "运行中"
                            active.isLoading -> "加载中"
                            else -> ""
                        },
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.weight(1f),
                    )
                    IconButton(onClick = { guarded { active?.goBack() } }, enabled = active?.canBack == true) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "后退")
                    }
                    IconButton(onClick = { guarded { active?.goForward() } }, enabled = active?.canForward == true) {
                        Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = "前进")
                    }
                    IconButton(onClick = { guarded { active?.goHome(model.homeUrl) } }, enabled = active != null) {
                        Icon(Icons.Filled.Home, contentDescription = "学习通首页")
                    }
                    IconButton(onClick = { guarded { active?.reload() } }, enabled = active != null) {
                        Icon(Icons.Filled.Refresh, contentDescription = "刷新网页")
                    }
                }
                val waiting = model.sessions.filter { it !== active && it.prompt != null }
                if (waiting.isNotEmpty()) {
                    TextButton(onClick = { model.select(waiting.first().id) }, modifier = Modifier.padding(horizontal = 8.dp)) {
                        Text("${waiting.joinToString("、") { model.accountLabel(it.id) }} 有待确认的提示，轻点切换")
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
                    Text(tab.name + if (session?.running == true) "（运行中）" else "")
                }
            }
            Footnote("在「设置 › 账号」中添加、重命名或删除账号。")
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
            val wanted = sessions.map { it.webView }
            for (index in frame.childCount - 1 downTo 0) {
                if (frame.getChildAt(index) !in wanted) frame.removeViewAt(index)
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
            TextButton(onClick = { session.answerPrompt(false) }) { Text(prompt.cancelLabel) }
            TextButton(onClick = { session.answerPrompt(true) }, enabled = remaining <= 0) {
                Text(if (remaining > 0) "${prompt.confirmLabel}（$remaining）" else prompt.confirmLabel)
            }
        },
    ) {
        Text(prompt.message)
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
