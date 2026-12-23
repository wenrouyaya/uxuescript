package top.wenrouyaya.uxs.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AppLog
import top.wenrouyaya.uxs.core.LogEntry
import top.wenrouyaya.uxs.core.LogLevel

private enum class LogFilter(val title: String) { ALL("全部"), WEB("网页"), APP("应用"), PROBLEMS("警告与错误") }

/** 日志: the in-memory ring (already redacted), filter, copy, share, clear. */
@Composable
fun LogScreen(model: AppModel) {
    val context = LocalContext.current
    var filter by remember { mutableStateOf(LogFilter.ALL) }
    var follow by remember { mutableStateOf(true) }
    val all = model.logs
    val shown = all.filter { entry ->
        when (filter) {
            LogFilter.ALL -> true
            LogFilter.WEB -> entry.target == "webview"
            LogFilter.APP -> entry.target != "webview"
            LogFilter.PROBLEMS -> entry.level.raw >= LogLevel.WARN.raw
        }
    }
    val listState = rememberLazyListState()
    LaunchedEffect(shown.size, follow) {
        if (follow && shown.isNotEmpty()) listState.scrollToItem(shown.size - 1)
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
            TextButton(onClick = {
                AppLog.clear()
                model.logs.clear()
            }) { Text("清空") }
        }
        Text("共 ${shown.size} 条", style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = 16.dp))
        LazyColumn(Modifier.fillMaxSize(), state = listState) {
            items(shown, key = { it.id }) { entry ->
                val color = when (entry.level) {
                    LogLevel.ERROR -> MaterialTheme.colorScheme.error
                    LogLevel.WARN -> MaterialTheme.colorScheme.tertiary
                    else -> MaterialTheme.colorScheme.onSurface
                }
                Text(
                    "${AppLog.format(entry.time).substring(11)} ${entry.level.label} ${if (entry.target == "webview") "网页" else "应用"}  ${entry.message}",
                    style = MaterialTheme.typography.bodySmall,
                    fontFamily = FontFamily.Monospace,
                    color = color,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 2.dp),
                )
            }
        }
    }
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
