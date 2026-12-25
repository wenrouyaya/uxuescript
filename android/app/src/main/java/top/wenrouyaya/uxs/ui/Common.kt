package top.wenrouyaya.uxs.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Card
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.FilterChip
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import top.wenrouyaya.uxs.core.Motion

/**
 * Keeps touches on its area from reaching what is drawn below (a page or scrim over the web stage).
 *
 * Android 1.0 (4) fix (「根本滑不动」): 1.0 (1)–(3) CONSUMED every pointer change here. Compose's
 * drag / scroll / slider detectors check in the Final pass whether a move was consumed and cancel the
 * gesture if so, so every scroll, slider and drag on the pages above the web stage was cancelled after
 * the first move (only taps without movement worked). Being hit-tested is enough: Compose stops hit
 * testing at the topmost sibling that has pointer input, so the WebView below never gets the touch;
 * nothing is consumed and the children's own gestures work normally.
 */
fun Modifier.blockTouches(): Modifier = pointerInput(Unit) {
    awaitPointerEventScope {
        while (true) {
            awaitPointerEvent(PointerEventPass.Final)
        }
    }
}

/** One dialog shown by [OverlayHost]. */
class OverlayEntry(val content: @Composable () -> Unit) {
    /** 1.0 阿尔法测试版: set false when its caller leaves; [OverlayHost] fades it out before removing it. */
    var visible by mutableStateOf(true)
        private set

    fun dismiss() { visible = false }
}

/**
 * Android 1.0 (4): where in-place dialogs are drawn. 1.0 (1)–(3) drew a dialog where it was declared,
 * so a dialog opened from a scrolling settings page was laid out inside the scroll content (at the end
 * of the list, possibly off screen) instead of over the page. Dialogs now register here and the
 * workspace draws them on top of everything.
 */
class OverlayHostState {
    val entries = mutableStateListOf<OverlayEntry>()
}

val LocalOverlayHost = staticCompositionLocalOf<OverlayHostState?> { null }

@Composable
fun OverlayHost(state: OverlayHostState) {
    for (entry in state.entries.toList()) {
        key(entry) { OverlayHostItem(entry, state) }
    }
}

/**
 * 1.0 阿尔法测试版: dialogs and confirm cards fade/scale in on a short spring; on dismissal they fade
 * out first and are then removed from the host. Only the native dialog is animated.
 */
@Composable
private fun OverlayHostItem(entry: OverlayEntry, state: OverlayHostState) {
    LaunchedEffect(entry.visible) {
        if (!entry.visible) {
            delay(Motion.DIALOG_OUT_MS + 40L)
            state.entries.remove(entry)
        }
    }
    AnimatedVisibility(
        visible = entry.visible,
        enter = fadeIn(tween(Motion.DIALOG_FADE_MS)) +
            scaleIn(initialScale = Motion.DIALOG_START_SCALE, animationSpec = spring(dampingRatio = 0.74f, stiffness = 360f)),
        exit = fadeOut(tween(Motion.DIALOG_OUT_MS)) +
            scaleOut(targetScale = Motion.DIALOG_EXIT_SCALE, animationSpec = tween(Motion.DIALOG_OUT_MS)),
        label = "overlayDialog",
    ) { entry.content() }
}

/**
 * A dialog drawn in place (no Dialog window): a scrim and a card with a title, a scrollable body and
 * buttons. Inside the workspace it is drawn by [OverlayHost], which also runs its short enter/exit
 * motion (1.0 阿尔法测试版).
 */
@Composable
fun OverlayDialog(
    title: String?,
    onDismiss: (() -> Unit)?,
    buttons: @Composable () -> Unit,
    body: @Composable () -> Unit,
) {
    val host = LocalOverlayHost.current
    if (host == null) {
        DialogFrame(title, onDismiss, buttons, body)
        return
    }
    val current = rememberUpdatedState<@Composable () -> Unit> { DialogFrame(title, onDismiss, buttons, body) }
    DisposableEffect(host) {
        val entry = OverlayEntry { current.value() }
        host.entries.add(entry)
        onDispose { entry.dismiss() }
    }
}

@Composable
private fun DialogFrame(
    title: String?,
    onDismiss: (() -> Unit)?,
    buttons: @Composable () -> Unit,
    body: @Composable () -> Unit,
) {
    BackHandler(enabled = true) { onDismiss?.invoke() }
    val dark = isSystemInDarkTheme()
    val shape = RoundedCornerShape(28.dp)
    val cardBlur = remember { Animatable(Motion.DIALOG_BLUR_DP) }
    val blurPx = with(LocalDensity.current) { Motion.DIALOG_BLUR_DP.dp.toPx() }
    LaunchedEffect(Unit) { cardBlur.animateTo(0f, tween(Motion.DIALOG_FADE_MS)) }
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = if (dark) 0.64f else 0.34f)).blockTouches(),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier
                .uxsBlurLayer { cardBlur.value * blurPx }
                .padding(20.dp)
                .widthIn(max = 560.dp)
                .fillMaxWidth()
                .shadow(24.dp, shape, clip = false)
                .clip(shape)
                .background(MaterialTheme.colorScheme.surface)
                .border(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f), shape)
                .padding(22.dp),
        ) {
            if (title != null) {
                Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.padding(6.dp))
            }
            Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                body()
            }
            Spacer(Modifier.padding(8.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                buttons()
            }
        }
    }
}

@Composable
fun SectionTitle(text: String) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.padding(start = 20.dp, end = 16.dp, top = 22.dp, bottom = 6.dp),
    ) {
        Box(Modifier.width(4.dp).height(14.dp).clip(RoundedCornerShape(999.dp)).background(MaterialTheme.colorScheme.primary))
        Text(
            text,
            style = MaterialTheme.typography.titleSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = 8.dp),
        )
    }
}

@Composable
fun Footnote(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.9f),
        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
    )
}

/** A switch row inside a translucent card; the whole card toggles (bigger target than the switch alone). */
@Composable
fun SwitchRow(title: String, checked: Boolean, subtitle: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    UxsListItem(
        headlineContent = { Text(title, style = MaterialTheme.typography.bodyLarge) },
        supportingContent = subtitle?.let { { Text(it, style = MaterialTheme.typography.bodySmall) } },
        trailingContent = { Switch(checked = checked, onCheckedChange = null, enabled = enabled) },
        modifier = Modifier.toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onChange),
    )
}

/**
 * Android 1.0 (4): a number setting without any dragging — 「−」, a typed field, 「+」 and optional
 * presets (replaces the sliders / wheels the user found laggy). [parse] turns typed text into the
 * clamped value (null = not a number); the field is rewritten from [display] when it loses focus or
 * when the value changes from a button, never while the user is typing.
 */
@Composable
fun <T> StepperSetting(
    value: T,
    display: (T) -> String,
    parse: (String) -> T?,
    onChange: (T) -> Unit,
    onMinus: () -> Unit,
    onPlus: () -> Unit,
    minusEnabled: Boolean,
    plusEnabled: Boolean,
    suffix: String? = null,
    decimal: Boolean = false,
    presets: List<Pair<String, T>> = emptyList(),
) {
    var draft by remember { mutableStateOf(display(value)) }
    var focused by remember { mutableStateOf(false) }
    var invalid by remember { mutableStateOf(false) }
    val focusManager = LocalFocusManager.current
    LaunchedEffect(value) {
        if (!focused) draft = display(value)
    }
    fun commit() {
        val parsed = parse(draft)
        invalid = parsed == null
        if (parsed != null && parsed != value) onChange(parsed)
        draft = display(parsed ?: value)
    }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        OutlinedButton(onClick = {
            focusManager.clearFocus()
            onMinus()
        }, enabled = minusEnabled, contentPadding = PaddingValues(0.dp), modifier = Modifier.width(56.dp)) {
            Text("−", style = MaterialTheme.typography.titleLarge)
        }
        OutlinedTextField(
            value = draft,
            onValueChange = { text ->
                draft = text.take(10)
                invalid = false
            },
            singleLine = true,
            isError = invalid,
            suffix = suffix?.let { { Text(it) } },
            keyboardOptions = KeyboardOptions(keyboardType = if (decimal) KeyboardType.Decimal else KeyboardType.Number, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = {
                commit()
                focusManager.clearFocus()
            }),
            modifier = Modifier.weight(1f).onFocusChanged { state ->
                if (focused && !state.isFocused) commit()
                focused = state.isFocused
            },
        )
        OutlinedButton(onClick = {
            focusManager.clearFocus()
            onPlus()
        }, enabled = plusEnabled, contentPadding = PaddingValues(0.dp), modifier = Modifier.width(56.dp)) {
            Text("+", style = MaterialTheme.typography.titleLarge)
        }
    }
    if (presets.isNotEmpty()) {
        Row(
            Modifier.fillMaxWidth().horizontalScroll(androidx.compose.foundation.rememberScrollState()).padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            for ((label, preset) in presets) {
                FilterChip(selected = preset == value, onClick = {
                    focusManager.clearFocus()
                    onChange(preset)
                }, label = { Text(label) })
            }
        }
    }
}

@Composable
fun ValueRow(title: String, value: String) {
    UxsListItem(
        headlineContent = { Text(title) },
        trailingContent = { Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant) },
    )
}

@Composable
fun Divider() = HorizontalDivider(Modifier.padding(horizontal = 20.dp, vertical = 4.dp), color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))

@Composable
fun Gap(width: Int = 8) = Spacer(Modifier.width(width.dp))

fun formatClock(seconds: Int): String {
    val s = maxOf(0, seconds)
    val h = s / 3600
    val m = (s % 3600) / 60
    val sec = s % 60
    return if (h > 0) String.format(java.util.Locale.ROOT, "%d:%02d:%02d", h, m, sec) else String.format(java.util.Locale.ROOT, "%d:%02d", m, sec)
}
