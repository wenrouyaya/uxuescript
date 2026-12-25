package top.wenrouyaya.uxs.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** Android 1.0 Alpha: soft ambient color blobs behind the native pages (never covers the course WebView). */
@Composable
fun AmbientBackground(modifier: Modifier = Modifier) {
    val dark = isSystemInDarkTheme()
    val base = MaterialTheme.colorScheme.background
    val blue = if (dark) Color(0xFF5C6BFF) else Color(0xFF7B8BFF)
    val mint = if (dark) Color(0xFF1BBFA2) else Color(0xFF4FD1B8)
    val warm = if (dark) Color(0xFF9A5CFF) else Color(0xFFFFA98A)
    val transition = rememberInfiniteTransition(label = "ambient")
    val shift by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(16000, easing = LinearEasing), RepeatMode.Reverse),
        label = "ambientShift",
    )
    Canvas(modifier.fillMaxSize()) {
        val w = size.width
        val h = size.height
        if (w <= 0f || h <= 0f) return@Canvas
        // Always paint an opaque base first: this layer sits over the course WebView and must never let it show through.
        drawRect(color = base)
        val alpha = if (dark) 0.30f else 0.26f
        fun blob(color: Color, cx: Float, cy: Float, radius: Float) {
            val center = Offset(cx, cy)
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(color.copy(alpha = alpha), color.copy(alpha = 0.05f), Color.Transparent),
                    center = center,
                    radius = radius,
                ),
                radius = radius,
                center = center,
            )
        }
        blob(blue, w * (0.12f + 0.10f * shift), h * (0.06f + 0.05f * shift), w * 0.82f)
        blob(mint, w * (0.92f - 0.10f * shift), h * (0.30f + 0.08f * shift), w * 0.62f)
        blob(warm, w * (0.18f + 0.12f * shift), h * (0.96f - 0.08f * shift), w * 0.72f)
    }
}

/** A rounded translucent card used by every native page. */
@Composable
fun UxsCard(
    modifier: Modifier = Modifier,
    padding: PaddingValues = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
    content: @Composable ColumnScope.() -> Unit,
) {
    val dark = isSystemInDarkTheme()
    val shape = RoundedCornerShape(22.dp)
    val background = if (dark) MaterialTheme.colorScheme.surface.copy(alpha = 0.94f) else Color.White.copy(alpha = 0.94f)
    Column(
        modifier = modifier
            .shadow(8.dp, shape, clip = false)
            .clip(shape)
            .background(background)
            .border(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f), shape)
            .padding(padding),
        content = content,
    )
}

/** A row inside a translucent card (replaces the stock Material ListItem). */
@Composable
fun UxsListItem(
    headlineContent: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    supportingContent: (@Composable () -> Unit)? = null,
    leadingContent: (@Composable () -> Unit)? = null,
    trailingContent: (@Composable () -> Unit)? = null,
) {
    UxsCard(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 5.dp),
        padding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (leadingContent != null) {
                Box(Modifier.padding(end = 12.dp)) { leadingContent() }
            }
            Column(Modifier.weight(1f)) {
                CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
                    headlineContent()
                }
                if (supportingContent != null) {
                    Box(Modifier.padding(top = 3.dp)) {
                        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurfaceVariant) {
                            supportingContent()
                        }
                    }
                }
            }
            if (trailingContent != null) {
                Box(Modifier.padding(start = 8.dp), contentAlignment = Alignment.CenterEnd) { trailingContent() }
            }
        }
    }
}

/** A colored rounded letter badge for settings rows (no extra icon-pack dependency). */
@Composable
fun UxsGlyphBadge(text: String, tint: Color, modifier: Modifier = Modifier) {
    val pop = remember { Animatable(0.72f) }
    LaunchedEffect(Unit) { pop.animateTo(1f, spring(dampingRatio = 0.5f, stiffness = 420f)) }
    Box(
        modifier = modifier
            .size(36.dp)
            .graphicsLayer {
                scaleX = pop.value
                scaleY = pop.value
            }
            .clip(RoundedCornerShape(12.dp))
            .background(tint.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text.take(1),
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = tint,
        )
    }
}

/** A small rounded status pill. */
@Composable
fun UxsPill(text: String, color: Color = MaterialTheme.colorScheme.primary, modifier: Modifier = Modifier) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelMedium,
        color = color,
        modifier = modifier
            .clip(RoundedCornerShape(999.dp))
            .background(color.copy(alpha = 0.14f))
            .padding(horizontal = 10.dp, vertical = 4.dp),
    )
}

/** Round translucent back button used by sub-pages. */
@Composable
fun UxsBackButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(40.dp)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.86f))
            .border(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f), CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = MaterialTheme.colorScheme.onSurface)
    }
}


/** Android 1.0 Alpha 3: real RenderEffect blur for native layers (Android 15/16 test devices). */
fun Modifier.uxsBlurLayer(blurPx: () -> Float): Modifier = this.graphicsLayer {
    val radius = blurPx()
    renderEffect = if (radius > 0.05f && radius.isFinite()) {
        BlurEffect(radius, radius, TileMode.Clamp)
    } else {
        null
    }
}

/** Self-drawn bottom-bar glyphs: no icon pack, rounded strokes that match the custom UI. */
enum class UxsTabIcon { HOME, CHECK, SPARK, GEAR, LOGS }

@Composable
fun UxsTabGlyph(kind: UxsTabIcon, tint: Color, modifier: Modifier = Modifier) {
    Canvas(modifier.size(24.dp)) {
        val w = size.width
        val h = size.height
        val stroke = Stroke(width = w * 0.085f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        val center = Offset(w * 0.5f, h * 0.5f)
        fun line(x1: Float, y1: Float, x2: Float, y2: Float) {
            drawLine(tint, start = Offset(w * x1, h * y1), end = Offset(w * x2, h * y2), strokeWidth = stroke.width, cap = StrokeCap.Round)
        }
        when (kind) {
            UxsTabIcon.HOME -> {
                line(0.13f, 0.47f, 0.50f, 0.14f)
                line(0.50f, 0.14f, 0.87f, 0.47f)
                line(0.24f, 0.43f, 0.24f, 0.80f)
                line(0.24f, 0.80f, 0.24f, 0.86f)
                line(0.24f, 0.86f, 0.76f, 0.86f)
                line(0.76f, 0.86f, 0.76f, 0.43f)
                line(0.42f, 0.86f, 0.42f, 0.64f)
                line(0.42f, 0.64f, 0.58f, 0.64f)
                line(0.58f, 0.64f, 0.58f, 0.86f)
            }
            UxsTabIcon.CHECK -> {
                drawCircle(tint, radius = w * 0.37f, center = center, style = stroke)
                line(0.32f, 0.51f, 0.45f, 0.64f)
                line(0.45f, 0.64f, 0.69f, 0.37f)
            }
            UxsTabIcon.SPARK -> {
                val path = Path().apply {
                    moveTo(w * 0.50f, h * 0.10f)
                    lineTo(w * 0.59f, h * 0.41f)
                    lineTo(w * 0.90f, h * 0.50f)
                    lineTo(w * 0.59f, h * 0.59f)
                    lineTo(w * 0.50f, h * 0.90f)
                    lineTo(w * 0.41f, h * 0.59f)
                    lineTo(w * 0.10f, h * 0.50f)
                    lineTo(w * 0.41f, h * 0.41f)
                    close()
                }
                drawPath(path, tint, style = stroke)
            }
            UxsTabIcon.GEAR -> {
                drawCircle(tint, radius = w * 0.18f, center = center, style = stroke)
                repeat(8) { index ->
                    rotate(45f * index, pivot = center) {
                        drawLine(
                            tint,
                            start = Offset(w * 0.50f, h * 0.10f),
                            end = Offset(w * 0.50f, h * 0.24f),
                            strokeWidth = stroke.width,
                            cap = StrokeCap.Round,
                        )
                    }
                }
            }
            UxsTabIcon.LOGS -> {
                for (y in listOf(0.26f, 0.50f, 0.74f)) {
                    drawCircle(tint, radius = w * 0.05f, center = Offset(w * 0.20f, h * y))
                    line(0.36f, y, 0.82f, y)
                }
            }
        }
    }
}
