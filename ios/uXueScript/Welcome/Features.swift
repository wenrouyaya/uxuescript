import Foundation

// 1.2 Beta (30): every new look / behaviour of this build has its own switch (user rule 2026-12-22
// 13:10). Pure data (Foundation only, unit-tested in WelcomeLogicTests): the stored switches, their
// defaults, the settings rows and the 使用说明 text (作用、何时开、默认值、风险) come from one table, so a
// row, its default and its explanation can never drift apart. Nothing here is ever applied to the
// 课程 web page (CourseTabView / Web/): every effect lives on native views only.

/// 「回到前台时显示欢迎」 (设置 › 欢迎区与外观): how long the app must have been in the background
/// (idle, nothing 运行中) before the 欢迎回来 page shows again. Default 3 分钟 = the rule of builds
/// 8–29 (`LayerState.welcomeAfterBackground`, 180 s).
enum WelcomeReturn: String, Codable, CaseIterable, Identifiable {
    case never, immediately, oneMinute, threeMinutes, fiveMinutes, tenMinutes

    static let standard: WelcomeReturn = .threeMinutes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "不显示"
        case .immediately: return "立即"
        case .oneMinute: return "1 分钟"
        case .threeMinutes: return "3 分钟"
        case .fiveMinutes: return "5 分钟"
        case .tenMinutes: return "10 分钟"
        }
    }

    /// Minimum time in the background; nil = never show the welcome on return.
    var seconds: TimeInterval? {
        switch self {
        case .never: return nil
        case .immediately: return 0
        case .oneMinute: return 60
        case .threeMinutes: return 180
        case .fiveMinutes: return 300
        case .tenMinutes: return 600
        }
    }
}

/// The 1.2 Beta (30) switches. Missing keys decode as their defaults (an older config keeps working).
struct FeaturesConfig: Codable, Equatable {
    // 动效与触感 (native pages only).
    var livelyText = true
    var numberRoll = true
    var countUp = true
    var symbolMotion = true
    var haptics = true
    var glassMorph = true
    var progressRing = true
    var elasticScroll = true
    var zoomTransition = true
    var pressBounce = true
    var tabBlur = true
    var celebration = true
    var shimmer = true
    var listCascade = true
    var coverFlow = true
    var coverParallax = false
    var toastBlur = true
    // 实时活动 (灵动岛 / 锁屏).
    var liveVideo = true
    var livePhaseIcons = true
    var liveQuickEnd = true
    // AI.
    var answerCache = true
    // 1.5 (57): 答题过程显示 — all default on.
    var autoSolveStatus = true
    var autoSolveReasoning = true
    var liveBatchAnswers = true
    var fillProgressDisplay = true
    var detailedReasoning = true
    // 课程.
    var studyOverview = false
    // 1.2 (31): 「全部动画」 master switch (off → every animation of this app off; the sub-switches keep
    // their stored values and apply again when it is back on), 「图标动效」 (choreographed settings
    // icons), 「实时题号」 (question number on the Live Activity while answering).
    var allMotion = true
    var settingsIconMotion = true
    var liveQuestion = true
    /// 1.2 (34): 「后台中断提示」 — the Live Activity shows 「已暂停」 when the app is suspended mid-run.
    var liveBackgroundPause = true
    /// 1.2 (35): 「视频实时进度」 — the app reads the playing video itself every 3 s (read-only) for the Live
    /// Activity (countdown in the island, 「视频 mm:ss / mm:ss」) and the 进度 tab.
    var liveVideoRealtime = true
    /// 1.2 (35): 「舒缓动画节奏」 — the calmer, unified timing scale (MotionTiming); off = the 1.2 (34) timing.
    var calmMotion = true
    /// 1.2 (35): 「混音播放（实验）」 — default OFF.
    var mixPlayback = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case livelyText, numberRoll, countUp, symbolMotion, haptics, glassMorph, progressRing, elasticScroll
        case zoomTransition, pressBounce, tabBlur, celebration, shimmer, listCascade, coverFlow, coverParallax
        case toastBlur, liveVideo, livePhaseIcons, liveQuickEnd, answerCache, studyOverview
        case autoSolveStatus, autoSolveReasoning, liveBatchAnswers, fillProgressDisplay, detailedReasoning
        case allMotion, settingsIconMotion, liveQuestion, liveBackgroundPause, liveVideoRealtime, calmMotion, mixPlayback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = FeaturesConfig()
        func v(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? fallback
        }
        livelyText = v(.livelyText, d.livelyText)
        numberRoll = v(.numberRoll, d.numberRoll)
        countUp = v(.countUp, d.countUp)
        symbolMotion = v(.symbolMotion, d.symbolMotion)
        haptics = v(.haptics, d.haptics)
        glassMorph = v(.glassMorph, d.glassMorph)
        progressRing = v(.progressRing, d.progressRing)
        elasticScroll = v(.elasticScroll, d.elasticScroll)
        zoomTransition = v(.zoomTransition, d.zoomTransition)
        pressBounce = v(.pressBounce, d.pressBounce)
        tabBlur = v(.tabBlur, d.tabBlur)
        celebration = v(.celebration, d.celebration)
        shimmer = v(.shimmer, d.shimmer)
        listCascade = v(.listCascade, d.listCascade)
        coverFlow = v(.coverFlow, d.coverFlow)
        coverParallax = v(.coverParallax, d.coverParallax)
        toastBlur = v(.toastBlur, d.toastBlur)
        liveVideo = v(.liveVideo, d.liveVideo)
        livePhaseIcons = v(.livePhaseIcons, d.livePhaseIcons)
        liveQuickEnd = v(.liveQuickEnd, d.liveQuickEnd)
        answerCache = v(.answerCache, d.answerCache)
        autoSolveStatus = v(.autoSolveStatus, d.autoSolveStatus)
        autoSolveReasoning = v(.autoSolveReasoning, d.autoSolveReasoning)
        liveBatchAnswers = v(.liveBatchAnswers, d.liveBatchAnswers)
        fillProgressDisplay = v(.fillProgressDisplay, d.fillProgressDisplay)
        detailedReasoning = v(.detailedReasoning, d.detailedReasoning)
        studyOverview = v(.studyOverview, d.studyOverview)
        allMotion = v(.allMotion, d.allMotion)
        settingsIconMotion = v(.settingsIconMotion, d.settingsIconMotion)
        liveQuestion = v(.liveQuestion, d.liveQuestion)
        liveBackgroundPause = v(.liveBackgroundPause, d.liveBackgroundPause)
        liveVideoRealtime = v(.liveVideoRealtime, d.liveVideoRealtime)
        calmMotion = v(.calmMotion, d.calmMotion)
        mixPlayback = v(.mixPlayback, d.mixPlayback)
    }

    /// Effective motion switch: off when the system 「减弱动态效果」 is on (haptics and data
    /// features are not motion and are unaffected).
    /// 1.2 (31): 「全部动画」 off turns every motion switch off as well (stored values untouched).
    func motion(_ key: WritableKeyPath<FeaturesConfig, Bool>, reduceMotion: Bool) -> Bool {
        guard self[keyPath: key] else { return false }
        guard let entry = FeatureCatalog.entry(key) else { return true }
        guard entry.isMotion else { return true }
        return !reduceMotion && allMotion
    }

    /// 1.2 (31): whether this app animates at all — 「全部动画」 on and the system 「减弱动态效果」 off.
    /// Also gates the older animation settings that live in 欢迎区与外观's config (页面入场动画,
    /// 背景流动) and the fixed native transitions; the course prompts (PromptLayer / ConfirmCard) are not
    /// affected.
    func animates(reduceMotion: Bool) -> Bool { allMotion && !reduceMotion }

    /// The effective value of an animation setting stored outside this struct (页面入场动画, 背景流动).
    func animationSetting(_ stored: Bool, reduceMotion: Bool) -> Bool { stored && animates(reduceMotion: reduceMotion) }

    /// 1.2 (31): a sub-switch row on the 动画 page is shown greyed out (not editable) while the master
    /// is off; its stored value is kept.
    func subSwitchEnabled(_ key: WritableKeyPath<FeaturesConfig, Bool>) -> Bool {
        guard key != \FeaturesConfig.allMotion, let entry = FeatureCatalog.entry(key), entry.isMotion else { return true }
        return allMotion
    }
}

/// Where a switch is shown in 设置.
enum FeatureGroup: String, CaseIterable {
    case motion, liveActivity, ai, answerFlow, course, run

    var title: String {
        switch self {
        case .motion: return "动效与触感"
        case .liveActivity: return "实时活动"
        case .ai: return "本地答案缓存"
        case .answerFlow: return "答题过程显示"
        case .course: return "学习总览"
        case .run: return "运行"
        }
    }
}

/// One switch: settings row + 使用说明 entry.
struct FeatureEntry {
    let key: WritableKeyPath<FeaturesConfig, Bool>
    let id: String
    let title: String
    let symbol: String
    /// SettingsIcon badge colour name (mapped to a SwiftUI colour by the view).
    let color: String
    let group: FeatureGroup
    /// Follows the system 「减弱动态效果」 (off while it is on).
    let isMotion: Bool
    /// 作用
    let what: String
    /// 何时开
    let when: String
    /// 风险 / 注意
    let risk: String

    var defaultOn: Bool { FeaturesConfig()[keyPath: key] }

    /// 使用说明 body: 作用、何时开、默认值、风险.
    var guideBody: String {
        "\(FeatureCatalog.tagline(id))。\(what)\(when)默认\(defaultOn ? "开启" : "关闭")。\(risk)"
    }
}

enum FeatureCatalog {
    static let entries: [FeatureEntry] = [
        FeatureEntry(key: \.livelyText, id: "livelyText", title: "灵动文字动画", symbol: "textformat", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "页面标题、问候语与分区标题逐字上浮、淡入，由模糊转为清晰；正文柔和淡入。",
                     when: "希望界面更有呼吸感时保持开启。",
                     risk: "仅作用于本软件原生页面，课程网页不受影响；系统开启「减弱动态效果」时只保留淡入。"),
        FeatureEntry(key: \.numberRoll, id: "numberRoll", title: "数字滚动", symbol: "number", color: "blue",
                     group: .motion, isMotion: true,
                     what: "百分比、章节数等数字变化时如计数器般滚动至新值。",
                     when: "希望直观感知数值变化时保持开启。",
                     risk: "关闭后数字直接切换。"),
        FeatureEntry(key: \.countUp, id: "countUp", title: "数字递增", symbol: "plus.forwardslash.minus", color: "teal",
                     group: .motion, isMotion: true,
                     what: "打开课程封面时，今日学习时长、章节数与答题数自 0 递增至当前值。",
                     when: "偏好入场数字律动时保持开启。",
                     risk: "只影响显示，数值本身不变。"),
        FeatureEntry(key: \.symbolMotion, id: "symbolMotion", title: "封面图标动效", symbol: "wand.and.stars", color: "purple",
                     group: .motion, isMotion: true,
                     what: "课程封面图标各自动作：首页、刷新、进入课程、计时、总结与账号切换在封面出现时播放一次，点按时重播，任务类型变化平滑切换；图标不拦截点按，按钮直接执行。",
                     when: "希望封面更具活力时保持开启。",
                     risk: "关闭后图标保持静止。"),
        FeatureEntry(key: \.haptics, id: "haptics", title: "触感反馈", symbol: "hand.tap.fill", color: "orange",
                     group: .motion, isMotion: false,
                     what: "按钮、开关、分组、保存、删除与提交按场景分级振动：选择最轻，普通点按轻触，主操作中等，删除与提交更重；成功、失败、警告各有区别。只是触感，不是通知，不出声、不弹窗。",
                     when: "需要按键手感时开启，安静场合也不会发出声音。",
                     risk: "系统关闭触感后不振动；不受「全部动画」影响，由本项独立控制。"),
        FeatureEntry(key: \.glassMorph, id: "glassMorph", title: "液态玻璃运行按钮", symbol: "capsule.on.capsule.fill", color: "cyan",
                     group: .motion, isMotion: true,
                     what: "任务开始运行时，课程封面「进入课程」按钮如液态玻璃般分出计时胶囊，结束时合回。",
                     when: "偏好液态玻璃动效时保持开启。",
                     risk: "关闭后计时直接呈现于卡片内。"),
        FeatureEntry(key: \.progressRing, id: "progressRing", title: "进度环动画", symbol: "circle.dashed", color: "green",
                     group: .motion, isMotion: true,
                     what: "课程封面呈现进度环，随章节进度平滑转动。",
                     when: "希望更直观看到进度时保持开启。",
                     risk: "关闭后仅显示进度条。"),
        FeatureEntry(key: \.elasticScroll, id: "elasticScroll", title: "弹性滚动", symbol: "arrow.up.and.down.circle.fill", color: "pink",
                     group: .motion, isMotion: true,
                     what: "设置、进度、使用说明等卡片页快速滚动时，卡片轻微错位、停稳回弹，手感贴近系统信息应用。",
                     when: "偏好弹性跟手手感时保持开启。",
                     risk: "仅用于原生卡片页面，课程网页不加；不适时可关闭。"),
        FeatureEntry(key: \.zoomTransition, id: "zoomTransition", title: "卡片放大进入", symbol: "arrow.up.left.and.arrow.down.right", color: "blue",
                     group: .motion, isMotion: true,
                     what: "从设置打开「使用说明」「关于」或「学习总览」时，页面由点按行放大展开。",
                     when: "偏好放大过渡时保持开启。",
                     risk: "关闭后改用系统默认推入效果。"),
        FeatureEntry(key: \.pressBounce, id: "pressBounce", title: "按压回弹", symbol: "hand.point.up.left.fill", color: "orange",
                     group: .motion, isMotion: true,
                     what: "按下课程封面快捷按钮时轻微缩小，松手回弹。",
                     when: "偏好按键回弹时保持开启。",
                     risk: "仅视觉反馈，不改变按钮行为。"),
        FeatureEntry(key: \.tabBlur, id: "tabBlur", title: "标签页模糊过渡", symbol: "square.stack.3d.down.forward.fill", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "切换进度、AI 设置、设置、日志页面时，页面由模糊转为清晰。",
                     when: "偏好柔和切换时保持开启。",
                     risk: "「课程」页为网页，不加模糊；性能较弱设备可关闭。"),
        FeatureEntry(key: \.celebration, id: "celebration", title: "完成庆祝", symbol: "checkmark.seal.fill", color: "green",
                     group: .motion, isMotion: true,
                     what: "任务完成时，课程封面呈现对勾并飘出彩色粒子，全程静音。",
                     when: "希望完成时有一点仪式感可保持开启。",
                     risk: "不发通知、不出声，仅在课程封面显示。"),
        FeatureEntry(key: \.shimmer, id: "shimmer", title: "运行中光晕", symbol: "sparkle", color: "yellow",
                     group: .motion, isMotion: true,
                     what: "任务运行时，课程封面运行卡片边缘呈现缓慢流动的光晕。",
                     when: "希望一眼识别运行状态时保持开启。",
                     risk: "持续动画略增耗电，长时间运行可关闭。"),
        FeatureEntry(key: \.listCascade, id: "listCascade", title: "列表瀑布入场", symbol: "list.bullet.indent", color: "teal",
                     group: .motion, isMotion: true,
                     what: "进入页面时，卡片内各行依次由模糊转清晰并落位，呈瀑布式入场。",
                     when: "开启「页面入场动画」时同步生效。",
                     risk: "关闭后各行仅轻微上移。"),
        FeatureEntry(key: \.coverFlow, id: "coverFlow", title: "封面流动背景", symbol: "photo.on.rectangle.angled", color: "cyan",
                     group: .motion, isMotion: true,
                     what: "课程封面在前台时，背景彩色渐变如欢迎页般缓慢流动。",
                     when: "开启「背景流动」时同步生效。",
                     risk: "持续动画略增耗电。"),
        FeatureEntry(key: \.coverParallax, id: "coverParallax", title: "封面视差", symbol: "move.3d", color: "purple",
                     group: .motion, isMotion: true,
                     what: "倾斜手机时，课程封面背景轻微移动，呈现纵深层次。仅封面显示时读取运动传感器，数据不保存。",
                     when: "需要纵深效果时开启。",
                     risk: "持续读取运动传感器，略增耗电。"),
        FeatureEntry(key: \.toastBlur, id: "toastBlur", title: "提示模糊弹入", symbol: "text.bubble.fill", color: "gray",
                     group: .motion, isMotion: true,
                     what: "顶部提示条由模糊转清晰弹入，消失时淡出。",
                     when: "偏好柔和提示时保持开启。",
                     risk: "课程、作业与考试确认弹窗不受影响。"),
        FeatureEntry(key: \.liveVideo, id: "liveVideo", title: "视频进度", symbol: "play.rectangle.fill", color: "blue",
                     group: .liveActivity, isMotion: false,
                     what: "播放视频任务点时，灵动岛与锁屏显示已播放时长、总时长与进度条，更新间隔内按倍速自动推进。",
                     when: "开启「后台保活（实验性）」后才有数据；读不到视频时不显示。",
                     risk: "进度来自约每 10 秒一次的保活心跳，与网页可能相差数秒。"),
        FeatureEntry(key: \.livePhaseIcons, id: "livePhaseIcons", title: "分阶段图标", symbol: "square.grid.2x2.fill", color: "orange",
                     group: .liveActivity, isMotion: false,
                     what: "灵动岛与锁屏图标随阶段切换：文档、视频、音频、作答、加载、完成、出错各有专属图标与颜色。",
                     when: "希望一眼看清当前阶段时保持开启。",
                     risk: "关闭后使用原图标。"),
        FeatureEntry(key: \.liveQuickEnd, id: "liveQuickEnd", title: "完成后自动收起", symbol: "checkmark.circle.fill", color: "green",
                     group: .liveActivity, isMotion: false,
                     what: "任务完成时，灵动岛与锁屏静默变为「已完成」，3 秒后自动收起；不弹出、不响铃。出错或停止按原方式显示。",
                     when: "不希望完成卡片停留锁屏时保持开启。",
                     risk: "关闭后完成卡片将在锁屏停留数分钟。"),
        FeatureEntry(key: \.answerCache, id: "answerCache", title: "本地答案缓存", symbol: "archivebox.fill", color: "brown",
                     group: .ai, isMotion: false,
                     what: "通过自查的答案按题型、题干与选项哈希存入本机，遇到相同题目直接复用，减少模型调用。",
                     when: "希望降低模型费用、缩短等待时保持开启。",
                     risk: "错答案可能被反复复用；可在 AI 设置清空（先确认），恢复出厂设置同步清空。日志只记题数，不记答案。"),
        // 1.5 (57): 答题过程显示 (设置 › AI).
        FeatureEntry(key: \.autoSolveStatus, id: "autoSolveStatus", title: "自动答题过程提示", symbol: "text.bubble.fill", color: "blue",
                     group: .answerFlow, isMotion: false,
                     what: "作业、考试、章节测验与讨论回帖等自动调用 AI 时，在课程页顶部状态条或其他页面胶囊呈现正在思考、整理答案、填写与已填题数；展开可查看思考与答案。",
                     when: "希望自动答题过程透明可控时保持开启。",
                     risk: "不改变自动提交、复核与保存流程，不向网页注入界面；完成后短暂呈现即收起。"),
        FeatureEntry(key: \.autoSolveReasoning, id: "autoSolveReasoning", title: "自动答题思考过程", symbol: "sparkles", color: "purple",
                     group: .answerFlow, isMotion: false,
                     what: "自动答题以流式方式读取模型思考内容，实时呈现于可展开面板；模型开始写答案时显示正在整理答案。",
                     when: "希望看到自动任务思考过程时保持开启。",
                     risk: "关闭后不再为自动任务开启流式请求，只显示阶段、批次与进度；模型不返回思考内容时不编造。"),
        FeatureEntry(key: \.liveBatchAnswers, id: "liveBatchAnswers", title: "显示批次答案", symbol: "list.bullet.rectangle.portrait.fill", color: "teal",
                     group: .answerFlow, isMotion: false,
                     what: "每批答案通过自查返回时，立即在展开面板列出题号、答案与解析，无需等待整页结束；手动识别同样支持。",
                     when: "希望边思考边核对已返回答案时保持开启。",
                     risk: "仅提前显示，最终填页仍由原自查与填写流程决定。"),
        FeatureEntry(key: \.fillProgressDisplay, id: "fillProgressDisplay", title: "显示填写进度", symbol: "checklist", color: "green",
                     group: .answerFlow, isMotion: false,
                     what: "自动答题返回答案后显示正在填写与已填题数；页面填完时显示已填完题数与需人工处理题数，随后自动收起。讨论回帖显示回答已生成。",
                     when: "希望确认答案是否真正填入页面时保持开启。",
                     risk: "关闭后自动提示在模型返回答案时直接收起；网页脚本仍正常填写与提交。"),
        FeatureEntry(key: \.detailedReasoning, id: "detailedReasoning", title: "详细思考流", symbol: "textformat", color: "orange",
                     group: .answerFlow, isMotion: false,
                     what: "手动与自动答题思考流按批次分组，不再混并并发批次；保留上限约 6 万字，面板可滚动区域加大，并解析更多服务商思考字段。模型开始写答案时单独显示整理阶段。",
                     when: "希望思考过程更完整、层次更清晰时保持开启。",
                     risk: "关闭后回到 1.4.6 的合并文本、约 1.2 万字上限与旧解析；模型不返回思考内容时仅显示等待状态。"),
        FeatureEntry(key: \.studyOverview, id: "studyOverview", title: "学习总览", symbol: "list.bullet.rectangle.portrait.fill", color: "indigo",
                     group: .course, isMotion: false,
                     what: "「进度」页新增「学习总览」卡片，按课程、作业、考试列出未完成项目。仅点「刷新」时用独立隐藏网页读取一次列表，不触碰运行中的课程网页；不读姓名、学号和手机号，数据只存在本机。",
                     when: "希望集中掌握未完成项目时开启。",
                     risk: "实验性功能，学习通改版后可能读取失败；刷新会增加一次网页请求。"),
        // 1.2 (31).
        FeatureEntry(key: \.allMotion, id: "allMotion", title: "全部动画", symbol: "power.circle.fill", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "动画总开关。关闭后本软件动画全部停止：页面入场、灵动文字、弹性滚动、背景流动、图标动效等；各项保留原选择，重开总开关即恢复。",
                     when: "界面动效过多、晃眼或设备发热时关闭。",
                     risk: "触感反馈不属于动画，不受总控影响；课程、作业与考试确认弹窗保持原样；系统开启「减弱动态效果」时全部关闭。"),
        FeatureEntry(key: \.settingsIconMotion, id: "settingsIconMotion", title: "图标动效", symbol: "square.stack.3d.up.fill", color: "purple",
                     group: .motion, isMotion: true,
                     what: "设置、关于、使用说明与进度页图标各有分部件动作：按线条绘制，部件分别画线、弹出、摆动、旋转、展开，错峰编排，播完归位。图标滚入屏幕才播放一次，开关该行时重播；图标不拦截点按。",
                     when: "希望设置页更生动时保持开启。",
                     risk: "仅播放可见图标，每段约 1 秒；关闭后图标静止。"),
        FeatureEntry(key: \.liveQuestion, id: "liveQuestion", title: "实时题号", symbol: "number.circle", color: "green",
                     group: .liveActivity, isMotion: false,
                     what: "作业与考试作答时，灵动岛显示已填题数「12/40」，展开与锁屏显示「已答 12 题 · 还差 28 题」及进度条。从 0 开始，只统计真正填入页面的题；跳过与需人工处理题不计。逐题模式每填一题加一，整页模式填完更新。",
                     when: "希望锁屏随时掌握答题进度时保持开启。",
                     risk: "仅显示实际读到的数字；读不到题目总数时不显示。"),
        // 1.2 (34).
        FeatureEntry(key: \.liveBackgroundPause, id: "liveBackgroundPause", title: "后台中断提示", symbol: "pause.circle.fill", color: "orange",
                     group: .liveActivity, isMotion: false,
                     what: "运行中切到后台后，iOS 可能暂停本软件与网页。开启后灵动岛显示「已暂停」，展开与锁屏显示「已暂停 · 回到 uXueScript 继续」与暂停图标，已答题数与章节进度保留。约 45 秒无新进度时出现（视频不再前进同样计入）；未开后台保活时切到后台立即显示。回到本软件、任务继续后自动恢复。只改实时活动显示，不发通知、不响铃。",
                     when: "希望及时获知任务被系统暂停时保持开启。",
                     risk: "运行中每 20 秒刷新一次实时活动，略增耗电；后台长时间等待模型或网页卡住时也可能显示暂停，回到前台即可确认。"),
        // 1.2 (35).
        FeatureEntry(key: \.liveVideoRealtime, id: "liveVideoRealtime", title: "视频实时进度", symbol: "film.fill", color: "blue",
                     group: .liveActivity, isMotion: false,
                     what: "刷视频时每 3 秒读取课程页面视频的播放位置、总时长、暂停状态与倍速，不改动页面。灵动岛显示剩余时间倒计时，展开与锁屏显示「视频 03:12 / 15:40」与进度条，「进度」页课程卡片同步呈现；读取间隔内按倍速自动推进，暂停即停。",
                     when: "希望随时掌握视频进度与剩余时间时保持开启。",
                     risk: "仅显示实际读到的数字；无法读取的页面不显示。运行中每 3 秒读取一次，略增耗电；锁屏视频行还受「视频进度」开关控制。"),
        FeatureEntry(key: \.calmMotion, id: "calmMotion", title: "舒缓动画节奏", symbol: "metronome.fill", color: "teal",
                     group: .motion, isMotion: true,
                     what: "原生页面统一采用更舒缓的动画节奏：页面入场、文字模糊浮现、数字递增、图标动画与标签页过渡不在 0.35 秒内仓促结束，过快动画放慢约 1.3～1.5 倍，卡片与行的先后间隔一致。「动画速度」仍可在此基础上整体调快或调慢。",
                     when: "觉得动画过快、节奏不协调时保持开启；偏好利落节奏可关闭。",
                     risk: "只调整动画时长与间隔；课程、作业与考试确认弹窗保持原样；系统开启「减弱动态效果」或关闭「全部动画」时无动画。"),
        FeatureEntry(key: \.mixPlayback, id: "mixPlayback", title: "混音播放（实验）", symbol: "speaker.wave.2.circle.fill", color: "pink",
                     group: .run, isMotion: false,
                     what: "运行中将课程视频声音按音乐应用方式处理：与其他应用混音播放，本软件不进入系统「正在播放」、控制中心媒体控件与灵动岛媒体，也不响应其播放、暂停、切换控制，避免后台被暂停。网页每次播放、耳机或线路变化、来电中断后重新设置。",
                     when: "后台刷视频常被控制中心或灵动岛媒体控件暂停，或出现在「正在播放」时可尝试开启。",
                     risk: "实验性功能，默认关闭。系统与网页仍可能自行显示或暂停媒体，本软件无法完全拦截；开启后耳机按键与控制中心不能控制课程视频。关闭后恢复原状。"),
    ]

    static let taglines: [String: String] = [
        "livelyText": "文字清晰 · 模糊渐显",
        "numberRoll": "数字滚动 · 变化可见",
        "countUp": "自零而起 · 数值落位",
        "symbolMotion": "封面图标 · 各有节奏",
        "haptics": "触感分级 · 轻重分明",
        "glassMorph": "玻璃形变 · 一触成形",
        "progressRing": "圆环随行 · 进度可见",
        "elasticScroll": "弹性随指 · 松手归位",
        "zoomTransition": "由点及面 · 放大转场",
        "pressBounce": "按压回弹 · 手感清晰",
        "tabBlur": "模糊过渡 · 层次渐显",
        "celebration": "完成反馈 · 静默庆祝",
        "shimmer": "光晕流动 · 运行可见",
        "listCascade": "逐行浮现 · 瀑布入场",
        "coverFlow": "渐变流动 · 封面随动",
        "coverParallax": "随动视差 · 纵深可见",
        "toastBlur": "提示轻弹 · 自然出现",
        "liveVideo": "视频进度 · 一屏可见",
        "livePhaseIcons": "阶段图标 · 一望即知",
        "liveQuickEnd": "完成即收 · 静默收尾",
        "answerCache": "本地缓存 · 同题直答",
        "autoSolveStatus": "答题过程 · 全程可见",
        "autoSolveReasoning": "思考流转 · 实时展开",
        "liveBatchAnswers": "批次答案 · 实时查看",
        "fillProgressDisplay": "填写进度 · 实时可见",
        "detailedReasoning": "思考分组 · 细节完整",
        "studyOverview": "学习总览 · 未完成项目集中查看",
        "allMotion": "动效总控 · 一键收放",
        "settingsIconMotion": "图标动画 · 可见才播",
        "liveQuestion": "实时题号 · 已答数量可见",
        "liveBackgroundPause": "后台中断 · 一眼可见",
        "liveVideoRealtime": "视频实时进度 · 剩余时间可见",
        "calmMotion": "舒缓节奏 · 动效统一",
        "mixPlayback": "混音播放 · 后台不被打断",
    ]

    static func tagline(_ id: String) -> String { taglines[id] ?? "" }

    /// 1.2 (31): the 动画 page's sub-switches (every motion switch except the master).
    static var motionSubEntries: [FeatureEntry] {
        entries(in: .motion).filter { $0.id != "allMotion" }
    }

    static func entry(_ key: WritableKeyPath<FeaturesConfig, Bool>) -> FeatureEntry? {
        entries.first { $0.key == key }
    }

    static func entries(in group: FeatureGroup) -> [FeatureEntry] {
        entries.filter { $0.group == group }
    }

    /// 使用说明 topics for one group.
    static func guideTopics(_ group: FeatureGroup) -> [GuideTopic] {
        entries(in: group).map { GuideTopic(title: $0.title, body: $0.guideBody) }
    }
}
