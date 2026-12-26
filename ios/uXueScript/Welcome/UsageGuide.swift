import Foundation

/// 1.6.2 (70): 说明与介绍统一为克制、准确、能力导向的发布宣传语。事实、默认值与风险保持准确。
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
                       body: "先读后行 · 边界清晰。首次启动需阅读免责声明，倒计时 3 秒结束后方可同意；此后是否先见欢迎页，由「设置 › 欢迎区与外观」控制。"),
            GuideTopic(title: "启动欢迎页与「欢迎回来」提示",
                       body: "欢迎页可控 · 开关联动。「进入应用时显示欢迎页」与「显示「欢迎回来」提示」默认开启；欢迎页关闭时，提示开关同步关闭并置灰。提示入口采用日出晨光剪影，动画管线与帧率与其他设置图标一致。"),
            GuideTopic(title: "配置 AI",
                       body: "模型就位 · 配置即用。进入「AI 设置」选择服务商与模型，填入 API Key 并「测试连接」；未配置时，自动答题不可用。"),
            GuideTopic(title: "登录学习通",
                       body: "网页登录 · 本机留存。在「课程」页进入课程，于网页内登录学习通账号；登录状态仅保留在本机。"),
            GuideTopic(title: "多个账号",
                       body: "多号并行 · 数据隔离。支持最多 10 个账号，各自网页数据独立；左滑（或长按）可重命名、备注或删除，删除前先确认。"),
            GuideTopic(title: "设置页的分组",
                       body: "八大分区 · 一触直达。账号、运行、AI、动画、实时活动、欢迎区与外观、隐私与数据、关于各司其职；说明默认收起，点「说明」展开。"),
            GuideTopic(title: "回到前台时显示欢迎",
                       body: "回到前台 · 节奏自定。可选择不显示、立即、1 分钟、3 分钟、5 分钟或 10 分钟，默认 3 分钟；任务运行中不切欢迎页，课程网页不刷新。手掌图标左右各摇两下后回弹稳住。"),
        ]),
        GuideSection(title: "课程页操作", symbol: "book.pages", topics: [
            GuideTopic(title: "课程封面",
                       body: "封面即总览 · 进度一目了然。上次进度、今日统计与快捷按钮集中落位；点「进入课程」回到网页，无任务运行时再次点底栏「课程」即可回到封面且不刷新，运行中不切换。"),
            GuideTopic(title: "灵动底栏图标",
                       body: "一触灵动 · 分层落位。默认开启，系统原生液态玻璃底栏保持原样，点按图标完成约 1 秒分部件动画；再点一次「课程」回到封面的规则不变，节奏跟随「舒缓动画节奏」与「动画速度」。系统开启「减弱动态效果」或关闭「全部动画」时图标保持静止；关闭后回到系统原生图标。"),
            GuideTopic(title: "滑动收纳底栏",
                       body: "向下即收 · 向上即回。默认开启，由系统原生底栏提供收纳行为，可按需关闭。"),
            GuideTopic(title: "上滑课程网页时底栏自动收起",
                       body: "上滑即收 · 不抢点按。默认开启，仅作用于课程网页；沿用系统原生收纳行为，不添加手势，不监听网页滚动。"),
            GuideTopic(title: "开始与停止",
                       body: "确认后开始 · 可随时停止。打开课程章节后先确认再开始；需要停止时点「刷新网页」或「学习通首页」，运行中会再次确认后取消任务。"),
            GuideTopic(title: "视频倍速",
                       body: "倍速可选 · 原速优先。支持「不调整」、1.0×、1.5×、2.0×；要求观看时长的任务点默认原速播放。"),
            GuideTopic(title: "等待时间",
                       body: "等待可控 · 节奏稳定。等待范围 0–10 秒，默认 1 秒，实际上下浮动 25%；点「等待时间」展开滚轮，再点收起。"),
            GuideTopic(title: "自动静音",
                       body: "静音播放 · 后台可续。默认开启，课程视频静音播放；开启后台保活后调整为 1% 音量。"),
            GuideTopic(title: "旧版主页与网页可滚动修复",
                       body: "旧版可选 · 滚动修复。「使用旧版主页」默认关闭，下次点主页或重启后生效；「网页可滚动修复」默认开启，重启本软件后生效。"),
            GuideTopic(title: "什么时候生效",
                       body: "即时保存 · 下次生效。课程设置在下次打开课程页面时生效，正在播放的视频不受影响。"),
            GuideTopic(title: "停止或刷新之后的封面",
                       body: "停止即归位 · 状态不滞留。停止任务后封面立即恢复常态；意外中断时最多提示 3 秒即恢复，不会长期停在已取消或已中断。"),
        ] + FeatureCatalog.guideTopics(.course)),
        GuideSection(title: "任务点与提交", symbol: "checklist", topics: [
            GuideTopic(title: "共同说明",
                       body: "交卷有序 · 提示清楚。本组共八个开关位于「设置 › AI」，下次打开课程或作业页面生效；「是否询问我提交」「检测到题目先提示」默认开启，其余六项默认关闭。章节测验填完自动提交；作业默认仅暂存；考试默认询问「是否提交？」，开启「考试自动交卷」后直接交卷。"),
            GuideTopic(title: "讨论任务点自动回帖",
                       body: "讨论自动回帖 · 规则先行。开启后自动回帖，规则见「讨论自动回帖规则」；关闭则跳过。"),
            GuideTopic(title: "观看时长任务保留倍速",
                       body: "倍速保留 · 风险自辨。默认取消倍速、按原速播放；开启后沿用「视频倍速」，标记「不可倍速」的任务点仍原速。平台按实际观看时间统计时，倍速可能不计入完成。"),
            GuideTopic(title: "作业全部作答后自动提交",
                       body: "全部作答 · 自动提交。作业全部填好并暂存后自动提交；存在需人工处理的题时仅暂存、不提交。提交后通常不可修改，模型答案可能有误。"),
            GuideTopic(title: "是否询问我提交",
                       body: "原「提交前复核」，默认开启。作业等非章节答题自动提交前先展示已填答案：选「是，提交」由本软件提交；选「否，我自己提交」保留答案停在页面。章节测验不询问，考试由「考试自动交卷」独立控制；运行中无人选择时会持续等待。"),
            GuideTopic(title: "考试自动交卷",
                       body: "考试交卷 · 自主可控。默认关闭，关闭时弹「是否提交？」并提供「是，提交」「否，我自己提交」；开启后答完直接交卷，仍有待人工处理题目时不自动提交并提示。交卷后通常不可修改。"),
            GuideTopic(title: "检测到题目先提示",
                       body: "识别先问 · 不越边界。默认开启，其他任务点识别出题目时提示「检测到题目，是否开始作答？」；选「开始作答」继续，选「跳过」保持不动。"),
            GuideTopic(title: "答案自查",
                       body: "逐题校验 · 不合格不填。填写前核对作答、选项、单选判断唯一性、多选重复与填空数量；不合格重问一次，仍不合格则跳过并记日志。"),
            GuideTopic(title: "无任务点标记的测验也作答",
                       body: "覆盖更全 · 提交谨慎。默认仅处理带标记测验；开启后逐份作答并提交未标记测验，已交跳过，存在未作答题不提交，不做未及格重试。提交后通常不可修改。"),
            GuideTopic(title: "其他任务点里的题也作答（实验）",
                       body: "按需识别 · 稳健作答。默认关闭；开启后仅读取网页内容不截图，识别到题目按「检测到题目先提示」确认，再走章节测验流程，并接入「是否询问我提交」。图片题可读地址则交 AI，画布题需手动作答；课程页出现「识别本页题目并作答」按钮，运行中不可用。提交后通常不可修改。"),
            GuideTopic(title: "有题没作答时",
                       body: "未通过即跳过 · 留待人工。题型不支持、未通过自查或图片无法读取时跳过并记日志；章节测验不自动提交，作业仅暂存。"),
        ]),
        GuideSection(title: "AI 设置与答题方式", symbol: "sparkles", topics: [
            GuideTopic(title: "服务商与模型",
                       body: "服务商可选 · 模型可配。含图片题需支持识图的模型；支持自定义服务商与模型，自定义模型左滑（或长按）可重命名或删除。"),
            GuideTopic(title: "API Key",
                       body: "密钥安全保存 · 自动保管。至少 12 个英文字符，测试连接、离开输入框或切换服务商时自动保存至 iOS 钥匙串；自签环境改存受保护文件。清空后点「保存 API Key」确认即删除。"),
            GuideTopic(title: "请求并发数与每批题数",
                       body: "并发可控 · 限流自动重试。并发默认 10，遇限流自动逐个重试；每批题数默认 5，可调小，保存后下一次答题生效。"),
            GuideTopic(title: "带图片的题",
                       body: "内容识图 · 单题容错。按文件内容识别格式（PNG、JPEG、GIF、WebP），不依赖服务器标注；单张失败仅跳过对应题目。"),
            GuideTopic(title: "答题方式：API（默认）",
                       body: "API 直连 · 默认之选。使用「AI 设置」中的服务商接口；AI 回答仅供参考，相关风险与费用由用户自行承担。"),
            GuideTopic(title: "答题方式：DeepSeek 网页版（实验）",
                       body: "网页答题 · 实验可控。默认关闭，独立页面登录一次，状态仅存本机并与学习通隔离；章节测验与作业文字题发送至对话，取回后照常自查再填写。第三方服务风险由用户自行承担。"),
            GuideTopic(title: "网页版的限制",
                       body: "纯文字优先 · 边界清晰。仅发送纯文字题，含图片改用 API，否则跳过记日志；慢于 API，每批最多等 90 秒；可能触发验证码或风控。考试始终使用 API。"),
            GuideTopic(title: "网页版出错时",
                       body: "出错即停 · 一键回退。未登录、超时或页面变化时跳过当前批次并提示，可一键切回 API；不会自动反复重试，暂停后可在 AI 设置解除。"),
            GuideTopic(title: FeatureCatalog.entry(\.answerCache)!.title, body: FeatureCatalog.entry(\.answerCache)!.guideBody),
            GuideTopic(title: "网页版登录",
                       body: "登录本机留存 · 退出即清。建议手机号验证码或密码登录；对话过长可新建对话；「退出登录」清除本机状态并切回 API。"),
        ]),
        GuideSection(title: "答题过程显示", symbol: "text.bubble.fill", topics: FeatureCatalog.guideTopics(.answerFlow)),
        GuideSection(title: "讨论自动回帖规则", symbol: "bubble.left.and.bubble.right", topics: [
            GuideTopic(title: "什么时候回帖",
                       body: "话题直达 · 回完即返。开启「讨论任务点自动回帖」后，打开话题页回帖并自动返回章节。"),
            GuideTopic(title: "回什么",
                       body: "已有即取 · 无则生成。已有回复时原样复制最新一条；无人回复时由 API 模型生成简短回答（不超过 120 字）；不走 DeepSeek 网页版。"),
            GuideTopic(title: "不会重复回帖",
                       body: "已有回复不重复。已有本账号回复或本机记录已回帖时不再重复。"),
            GuideTopic(title: "风险",
                       body: "公开可见 · 谨慎使用。回帖以用户账号公开显示，复制内容可能重复，AI 内容可能不准确。"),
        ]),
        GuideSection(title: "动画与触感", symbol: "sparkles.rectangle.stack", topics: [
            GuideTopic(title: "共同说明",
                       body: "动效分层 · 触感分级。开关集中在「设置 › 动画」，除「封面视差」外默认开启；只作用于原生页面，课程网页不加动画或模糊；「减弱动态效果」时自动关闭（触感除外）。触感按控件与场景分级，不出声、不发通知。"),
            GuideTopic(title: FeatureCatalog.entry(\.allMotion)!.title, body: FeatureCatalog.entry(\.allMotion)!.guideBody),
            GuideTopic(title: "页面入场动画、动画速度与背景流动",
                       body: "入场有序 · 节奏可控。页面入场、动画速度与背景流动默认开启，统一受「全部动画」总控；可按需关闭。"),
        ] + FeatureCatalog.motionSubEntries.map { GuideTopic(title: $0.title, body: $0.guideBody) }),
        GuideSection(title: "实时活动", symbol: "iphone.gen3", topics: [
            GuideTopic(title: "共同说明",
                       body: "灵动岛随行 · 进度在线。运行中在灵动岛与锁屏呈现课程、章节、任务点、视频进度、课程进度与今日统计；可在系统设置整体关闭。"),
            GuideTopic(title: "任务结束后",
                       body: "结束即收 · 状态归位。任务结束后数秒内转为「已完成」「已停止」或「已中断」并自动收起；退到后台立即核对，回到前台清理无主活动；全程静默，不发通知、不响铃。"),
        ] + FeatureCatalog.guideTopics(.liveActivity)),
        GuideSection(title: "运行与日志", symbol: "waveform.path.ecg", topics: [
            GuideTopic(title: "保持屏幕常亮",
                       body: "屏幕常亮 · 运行不断。「运行时保持屏幕常亮」默认开启，运行期间屏幕不自动锁定；建议保持本软件在前台。"),
            GuideTopic(title: "后台保活",
                       body: "后台保活 · 实时探针 · 状态在线。静音音频维持应用活跃，1% 音量延续网页播放；两项默认开启，但不保证后台持续运行。若听到课程声音，关闭「后台保活（静音音频 · 实验性）」。"),
            GuideTopic(title: "保活心跳",
                       body: "心跳可见 · 状态可查。运行时每 10 秒在「日志 › 保活」写入心跳，用于确认后台是否被暂停。"),
            GuideTopic(title: "灵动岛与锁屏",
                       body: "灵动岛与锁屏同步呈现实时进度，详见「实时活动」分组。"),
            GuideTopic(title: "不发任何通知",
                       body: "全程静默 · 不打扰。不发送任何通知，也不会申请通知权限；完成时灵动岛与锁屏静默转为「已完成」，不弹出、不响铃。"),
            GuideTopic(title: "日志",
                       body: "日志可控 · 详情可查。支持全部、网页、保活筛选与分享导出；「设置 › 隐私与数据 › 日志级别」控制记录粒度（INFO / DEBUG / ERROR）。"),
        ] + FeatureCatalog.guideTopics(.run)),
        GuideSection(title: "常见问题与恢复出厂", symbol: "questionmark.circle", topics: [
            GuideTopic(title: "视频停在最后一秒",
                       body: "停在末尾 · 自动收尾。视频距结尾不足 1 秒停住且 10 秒无进展时，跳至结尾一次；只试一次，超过 1 秒不跳过。"),
            GuideTopic(title: "视频倍速被改回",
                       body: "倍速保持 · 自动纠偏。播放器重新加载或自行改速时，自动改回用户设的倍速；10 秒内被改回超过 20 次即停止纠正并记日志。"),
            GuideTopic(title: "日志里看不到答案",
                       body: "日志守隐私 · 不记录答案。仅记录题数、题目 id 与原因，不再写出答案或题目数据。"),
            GuideTopic(title: "确认弹窗为什么要等几秒",
                       body: "读秒可控 · 自行确认。确认弹窗默认读秒；「设置 › 运行 › 跳过读秒」（默认关闭）开启后可立即点按，仍需用户自行确认。"),
            GuideTopic(title: "网页显示不全或无法滑动",
                       body: "滚动可修复 · 异常可关闭。确认「网页可滚动修复」已开启；若排版混乱，关闭并重启本软件。"),
            GuideTopic(title: "测试连接失败",
                       body: "连接可测 · 失败可查。核对服务商、模型与接口地址，确认 API Key 已保存；失败提示注明原因，也可查看日志。"),
            GuideTopic(title: "清除网页数据",
                       body: "清空数据 · 仅留新号。所有账号退出登录、网页数据清空，仅保留一个新账号，其余设置不变；操作前先确认。"),
            GuideTopic(title: "恢复出厂设置",
                       body: "彻底重置 · 二次确认。账号、网页数据与设置全部清除并恢复默认，答题方式回到 API，免责声明需重新阅读并同意；恢复出厂设置需确认两次，撤不回。"),
        ]),
    ]

    static var allText: String {
        ([intro] + sections.flatMap { [$0.title] + $0.topics.flatMap { [$0.title, $0.body] } }).joined(separator: "\n")
    }
}

/// 1.6.2 (70): 设置页短说明同步升级为宣传语式短句，保留关键默认值与风险提示。
enum SettingsFooters {
    static let course = "即时保存 · 下次生效；「网页可滚动修复」重启后生效。"
    static let automation = "八项开关 · 询问提交与检测提示默认开启，其余默认关闭；自动提交后通常不可修改。"
    static func accounts(limit: Int) -> String { "多号并行 · 最多 \(limit) 个；左滑或长按可重命名、备注或删除。" }
    static let welcome = "称呼仅存本机；底栏图标、收纳与挥手动画均可关闭；动画总控在「设置 › 动画」。"
    static let device = "后台保活 · 实时探针 · 状态在线；实验性能力，不保证有效，听到声音时关闭。"
    static let general = "「跳过读秒」默认关闭；恢复出厂设置需确认两次，无法撤销。"
    static let guideRow = "各项能力的完整说明见「使用说明」。"
    static let motion = "仅作用于原生页面，课程网页不加动画；减弱动态效果时自动关闭。"
    static let liveActivity = "完成即收 · 全程静默；后台被暂停时提示回到前台，不发通知。"
    static let answerCache = "同题直答 · 仅存通过自查的答案；日志只记题数，清空前先确认。"
    static let answerFlow = "答题过程全程可见；自动提示、思考、批次答案、填写进度与详细思考流默认全开。"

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
