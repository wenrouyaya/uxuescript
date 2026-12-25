import Foundation

/// 1.2 Beta (28): text of 设置 › 「使用说明」. The detail that used to fill the settings footers lives
/// here (each footer is now one or two short lines). Plain words, 「用户」 / 「本软件」, never 「你」.
/// Every statement matches the code of this build (defaults in Core/Config.swift, scripts in injected/).
struct GuideTopic: Equatable {
    let title: String
    let body: String
}

struct GuideSection: Equatable {
    let title: String
    let symbol: String
    let topics: [GuideTopic]
}

enum UsageGuide {
    static let intro = "按主题分成几组，点标题展开。设置项下面只留一两句提醒，完整说明都放在这里。"

    static let sections: [GuideSection] = [
        GuideSection(title: "开始使用", symbol: "play.circle", topics: [
            GuideTopic(title: "第一次打开",
                       body: "第一次打开（或者恢复出厂设置之后），要先看完免责声明，倒计时 3 秒结束才能点同意。之后每次启动要不要先见欢迎页，由「设置 › 欢迎区与外观」里的两个开关决定；进了欢迎页，点「进去看看」进入工作区。"),
            GuideTopic(title: "启动欢迎页与「欢迎回来」提示",
                       body: "「设置 › 欢迎区与外观」里，「进入应用时显示欢迎页」默认开启，关掉后启动直接进工作区；「显示「欢迎回来」提示」默认开启，关掉后进欢迎页时直接看到时钟和卡片，不再先播文字提示。可以只开欢迎页；欢迎页关掉时，提示开关会跟着关掉并变灰，不能单独开。这一行配的是日出/晨光剪影：圆形半太阳从圆头拱形地平线后弹起，五根圆头光芒从左到右错开舒展，停稳后收住，动画管线、帧率和开关跟其它设置图标一样。"),
            GuideTopic(title: "配置 AI",
                       body: "到「AI 设置」里选服务商和模型，填好 API Key，点「测试连接」确认能用。没配 AI 就不能自动答题。"),
            GuideTopic(title: "登录学习通",
                       body: "在「课程」页点「进入课程」，在网页里登录学习通账号。登录状态只留在这台设备上。"),
            GuideTopic(title: "多个账号",
                       body: "「设置 › 账号」里可以新建账号，最多 10 个，每个账号的网页数据各管各的，互不影响。左滑（或长按）账号能重命名、写备注或删除；备注会显示在欢迎页和课程封面上，删除前先确认。"),
            GuideTopic(title: "设置页的分组",
                       body: "「设置」首页只列几个分组：账号、运行、AI、动画、实时活动、欢迎区与外观、隐私与数据、关于，点一下进对应页面。每张卡片下面的说明默认收着，点「说明」再展开。设置换了位置，原来的选择和默认值都没有变。"),
            GuideTopic(title: "回到前台时显示欢迎",
                       body: "「设置 › 欢迎区与外观 › 回到前台时显示欢迎」管的是：本软件在后台待多久后，回来要重新显示「欢迎回来」页——不显示、立即、1 分钟、3 分钟、5 分钟或 10 分钟，默认 3 分钟（和以前一样）。有任务在跑时永远不会切去欢迎页，课程网页也不会因此刷新。如果「显示「欢迎回来」提示」已经关掉，回到欢迎页也不会再播那个提示。这一行的图标用了和 iOS「隐私与安全性」同款的长手指手掌轮廓（圆润掌根、右侧拇指、四指紧挨），点开这一行时整只手掌绕手腕左右各摇两下，两侧圆头弧线跟着摆向闪一下，最后回弹稳住；动画管线和帧率跟其它设置图标一致。"),
        ]),
        GuideSection(title: "课程页操作", symbol: "book.pages", topics: [
            GuideTopic(title: "课程封面",
                       body: "「课程」页先出封面：上次学到哪、今天的统计和快捷按钮都在这里。点「进入课程」回到网页，网页一直在后台照常加载。没有任务在跑时，再点一次底栏的「课程」就能回到封面（网页不会刷新）；运行中再点不会切。"),
            GuideTopic(title: "灵动底栏图标",
                       body: "「设置 › 欢迎区与外观 › 灵动底栏图标」默认开启：底栏还是系统原生的液态玻璃底栏（位置、大小、按住拖动选标签都和系统一样），只把图标换成本软件照着系统风格重画、能分部件活动的版本（设置是齿轮，AI 设置是魔法棒）。点一个标签（再点一次当前标签也算），它的图标会做一段约 1 秒的灵动动画，比如设置的 12 齿柔齿轮外圈顺时针转半圈、三辐内轮反向更快转一截、中心轴弹一下再回弹，AI 设置的魔法棒一挥、迸出星点，课程的书页合拢再弹开，最后回到原来的静止样子。再点一次「课程」回到封面的规则没变。系统开了「减弱动态效果」或关掉「全部动画」时图标不动；动画节奏跟着「舒缓动画节奏」和「动画速度」走。关掉后底栏图标恢复系统原生图标，和 1.2 (36) 完全一样。"),
            GuideTopic(title: "滑动收纳底栏",
                       body: "「设置 › 欢迎区与外观 › 滑动收纳底栏」默认开启：页面向下滚时底栏自动缩小，向上滚或轻点就恢复。这是系统原生底栏自己的行为，不习惯可以关掉。"),
            GuideTopic(title: "上滑课程网页时底栏自动收起",
                       body: "「设置 › 欢迎区与外观 › 上滑课程网页时底栏自动收起」默认开启，只管「课程」标签里的网页：上滑时优先用系统原生底栏的收纳行为，不加会抢点击的手势，也不监听网页滚动。系统对网页不生效就保持原样，不硬做；其他标签仍归「滑动收纳底栏」管。"),
            GuideTopic(title: "开始与停止",
                       body: "在网页里打开课程章节后，本软件会先弹确认，确认了才开始；作业和考试页面也各自有答题确认。想停的时候，点封面上的「刷新网页」或「学习通首页」，运行中会先问一遍再取消当前任务。"),
            GuideTopic(title: "视频倍速",
                       body: "可以选「不调整」、1.0×、1.5×、2.0×，左右拖滑块来选；「不调整」就按网页原来的速度。要求观看时长的任务点默认原速播放（见「任务点与提交」）。"),
            GuideTopic(title: "等待时间",
                       body: "每次填题、开始任务或发验证请求前会先等一会儿，范围 0–10 秒（0 就是不等待），默认 1 秒，实际会在范围上下浮动 25%。点「等待时间」展开滚轮，再点一次收起。"),
            GuideTopic(title: "自动静音",
                       body: "默认开启，课程视频静音播放；开了「后台保活（实验性）」后会改成 1% 音量。"),
            GuideTopic(title: "旧版主页与网页可滚动修复",
                       body: "「使用旧版主页」默认关闭，下次点主页或重启后生效。「网页可滚动修复」默认开启，专门救那些内容被裁掉、滑不动的课程网页；如果网页排版反而乱了，可以关掉，重启本软件后生效。"),
            GuideTopic(title: "什么时候生效",
                       body: "课程设置改完自动保存，下次打开课程页面时生效，正在播的视频不受影响。"),
            GuideTopic(title: "停止或刷新之后的封面",
                       body: "运行中点「刷新网页」「学习通首页」或工具栏的主页、刷新、前进、后退停下任务后，课程封面会马上恢复平常的样子；任务意外中断时，封面最多提示 3 秒就恢复，不会一直停在已取消或已中断。"),
        ] + FeatureCatalog.guideTopics(.course)),
        GuideSection(title: "任务点与提交", symbol: "checklist", topics: [
            GuideTopic(title: "共同说明",
                       body: "这一组一共八个开关，都在「设置 › AI」页，改完下次打开课程或作业页面时生效。「是否询问我提交」「检测到题目先提示」默认开启，其余六个默认关闭。章节测验填完后总会自动提交（和原项目一样），作业默认只暂存；考试默认答完先问「是否提交？」，打开「考试自动交卷」后答完直接交。每个新加的提示都有原生弹入动画。"),
            GuideTopic(title: "讨论任务点自动回帖",
                       body: "开启后，碰到章节里的讨论任务点会自动回一条帖，规则见「讨论自动回帖规则」。关闭时讨论任务点直接跳过。"),
            GuideTopic(title: "观看时长任务保留倍速",
                       body: "有些视频任务点只要求「观看时长」，默认会给它们取消倍速、按原速放；开启后也按「视频倍速」来，标着「不可倍速」的任务点仍然原速。风险：如果平台按实际观看时间统计，倍速播放可能不算完成。"),
            GuideTopic(title: "作业全部作答后自动提交",
                       body: "作业页每道题都填好并暂存后，本软件会自动点提交；只要有一道题需要人工处理，就只暂存、不提交。风险：交上去后一般不能改，模型答案也可能有错。"),
            GuideTopic(title: "是否询问我提交",
                       body: "原名「提交前复核」，默认开启。作业这类非章节答题（含其他任务点里的题和「识别本页题目并作答」）在自动提交前，会先弹一页列出本软件填好的答案：选「是，提交」就由本软件提交；选「否，我自己提交」就停在页面，填好的答案留着、不会被覆盖，用户检查后自己交。关闭后答完直接自动提交。章节任务点里的测验不会问，照常自动提交。作业只有开了「作业全部作答后自动提交」才会自动交；考试由「考试自动交卷」单独管，这个开关不影响考试。运行中需要有人选，没人选择时会一直等待。"),
            GuideTopic(title: "考试自动交卷",
                       body: "默认关闭。关闭时，整卷预览和逐题模式填完后都会先弹「是否提交？」：选「是，提交」由本软件交卷；选「否，我自己提交」就停在页面，答案保留，用户核对后自己交。开启后答完直接交，不再问；如果还有题需要人工处理，就不自动交，只提示用户自己处理。风险：考试交卷后一般不能改，模型答案可能有错。"),
            GuideTopic(title: "检测到题目先提示",
                       body: "默认开启。其他类型的任务点里认出题目时，先弹「检测到题目，是否开始作答？」：选「开始作答」继续；选「跳过」就留着这个任务点不动。关闭后认出题目就直接开始作答。"),
            GuideTopic(title: "答案自查",
                       body: "填写前逐题检查模型的答案：有没有作答、选项是不是这道题的、单选和判断是不是只选了一个、多选有没有重复、填空数量对不对。不合格的题会再问一次，还不合格就跳过并写进日志，留给用户处理。"),
            GuideTopic(title: "无任务点标记的测验也作答",
                       body: "有的章节里有多份测验，默认只处理带任务点标记的那份（和原项目一样）。开启后，处理完本页任务点，再把没带任务点标记的测验各作答并提交一次：交过的跳过，有题没作答就不交，不做未及格重试；「提交前复核」照常生效。风险：这些测验可能是选做的，交上去后一般不能改。"),
            GuideTopic(title: "其他任务点里的题也作答（实验）",
                       body: "默认关闭。有的任务点不是测验类型，但里面也有题，原先会被跳过。开启后，碰到这类任务点只读网页内容、不截图；先看里面有没有认得出的题，认得出就按「检测到题目先提示」问一下，再按章节测验的流程作答，并由「是否询问我提交」决定交卷前要不要复核，认不出就照旧跳过并写日志。能拿到图片地址的图片题会把地址交给 AI；题是图片或画在画布上、读不出内容时，需要用户手动作答。开启后课程页工具栏还会出现「识别本页题目并作答」按钮（放大镜方框图标），点一下识别并填写当前页的题；填完同样接上「是否询问我提交」，选是提交、选否留答案，运行中不能用。风险：交上去后一般不能改，识别也可能有遗漏。"),
            GuideTopic(title: "有题没作答时",
                       body: "题型不支持、答案没过自查或者题目图片读不出来，这道题就会跳过并写进日志；章节测验因此不会自动提交，作业只暂存。"),
        ]),
        GuideSection(title: "AI 设置与答题方式", symbol: "sparkles", topics: [
            GuideTopic(title: "服务商与模型",
                       body: "选 AI 答题用的服务商和模型；带图片的题得用支持识图的模型。也可以新建自定义服务商（填协议、接口地址和模型）。内置服务商的模型列表跟着本软件更新；自定义服务商的模型左滑（或长按）能重命名或删除。"),
            GuideTopic(title: "API Key",
                       body: "API Key 至少要 12 个英文字符。点「测试连接」、离开输入框或切换服务商时会自动保存，放在 iOS 钥匙串里；自签安装不支持钥匙串时，改存在本软件内受保护的文件里。想删掉：清空输入框后点「保存 API Key」，确认后删除。"),
            GuideTopic(title: "请求并发数与每批题数",
                       body: "请求并发数是同时发出的答题请求上限，默认 10，遇到限流会自动改成逐个重试。每批题数默认 5，题目长或带图片时可以调小。改完点「保存」或离开输入框就保存，从下一次答题开始生效。"),
            GuideTopic(title: "带图片的题",
                       body: "题目图片按文件内容辨格式（PNG、JPEG、GIF、WebP），不只看服务器标的类型，公式图片也能正常读。某张图读不出来时，只跳过它所在的那道题，同批其它题照常作答。"),
            GuideTopic(title: "答题方式：API（默认）",
                       body: "默认走「AI 设置」里配好的服务商接口答题。AI 回答只供参考，相关风险和费用由用户自行承担。"),
            GuideTopic(title: "答题方式：DeepSeek 网页版（实验）",
                       body: "实验性功能，默认关闭。选了以后，本软件在单独页面打开 DeepSeek 网页（chat.deepseek.com），用户登录一次就行，登录状态只保存在本机，和学习通网页完全分开。登录后在页面里随便发一句话开个对话，之后章节测验和作业的文字题都会发到这个对话里，回答取回后照样先自查再填写。DeepSeek 网页是第三方服务，由用户自行登录和使用，相关风险由用户自行承担。"),
            GuideTopic(title: "网页版的限制",
                       body: "只发纯文字题，带图片或公式图片的题改用 API（已经配好服务商和 API Key 时），否则跳过并写日志；比 API 慢，每批题最多等 90 秒；同一时间只开一个对话；DeepSeek 改版后可能失效，也可能碰上验证码或风控。考试始终使用 API，不走网页版。"),
            GuideTopic(title: "网页版出错时",
                       body: "没登录、超时或页面变了，这批题会跳过并提示，可以一键切回 API；本软件不会自动反复重试。超时等情况会暂停网页版，到「AI 设置」点「重新载入 DeepSeek 页面（解除暂停）」就能恢复。"),
            GuideTopic(title: FeatureCatalog.entry(\.answerCache)!.title, body: FeatureCatalog.entry(\.answerCache)!.guideBody),
            GuideTopic(title: "网页版登录",
                       body: "建议用手机号验证码或密码登录（微信扫码需要另一台设备）。对话太长时，可以在页面里新开一个对话，再发一句话。「退出登录」会清掉本机保存的 DeepSeek 登录状态，并切回 API。"),
        ]),
        GuideSection(title: "答题过程显示", symbol: "text.bubble.fill", topics: FeatureCatalog.guideTopics(.answerFlow)),
        GuideSection(title: "讨论自动回帖规则", symbol: "bubble.left.and.bubble.right", topics: [
            GuideTopic(title: "什么时候回帖",
                       body: "只在开了「讨论任务点自动回帖」时生效。本软件会打开讨论任务点对应的话题页，回完帖自动回章节继续；回去后不会再打开同一个话题。"),
            GuideTopic(title: "回什么",
                       body: "话题下已经有别人的回复时，原样复制最新的一条；还没有回复时，让「AI 设置」里配好的 API 模型按话题写一条简短回答（不超过 120 字）。讨论回帖不走 DeepSeek 网页版。"),
            GuideTopic(title: "不会重复回帖",
                       body: "页面上已经有本账号的回复，或者本机记过已经回过了，就不再回。"),
            GuideTopic(title: "风险",
                       body: "回帖会用用户的账号公开显示；复制的内容可能和别人撞车，AI 写的内容也可能不准确，是否合适请用户自己判断。"),
        ]),
        GuideSection(title: "动画与触感", symbol: "sparkles.rectangle.stack", topics: [
            GuideTopic(title: "共同说明",
                       body: "这些开关都在「设置 › 动画」页，每项各管各的，除了「封面视差」都默认开启。所有效果只作用在本软件自己的页面，课程网页永远不加动画或模糊；系统开了「减弱动态效果」时，这些动画会自动关掉（触感反馈除外）。触感按控件和场景分级：底部标签、分段菜单和选择器最轻，普通行和展开分组是轻触，收起和取消更软，设置开关打开略实、关闭更轻，保存、刷新、测试连接这类主操作中等，删除、清空、停止运行、提交这类重要操作更重，连接测试和保存等结果分成功 / 失败 / 警告；一次操作只触发一次，不出声、不发通知，也继续受「触感反馈」总开关控制。"),
            GuideTopic(title: FeatureCatalog.entry(\.allMotion)!.title, body: FeatureCatalog.entry(\.allMotion)!.guideBody),
            GuideTopic(title: "页面入场动画、动画速度与背景流动",
                       body: "「页面入场动画」让卡片和文字挨个浮出来，「动画速度」管它快慢，「背景流动」让背景的彩色渐变慢慢流；三项默认开启（动画速度默认「标准」），都受「全部动画」管。觉得晃眼或者耗电，可以关掉。"),
        ] + FeatureCatalog.motionSubEntries.map { GuideTopic(title: $0.title, body: $0.guideBody) }),
        GuideSection(title: "实时活动", symbol: "iphone.gen3", topics: [
            GuideTopic(title: "共同说明",
                       body: "运行中，灵动岛和锁屏会显示实时进度：课程名、账号、第几章、任务点、视频进度、课程进度和今日统计（只显示本软件实际记到的数字）。可以在系统「设置 › uXueScript › 实时活动」里整体关掉。"),
            GuideTopic(title: "任务结束后",
                       body: "实时活动跟着任务的真实状态走：任务完成、用户在课程页点主页 / 刷新 / 后退 / 前进停下、出错，或者所有账号都不再运行，几秒内就会变成「已完成」「已停止」或「已中断」并自动收起，不会一直挂着「执行中」。本软件切到后台时会马上核对一次，回到前台或重新打开时会清掉不属于任何任务的旧实时活动。全程静默，不发通知、不响铃。"),
        ] + FeatureCatalog.guideTopics(.liveActivity)),
        GuideSection(title: "运行与日志", symbol: "waveform.path.ecg", topics: [
            GuideTopic(title: "保持屏幕常亮",
                       body: "「运行时保持屏幕常亮」默认开启，运行期间屏幕不会自己锁上。建议运行时让本软件留在前台。"),
            GuideTopic(title: "后台保活",
                       body: "iOS 会暂停后台应用里的网页。「后台保活（静音音频 · 实验性）」只让本软件本身留在后台；「后台保活（实验性）」会在课程网页里放听不见的声音，并让课程视频以 1% 音量播放，尽量让网页在后台和锁屏时继续跑，但不保证有效。两项默认开启；如果听到了课程声音，就关掉后一项。"),
            GuideTopic(title: "保活心跳",
                       body: "运行时每 10 秒在「日志 › 保活」写一次心跳，可以用来看后台有没有被暂停。"),
            GuideTopic(title: "灵动岛与锁屏",
                       body: "运行中灵动岛和锁屏会显示实时进度，详见「实时活动」一组。"),
            GuideTopic(title: "不发任何通知",
                       body: "本软件不发送任何通知，也不会申请通知权限。运行结束的小结放在课程封面和日志里；任务完成时灵动岛和锁屏只是静默变成「已完成」，不弹出、不响铃。"),
            GuideTopic(title: "日志",
                       body: "「日志」页能按全部、网页、保活筛选，右上角可以分享导出或清空（清空前会确认）。「设置 › 隐私与数据 › 日志级别」决定记多细（INFO / DEBUG / ERROR）。日志文件也放在「文件」App 的本软件目录 logs 文件夹里。"),
               ] + FeatureCatalog.guideTopics(.run)),
        GuideSection(title: "常见问题与恢复出厂", symbol: "questionmark.circle", topics: [
            GuideTopic(title: "视频停在最后一秒",
                       body: "视频播到最后不到 1 秒停住、10 秒内没有任何进展时，本软件会把它跳到结尾一次，让网页按正常流程结束；只试一次，离结尾超过 1 秒的视频不会被跳过。互动题或批注出现时不动。"),
            GuideTopic(title: "视频倍速被改回",
                       body: "设了视频倍速后，网页播放器重新加载视频或者自己改了速度，本软件会改回用户设的倍速；10 秒内被改回超过 20 次就停止纠正，并写进日志。"),
            GuideTopic(title: "日志里看不到答案",
                       body: "视频互动题的日志和失败提示只写题数、题目 id 和原因，不再写出答案或整份题目数据。"),
            GuideTopic(title: "确认弹窗为什么要等几秒",
                       body: "课程、作业和考试的确认弹窗默认有几秒读秒。「设置 › 运行 › 跳过读秒」（默认关闭）打开后可以马上点，但仍要用户自己选，也不影响考试平台自己的计时。"),
            GuideTopic(title: "网页显示不全或无法滑动",
                       body: "先确认「网页可滚动修复」开着；如果反而排版乱，关掉它并重启本软件。"),
            GuideTopic(title: "测试连接失败",
                       body: "先核对服务商、模型和接口地址，确认 API Key 已经保存（状态显示「已配置」）。失败提示会写原因，也能到「日志」里看。"),
            GuideTopic(title: "清除网页数据",
                       body: "所有账号都会退出登录、网页数据被删掉，只留一个新账号；其他设置不变。每次都会先确认。"),
            GuideTopic(title: "恢复出厂设置",
                       body: "所有账号、网页数据和设置（含 API Key 和 DeepSeek 网页版登录）都会删掉并恢复默认，答题方式回到 API，免责声明也要重新看并同意。要确认两次，撤不回。"),
        ]),
    ]

    /// Every word of the guide (tests).
    static var allText: String {
        ([intro] + sections.flatMap { [$0.title] + $0.topics.flatMap { [$0.title, $0.body] } }).joined(separator: "\\n")
    }
}

/// 1.2 Beta (28): the short footers of 设置 / AI 设置 / 进度 (one or two lines each: what it does and
/// the key default or risk). The long explanations moved to `UsageGuide`.
enum SettingsFooters {
    static let course = "改完自动保存，下次打开课程页面时生效；「网页可滚动修复」重启后生效。"
    static let automation = "八项开关，多数默认关闭，只开询问提交和检测提示。自动提交后通常不能修改。"
    static func accounts(limit: Int) -> String { "各账号网页数据独立，最多 \(limit) 个；左滑或长按可重命名、备注或删除。" }
    static let welcome = "称呼只存在本机；底栏图标、收纳和挥手动画都能关；动画开关在「设置 › 动画」里。"
    static let device = "后台保活为实验性功能，不保证有效；听到课程声音时请关闭。"
    static let general = "「跳过读秒」默认关闭；恢复出厂设置要确认两次，无法撤销。"
    static let guideRow = "各项功能的详细说明见「使用说明」。"
    /// 1.2 Beta (30).
    static let motion = "只用于本软件自己的页面，课程网页不加动画；减弱动态效果时自动关闭。"
    static let liveActivity = "完成时静默收起、不响铃；后台被暂停时提示回到前台，不发通知。"
    static let answerCache = "只存通过自查的答案，日志不记答案；清空前会先确认。"
    static let answerFlow = "自动提示、思考、批次答案、填写进度和详细思考流；默认全开，关闭后退回旧表现。"

    static let provider = "带图片的题需要模型支持识图；章节测验填完会自动提交。"
    static let customModels = "左滑（或长按）模型可以重命名或删除。"
    static let builtinModels = "内置服务商的模型列表随本软件更新。"
    static let connection = "API Key 会自动保存；清空后点「保存 API Key」即可删除。"
    static let global = "并发默认 10，遇到限流自动逐个重试；每批题数默认 5。"
    static let solverMode = "网页版是实验性功能，默认关闭，风险由用户自行承担；考试始终使用 API。"
    static let deepseekLogin = "建议用手机号验证码或密码登录；「退出登录」会清除登录状态并切回 API。"
    static let progressHint = "在「课程」页进入课程章节，确认后开始；运行时尽量让本软件留在前台。"
    static let speedSheet = "「不调整」按网页原速；下次打开课程页面时生效。"

    /// Every footer (tests), with the account limit filled in.
    static var all: [String] {
        [course, automation, accounts(limit: 10), welcome, device, general, guideRow, provider, customModels,
         builtinModels, connection, global, solverMode, deepseekLogin, progressHint, speedSheet,
         motion, liveActivity, answerCache, answerFlow, StudyOverviewText.footer]
    }
}
