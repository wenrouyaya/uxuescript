package top.wenrouyaya.uxs.ui

import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.DeepSeekWebText
import top.wenrouyaya.uxs.core.SolverMode

/** AI 设置 › 「答题方式」 (Android 1.0 (4)): API（默认） / DeepSeek 网页版（实验）. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SolverModeSection(model: AppModel, onOpenPage: () -> Unit) {
    val mode = model.config.solverMode
    SectionTitle("答题方式")
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        SolverMode.entries.forEachIndexed { index, item ->
            SegmentedButton(
                selected = mode == item,
                onClick = {
                    if (mode != item) {
                        model.deepSeek.setMode(item)
                        if (item == SolverMode.DEEPSEEK_WEB) onOpenPage()
                    }
                },
                shape = SegmentedButtonDefaults.itemShape(index, SolverMode.entries.size),
                icon = {},
            ) { Text(if (item == SolverMode.API) "API（默认）" else "网页版（实验）") }
        }
    }
    if (mode == SolverMode.DEEPSEEK_WEB) {
        val web = model.deepSeek
        ListItem(
            headlineContent = { Text("DeepSeek 页面") },
            supportingContent = { Text(web.statusLine) },
            trailingContent = { Text("›", style = MaterialTheme.typography.titleLarge) },
            modifier = Modifier.clickable(onClick = onOpenPage),
        )
        if (web.paused) {
            TextButton(onClick = { web.reload() }, modifier = Modifier.padding(horizontal = 8.dp)) { Text("重新载入 DeepSeek 页面（解除暂停）") }
        }
    }
    Footnote(DeepSeekWebText.FOOTER)
}

/**
 * The DeepSeek page (full screen over the workspace, no animation): status line, the separate
 * DeepSeek WebView, a short note, 完成 / 重新载入 / 重新登录 / 退出登录 (the last two confirmed).
 */
@Composable
fun DeepSeekPage(model: AppModel, onClose: () -> Unit) {
    val web = model.deepSeek
    var pending by remember { mutableStateOf<String?>(null) }
    BackHandler(enabled = true) {
        val view = web.webView
        if (view != null && view.canGoBack()) view.goBack() else onClose()
    }
    DisposableEffect(Unit) {
        web.hosted = true
        web.open()
        web.beginStatusUpdates()
        onDispose {
            web.endStatusUpdates()
            web.hosted = false
        }
    }
    Surface(Modifier.fillMaxSize().blockTouches(), color = MaterialTheme.colorScheme.background) {
        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 4.dp)) {
                IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "完成") }
                Text("DeepSeek 网页版（实验）", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                TextButton(onClick = { web.reload() }) { Text("重新载入") }
            }
            Text(
                web.statusLine,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
            )
            AndroidView(
                modifier = Modifier.fillMaxWidth().weight(1f),
                factory = { context -> FrameLayout(context) },
                update = { frame ->
                    val view = web.webView
                    for (index in frame.childCount - 1 downTo 0) {
                        if (frame.getChildAt(index) !== view) frame.removeViewAt(index)
                    }
                    if (view != null && view.parent !== frame) {
                        (view.parent as? ViewGroup)?.removeView(view)
                        frame.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                    }
                },
                onRelease = { frame -> frame.removeAllViews() },
            )
            Text(
                DeepSeekWebText.LOGIN_NOTE,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
            )
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = { pending = "relogin" }) { Text("重新登录") }
                TextButton(onClick = { pending = "signout" }) { Text("退出登录", color = MaterialTheme.colorScheme.error) }
                Row(Modifier.weight(1f), horizontalArrangement = Arrangement.End) {
                    Button(onClick = onClose) { Text("完成") }
                }
            }
        }
    }
    when (pending) {
        "relogin" -> OverlayDialog("重新登录 DeepSeek？", onDismiss = { pending = null }, buttons = {
            TextButton(onClick = { pending = null }) { Text("取消") }
            TextButton(onClick = {
                pending = null
                web.signOut(thenOpen = true)
            }) { Text("重新登录") }
        }) { Text("会清除本机保存的 DeepSeek 登录状态，然后打开登录页面重新登录。") }
        "signout" -> OverlayDialog("退出 DeepSeek 登录？", onDismiss = { pending = null }, buttons = {
            TextButton(onClick = { pending = null }) { Text("取消") }
            TextButton(onClick = {
                pending = null
                web.signOut(thenOpen = false)
                onClose()
            }) { Text("退出登录", color = MaterialTheme.colorScheme.error) }
        }) { Text("会清除本机保存的 DeepSeek 登录状态，答题方式切回 API。") }
        else -> {}
    }
}

/** The hint for a batch the web page could not answer (top of the workspace, no animation). */
@Composable
fun DeepSeekBanner(model: AppModel) {
    val web = model.deepSeek
    val notice = web.notice ?: return
    if (model.config.solverMode != SolverMode.DEEPSEEK_WEB) return
    Card(
        Modifier.padding(12.dp).widthIn(max = 560.dp).fillMaxWidth().blockTouches(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("DeepSeek 网页版（实验）", style = MaterialTheme.typography.titleSmall)
            Text(notice.failure.hint(notice.apiUsed), style = MaterialTheme.typography.bodySmall)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { web.notice = null }) { Text("知道了") }
                if (web.paused) TextButton(onClick = { web.reload() }) { Text("重新载入") }
                Row(Modifier.weight(1f), horizontalArrangement = Arrangement.End) {
                    Button(onClick = { web.setMode(SolverMode.API) }) { Text("切回 API") }
                }
            }
        }
    }
}
