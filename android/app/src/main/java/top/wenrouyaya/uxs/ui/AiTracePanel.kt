package top.wenrouyaya.uxs.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import top.wenrouyaya.uxs.core.AiTrace
import java.util.Locale

/**
 * Android 1.0 Alpha 4: native 「AI 进行中」 panel shown above every screen while an account is calling AI.
 * It never touches the course WebView and its surface is fully opaque (no bleed-through).
 */
@Composable
fun AiTracePanel(trace: AiTrace, modifier: Modifier = Modifier) {
    if (!trace.active) return
    val dark = isSystemInDarkTheme()
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(trace.active, trace.startedAt) {
        while (trace.active) {
            now = System.currentTimeMillis()
            delay(500)
        }
    }
    var expanded by remember(trace.scope, trace.startedAt) { mutableStateOf(true) }
    val shape = RoundedCornerShape(24.dp)
    val cardColor = if (dark) MaterialTheme.colorScheme.surface else Color.White
    val borderColor = if (dark) MaterialTheme.colorScheme.outlineVariant else Color(0xFFD9E0FF)
    val elapsed = formatClock((trace.elapsedMs(now) / 1000L).toInt())
    Column(
        modifier = modifier
            .fillMaxWidth()
            .shadow(16.dp, shape, clip = false)
            .clip(shape)
            .background(cardColor)
            .border(1.dp, borderColor, shape)
            .clickable { expanded = !expanded }
            .padding(horizontal = 16.dp, vertical = 14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.width(32.dp).height(32.dp).clip(RoundedCornerShape(11.dp))
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                Text("AI", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Black, color = MaterialTheme.colorScheme.primary)
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    "${trace.scope.ifEmpty { "AI 答题" }} · ${AiTrace.stageLabel(trace.stage)}",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val sub = buildString {
                    if (trace.total > 0) append("${trace.filled} / ${trace.total} 题")
                    if (trace.batchesTotal > 0) {
                        if (isNotEmpty()) append(" · ")
                        append("批次 ${trace.batchesDone} / ${trace.batchesTotal}")
                    }
                    if (trace.skipped > 0) append(" · 跳过 ${trace.skipped}")
                }
                if (sub.isNotEmpty()) {
                    Text(sub, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
            }
            Text(
                elapsed,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.clip(RoundedCornerShape(10.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f))
                    .padding(horizontal = 8.dp, vertical = 4.dp),
            )
        }
        if (expanded) {
            if (trace.reasoning.isNotEmpty()) {
                Spacer(Modifier.height(10.dp))
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp))
                        .background(if (dark) MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f) else Color(0xFFF5F7FF))
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                ) {
                    Text(
                        "思考过程" + if (trace.source.isNotEmpty()) " · ${trace.source}" else "",
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        trace.reasoning,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 7,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (trace.message.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                Text(
                    trace.message,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        } else {
            Spacer(Modifier.height(6.dp))
            Text("点按展开思考过程", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** Compact elapsed label for the progress page. */
fun traceElapsedLabel(trace: AiTrace): String {
    val sec = (trace.elapsedMs() / 1000L).toInt()
    return String.format(Locale.ROOT, "%02d:%02d", sec / 60, sec % 60)
}
