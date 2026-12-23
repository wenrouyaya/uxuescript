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
    case motion, liveActivity, ai, course, run

    var title: String {
        switch self {
        case .motion: return "动效与触感"
        case .liveActivity: return "实时活动"
        case .ai: return "本地答案缓存"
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
        "\(what)\(when)默认\(defaultOn ? "开启" : "关闭")。\(risk)"
    }
}

enum FeatureCatalog {
    static let entries: [FeatureEntry] = [
        FeatureEntry(key: \.livelyText, id: "livelyText", title: "灵动文字动画", symbol: "textformat", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "页面标题、问候语和分区标题逐字上浮、淡入并由模糊变清晰，正文只轻轻淡入。",
                     when: "喜欢更生动的页面时保持开启。",
                     risk: "只用于本软件自己的页面，课程网页不受影响；开启系统「减弱动态效果」时只淡入。"),
        FeatureEntry(key: \.numberRoll, id: "numberRoll", title: "数字滚动", symbol: "number", color: "blue",
                     group: .motion, isMotion: true,
                     what: "百分比、章节数等数字变化时像计数器一样滚动到新值。",
                     when: "想一眼看出数字在变时保持开启。",
                     risk: "关掉后数字直接换成新值。"),
        FeatureEntry(key: \.countUp, id: "countUp", title: "数字递增", symbol: "plus.forwardslash.minus", color: "teal",
                     group: .motion, isMotion: true,
                     what: "课程封面「今天」的学习时长、章节和答题数打开时从 0 递增到当前值。",
                     when: "喜欢入场时数字跳动的效果时保持开启。",
                     risk: "只是显示效果，数值本身不变。"),
        FeatureEntry(key: \.symbolMotion, id: "symbolMotion", title: "封面图标动效", symbol: "wand.and.stars", color: "purple",
                     group: .motion, isMotion: true,
                     what: "课程封面的图标（首页、刷新、进入课程的箭头、计时、总结、账号切换）各有一段自己的小动画：封面出现时播放一次，轻点按钮时从头再播；任务类型变化时平滑替换。图标不接收点按，按钮总是直接执行。",
                     when: "喜欢更生动的图标时保持开启。",
                     risk: "关掉后图标保持静止。"),
        FeatureEntry(key: \.haptics, id: "haptics", title: "触感反馈", symbol: "hand.tap.fill", color: "orange",
                     group: .motion, isMotion: false,
                     what: "轻点封面按钮、切换开关、任务完成时手机轻轻振动一下。触感不是通知，不会发出声音或弹窗。",
                     when: "想要按键手感时保持开启；在安静场合也不会有声音。",
                     risk: "系统「设置 › 声音与触感」里关闭系统触感后不会振动。"),
        FeatureEntry(key: \.glassMorph, id: "glassMorph", title: "液态玻璃运行按钮", symbol: "capsule.on.capsule.fill", color: "cyan",
                     group: .motion, isMotion: true,
                     what: "任务开始运行时，课程封面的「进入课程」按钮像液态玻璃一样分出一个计时胶囊，结束时再融合回去。",
                     when: "喜欢液态玻璃效果时保持开启。",
                     risk: "关掉后计时直接显示在卡片里。"),
        FeatureEntry(key: \.progressRing, id: "progressRing", title: "进度环动画", symbol: "circle.dashed", color: "green",
                     group: .motion, isMotion: true,
                     what: "课程封面显示一个随章节进度平滑转动的进度环。",
                     when: "想更直观地看到进度时保持开启。",
                     risk: "关掉后只显示进度条。"),
        FeatureEntry(key: \.elasticScroll, id: "elasticScroll", title: "弹性滚动", symbol: "arrow.up.and.down.circle.fill", color: "pink",
                     group: .motion, isMotion: true,
                     what: "设置、进度、使用说明等卡片页面快速滚动时，卡片像「信息」里的气泡一样略有先后、停下后弹回合拢。",
                     when: "喜欢这种跟手的弹性效果时保持开启。",
                     risk: "只用于原生卡片页面，课程网页不加；觉得晃眼或卡顿时可以关掉。"),
        FeatureEntry(key: \.zoomTransition, id: "zoomTransition", title: "卡片放大进入", symbol: "arrow.up.left.and.arrow.down.right", color: "blue",
                     group: .motion, isMotion: true,
                     what: "从设置里打开「使用说明」「关于」或打开「学习总览」时，页面从所点的那一行放大展开。",
                     when: "喜欢放大过渡时保持开启。",
                     risk: "关掉后使用系统默认的推入效果。"),
        FeatureEntry(key: \.pressBounce, id: "pressBounce", title: "按压回弹", symbol: "hand.point.up.left.fill", color: "orange",
                     group: .motion, isMotion: true,
                     what: "按下课程封面的快捷按钮（学习通首页、刷新网页、倍速）时轻轻缩小，松开后弹回。",
                     when: "喜欢按键有回弹感时保持开启。",
                     risk: "只是显示效果，不改变按钮的作用。"),
        FeatureEntry(key: \.tabBlur, id: "tabBlur", title: "标签页模糊过渡", symbol: "square.stack.3d.down.forward.fill", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "切换到进度、AI 设置、设置、日志页面时，页面由模糊变清晰地出现。",
                     when: "喜欢柔和的切换效果时保持开启。",
                     risk: "「课程」页（网页）永远不加模糊；性能较弱的设备上可以关掉。"),
        FeatureEntry(key: \.celebration, id: "celebration", title: "完成庆祝", symbol: "checkmark.seal.fill", color: "green",
                     group: .motion, isMotion: true,
                     what: "任务完成时，课程封面画出一个对勾并飘出一小簇彩色粒子，全程静音。",
                     when: "想在完成时看到一点小庆祝时保持开启。",
                     risk: "不发通知、不发声音，只在课程封面上显示。"),
        FeatureEntry(key: \.shimmer, id: "shimmer", title: "运行中光晕", symbol: "sparkle", color: "yellow",
                     group: .motion, isMotion: true,
                     what: "任务运行中，课程封面的运行卡片边缘有一圈缓慢流动的光晕。",
                     when: "想一眼看出任务正在运行时保持开启。",
                     risk: "持续动画会多耗一点电，长时间运行时可以关掉。"),
        FeatureEntry(key: \.listCascade, id: "listCascade", title: "列表瀑布入场", symbol: "list.bullet.indent", color: "teal",
                     group: .motion, isMotion: true,
                     what: "进入页面时，卡片里的每一行依次由模糊变清晰地落入，像瀑布一样。",
                     when: "开启「页面入场动画」时才有效果。",
                     risk: "关掉后各行只轻轻上移。"),
        FeatureEntry(key: \.coverFlow, id: "coverFlow", title: "封面流动背景", symbol: "photo.on.rectangle.angled", color: "cyan",
                     group: .motion, isMotion: true,
                     what: "课程封面在前台时，背后的彩色渐变像欢迎页一样缓慢流动。",
                     when: "开启「背景流动」时才有效果。",
                     risk: "持续动画会多耗一点电。"),
        FeatureEntry(key: \.coverParallax, id: "coverParallax", title: "封面视差", symbol: "move.3d", color: "purple",
                     group: .motion, isMotion: true,
                     what: "倾斜手机时，课程封面的背景随之轻微移动，产生纵深感。只在封面显示时读取手机的运动传感器，数据不保存。",
                     when: "喜欢纵深效果时打开。",
                     risk: "需要持续读取运动传感器，会多耗一点电。"),
        FeatureEntry(key: \.toastBlur, id: "toastBlur", title: "提示模糊弹入", symbol: "text.bubble.fill", color: "gray",
                     group: .motion, isMotion: true,
                     what: "顶部的普通提示条出现时由模糊变清晰地弹入，消失时淡出。",
                     when: "喜欢柔和的提示效果时保持开启。",
                     risk: "课程、作业和考试的确认弹窗不受影响，保持原来的效果。"),
        FeatureEntry(key: \.liveVideo, id: "liveVideo", title: "视频进度", symbol: "play.rectangle.fill", color: "blue",
                     group: .liveActivity, isMotion: false,
                     what: "播放视频任务点时，灵动岛和锁屏显示「已播放 / 总时长」和进度条，两次更新之间按倍速平滑走动。",
                     when: "开启「后台保活（实验性）」时才有数据；读不到视频时不显示这一行。",
                     risk: "进度来自保活心跳（约每 10 秒一次），和网页上的进度可能差几秒。"),
        FeatureEntry(key: \.livePhaseIcons, id: "livePhaseIcons", title: "分阶段图标", symbol: "square.grid.2x2.fill", color: "orange",
                     group: .liveActivity, isMotion: false,
                     what: "灵动岛和锁屏的图标随阶段切换：文档、视频、音频、作答、加载、完成、出错各有自己的图标和颜色。",
                     when: "想一眼看出正在做什么时保持开启。",
                     risk: "关掉后使用原来的图标。"),
        FeatureEntry(key: \.liveQuickEnd, id: "liveQuickEnd", title: "完成后自动收起", symbol: "checkmark.circle.fill", color: "green",
                     group: .liveActivity, isMotion: false,
                     what: "任务完成时，灵动岛和锁屏静默变为「已完成」，3 秒后自动收起；不弹出、不响铃。出错或停止时仍按原来的方式显示。",
                     when: "不想让完成的卡片长时间留在锁屏上时保持开启。",
                     risk: "关掉后完成的卡片会在锁屏上停留几分钟。"),
        FeatureEntry(key: \.answerCache, id: "answerCache", title: "本地答案缓存", symbol: "archivebox.fill", color: "brown",
                     group: .ai, isMotion: false,
                     what: "通过自查的答案按题型、题干和选项的哈希保存在本机，下次遇到完全相同的题直接使用，不再询问模型。",
                     when: "想少花模型费用、少等时间时保持开启。",
                     risk: "缓存的答案如果本身有错，会被重复使用；可以在 AI 设置里清空（会先确认），恢复出厂设置也会清空。日志只记题数，不记答案。"),
        FeatureEntry(key: \.studyOverview, id: "studyOverview", title: "学习总览", symbol: "list.bullet.rectangle.portrait.fill", color: "indigo",
                     group: .course, isMotion: false,
                     what: "「进度」页多一个「学习总览」卡片，轻点打开后分课程、作业、考试列出未完成的项目。只在用户点「刷新」时，用一个单独的隐藏网页读取一次列表，不碰正在运行的课程网页；不读姓名、学号和手机号，数据只存在本机。",
                     when: "想集中查看还有哪些没完成时打开。",
                     risk: "实验性，学习通改版后可能读不到；读取会产生一次额外的网页请求。"),
        // 1.2 (31).
        FeatureEntry(key: \.allMotion, id: "allMotion", title: "全部动画", symbol: "power.circle.fill", color: "indigo",
                     group: .motion, isMotion: true,
                     what: "动画的总开关。关闭后本软件的所有动画都停止：页面入场、灵动文字、弹性滚动、背景流动、图标动效等；下面各项开关保留原来的选择，重新打开总开关后按原选择恢复。",
                     when: "觉得动画太多、晃眼或手机发热时关闭。",
                     risk: "触感反馈不是动画，不受总开关影响；课程、作业和考试的确认弹窗保持原样；开启系统「减弱动态效果」时同样全部关闭。"),
        FeatureEntry(key: \.settingsIconMotion, id: "settingsIconMotion", title: "图标动效", symbol: "square.stack.3d.up.fill", color: "purple",
                     group: .motion, isMotion: true,
                     what: "设置、关于、使用说明和进度页的图标各有一段自己的小动画：每个图标都是本软件自己画的线条图标，由几个部件分别动起来（画出线条、弹出、摆动、旋转、展开），错开节奏，播完回到原样。每个图标真正滚动到屏幕上时才播放一次；打开或关闭这一行的开关时再播放一次。图标不接收点按，点一行总是直接执行这一行。",
                     when: "喜欢更生动的设置页时保持开启。",
                     risk: "只播放屏幕上看得到的图标，每段约 1 秒多；关掉后图标保持静止。"),
        FeatureEntry(key: \.liveQuestion, id: "liveQuestion", title: "实时题号", symbol: "list.number", color: "green",
                     group: .liveActivity, isMotion: false,
                     what: "作业和考试作答时，灵动岛显示已填写的题数「12/40」，展开和锁屏显示「已答 12 题 · 还差 28 题」和进度条。从 0 开始，只数真正填进页面的题；跳过或需要人工处理的题不算。考试逐题填写时每填一题加一；作业页面整页填写，填完后一次更新。",
                     when: "想在锁屏上看到答了多少题时保持开启。",
                     risk: "只显示本软件实际读到的数字；读不到题目数量时不显示。"),
        // 1.2 (34).
        FeatureEntry(key: \.liveBackgroundPause, id: "liveBackgroundPause", title: "后台中断提示", symbol: "pause.circle.fill", color: "orange",
                     group: .liveActivity, isMotion: false,
                     what: "运行中切到后台后，iOS 可能在答了几题后暂停本软件和网页，答题随之停下。开启后，灵动岛显示「已暂停」，展开和锁屏显示「已暂停 · 回到 uXueScript 继续」和暂停图标，已答的题数和章节进度保留。约 45 秒没有新的进度时出现（视频不再前进也算没有进度）；没有后台保活时，切到后台后立即显示，因为系统很快会暂停本软件。回到本软件、任务继续后自动恢复。只改变实时活动的显示，不发通知、不响铃。",
                     when: "想在锁屏上及时知道任务被系统暂停、需要回到前台时保持开启。",
                     risk: "运行中本软件每 20 秒刷新一次实时活动，会多耗一点电；在后台长时间等待模型回复、或网页本身停住时也可能显示「已暂停」，回到前台即可确认。"),
        // 1.2 (35).
        FeatureEntry(key: \.liveVideoRealtime, id: "liveVideoRealtime", title: "视频实时进度", symbol: "film.fill", color: "blue",
                     group: .liveActivity, isMotion: false,
                     what: "刷视频时，本软件每 3 秒读取一次课程页面里正在播放的视频（只读取播放位置、总时长、是否暂停和倍速，不改动页面），在灵动岛显示视频剩余时间倒计时，展开和锁屏显示「视频 03:12 / 15:40」和进度条，「进度」页的课程卡片也显示同样的视频进度。两次读取之间按倍速自动往前走，暂停时停住。",
                     when: "想随时看到当前视频看到哪里、还要多久时保持开启。",
                     risk: "只显示本软件实际读到的数字；视频放在读取不到的页面里时不显示。运行中每 3 秒读取一次，会多耗一点电。锁屏上的视频行还受「视频进度」开关控制。"),
        FeatureEntry(key: \.calmMotion, id: "calmMotion", title: "舒缓动画节奏", symbol: "metronome.fill", color: "teal",
                     group: .motion, isMotion: true,
                     what: "所有原生页面的动画使用同一套更舒缓的节奏：页面入场、文字模糊浮现、数字递增、图标动画、标签页过渡等不会在 0.35 秒内匆匆结束，过快的动画放慢约 1.3～1.5 倍，各页面卡片和行的先后间隔一致。「动画速度」仍在此基础上整体调快或调慢。",
                     when: "觉得动画太快、彼此不协调时保持开启；想要以前更利落的节奏时关闭。",
                     risk: "只改变动画的时长和间隔；课程、作业和考试的确认弹窗保持原样；开启系统「减弱动态效果」或关闭「全部动画」时没有动画。"),
        FeatureEntry(key: \.mixPlayback, id: "mixPlayback", title: "混音播放（实验）", symbol: "speaker.wave.2.circle.fill", color: "pink",
                     group: .run, isMotion: false,
                     what: "运行中把课程视频的声音像音乐应用的「允许与其他应用同时播放」一样处理：与其他应用的声音混合播放，本软件不在系统「正在播放」、控制中心媒体控件和灵动岛媒体中出现，也不响应那里的播放、暂停和切换，避免视频在后台被从那里暂停。网页每次开始播放、耳机或线路变化、来电等中断之后，本软件都会重新设置一次。",
                     when: "后台刷视频时视频常被控制中心或灵动岛的媒体控件暂停、或出现在「正在播放」里时试着打开。",
                     risk: "实验性，默认关闭。系统和网页可能仍会自行显示或暂停媒体，本软件无法完全阻止；开启后耳机按键和控制中心无法控制课程视频。关闭后与以前完全相同。"),
    ]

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
