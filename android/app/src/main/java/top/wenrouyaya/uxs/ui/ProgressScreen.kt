package top.wenrouyaya.uxs.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.AccountDailyStats
import top.wenrouyaya.uxs.core.Motion
import top.wenrouyaya.uxs.core.OverviewKind
import top.wenrouyaya.uxs.core.StudyOverviewParse
import top.wenrouyaya.uxs.core.UrlClassifier
import top.wenrouyaya.uxs.core.VideoText
import top.wenrouyaya.uxs.web.AccountSession
import top.wenrouyaya.uxs.web.CoursePhase
import top.wenrouyaya.uxs.web.TaskCategory

/**
 * 进度: 「今日学习」 of the current account (1.0 (4)), the 「学习总览」 card (1.0 (4), when on), then one
 * card per account — state, course, chapter (n/m), tab, task point, 作业 fill count, video position,
 * last run summary.
 */
@Composable
fun ProgressScreen(model: AppModel) {
    var overviewOpen by remember { mutableStateOf(false) }
    if (overviewOpen && model.config.studyOverview) {
        StudyOverviewPage(model) { overviewOpen = false }
        return
    }
    val active = model.activeSession
    LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item(key = "title") { PageTitle("进度") }
        if (active != null) {
            item(key = "today") { TodayCard(model, active) }
        }
        if (model.config.studyOverview) {
            item(key = "overview") { OverviewEntry(model) { overviewOpen = true } }
        }
        items(model.sessions.toList(), key = { it.id }) { session ->
            AccountProgressCard(model, session)
        }
        item(key = "footer") {
            Footnote("进度来自课程网页脚本上报的状态，每 2 秒读取一次课程目录和视频位置。开启「后台保活」时切到后台或锁屏也继续运行，进度每 3 秒更新到通知。")
        }
    }
}

/** 「今日学习」 (iOS TodaySummary): study time, chapters, questions, then where the account is / was. */
@Composable
private fun TodayCard(model: AppModel, session: AccountSession) {
    val stats = model.today(session.id)
    val running = session.running
    val chapter = session.chapter
    UxsCard(Modifier.fillMaxWidth().padding(horizontal = 16.dp), padding = PaddingValues(0.dp)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("今日学习", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                if (model.sessions.size > 1) {
                    Text(model.accountLabel(session.id), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Row(Modifier.fillMaxWidth()) {
                Tile(AccountDailyStats.durationText(stats.studySeconds), "学习时长", Modifier.weight(1f))
                Tile("${stats.chapters} 节", "完成章节", Modifier.weight(1f))
                Tile("${stats.questions} 道", "自动答题", Modifier.weight(1f))
            }
            HorizontalDivider()
            val last = stats.last
            val course = if (running) session.progress.metadata?.title ?: last?.course ?: "" else last?.course ?: ""
            val title = if (running && chapter.title.isNotEmpty()) chapter.title else last?.chapter ?: ""
            val done = if (running && chapter.total > 0) chapter.completed else last?.completed ?: 0
            val total = if (running && chapter.total > 0) chapter.total else last?.total ?: 0
            if (course.isEmpty() && title.isEmpty() && total == 0) {
                Text(if (running) "正在学习" else "还没有学习记录", style = MaterialTheme.typography.titleSmall)
                Text(
                    if (running) "正在读取课程进度…" else "在「课程」页打开课程章节就能开始",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Text(if (running) "正在学习" else "上次停在", style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(listOf(course, title).filter { it.isNotEmpty() }.joinToString(" · "), maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (total > 0) {
                    Text("章节 $done/$total", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    LinearProgressIndicator(progress = { done.toFloat() / maxOf(1, total) }, modifier = Modifier.fillMaxWidth(), drawStopIndicator = {})
                }
            }
        }
    }
}

@Composable
private fun Tile(value: String, caption: String, modifier: Modifier) {
    Column(modifier) {
        Text(value, style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.primary, maxLines = 1)
        Text(caption, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun OverviewEntry(model: AppModel, onOpen: () -> Unit) {
    val active = model.activeSession ?: return
    val snapshot = model.overview[active.id]
    UxsCard(Modifier.fillMaxWidth().padding(horizontal = 16.dp).clickable(onClick = onOpen), padding = PaddingValues(0.dp)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row {
                Text("学习总览", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                Text("未完成项目 ›", color = MaterialTheme.colorScheme.primary)
            }
            Text(
                if (snapshot == null) "实验性；轻点查看未完成的课程、作业和考试。"
                else "课程 ${snapshot.items(OverviewKind.COURSE).size} · 作业 ${snapshot.items(OverviewKind.HOMEWORK).size} · 考试 ${snapshot.items(OverviewKind.EXAM).size} · " +
                    StudyOverviewParse.updatedText(snapshot.updatedAt, System.currentTimeMillis()),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

/** 学习总览 page (iOS StudyOverviewView): 课程 / 作业 / 考试 segments; 「刷新」 reads once. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun StudyOverviewPage(model: AppModel, onBack: () -> Unit) {
    BackHandler(enabled = true, onBack = onBack)
    val active = model.activeSession
    var kind by remember { mutableStateOf(OverviewKind.COURSE) }
    val snapshot = active?.let { model.overview[it.id] }
    val reading = model.overviewReading != null
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(start = 12.dp, end = 12.dp, top = 10.dp)) {
            UxsBackButton(onClick = onBack)
            Text("学习总览", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f).padding(start = 12.dp))
            TextButton(onClick = { active?.let { model.refreshOverview(it.id) } }, enabled = active != null && !reading) {
                Text(if (reading) "读取中…" else "刷新")
            }
        }
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            OverviewKind.entries.forEachIndexed { index, item ->
                SegmentedButton(
                    selected = kind == item,
                    onClick = { kind = item },
                    shape = SegmentedButtonDefaults.itemShape(index, OverviewKind.entries.size),
                    icon = {},
                ) { Text(item.title) }
            }
        }
        model.overviewMessage?.let { Footnote(it) }
        if (snapshot == null) {
            Footnote("还没有读取过。点右上角「刷新」读取一次（会用一个单独的隐藏网页，不影响课程页）。")
        } else {
            Footnote(StudyOverviewParse.updatedText(snapshot.updatedAt, System.currentTimeMillis()) +
                if (snapshot.skipped > 0) "，${snapshot.skipped} 个列表未读到" else "")
        }
        val rows = snapshot?.items(kind) ?: emptyList()
        LazyColumn(Modifier.fillMaxSize()) {
            if (snapshot != null && rows.isEmpty()) {
                item(key = "empty") { Footnote("这一类没有未完成的项目。") }
            }
            itemsIndexed(rows, key = { index, row -> "${row.key}#$index" }) { _, item ->
                UxsCard(
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
                    padding = PaddingValues(0.dp),
                ) {
                    Column(Modifier.fillMaxWidth().padding(15.dp)) {
                        Text(item.name, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        val detail = listOfNotNull(item.course, item.status.takeIf { it.isNotEmpty() }, item.deadline).joinToString(" · ")
                        if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        item.progress?.let {
                            LinearProgressIndicator(progress = { it.toFloat() }, modifier = Modifier.fillMaxWidth().padding(top = 6.dp), drawStopIndicator = {})
                        }
                    }
                }
            }
            item(key = "note") { Footnote("实验性，默认关闭；只在点「刷新」时读取当前账号，数据只存在本机。学习通改版或登录过期时可能读不到。") }
        }
    }
}

@Composable
private fun AccountProgressCard(model: AppModel, session: AccountSession) {
    val progress = session.progress
    val chapter = session.chapter
    UxsCard(Modifier.fillMaxWidth().padding(horizontal = 16.dp), padding = PaddingValues(0.dp)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row {
                Text(model.accountLabel(session.id), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                if (session.id == model.config.active) Text("当前", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
            }
            val note = model.accountNote(session.id)
            if (note.isNotEmpty()) Text(note, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            val state = when {
                session.prompt != null -> "等待确认"
                session.solvingCount > 0 -> "AI 答题中"
                session.pageRun != null -> "${session.pageRun}运行中"
                progress.state == CoursePhase.EXECUTING -> "运行中"
                progress.state == CoursePhase.FINISHED -> "已完成"
                else -> "等待开始"
            }
            UxsPill(state, color = if (session.running) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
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
            session.fill?.let { LabeledLine("作业", it.text) }
            session.media?.let { media ->
                val total = if (media.duration > 0) formatClock(media.duration) else "--:--"
                val rate = if (media.rate != 1.0) " · ${media.rate}×" else ""
                val left = if (media.paused) "（暂停）" else VideoText.remaining(media.current, media.duration, media.rate)?.let { " · $it" } ?: ""
                LabeledLine("视频", "${formatClock(media.current)} / $total$rate$left")
            }
            session.lastSolve?.let { LabeledLine("AI", it) }
            session.lastRun?.let { LabeledLine("上次运行", it) }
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
    // 1.0 Alpha 3: first-screen title clears from a real blur while fading in and rising once.
    val risePx = with(LocalDensity.current) { Motion.TITLE_RISE_DP.dp.toPx() }
    val blurPx = with(LocalDensity.current) { Motion.TITLE_BLUR_DP.dp.toPx() }
    var started by rememberSaveable(text) { mutableStateOf(false) }
    val progress = remember(text) { Animatable(if (started) 1f else 0f) }
    LaunchedEffect(text) {
        if (started) {
            progress.snapTo(1f)
        } else {
            started = true
            progress.animateTo(1f, tween(Motion.TITLE_FADE_MS))
        }
    }
    Text(
        text,
        style = MaterialTheme.typography.headlineSmall,
        modifier = Modifier
            .padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 2.dp)
            .graphicsLayer {
                val p = progress.value
                alpha = p
                translationY = (1f - p) * risePx
                val radius = (1f - p) * blurPx
                renderEffect = if (radius > 0.05f) BlurEffect(radius, radius, TileMode.Clamp) else null
            },
    )
}
