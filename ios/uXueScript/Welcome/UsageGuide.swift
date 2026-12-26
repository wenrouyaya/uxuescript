import Foundation

/// 1.6 (68): 应用内「使用说明」统一为发布宣传语风格：短句、名词化、能力导向，事实与默认值保持准确。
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
    static let intro = "八大主题 · 一触直达。说明即收即展，完整解读清晰落位。"

    static let sections: [GuideSection] = [
        GuideSection(title: "开始使用", symbol: "play.circle", topics: [
            GuideTopic(title: "第一次打开",
                       body: "先读后行 · 边界清晰。首次启动需阅读免责声明，倒计时 3 秒结束后方可同意。之后是否先见欢迎页，由「设置 › 欢迎区与外观」控制；进入欢迎页后点「进去看看」进入工作区。"),
            GuideTopic(title: "启动欢迎页与「欢迎回来」提示",
                       body: "「进入应用时显示欢迎页」与「显示「欢迎回来」提示」默认开启。欢迎页可单独开启；欢迎页关闭时，提示开关同步关闭并置灰。提示入口采用日出晨光剪影，圆头半太阳自地平线后弹起，五根光芒错峰舒展后收束，动画管线、帧率与其他设置图标一致。"),
            GuideTopic(title: "配置 AI",
                       body: "进入「AI 设置」，选择服务商与模型，填入 API Key 并点「测试连接」。未配置 AI 时，自动答题不可用。"),
            GuideTopic(title: "登录学习通",
                       body: "在「课程」页点「进入课程」，于网页内登录学习通账号。登录状态仅保留在本机。"),
            GuideTopic(title: "多个账号",
                       body: "「设置 › 账号」支持新建账号，最多 10 个，各账号网页数据独立隔离。左滑（或长按）可重命名、写备注或删除；备注同步显示在欢迎页与课程封面，删除前需确认。"),
            GuideTopic(title: "设置页的分组",
                       body: "八大分区 · 一触直达。「设置」首页按账号、运行、AI、动画、实时活动、欢迎区与外观、隐私与数据、关于分组，点按进入对应页面。卡片说明默认收起，点「说明」展开；原有选择与默认值保持不变。"),
            GuideTopic(title: "回到前台时显示欢迎",
                       body: "控制后台停留多久后回到前台重新显示「欢迎回来」：不显示、立即、1 分钟、3 分钟、5 分钟或 10 分钟，默认 3 分钟。任务运行中不会切至欢迎页，课程网页也不会刷新。入口图标采用长手指手掌轮廓，点开时手掌绕手腕左右各摇两下，弧线随动闪显后回弹稳住，动画管线与其他图标一致。"),
        ]),
        GuideSection(title: "课程页操作", symbol: "book.pages", topics: [
            GuideTopic(title: "课程封面",
                       body: "「课程」页优先呈现封面：上次进度、今日统计与快捷按钮集中落位。点「进入课程」回到网页，网页持续在后台加载。无任务运行时，再次点底栏「课程」即可回到封面且不刷新；运行中不切换。"),
            GuideTopic(title: "灵动底栏图标",
                       body: "一触灵动 · 分层落位。默认开启。底栏保持系统原生液态玻璃形态，位置、尺寸与拖动选标签均不改变，仅替换为可按部件运动的自绘图标。点按标签时，图标完成约 1 秒灵动动画：设置齿轮外圈顺时针半转、三辐内轮反向加速、中心轴回弹；AI 魔法棒挥动并迸出星点；课程书页合拢再弹开。再点一次「课程」回到封面的规则不变。系统开启「减弱动态效果」或关闭「全部动画」时图标保持静止；节奏跟随「舒缓动画节奏」与「动画速度」。关闭后恢复系统原生图标。"),
            GuideTopic(title: "滑动收纳底栏",
                       body: "默认开启。页面向下滚动时底栏自动缩小，向上滚动或轻点即恢复；行为由系统原生底栏提供，可按需关闭。"),
            GuideTopic(title: "上滑课程网页时底栏自动收起",
                       body: "默认开启，仅作用于「课程」标签内网页。上滑时沿用系统原生底栏收纳行为，不添加抢点击手势，也不监听网页滚动；系统不生效时保持原样，其他标签仍由「滑动收纳底栏」控制。"),
            GuideTopic(title: "开始与停止",
                       body: "打开课程章节后先弹确认，确认后开始；作业与考试页面各自保留答题确认。需要停止时，点封面「刷新网页」或「学习通首页」，运行中会再次确认后取消当前任务。"),
            GuideTopic(title: "视频倍速",
                       body: "支持「不调整」、1.0×、1.5×、2.0×，拖动滑块选择；「不调整」沿用网页原速。要求观看时长的任务点默认原速播放。"),
            GuideTopic(title: "等待时间",
                       body: "填题、开始任务或发送验证请求前预留等待：范围 0–10 秒，默认 1 秒，实际在范围上下浮动 25%。点「等待时间」展开滚轮，再点收起。"),
            GuideTopic(title: "自动静音",
                       body: "默认开启，课程视频静音播放；开启「后台保活（实验性）」后调整为 1% 音量。"),
            GuideTopic(title: "旧版主页与网页可滚动修复",
                       body: "「使用旧版主页」默认关闭，下次点主页或重启后生效。「网页可滚动修复」默认开启，用于恢复被裁切、无法滚动的课程网页；若排版异常可关闭，重启本软件后生效。"),
            GuideTopic(title: "什么时候生效",
                       body: "课程设置即时保存，下次打开课程页面时生效，正在播放的视频不受影响。"),
            GuideTopic(title: "停止或刷新之后的封面",
                       body: "运行中点「刷新网页」「学习通首页」或工具栏主页、刷新、前进、后退停止任务后，封面立即恢复常态；任务意外中断时，封面最多提示 3 秒即恢复，不会长期停在已取消或已中断。"),
        ] + FeatureCatalog.guideTopics(.course)),
        GuideSection(title: "任务点与提交", symbol: "checklist", topics: [
            GuideTopic(title: "共同说明",
                       body: "交卷有序 · 提示有度。本组共八个开关，位于「设置 › AI」，下次打开课程或作业页面时生效。「是否询问我提交」「检测到题目先提示」默认开启，其余六项默认关闭。章节测验填完自动提交；作业默认仅暂存；考试默认答完询问「是否提交？」，开启「考试自动交卷」后直接交卷。新提示统一采用原生弹入动画。"),
            GuideTopic(title: "讨论任务点自动回帖",
                       body: "开启后，遇到章节讨论任务点自动回帖，规则见「讨论自动回帖规则」；关闭则直接跳过。"),
            GuideTopic(title: "观看时长任务保留倍速",
                       body: "仅要求「观看时长」的视频任务点默认取消倍速、按原速播放；开启后沿用「视频倍速」，标记「不可倍速」的任务点仍保持原速。风险：平台按实际观看时间统计时，倍速播放可能不计入完成。"),
            GuideTopic(title: "作业全部作答后自动提交",
                       body: "作业页全部题目填好并暂存后自动提交；存在需人工处理的题时仅暂存、不提交。风险：提交后通常不可修改，模型答案也可能有误。"),
            GuideTopic(title: "是否询问我提交",
                       body: "原「提交前复核」，默认开启。作业等非章节答题（含其他任务点题目与「识别本页题目并作答」）自动提交前先展示已填答案：选「是，提交」由本软件提交；选「否，我自己提交」保留答案停在页面，由用户核对后提交。关闭后答完直接提交。章节测验不询问；作业仅在开启自动提交时生效；考试由「考试自动交卷」独立控制。运行中无人选择时会持续等待。"),
            GuideTopic(title: "考试自动交卷",
                       body: "默认关闭。关闭时，整卷预览与逐题模式填完后弹「是否提交？」：选「是，提交」交卷；选「否，我自己提交」保留答案停在页面。开启后答完直接交卷；仍有待人工处理题目时不自动提交并提示。风险：交卷后通常不可修改，模型答案可能有误。"),
            GuideTopic(title: "检测到题目先提示",
                       body: "默认开启。其他任务点识别出题目时提示「检测到题目，是否开始作答？」：选「开始作答」继续；选「跳过」保持任务点不动。关闭后识别即开始。"),
            GuideTopic(title: "答案自查",
                       body: "填写前逐题校验：是否作答、选项是否匹配、单选与判断是否唯一、多选是否重复、填空数量是否一致。不合格题重问一次，仍不合格则跳过并写入日志，留给用户处理。"),
            GuideTopic(title: "无任务点标记的测验也作答",
                       body: "默认仅处理带任务点标记的测验。开启后，处理完本页任务点，再逐份作答并提交未标记测验：已交跳过，存在未作答题不提交，不做未及格重试；「提交前复核」照常生效。风险：此类测验可能为选做，提交后通常不可修改。"),
            GuideTopic(title: "其他任务点里的题也作答（实验）",
                       body: "默认关闭。开启后，非测验任务点内识别到题目也可作答：仅读取网页内容、不截图，按「检测到题目先提示」确认，再走章节测验流程，并由「是否询问我提交」控制交卷前复核；无法识别则跳过并记日志。可获取图片地址的图片题交给 AI；图片或画布题需用户手动作答。课程页工具栏同步出现「识别本页题目并作答」按钮，点按识别并填写当前页题目，完成后接入「是否询问我提交」；运行中不可用。风险：提交后通常不可修改，识别可能存在遗漏。"),
            GuideTopic(title: "有题没作答时",
                       body: "题型不支持、答案未通过自查或图片无法读取时，该题跳过并记入日志；章节测验不自动提交，作业仅暂存。"),
        ]),
        GuideSection(title: "AI 设置与答题方式", symbol: "sparkles", topics: [
            GuideTopic(title: "服务商与模型",
                       body: "选择答题服务商与模型；含图片题目需使用支持识图的模型。支持自定义服务商（协议、接口地址与模型）。内置模型列表随版本更新；自定义模型左滑（或长按）可重命名或删除。"),
            GuideTopic(title: "API Key",
                       body: "API Key 至少 12 个英文字符。测试连接、离开输入框或切换服务商时自动保存，存放于 iOS 钥匙串；自签环境不支持钥匙串时，改存本机受保护文件。清空输入框后点「保存 API Key」，确认即删除。"),
            GuideTopic(title: "请求并发数与每批题数",
                       body: "请求并发数为同时发出的答题请求上限，默认 10，遇限流自动改为逐个重试。每批题数默认 5，题目较长或含图片时可调小。保存后从下一次答题生效。"),
            GuideTopic(title: "带图片的题",
                       body: "图片按文件内容识别格式（PNG、JPEG、GIF、WebP），不依赖服务器标注类型，公式图片亦可读取。单张读取失败仅跳过对应题目，同批其余题目照常作答。"),
            GuideTopic(title: "答题方式：API（默认）",
                       body: "默认使用「AI 设置」中的服务商接口答题。AI 回答仅供参考，相关风险与费用由用户自行承担。"),
            GuideTopic(title: "答题方式：DeepSeek 网页版（实验）",
                       body: "实验性功能，默认关闭。启用后在独立页面打开 DeepSeek 网页，登录一次即可，状态仅存本机并与学习通网页隔离。发送一句话开启对话后，章节测验与作业文字题均发送至该对话，回答取回后照常自查再填写。第三方服务由用户自行登录使用并承担相关风险。"),
            GuideTopic(title: "网页版的限制",
                       body: "仅发送纯文字题；含图片或公式图片时改用已配置的 API，否则跳过并记日志。速度慢于 API，每批最多等待 90 秒；同时仅一个对话；DeepSeek 改版可能导致失效，亦可能触发验证码或风控。考试始终使用 API，不走网页版。"),
            GuideTopic(title: "网页版出错时",
                       body: "未登录、超时或页面变化时跳过当前批次并提示，可一键切回 API；不会自动反复重试。超时等情况会暂停网页版，进入「AI 设置」点「重新载入 DeepSeek 页面（解除暂停）」恢复。"),
            GuideTopic(title: FeatureCatalog.entry(\.answerCache)!.title, body: FeatureCatalog.entry(\.answerCache)!.guideBody),
            GuideTopic(title: "网页版登录",
                       body: "建议使用手机号验证码或密码登录。对话过长时可在页面内新建对话并发送一句话。「退出登录」清除本机 DeepSeek 登录状态并切回 API。"),
        ]),
        GuideSection(title: "答题过程显示", symbol: "text.bubble.fill", topics: FeatureCatalog.guideTopics(.answerFlow)),
        GuideSection(title: "讨论自动回帖规则", symbol: "bubble.left.and.bubble.right", topics: [
            GuideTopic(title: "什么时候回帖",
                       body: "仅在开启「讨论任务点自动回帖」时生效。打开讨论任务点话题页，回帖后自动返回章节继续，同一话题不重复打开。"),
            GuideTopic(title: "回什么",
                       body: "话题已有他人回复时，原样复制最新一条；暂无回复时，由已配置的 API 模型按话题生成简短回答（不超过 120 字）。讨论回帖不走 DeepSeek 网页版。"),
            GuideTopic(title: "不会重复回帖",
                       body: "页面已存在本账号回复，或本机记录已回帖时不再重复。"),
            GuideTopic(title: "风险",
                       body: "回帖以用户账号公开显示；复制内容可能重复，AI 内容可能不准确，是否合适由用户自行判断。"),
        ]),
        GuideSection(title: "动画与触感", symbol: "sparkles.rectangle.stack", topics: [
            GuideTopic(title: "共同说明",
                       body: "动效分层 · 触感有度。开关集中在「设置 › 动画」，各自独立，除「封面视差」外默认开启。效果仅作用于本软件原生页面，课程网页不加动画或模糊；开启「减弱动态效果」时自动关闭（触感反馈除外）。触感按控件与场景分级：标签、分段菜单与选择器最轻；普通行与展开为轻触；收起与取消更柔；开关按场景轻重；保存、刷新、测试连接为主操作中等；删除、清空、停止、提交为重触；结果按成功、失败、警告区分。单次操作仅触发一次，不出声、不发通知，受「触感反馈」总开关控制。"),
            GuideTopic(title: FeatureCatalog.entry(\.allMotion)!.title, body: FeatureCatalog.entry(\.allMotion)!.guideBody),
            GuideTopic(title: "页面入场动画、动画速度与背景流动",
                       body: "「页面入场动画」令卡片与文字依次浮现，「动画速度」控制整体节奏，「背景流动」令渐变缓慢流动；默认开启，均受「全部动画」总控。需要降低视觉负担或省电时可关闭。"),
        ] + FeatureCatalog.motionSubEntries.map { GuideTopic(title: $0.title, body: $0.guideBody) }),
        GuideSection(title: "实时活动", symbol: "iphone.gen3", topics: [
            GuideTopic(title: "共同说明",
                       body: "灵动岛随行 · 进度在线。运行中，灵动岛与锁屏呈现实时进度：课程名、账号、章节、任务点、视频进度、课程进度与今日统计（仅显示实际记录的数据）。可在系统「设置 › uXueScript › 实时活动」整体关闭。"),
            GuideTopic(title: "任务结束后",
                       body: "实时活动跟随真实任务状态：完成、手动停止、出错或所有账号停止后，数秒内转为「已完成」「已停止」或「已中断」并自动收起，不长期停留「执行中」。应用退到后台立即核对一次，回到前台或重启时清理无主活动。全程静默，不发通知、不响铃。"),
        ] + FeatureCatalog.guideTopics(.liveActivity)),
        GuideSection(title: "运行与日志", symbol: "waveform.path.ecg", topics: [
            GuideTopic(title: "保持屏幕常亮",
                       body: "「运行时保持屏幕常亮」默认开启，运行期间屏幕不自动锁定。建议运行时保持本软件在前台。"),
            GuideTopic(title: "后台保活",
                       body: "后台保活 · 实时探针 · 状态在线。iOS 会暂停后台应用中的网页。「后台保活（静音音频 · 实验性）」保持本软件自身后台存活；「后台保活（实验性）」在课程网页播放近乎无声的音频，并让视频以 1% 音量播放，尽量维持后台与锁屏运行，但不保证有效。两项默认开启；若听到课程声音，关闭后一项。"),
            GuideTopic(title: "保活心跳",
                       body: "运行时每 10 秒在「日志 › 保活」写入心跳，用于判断后台是否被暂停。"),
            GuideTopic(title: "灵动岛与锁屏",
                       body: "运行中灵动岛与锁屏展示实时进度，详见「实时活动」分组。"),
            GuideTopic(title: "不发任何通知",
                       body: "本软件不发送任何通知，也不会申请通知权限。运行小结保留在课程封面与日志；任务完成时灵动岛和锁屏静默转为「已完成」，不弹出、不响铃。"),
            GuideTopic(title: "日志",
                       body: "「日志」页支持全部、网页、保活筛选，右上角可分享导出或清空（清空前确认）。「设置 › 隐私与数据 › 日志级别」控制记录粒度（INFO / DEBUG / ERROR）。日志文件同步存放在「文件」App 的本软件目录 logs 文件夹。"),
        ] + FeatureCatalog.guideTopics(.run)),
        GuideSection(title: "常见问题与恢复出厂", symbol: "questionmark.circle", topics: [
            GuideTopic(title: "视频停在最后一秒",
                       body: "视频距结尾不足 1 秒停住、且 10 秒内无进展时，跳至结尾一次，让网页正常收尾；只试一次，距结尾超过 1 秒不跳过。出现互动题或批注时不处理。"),
            GuideTopic(title: "视频倍速被改回",
                       body: "播放器重新加载或自行改速时，自动改回用户设的倍速；10 秒内被改回超过 20 次则停止纠正并写入日志。"),
            GuideTopic(title: "日志里看不到答案",
                       body: "视频互动题日志与失败提示仅记录题数、题目 id 与原因，不再写出答案或整份题目数据。"),
            GuideTopic(title: "确认弹窗为什么要等几秒",
                       body: "课程、作业与考试确认弹窗默认读秒。「设置 › 运行 › 跳过读秒」（默认关闭）开启后可立即点按，仍需用户自行选择，不影响考试平台计时。"),
            GuideTopic(title: "网页显示不全或无法滑动",
                       body: "先确认「网页可滚动修复」已开启；若排版反而混乱，关闭并重启本软件。"),
            GuideTopic(title: "测试连接失败",
                       body: "核对服务商、模型与接口地址，确认 API Key 已保存（状态显示「已配置」）。失败提示会注明原因，也可在「日志」查看。"),
            GuideTopic(title: "清除网页数据",
                       body: "所有账号退出登录、网页数据清空，仅保留一个新账号；其余设置不变。操作前会先确认。"),
            GuideTopic(title: "恢复出厂设置",
                       body: "账号、网页数据与设置（含 API Key 与 DeepSeek 网页版登录）全部清除并恢复默认，答题方式回到 API，免责声明需重新阅读并同意。需确认两次，撤不回。"),
        ]),
    ]

    static var allText: String {
        ([intro] + sections.flatMap { [$0.title] + $0.topics.flatMap { [$0.title, $0.body] } }).joined(separator: "\n")
    }
}

/// 1.6 (68): 设置页短说明同步升级为高级表达，保留关键默认值与风险提示。
enum SettingsFooters {
    static let course = "修改即时保存，下次打开课程页面生效；「网页可滚动修复」重启后生效。"
    static let automation = "八项开关，多数默认关闭，仅开启询问提交与检测提示。自动提交后通常不可修改。"
    static func accounts(limit: Int) -> String { "各账号网页数据独立，最多 \(limit) 个；左滑或长按可重命名、备注或删除。" }
    static let welcome = "称呼仅存本机；底栏图标、收纳与挥手动效均可关闭；动画总控在「设置 › 动画」。"
    static let device = "后台保活为实验性能力，不保证有效；听到课程声音时关闭。"
    static let general = "「跳过读秒」默认关闭；恢复出厂设置需确认两次，无法撤销。"
    static let guideRow = "各项能力的完整说明见「使用说明」。"
    static let motion = "仅作用于本软件原生页面，课程网页不加动画；减弱动态效果时自动关闭。"
    static let liveActivity = "完成时静默收起、不响铃；后台被暂停时提示回到前台，不发通知。"
    static let answerCache = "仅存通过自查的答案，日志只记题数；清空前先确认。"
    static let answerFlow = "自动提示、思考、批次答案、填写进度与详细思考流；默认全开，关闭退回旧表现。"

    static let provider = "带图片的题需要模型支持识图；章节测验填完自动提交。"
    static let customModels = "左滑或长按模型可重命名或删除。"
    static let builtinModels = "内置模型列表随本软件更新。"
    static let connection = "API Key 自动保存；清空后点「保存 API Key」即可删除。"
    static let global = "并发默认 10，遇限流自动逐个重试；每批题数默认 5。"
    static let solverMode = "网页版为实验性能力，默认关闭，风险由用户自行承担；考试始终使用 API。"
    static let deepseekLogin = "建议手机号验证码或密码登录；「退出登录」清除状态并切回 API。"
    static let progressHint = "在「课程」页进入章节，确认后开始；运行时尽量保持本软件在前台。"
    static let speedSheet = "「不调整」按网页原速；下次打开课程页面时生效。"

    static var all: [String] {
        [course, automation, accounts(limit: 10), welcome, device, general, guideRow, provider, customModels,
         builtinModels, connection, global, solverMode, deepseekLogin, progressHint, speedSheet,
         motion, liveActivity, answerCache, answerFlow, StudyOverviewText.footer]
    }
}
