package top.wenrouyaya.uxs.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Card
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.UrlClassifier
import top.wenrouyaya.uxs.web.AccountSession
import top.wenrouyaya.uxs.web.CoursePhase
import top.wenrouyaya.uxs.web.TaskCategory

/** 进度: one card per account — state, course, chapter (n/m), tab, task point, video position. */
@Composable
fun ProgressScreen(model: AppModel) {
    LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { PageTitle("进度") }
        items(model.sessions.toList(), key = { it.id }) { session ->
            AccountProgressCard(model, session)
        }
        item {
            Footnote("进度来自课程网页脚本上报的状态，每 2 秒读取一次课程目录和视频位置。本软件只在前台运行：切到后台或锁屏后系统可能暂停网页，回到本软件后继续。")
        }
    }
}

@Composable
private fun AccountProgressCard(model: AppModel, session: AccountSession) {
    val progress = session.progress
    val chapter = session.chapter
    Card(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row {
                Text(model.accountLabel(session.id), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                if (session.id == model.config.active) Text("当前", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
            }
            val state = when {
                session.prompt != null -> "等待确认"
                session.solvingCount > 0 -> "AI 答题中"
                session.pageRun != null -> "${session.pageRun}运行中"
                progress.state == CoursePhase.EXECUTING -> "运行中"
                progress.state == CoursePhase.FINISHED -> "已完成"
                else -> "等待开始"
            }
            Text(state, color = if (session.running) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
            Text(progress.metadata?.title ?: "未在课程中", style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (progress.state != CoursePhase.LOADING || chapter.total > 0) {
                if (chapter.total > 0) {
                    LinearProgressIndicator(
                        progress = { chapter.completed.toFloat() / maxOf(1, chapter.total) },
                        modifier = Modifier.fillMaxWidth(),
                        drawStopIndicator = {},
                    )
                    Text("章节 ${chapter.completed}/${chapter.total} 已完成", style = MaterialTheme.typography.bodySmall)
                }
                if (chapter.title.isNotEmpty()) LabeledLine("当前章节", chapter.title)
                if (progress.tab.total > 0) LabeledLine("页签", "${progress.tab.index + 1}/${progress.tab.total}")
                if (progress.task.category.isNotEmpty()) {
                    LabeledLine("任务点", "第 ${progress.task.index + 1} 个 · ${TaskCategory.name(progress.task.category)}")
                }
            }
            session.media?.let { media ->
                val total = if (media.duration > 0) formatClock(media.duration) else "--:--"
                val rate = if (media.rate != 1.0) " · ${media.rate}×" else ""
                LabeledLine("视频", "${formatClock(media.current)} / $total${if (media.paused) "（暂停）" else ""}$rate")
            }
            session.lastSolve?.let { LabeledLine("AI", it) }
            session.currentUrl?.let {
                Text(UrlClassifier.host(it), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.outline, maxLines = 1)
            }
        }
    }
}

@Composable
private fun LabeledLine(label: String, value: String) {
    Row {
        Text(label, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(end = 12.dp))
        Text(value, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun PageTitle(text: String) {
    Text(text, style = MaterialTheme.typography.headlineSmall, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp))
}
