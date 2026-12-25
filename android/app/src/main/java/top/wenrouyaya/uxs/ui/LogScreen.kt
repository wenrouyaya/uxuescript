package top.wenrouyaya.uxs.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AppLog
import top.wenrouyaya.uxs.core.LogEntry
import top.wenrouyaya.uxs.core.LogLevel

private enum class LogFilter(val title: String) { ALL("全部"), WEB("网页"), KEEPALIVE("保活"), APP("应用"), PROBLEMS("警告与错误") }

private fun LogEntry.isKeepAlive(): Boolean = target == "keepalive" || message.startsWith("[keepalive]")

/** 日志: the in-memory ring (already redacted), filter, copy, share, clear. */
@Composable
fun LogScreen(model: AppModel) {
    val context = LocalContext.current
    var filter by remember { mutableStateOf(LogFilter.ALL) }
    var follow by remember { mutableStateOf(true) }
    var confirmClear by remember { mutableStateOf(false) }
    // 1.0 (4): filtered once per change of the list or the filter, not on every recomposition.
    val shown by remember(filter) {
        derivedStateOf {
            model.logs.filter { entry ->
                when (filter) {
                    LogFilter.ALL -> true
                    LogFilter.WEB -> entry.target == "webview"
                    LogFilter.KEEPALIVE -> entry.isKeepAlive()
                    LogFilter.APP -> entry.target != "webview" && !entry.isKeepAlive()
                    LogFilter.PROBLEMS -> entry.level.raw >= LogLevel.WARN.raw
                }
            }
        }
    }
    val listState = rememberLazyListState()
    val atBottom by remember {
        derivedStateOf {
            val info = listState.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            info.totalItemsCount == 0 || last >= info.totalItemsCount - 2
        }
    }
    // 1.0 (4): a drag away from the bottom stops following (new lines no longer pull the list back
    // while the user scrolls); scrolling back to the bottom follows again.
    LaunchedEffect(listState) {
        snapshotFlow { listState.isScrollInProgress to atBottom }.collect { (scrolling, bottom) ->
            if (scrolling && !bottom) follow = false
            if (!scrolling && bottom) follow = true
        }
    }
    LaunchedEffect(shown.size, follow) {
        if (follow && shown.isNotEmpty() && !listState.isScrollInProgress) listState.scrollToItem(shown.size - 1)
    }
    Column(Modifier.fillMaxSize()) {
        PageTitle("日志")
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (f in LogFilter.entries) {
                FilterChip(selected = filter == f, onClick = { filter = f }, label = { Text(f.title) })
            }
        }
        Row(Modifier.padding(horizontal = 4.dp)) {
            TextButton(onClick = { follow = !follow }) { Text(if (follow) "停止跟随" else "跟随最新") }
            TextButton(onClick = { copy(context, text(shown)) }) { Text("复制") }
            TextButton(onClick = { share(context, text(shown)) }) { Text("分享") }
            TextButton(onClick = { confirmClear = true }) { Text("清空") }
        }
        Text("共 ${shown.size} 条", style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = 16.dp))
        LazyColumn(Modifier.fillMaxSize(), state = listState) {
            items(shown, key = { it.id }) { entry ->
                val color = when (entry.level) {
                    LogLevel.ERROR -> MaterialTheme.colorScheme.error
                    LogLevel.WARN -> MaterialTheme.colorScheme.tertiary
                    else -> MaterialTheme.colorScheme.onSurface
                }
                val shape = RoundedCornerShape(14.dp)
                Column(
                    Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 3.dp)
                        .clip(shape)
                        .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.72f))
                        .border(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.55f), shape)
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                ) {
                    Text(
                        "${AppLog.format(entry.time).substring(11)} ${entry.level.label} ${when {
                            entry.target == "webview" -> "网页"
                            entry.isKeepAlive() -> "保活"
                            else -> "应用"
                        }}  ${entry.message}",
                        style = MaterialTheme.typography.bodySmall,
                        fontFamily = FontFamily.Monospace,
                        color = color,
                    )
                }
            }
        }
    }
    if (confirmClear) ClearDialog(model) { confirmClear = false }
}

@Composable
private fun ClearDialog(model: AppModel, onDone: () -> Unit) {
    OverlayDialog("清空日志？", onDismiss = onDone, buttons = {
        TextButton(onClick = onDone) { Text("取消") }
        TextButton(onClick = {
            AppLog.clear()
            model.logs.clear()
            onDone()
        }) { Text("清空") }
    }) { Text("页面上的日志都会被删除；需要的话先用「分享」导出。本机日志文件不受影响。") }
}

private fun text(entries: List<LogEntry>): String = entries.joinToString("\n") { it.line() }

private fun copy(context: Context, text: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText("uXueScript 日志", text.takeLast(500_000)))
}

private fun share(context: Context, text: String) {
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, text.takeLast(200_000))
    }
    runCatching { context.startActivity(Intent.createChooser(intent, "分享日志")) }
}
