package top.wenrouyaya.uxs.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

@Composable
fun DisclaimerBody() {
    Column(Modifier.padding(horizontal = 16.dp)) {
        Text(DisclaimerContent.TITLE, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(top = 8.dp))
        Text(DisclaimerContent.INTRO, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
        for ((section, items) in DisclaimerContent.sections) {
            Text(section, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(top = 20.dp, bottom = 4.dp))
            for ((title, body) in items) {
                Text(title, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 10.dp))
                Text(body, style = MaterialTheme.typography.bodyMedium)
            }
        }
        Text(DisclaimerContent.AUTO_SUBMIT_NOTE, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 20.dp))
    }
}

/** First launch (and after 恢复出厂设置): read, then agree after a 3 s countdown. */
@Composable
fun DisclaimerGate(onAccept: () -> Unit) {
    var remaining by remember { mutableIntStateOf(3) }
    LaunchedEffect(Unit) {
        while (remaining > 0) {
            delay(1000)
            remaining -= 1
        }
    }
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            DisclaimerBody()
            Text("", Modifier.padding(bottom = 16.dp))
        }
        Button(onClick = onAccept, enabled = remaining <= 0, modifier = Modifier.fillMaxWidth().padding(16.dp)) {
            Text(if (remaining > 0) "我已阅读并同意（$remaining）" else "我已阅读并同意")
        }
    }
}

object UsageGuide {
    val sections: List<Pair<String, List<Pair<String, String>>>> = listOf(
        "开始使用" to listOf(
            "第一次打开" to "第一次打开（以及恢复出厂设置之后）需要先阅读免责声明，倒计时 3 秒后才能点同意。",
            "配置 AI" to "在「AI 设置」里填写 DeepSeek 的 API Key，选择模型，点「测试连接」确认可用。没有配置 API Key 时不能自动答题。",
            "登录学习通" to "在「课程」页的网页里登录学习通账号。登录状态只保存在本机。",
            "多个账号" to "「设置 › 账号」可以添加账号，最多 10 个。设备的 Android System WebView 支持多配置文件时，每个账号的网页数据各自独立、互不影响；不支持时会在账号页提示。",
        ),
        "课程页操作" to listOf(
            "开始与停止" to "在网页里打开课程章节后，本软件自动确认并立即开始（「设置 › 运行 › 自动确认」，默认开启；关闭后会先弹出确认）；作业和考试页面同样自动开始答题。想停止时，点工具栏的主页或刷新，运行中会先确认再停止当前任务。",
            "切换账号" to "点工具栏左侧的账号名切换。其他账号的网页继续在后面运行；有账号在等待确认时，工具栏下方会提示。",
            "视频倍速" to "「设置 › 运行」可选「不调整」或「指定倍速」。指定倍速可输入任意数字，按 0.5 四舍五入（如 2.3 → 2.5x、0.74 → 0.5x、7.8 → 8.0x），最小 0.5x，本软件不限上限；网页播放器（Android System WebView）最高只支持 16x，超过时按 16x 播放并写进日志。要求观看时长的任务点默认按原速播放。",
            "等待时间" to "每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。",
            "什么时候生效" to "课程设置改完自动保存，下次打开课程页面时生效，正在播放的视频不受影响。",
        ),
        "AI 答题" to listOf(
            "答题方式" to "作业、考试和章节测验的题目由本软件发送到 DeepSeek API 作答，默认自动确认开始，章节测验和全部作答的作业自动提交（「AI 设置 › 任务点与提交」可关闭作业自动提交）。答案逐题自查，不合格的题再问一次，仍不合格就跳过并写进日志，留给用户处理。",
            "API Key" to "API Key 至少 12 个英文字符，只保存在本机的加密存储里，不会显示在界面或日志中。",
            "费用" to "调用 DeepSeek API 的费用由用户的 DeepSeek 账户承担。",
        ),
        "后台运行" to listOf(
            "后台保活" to "「设置 › 运行 › 后台保活」默认开启：有账号运行时显示常驻通知「uXueScript 正在后台运行」，并保持 CPU 和网页运行，切到后台或锁屏也继续；全部运行结束 15 秒后自动关闭。第一次运行时会请求通知权限和忽略电池优化，部分手机还需在系统设置里允许自启动 / 后台运行。",
            "进度" to "「进度」页显示每个账号的课程、章节完成数、页签、任务点和当前视频的播放位置。",
            "日志" to "「日志」页显示运行日志，可以复制或分享给用户自己排查问题。写入日志前会隐藏手机号、证件号和学号等数字。",
        ),
    )
}

@Composable
fun GuideBody() {
    Column(Modifier.padding(horizontal = 16.dp)) {
        for ((section, topics) in UsageGuide.sections) {
            Text(section, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(top = 20.dp, bottom = 4.dp))
            for ((title, body) in topics) {
                Text(title, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 10.dp))
                Text(body, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

/** 更新记录, newest first (shown in 设置 › 关于). */
object Changelog {
    val entries: List<Pair<String, String>> = listOf(
        "1.0 (3)" to "倍速可自由输入，按 0.5 四舍五入，不再限制 2 倍",
        "1.0 (2)" to "自动确认不读秒、作业自动提交默认开启；后台保活（常驻通知）",
        "1.0 (1)" to "Android 首版",
    )
}
