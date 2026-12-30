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
        Text(DisclaimerContent.DEEPSEEK_WEB_NOTE, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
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
            "多个账号" to "「设置 › 账号」可以添加账号，最多 10 个。设备的 Android System WebView 支持多配置文件时，每个账号的网页数据各自独立、互不影响；不支持时会在账号页提示。每个账号可以重命名、写备注（只存在本机）或删除（会先确认）。",
            "滑动与输入" to "设置、进度、AI 设置和日志页都可以正常上下滑动；数字类设置（等待时间、请求并发数、每批题数）不用拖动：点「−」「+」逐步调整，也可以直接输入数字或点常用值，离开输入框或点完成即保存。",
        ),
        "课程页操作" to listOf(
            "开始与停止" to "在网页里打开课程章节后，本软件自动确认并立即开始（「设置 › 运行 › 自动确认」，默认开启；关闭后会先弹出确认）；作业和考试页面同样自动开始答题。想停止时，点工具栏的主页或刷新，运行中会先确认再停止当前任务。",
            "切换账号" to "点工具栏左侧的账号名切换。其他账号的网页继续在后面运行；有账号在等待确认时，工具栏下方会提示。",
            "视频倍速" to "「设置 › 运行」可选「不调整」或「指定倍速」。指定倍速可输入任意数字，按 0.5 四舍五入（如 2.3 → 2.5x、0.74 → 0.5x、7.8 → 8.0x），最小 0.5x，本软件不限上限；网页播放器（Android System WebView）最高只支持 16x，超过时按 16x 播放并写进日志。要求观看时长的任务点默认按原速播放。",
            "等待时间" to "每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。点「−」「+」每次调 0.5 秒，也可以直接输入（按 0.5 秒取整，超过 10 按 10）或点「不等待 / 1 / 2 / 3 / 5 秒」。",
            "倍速快捷入口" to "课程页工具栏的「倍速」按钮（显示当前倍速）可以直接改视频倍速，和「设置 › 运行 › 视频倍速」是同一个设置。",
            "什么时候生效" to "课程设置改完自动保存，下次打开课程页面时生效，正在播放的视频不受影响。",
        ),
        "AI 答题" to listOf(
            "答题方式" to "作业、考试和章节测验的题目由本软件发送到 DeepSeek API 作答，默认自动确认开始，章节测验和全部作答的作业自动提交（「AI 设置 › 任务点与提交」可关闭作业自动提交）。答案逐题自查，不合格的题再问一次，仍不合格就跳过并写进日志，留给用户处理。",
            "API Key" to "API Key 至少 12 个英文字符，只保存在本机的加密存储里，不会显示在界面或日志中。",
            "费用" to "调用 DeepSeek API 的费用由用户的 DeepSeek 账户承担。",
            "请求并发数与每批题数" to "请求并发数默认 10，遇到限流会自动改为逐个重试；每批题数默认 5，题目长或带图片时可以调小。范围 1–50，用「−」「+」或直接输入，改完自动保存，从下一次答题开始生效。",
            "提交前复核" to "开启「AI 设置 › 任务点与提交 › 提交前复核」后，自动提交前会列出本软件填写的答案：点「确认提交」才提交，点「暂不提交」就留给用户自己处理（即使开启了自动确认，这个复核也会显示）。",
        ),
        "DeepSeek 网页版（实验）" to listOf(
            "是什么" to "「AI 设置 › 答题方式」可以选「API（默认）」或「网页版（实验）」。选网页版后，本软件在单独的页面里打开 DeepSeek 网页（chat.deepseek.com），用户登录一次即可；登录状态只保存在本机，和学习通的网页完全分开。登录后请在页面里随便发一句话开一个对话，之后章节测验和作业的文字题会发到这个对话里，回答取回后同样先自查再填写。默认关闭。",
            "哪些题用网页版" to "只发纯文字题。带图片或公式的题、考试（始终）、讨论回帖和其他页面都使用 API。每批题最多等 90 秒，同一时间只开一个对话。",
            "出错时" to "没登录、超时、页面变化或回答无法读懂时，这一批和后面的题改用 API 作答（需要在 AI 设置里保存了 API Key，否则跳过并写进日志），顶部会出现提示，可以一键「切回 API」。超时或页面变化时网页版会暂停（避免重复提问），在 DeepSeek 页面或 AI 设置里点「重新载入」后恢复。本软件不会自动反复重试。",
            "登录与退出" to "建议用手机号验证码或密码登录。DeepSeek 页面右下可以「重新登录」或「退出登录」（会先确认）；退出登录会清除本机保存的 DeepSeek 登录状态并切回 API。恢复出厂设置同样会清除。",
            "风险" to "DeepSeek 网页属于第三方服务，由用户自行登录和使用，相关风险由用户自行承担；DeepSeek 改版后可能失效，也可能遇到验证码或风控。",
        ),
        "后台运行与记录" to listOf(
            "后台保活" to "「设置 › 运行 › 后台保活」默认开启：有账号运行时显示常驻通知「uXueScript 正在后台运行」，并保持 CPU 和网页运行，切到后台或锁屏也继续；全部运行结束 15 秒后自动关闭。第一次运行时会请求通知权限和忽略电池优化，部分手机还需在系统设置里允许自启动 / 后台运行。",
            "进度" to "「进度」页显示每个账号的课程、章节完成数、页签、任务点、作业已答题数、当前视频的播放位置（含约几分钟看完）和上次运行的小结。",
            "今日学习" to "「进度」页顶部的「今日学习」显示当前账号今天的学习时长（运行中的时间）、完成章节和自动答题数，以及正在学习或上次停在哪里。只按本软件自己记录的数字计算，每天零点清零，只存在本机。",
            "学习总览" to "「设置 › 运行 › 学习总览（实验）」默认关闭。打开后「进度」页多一张卡片，轻点进入后分课程、作业、考试列出未完成的项目。只在用户点「刷新」时，用一个单独的隐藏网页（当前账号的登录状态）读取一次列表，不碰正在运行的课程网页；不读姓名、学号和手机号，数据只存在本机。学习通改版或登录过期时可能读不到，读取会产生几次额外的网页请求。",
            "运行小结" to "每次运行结束（完成或停止 15 秒后）会在日志和「进度」页记一行小结：用时、完成章节、自动答题数，以及因出错或超时自动跳过的次数。",
            "日志" to "「日志」页显示运行日志，可以按全部、网页、保活、应用、警告与错误筛选，复制或分享给用户自己排查问题，清空前会先确认。往上滑动时停止自动跟随最新，滑回底部后继续跟随。写入日志前会隐藏手机号、证件号和学号等数字。",
            "保活心跳" to "有账号运行时每 10 秒在「日志 › 保活」记一行心跳（前台 / 后台、各账号状态），可以用来检查后台有没有被系统暂停。",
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
        "1.0 Alpha 5" to "修复课程刷新与重定向时脚本重复启动：同一文档只注入一次、课程脚本单实例运行、重复确认合并到同一提示，自动确认不再反复刷新，关闭时不再反复弹窗；同步待批阅判定，覆盖「等待/待教师/老师批阅、批改、评阅」与「批阅中/批改中/评阅中」，排除已批阅与批阅完成状态；修正章节测验、作业、考试答题提前显示填写完成的问题，多页与重试流程结束后统一回报最终进度",
        "1.0 Alpha 4" to "脚本链路对齐 iOS 1.7.2：更新手动作答、题目填写和讨论脚本，章节刷新、重定向、返回后都会重新执行注入，切页丢弃旧页面的求解结果，填写进度与手动作答状态回报到原生面板；任务点提交后明确显示「待批阅」时视为已处理并继续下一个任务点，没有提示时保持原等待逻辑。新增 AI 进行中面板：章节测验、作业、考试、讨论、手动作答和 DeepSeek 网页版都会显示识别、思考、生成、填写、校验阶段，当前题数、批次、已填与跳过数量、耗时和实时思考流；设置 › 运行新增「自动答题过程显示」「自动答题思考过程」「详细思考流」。重做界面：去掉半透明叠加和穿透，课程页顶栏重新分组，底栏、顶栏与卡片改为不透明，原生页面切换不再透出课程网页；页面切换改为不透明淡入，底栏选中胶囊改为实色；页面背景光晕改为静态",
        "1.0 Alpha 3" to "原生界面加入真实模糊与更接近 iOS 的动效：页面和设置子页切换时从模糊中清晰进入，页面标题由模糊渐变为清晰，弹窗弹入带模糊过渡；底栏改用自绘图标，选中胶囊在 Tab 之间滑动，图标加入弹性、轻微旋转和按压回弹；设置入口徽章弹入",
        "1.0 Alpha 2" to "修复原生页面背景透明、课程网页和工具栏从底下透出来的问题；页面背景改为不透明底色，卡片和底栏更清晰，界面不再和网页叠在一起",
        "1.0 Alpha" to "重做界面：新的配色、柔和背景光晕、圆角半透明卡片和悬浮胶囊底栏；底栏图标选中更有弹性，页面切换加入缩放与上浮，设置子页左右滑动，弹窗、标题和列表过渡更柔和；设置 › 关于的作者改为 wenrouyaya；版本名改为英文 Alpha",
        "1.0 阿尔法测试版" to "新增界面动效：底栏选中图标轻弹、底栏页面切换淡入上移、设置子页左右滑入返回、弹窗与确认卡弹入淡出、页面标题首次淡入上移；动效只作用于原生界面，课程网页本身不做动画，系统关闭动画时直接显示最终状态",
        "1.0 (5)" to "同步上游 v2.6.1：修复子框架相对导航导致考试入口跳错域名、不同分区题号重复、课程列表元数据；新增其他任务点题目作答（实验）、识别本页题目并作答；「提交前复核」改名「是否询问我提交」并默认开启；新增考试自动交卷（默认关）、检测到题目先提示（默认开）",
        "1.0 (4)" to "修复设置、进度、日志等页面无法滑动；等待时间、并发数、每批题数改为 −/+ 与直接输入；新增 DeepSeek 网页版（实验，出错改用 API）、今日学习、学习总览（实验）、账号备注、作业已答题数、运行小结、保活心跳、提交前复核答案列表、课程页倍速快捷入口；恢复出厂设置确认两次；设置文件损坏时不再覆盖",
        "1.0 (3)" to "倍速可自由输入，按 0.5 四舍五入，不再限制 2 倍",
        "1.0 (2)" to "自动确认不读秒、作业自动提交默认开启；后台保活（常驻通知）",
        "1.0 (1)" to "Android 首版",
    )
}

/** 设置 › 关于 › 功能介绍 (1.0 阿尔法测试版, iOS 关于 uXueScript › 功能介绍 without the iOS-only items). */
object Features {
    val entries: List<Pair<String, String>> = listOf(
        "网页学习与多账号" to "「课程」页就是学习通网页，最多 10 个账号，各自的网页数据独立；运行中切换账号，其他账号继续在后面运行。",
        "AI 答题" to "作业、考试和章节测验交给 DeepSeek API 作答；也可以试用 DeepSeek 网页版（实验，只发文字题，出错改用 API）。",
        "答案自查与提交前询问" to "填写前逐题检查模型的答案，不合格的再问一次，仍不合格就留给用户；可在自动提交前先列出答案确认（章节测验不问），考试也可以单独设为自动交卷。",
        "讨论任务点自动回帖" to "可选：已有回复就复制最近一条，没有回复就请模型写一条简短回答；回过的话题不重复回。默认关闭。",
        "其他任务点与手动识别" to "可选（实验）：其他类型任务点里有题目也尝试作答；开启后课程页会多一个「识别本页题目并作答」按钮，只填写不直接提交，运行中不能用。",
        "进度与今日统计" to "「进度」页显示每个账号的课程、章节、任务点、视频进度和作业已答题数，还有今天的学习时长、完成章节和自动答题数。",
        "学习总览（实验）" to "集中查看未完成的课程、作业和考试，只在点「刷新」时读取。默认关闭。",
        "后台保活" to "运行时显示常驻通知，锁屏或切到后台也继续运行；全部结束 15 秒后自动关闭。",
        "本地答案缓存" to "通过自查的答案保存在本机，同样的题再次出现时直接使用。",
        "AI 思考过程" to "章节测验、作业、考试、讨论、手动作答和 DeepSeek 网页版运行时，屏幕底部显示原生「AI 进行中」面板：当前阶段、题号与总题数、批次进度、已填与跳过题数、耗时，以及模型流式返回的思考内容；每个账号独立显示，切页或切账号不会串到另一个页面。可在设置 › 运行关闭或调整详细程度。",
        "界面与动效" to "界面采用自定义配色、静态柔和背景、圆角不透明卡片和悬浮胶囊底栏；底栏使用自绘图标，选中胶囊在页面之间平滑滑动，图标带弹性、轻微旋转和按压回弹；课程页顶栏按账号、状态、倍速、识别与导航分组；原生页面切换只在完全不透明的容器内淡入，任何时刻都不会透出课程网页与底层内容。动效只加在原生界面上，课程网页本身不参与动画；系统关闭动画时直接显示最终状态。",
    )
}

@Composable
fun FeaturesBody() {
    Column(Modifier.padding(horizontal = 16.dp)) {
        for ((title, body) in Features.entries) {
            Text(title, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 14.dp))
            Text(body, style = MaterialTheme.typography.bodyMedium)
        }
    }
}
