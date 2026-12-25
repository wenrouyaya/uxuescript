package top.wenrouyaya.uxs.ui

import android.Manifest
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.Motion
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn

private enum class Tab(val title: String, val icon: ImageVector) {
    COURSE("课程", Icons.Filled.Home),
    PROGRESS("进度", Icons.Filled.CheckCircle),
    AI("AI 设置", Icons.Filled.Star),
    SETTINGS("设置", Icons.Filled.Settings),
    LOGS("日志", Icons.AutoMirrored.Filled.List),
}

/**
 * The only Activity. The screen stays on while an account runs (when 运行时保持屏幕常亮 is on).
 * WebViews live in [AppModel] and are attached to this Activity's window through the course page's
 * web stage; they are never paused here, so with 「后台保活」 they keep running when this Activity
 * stops. On the first run start it asks for the notification permission, then 忽略电池优化, then shows
 * the one-time background guide.
 */
class MainActivity : ComponentActivity() {
    private lateinit var model: AppModel
    private var showGuide by mutableStateOf(false)

    private val notificationPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        logInfo("[keepalive] 通知权限：${if (granted) "已允许" else "未允许（后台保活仍会运行，只是不显示通知）"}")
        askBatteryThenGuide()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        model = AppModel.get(this)
        model.webContext.baseContext = this
        model.onRunningChanged = { applyKeepScreenOn() }
        model.onRunStarted = { askBackgroundPermissions() }
        applyKeepScreenOn()
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                while (true) {
                    model.tick()
                    applyKeepScreenOn()
                    delay(2000)
                }
            }
        }
        setContent {
            UxsTheme {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    if (!model.config.disclaimerAccepted) {
                        Box(Modifier.fillMaxSize().systemBarsPadding()) {
                            DisclaimerGate {
                                model.update { it.copy(disclaimerAccepted = true) }
                                model.start()
                            }
                        }
                    } else {
                        if (!model.started) model.start()
                        Workspace(model)
                        if (showGuide) BackgroundGuide(onDismiss = { showGuide = false })
                    }
                }
            }
        }
    }

    private fun applyKeepScreenOn() {
        if (model.anyRunning && model.config.device.keepScreenOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    /** First run start: notification permission → 忽略电池优化 → one-time guide. Each asked once. */
    private fun askBackgroundPermissions() {
        if (!model.activityVisible) return
        try {
            if (BackgroundSetup.shouldAskNotifications(this)) {
                notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                askBatteryThenGuide()
            }
        } catch (e: Exception) {
            logWarn("[keepalive] 权限请求失败：${e.javaClass.simpleName}")
        }
    }

    private fun askBatteryThenGuide() {
        try {
            BackgroundSetup.askBatteryOnce(this)
            if (BackgroundSetup.takeGuide(this)) showGuide = true
        } catch (e: Exception) {
            logWarn("[keepalive] 电池优化设置失败：${e.javaClass.simpleName}")
        }
    }

    override fun onStart() {
        super.onStart()
        model.activityVisible = true
    }

    override fun onStop() {
        model.activityVisible = false
        // Nothing is paused: with 后台保活 the WebViews and their timers keep running.
        if (model.keepAliveOn) {
            for (session in model.sessions) {
                session.webView.onResume()
                session.webView.resumeTimers()
            }
        }
        super.onStop()
    }

    override fun onDestroy() {
        if (model.webContext.baseContext === this) model.webContext.baseContext = applicationContext
        model.onRunningChanged = null
        model.onRunStarted = null
        super.onDestroy()
    }
}

/** 1.0 阿尔法测试版: the selected bottom-bar icon pops on a short spring and settles back. */
@Composable
private fun RowScope.AnimatedNavItem(item: Tab, selected: Boolean, onClick: () -> Unit) {
    val scale = remember { Animatable(1f) }
    LaunchedEffect(selected) {
        if (selected) {
            scale.snapTo(1f)
            scale.animateTo(Motion.TAB_ICON_PEAK, spring(dampingRatio = 0.55f, stiffness = 650f))
            scale.animateTo(1f, spring(dampingRatio = 0.45f, stiffness = 450f))
        } else {
            scale.animateTo(1f, tween(Motion.TAB_ICON_SETTLE_MS))
        }
    }
    NavigationBarItem(
        selected = selected,
        onClick = onClick,
        icon = {
            Icon(
                item.icon,
                contentDescription = null,
                modifier = Modifier.graphicsLayer {
                    scaleX = scale.value
                    scaleY = scale.value
                },
            )
        },
        label = { Text(item.title) },
        colors = NavigationBarItemDefaults.colors(indicatorColor = Color.Transparent),
    )
}

@Composable
private fun Workspace(model: AppModel) {
    var tab by rememberSaveable { mutableStateOf(Tab.COURSE) }
    var lastNonCourse by remember { mutableStateOf(Tab.PROGRESS) }
    var settingsPage by remember { mutableStateOf(SettingsPage.ROOT) }
    var deepSeekOpen by remember { mutableStateOf(false) }
    val overlays = remember { OverlayHostState() }
    BackHandler(enabled = tab != Tab.COURSE) { tab = Tab.COURSE }
    val active = model.activeSession
    // 课程: system back goes back in the account's own history, unless it is running.
    BackHandler(enabled = tab == Tab.COURSE && active != null && active.canBack && !active.running) { active?.goBack() }
    // 1.0 阿尔法测试版: keep the last non-course tab while the overlay fades out back to 课程.
    LaunchedEffect(tab) { if (tab != Tab.COURSE) lastNonCourse = tab }
    val overlayTab = if (tab != Tab.COURSE) tab else lastNonCourse
    val tabSlidePx = Motion.tabSlidePx(Motion.TAB_SLIDE_DP, LocalDensity.current.density)
    CompositionLocalProvider(LocalOverlayHost provides overlays) {
    Scaffold(
        bottomBar = {
            NavigationBar {
                for (item in Tab.entries) {
                    AnimatedNavItem(item, selected = tab == item, onClick = { tab = item })
                }
            }
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding()) {
            // The course page (and every WebView) stays composed and attached under the other pages.
            CourseScreen(model)
            // 1.0 阿尔法测试版: native pages only; the WebView under them is never animated.
            AnimatedVisibility(
                visible = tab != Tab.COURSE,
                enter = fadeIn(tween(Motion.TAB_FADE_MS)) + slideInVertically(tween(Motion.TAB_FADE_MS)) { _ -> tabSlidePx },
                exit = fadeOut(tween(Motion.TAB_EXIT_MS)),
                label = "tabOverlay",
            ) {
                AnimatedContent(
                    targetState = overlayTab,
                    transitionSpec = {
                        (fadeIn(tween(Motion.TAB_FADE_MS)) + slideInVertically(tween(Motion.TAB_FADE_MS)) { _ -> tabSlidePx / 2 }) togetherWith fadeOut(tween(Motion.TAB_EXIT_MS))
                    },
                    modifier = Modifier.fillMaxSize(),
                    label = "tabPages",
                ) { target ->
                    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).blockTouches()) {
                        when (target) {
                            Tab.PROGRESS -> ProgressScreen(model)
                            Tab.AI -> AiScreen(model, onOpenPage = { deepSeekOpen = true })
                            Tab.SETTINGS -> SettingsScreen(model, settingsPage) { settingsPage = it }
                            Tab.LOGS -> LogScreen(model)
                            Tab.COURSE -> {}
                        }
                    }
                }
            }
            val prompt = active?.prompt
            val panel = active?.panel
            // 1.0 (4): DeepSeek web hint at the top (no animation); its card takes its own touches only.
            Box(Modifier.align(Alignment.TopCenter)) { DeepSeekBanner(model) }
            if (deepSeekOpen) DeepSeekPage(model) { deepSeekOpen = false }
            if (active != null && prompt != null) {
                PromptOverlay(model, active, prompt)
            } else if (active != null && panel != null && tab == Tab.COURSE) {
                PagePanelOverlay(active, panel)
            }
            // Every in-place dialog of the workspace, drawn last (on top).
            OverlayHost(overlays)
        }
    }
    }
}
