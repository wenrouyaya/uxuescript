package top.wenrouyaya.uxs.ui

import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.wenrouyaya.uxs.app.AppModel

private enum class Tab(val title: String, val icon: ImageVector) {
    COURSE("课程", Icons.Filled.Home),
    PROGRESS("进度", Icons.Filled.CheckCircle),
    AI("AI 设置", Icons.Filled.Star),
    SETTINGS("设置", Icons.Filled.Settings),
    LOGS("日志", Icons.AutoMirrored.Filled.List),
}

/**
 * The only Activity. Foreground only: no service, no notification; the screen stays on while an
 * account runs (when 运行时保持屏幕常亮 is on). WebViews live in [AppModel] and are attached to
 * this Activity's window through the course page's web stage.
 */
class MainActivity : ComponentActivity() {
    private lateinit var model: AppModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        model = AppModel.get(this)
        model.webContext.baseContext = this
        model.onRunningChanged = { applyKeepScreenOn() }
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

    override fun onDestroy() {
        if (model.webContext.baseContext === this) model.webContext.baseContext = applicationContext
        model.onRunningChanged = null
        super.onDestroy()
    }
}

@Composable
private fun Workspace(model: AppModel) {
    var tab by rememberSaveable { mutableStateOf(Tab.COURSE) }
    var settingsPage by remember { mutableStateOf(SettingsPage.ROOT) }
    BackHandler(enabled = tab != Tab.COURSE) { tab = Tab.COURSE }
    val active = model.activeSession
    // 课程: system back goes back in the account's own history, unless it is running.
    BackHandler(enabled = tab == Tab.COURSE && active != null && active.canBack && !active.running) { active?.goBack() }
    Scaffold(
        bottomBar = {
            NavigationBar {
                for (item in Tab.entries) {
                    NavigationBarItem(
                        selected = tab == item,
                        onClick = { tab = item },
                        icon = { Icon(item.icon, contentDescription = null) },
                        label = { Text(item.title) },
                        colors = NavigationBarItemDefaults.colors(indicatorColor = Color.Transparent),
                    )
                }
            }
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding()) {
            // The course page (and every WebView) stays composed and attached under the other pages.
            CourseScreen(model)
            if (tab != Tab.COURSE) {
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).blockTouches()) {
                    when (tab) {
                        Tab.PROGRESS -> ProgressScreen(model)
                        Tab.AI -> AiScreen(model)
                        Tab.SETTINGS -> SettingsScreen(model, settingsPage) { settingsPage = it }
                        Tab.LOGS -> LogScreen(model)
                        Tab.COURSE -> {}
                    }
                }
            }
            val prompt = active?.prompt
            val panel = active?.panel
            if (active != null && prompt != null) {
                PromptOverlay(model, active, prompt)
            } else if (active != null && panel != null && tab == Tab.COURSE) {
                PagePanelOverlay(active, panel)
            }
        }
    }
}
