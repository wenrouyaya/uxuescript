import Foundation

// 1.2 (31): 设置 is a short list of rows that open grouped sub-pages (user 2026-12-22 15:28). Pure data
// (Foundation only, unit-tested in WelcomeLogicTests): which page and which card every setting lives
// in. The views render the switch rows of `FeatureCatalog` from this table, and a test checks that
// every stored setting (the 22 switches of build 30, the 3 new ones and every older setting) is on
// exactly one page. No stored key moved: only where a row is drawn changed.

/// One sub-page of 设置 (the order of the root list).
enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case account, run, ai, motion, liveActivity, welcome, privacy, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .account: return "账号"
        case .run: return "运行"
        case .ai: return "AI"
        case .motion: return "动画"
        case .liveActivity: return "实时活动"
        case .welcome: return "欢迎区与外观"
        case .privacy: return "隐私与数据"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .account: return "person.2.fill"
        case .run: return "play.circle.fill"
        case .ai: return "brain.head.profile"
        case .motion: return "wand.and.stars.inverse"
        case .liveActivity: return "iphone.gen3"
        case .welcome: return "paintbrush.fill"
        case .privacy: return "lock.shield.fill"
        case .about: return "info.circle.fill"
        }
    }

    var color: String {
        switch self {
        case .account: return "blue"
        case .run: return "green"
        case .ai: return "purple"
        case .motion: return "pink"
        case .liveActivity: return "orange"
        case .welcome: return "teal"
        case .privacy: return "gray"
        case .about: return "indigo"
        }
    }

    /// Root list cards: [账号 · 运行 · AI] [动画 · 实时活动 · 欢迎区与外观] [隐私与数据 · 关于].
    static let rootGroups: [[SettingsPage]] = [[.account, .run, .ai], [.motion, .liveActivity, .welcome], [.privacy, .about]]
    static let rootTitles = ["常用", "动画与外观", "数据与关于"]
}

/// One setting row: stable id (the stored key it changes, or the row's purpose), its title, page and
/// card (section title on that page).
struct SettingsItem: Equatable {
    let id: String
    let title: String
    let page: SettingsPage
    let section: String
    /// A `FeaturesConfig` switch (drawn by `FeatureToggleRow`).
    let isFeature: Bool
}

enum SettingsLayout {
    // Section titles.
    static let courseSection = "课程"
    static let runSection = "运行"
    static let generalSection = "读秒"
    static let automationSection = "任务点与提交"
    static let answerFlowSection = "答题过程显示"
    static let accountsSection = "账号"
    static let masterSection = "总开关"
    static let pageMotionSection = "页面"
    static let textMotionSection = "文字与数字"
    static let iconMotionSection = "图标与按钮"
    static let coverMotionSection = "课程封面"
    static let hintMotionSection = "提示"
    static let liveSection = "灵动岛与锁屏"
    static let welcomeSection = "欢迎区与外观"
    static let dataSection = "日志与数据"
    static let aboutSection = "关于"

    /// The 动画 page's cards, in order, with their switches (ids of `FeatureCatalog`), plus the two
    /// older animation settings of 欢迎区与外观 (页面入场动画 / 动画速度 / 背景流动) in 页面.
    static let motionSections: [(title: String, ids: [String])] = [
        (masterSection, ["allMotion"]),
        (pageMotionSection, ["pageAnimations", "animationSpeed", "calmMotion", "backgroundFlow", "listCascade", "tabBlur", "zoomTransition", "elasticScroll"]),
        (textMotionSection, ["livelyText", "numberRoll", "countUp"]),
        (iconMotionSection, ["settingsIconMotion", "symbolMotion", "pressBounce", "glassMorph", "progressRing", "haptics"]),
        (coverMotionSection, ["coverFlow", "coverParallax", "shimmer", "celebration"]),
        (hintMotionSection, ["toastBlur"]),
    ]

    /// Every row of every sub-page.
    static let items: [SettingsItem] = {
        var list: [SettingsItem] = []
        func add(_ id: String, _ title: String, _ page: SettingsPage, _ section: String, feature: Bool = false) {
            list.append(SettingsItem(id: id, title: title, page: page, section: section, isFeature: feature))
        }
        func feature(_ id: String, _ page: SettingsPage, _ section: String) {
            let entry = FeatureCatalog.entries.first { $0.id == id }!
            add(id, entry.title, page, section, feature: true)
        }
        // 账号
        add("accounts", "账号列表", .account, accountsSection)
        add("newAccount", "新建账号", .account, accountsSection)
        // 运行
        add("lockSpeed", "视频倍速", .run, courseSection)
        add("switchingCd", "等待时间", .run, courseSection)
        add("muteWebview", "自动静音", .run, courseSection)
        add("oldHome", "使用旧版主页", .run, courseSection)
        add("pageScrollFix", "网页可滚动修复", .run, courseSection)
        feature("studyOverview", .run, courseSection)
        add("keepScreenOn", "运行时保持屏幕常亮", .run, runSection)
        add("backgroundAudio", "后台保活（静音音频 · 实验性）", .run, runSection)
        add("pageKeepAlive", "后台保活（实验性）", .run, runSection)
        feature("mixPlayback", .run, runSection)
        add("skipCountdown", "跳过读秒", .run, generalSection)
        // AI
        add("autoDiscuss", "讨论任务点自动回帖", .ai, automationSection)
        add("keepSpeedOnWatchDuration", "观看时长任务保留倍速", .ai, automationSection)
        add("autoSubmitWork", "作业全部作答后自动提交", .ai, automationSection)
        add("reviewBeforeSubmit", "是否询问我提交", .ai, automationSection)
        add("autoSubmitExam", "考试自动交卷", .ai, automationSection)
        add("promptOnDetectedQuestions", "检测到题目先提示", .ai, automationSection)
        add("answerUnmarkedQuiz", "无任务点标记的测验也作答", .ai, automationSection)
        add("answerOtherTasks", "其他任务点里的题也作答（实验）", .ai, automationSection)
        // 答题过程显示
        for entry in FeatureCatalog.entries(in: .answerFlow) { feature(entry.id, .ai, answerFlowSection) }
        // 动画
        for section in motionSections {
            for id in section.ids {
                switch id {
                case "pageAnimations": add(id, "页面入场动画", .motion, section.title)
                case "animationSpeed": add(id, "动画速度", .motion, section.title)
                case "backgroundFlow": add(id, "背景流动", .motion, section.title)
                default: feature(id, .motion, section.title)
                }
            }
        }
        // 实时活动
        for entry in FeatureCatalog.entries(in: .liveActivity) { feature(entry.id, .liveActivity, liveSection) }
        // 欢迎区与外观
        add("nickname", "称呼", .welcome, welcomeSection)
        add("telegramTabBar", "灵动底栏图标", .welcome, welcomeSection)
        add("tabBarMinimize", "滑动收纳底栏", .welcome, welcomeSection)
        add("courseWebTabBarMinimize", "上滑课程网页时底栏自动收起", .welcome, welcomeSection)
        add("showWelcomeOnLaunch", "进入应用时显示欢迎页", .welcome, welcomeSection)
        add("showWelcomeIntro", "显示「欢迎回来」提示", .welcome, welcomeSection)
        add("welcomeReturn", "回到前台时显示欢迎", .welcome, welcomeSection)
        add("orbSpeed", "欢迎页收拢速度", .welcome, welcomeSection)
        add("background", "背景配色", .welcome, welcomeSection)
        // 隐私与数据
        add("logLevel", "日志级别", .privacy, dataSection)
        add("clearWebData", "清除网页数据", .privacy, dataSection)
        add("factoryReset", "恢复出厂设置", .privacy, dataSection)
        // 关于
        add("guide", "使用说明", .about, aboutSection)
        add("releaseHistory", "版本更新历史", .about, aboutSection)
        add("disclaimer", "免责声明", .about, aboutSection)
        add("version", "版本", .about, aboutSection)
        add("aboutApp", "关于 uXueScript", .about, aboutSection)
        return list
    }()

    static func items(on page: SettingsPage) -> [SettingsItem] { items.filter { $0.page == page } }

    /// Section titles of a page, in order.
    static func sections(on page: SettingsPage) -> [String] {
        var seen: [String] = []
        for item in items(on: page) where !seen.contains(item.section) { seen.append(item.section) }
        return seen
    }

    /// The `FeatureCatalog` switches of one card, in order.
    static func featureIDs(on page: SettingsPage, section: String) -> [String] {
        items.filter { $0.page == page && $0.section == section && $0.isFeature }.map(\.id)
    }

    /// Every stored setting this layout must place (config keys of builds 1–30 + the 1.2 (31) switches).
    /// `answerCache` lives on the AI 设置 tab (with its 清空 button), not in 设置.
    static let storedSettings: [String] = [
        "lockSpeed", "switchingCd", "muteWebview", "oldHome", "pageScrollFix", "keepScreenOn", "backgroundAudio",
        "pageKeepAlive", "skipCountdown", "autoDiscuss", "keepSpeedOnWatchDuration", "autoSubmitWork",
        "reviewBeforeSubmit", "autoSubmitExam", "promptOnDetectedQuestions", "answerUnmarkedQuiz", "answerOtherTasks", "nickname", "pageAnimations", "animationSpeed", "backgroundFlow",
        "telegramTabBar", "tabBarMinimize", "courseWebTabBarMinimize", "showWelcomeOnLaunch", "showWelcomeIntro",
        "welcomeReturn", "orbSpeed", "background", "logLevel",
    ] + FeatureCatalog.entries.map(\.id).filter { $0 != "answerCache" }
}

/// 1.2 (31): short footers of the sub-pages (shown behind 「说明」, tap to expand).
enum SettingsPageFooters {
    static let root = "八大分区 · 一触直达；说明即收即展，点「说明」查看完整解读。"
    static let run = "即时保存 · 下次生效；课程设置自动落盘。"
    static let ai = "提交有序 · 八项开关；模型、接口与答题方式前往「AI 设置」。"
    static let master = "动效总控 · 一键收放；分项保留原选择，减弱动态效果时自动关闭。"
    static let privacy = "数据保留在本机 · 清除需确认；恢复出厂设置需确认两次，无法撤销。"
    static let readCountdown = "读秒可控 · 确认自主；「跳过读秒」默认关闭。"
    static let iconMotion = "进入可见范围即播放 · 每次进入重播；离开屏幕不提前播放。"
}
