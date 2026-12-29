import Foundation

/// Mirrors src-tauri/src/config/llm.rs `LLMProtocol`.
enum LLMProtocol: String, Codable, CaseIterable, Identifiable {
    case openAIChatCompletions = "OpenAIChatCompletions"
    case openAIResponses = "OpenAIResponses"
    case googleGemini = "GoogleGemini"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openAIChatCompletions: return "OpenAI Chat Completions（兼容）"
        case .openAIResponses: return "OpenAI Responses"
        case .googleGemini: return "Google Gemini"
        }
    }
}

/// Mirrors `LLMProvider`. The API key is not part of the persisted JSON; it lives in `KeyStore`
/// (Keychain, else a protected file) under the provider id and is attached when a request is made.
struct LLMProvider: Codable, Equatable {
    var name: String
    var isCustom: Bool
    var proto: LLMProtocol
    var baseUrl: String
    var models: [String]
    var chosenModel: Int?
    var extraBody: JSONBox?
    /// 1.7.5 (81): 仅内置 DeepSeek 使用的实验性联网搜索开关。旧配置缺省为关闭。
    var webSearch: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case name, isCustom, baseUrl, models, chosenModel, extraBody, webSearch
        case proto = "protocol"
    }
}

/// Codable wrapper so the free-form `extraBody` JSON survives config round-trips.
struct JSONBox: Codable, Equatable {
    var value: JSON

    init(_ value: JSON) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try JSONBox.decode(container)
    }

    private static func decode(_ container: SingleValueDecodingContainer) throws -> JSON {
        if container.decodeNil() { return .null }
        if let bool = try? container.decode(Bool.self) { return .bool(bool) }
        if let int = try? container.decode(Int64.self) { return .int(int) }
        if let double = try? container.decode(Double.self) { return .double(double) }
        if let string = try? container.decode(String.self) { return .string(string) }
        if let array = try? container.decode([JSONBox].self) { return .array(array.map { $0.value }) }
        if let dict = try? container.decode([String: JSONBox].self) { return .object(dict.mapValues { $0.value }) }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "JSON 值无效")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case .null: try container.encodeNil()
        case .bool(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .string(let v): try container.encode(v)
        case .array(let items): try container.encode(items.map { JSONBox($0) })
        case .object(let dict): try container.encode(dict.mapValues { JSONBox($0) })
        }
    }
}

/// Mirrors `OptionsConfig` (course options). Decoding follows `#[serde(default)]`: a missing
/// field keeps its default, except `switchingCd`, whose absence means the delay was turned off
/// (a nil optional is not written, like TOML not storing None).
struct OptionsConfig: Codable, Equatable {
    var muteWebview: Bool = true
    var lockSpeed: Double? = nil
    var switchingCd: Double? = 1.0
    /// 1.1 (26), all default OFF and passed to the page scripts with the other course options
    /// (`options` bridge command → injected runtime.js `config`):
    /// 讨论任务点自动回帖 (discuss.js).
    var autoDiscuss: Bool = false
    /// 观看时长任务保留倍速: videos that only require a watch duration keep the 倍速 (tasks.js /
    /// video.js); 「不可倍速」 tasks always play at 1×.
    var keepSpeedOnWatchDuration: Bool = false
    /// 作业全部作答后自动提交 (work.js): only when every question has an answer.
    var autoSubmitWork: Bool = false
    /// 提交前复核: before any automatic submit (chapter quiz, homework) a native review asks first.
    /// 1.3 Beta (39) 「是否询问我提交」 (same key): asks before submitting 作业 etc., never for chapter quizzes
    /// (review.js); default ON — configs written before build 39 are moved to ON once (`submitAskVersion`).
    var reviewBeforeSubmit: Bool = true
    /// 1.3 Beta (39): marks a config that already has the 「是否询问我提交」 default (absent = written before 39).
    var submitAskVersion: Int = 39
    /// 1.3 Beta (39) 「其他任务点里的题也作答（实验）」, default OFF. Not part of the `options` bridge reply (the web
    /// layer is unchanged): the page asks through its log line `[uxs:flags?]` and the app writes
    /// `window.__uxsFlags` back (App/PageFlags.swift). Also shows the 课程 toolbar's 「识别本页题目并作答」.
    var answerOtherTasks: Bool = false
    /// 1.3 Beta (41) 「考试自动交卷」, default OFF. On = submit right after the paper has been filled; off =
    /// ask 「是否提交？」 first (yes submits, no leaves the filled answers on the page). Both the whole-paper
    /// preview and the paged exam flow honour it. Sent to the page through `window.__uxsFlags`.
    var autoSubmitExam: Bool = false
    /// 1.3 Beta (41) 「检测到题目先提示」, default ON. When an Other task point is recognised, ask
    /// 「检测到题目，是否开始作答？」 first; off skips the question and starts right away. Sent through `__uxsFlags`.
    var promptOnDetectedQuestions: Bool = true
    /// 1.2 Beta (29), default OFF: 无任务点标记的章节测验也作答 (upstream issue #72) — tasks.js answers
    /// and submits a chapter quiz that has no task-point marker once, after the marked task points.
    var answerUnmarkedQuiz: Bool = false
    /// 1.7.5 (81): 动态混淆字体本地识别兜底，默认开启；失败自动退回原静态解密。
    var dynamicFontOCR: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        muteWebview = (try? c.decodeIfPresent(Bool.self, forKey: .muteWebview)) ?? true
        lockSpeed = try? c.decodeIfPresent(Double.self, forKey: .lockSpeed)
        switchingCd = try? c.decodeIfPresent(Double.self, forKey: .switchingCd)
        autoDiscuss = (try? c.decodeIfPresent(Bool.self, forKey: .autoDiscuss)) ?? false
        keepSpeedOnWatchDuration = (try? c.decodeIfPresent(Bool.self, forKey: .keepSpeedOnWatchDuration)) ?? false
        autoSubmitWork = (try? c.decodeIfPresent(Bool.self, forKey: .autoSubmitWork)) ?? false
        // 1.3 Beta (39): a config from before build 39 gets the new default (ask = on) once.
        let askVersion = try? c.decodeIfPresent(Int.self, forKey: .submitAskVersion)
        if askVersion == nil {
            reviewBeforeSubmit = true
        } else {
            reviewBeforeSubmit = (try? c.decodeIfPresent(Bool.self, forKey: .reviewBeforeSubmit)) ?? true
        }
        submitAskVersion = 39
        answerUnmarkedQuiz = (try? c.decodeIfPresent(Bool.self, forKey: .answerUnmarkedQuiz)) ?? false
        answerOtherTasks = (try? c.decodeIfPresent(Bool.self, forKey: .answerOtherTasks)) ?? false
        autoSubmitExam = (try? c.decodeIfPresent(Bool.self, forKey: .autoSubmitExam)) ?? false
        promptOnDetectedQuestions = (try? c.decodeIfPresent(Bool.self, forKey: .promptOnDetectedQuestions)) ?? true
        dynamicFontOCR = (try? c.decodeIfPresent(Bool.self, forKey: .dynamicFontOCR)) ?? true
    }
}

/// Mirrors `GeneralConfig`; label language and theme are desktop-only and dropped.
/// Missing fields keep their defaults; concurrency and batch size are non-zero like `NonZeroU32`.
struct GeneralConfig: Codable, Equatable {
    var oldHome: Bool = false
    /// Upstream v2.6.0 `skip_countdown` 「跳过读秒」: course confirms open with their confirm button
    /// enabled at once (no reading countdown); the user still has to choose. Default off.
    var skipCountdown: Bool = false
    var concurrency: Int = 10
    var batchSize: Int = 5

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = GeneralConfig()
        oldHome = (try? c.decodeIfPresent(Bool.self, forKey: .oldHome)) ?? defaults.oldHome
        skipCountdown = (try? c.decodeIfPresent(Bool.self, forKey: .skipCountdown)) ?? defaults.skipCountdown
        let concurrency = (try? c.decodeIfPresent(Int.self, forKey: .concurrency)) ?? defaults.concurrency
        self.concurrency = concurrency > 0 ? concurrency : defaults.concurrency
        let batchSize = (try? c.decodeIfPresent(Int.self, forKey: .batchSize)) ?? defaults.batchSize
        self.batchSize = batchSize > 0 ? batchSize : defaults.batchSize
    }
}

struct AccountTab: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    /// 备注 shown on the welcome area instead of 「账号 N」 (optional, iOS only).
    var note: String? = nil
}

/// 欢迎区 settings (iOS only).
struct WelcomeConfig: Codable, Equatable {
    /// 称呼 added to the greeting; blank = no name.
    var nickname: String = ""
    /// 「页面入场动画」: rows float in one by one on the welcome area and the non-web pages.
    var pageAnimations: Bool = true
    /// 「动画速度」 of the entrances: 快 / 标准 / 柔和 (build 12; missing or unknown → 标准).
    var animationSpeed: AnimationSpeed = .standard
    /// 1.7 Beta 5: 「欢迎页收拢速度」 of the welcome swipe — 更快 / 标准 / 更慢 (default 标准).
    var orbSpeed: WelcomeOrbSpeed = .standard
    /// 「背景配色」 of the welcome area and the non-web pages (build 12; missing or unknown → 随时间).
    var background: BackgroundPreset = .timeOfDay
    /// Build 19: colours / accent / text of 「自定义」 (used when `background` is `.custom`).
    var customTheme = CustomTheme()
    /// Build 21: 「背景流动」 — the background mesh drifts slowly on the page in front (default on).
    var backgroundFlow: Bool = true
    /// 1.2 Beta (29): 「滑动收纳底栏」 — the workspace tab bar minimises on scroll down (iOS 26
    /// `tabBarMinimizeBehavior(.onScrollDown)` on the outer TabView only; default on).
    var tabBarMinimize: Bool = true
    /// 1.3 Beta (41) 「上滑课程网页时底栏自动收起」 — default on; applies the system
    /// `tabBarMinimizeBehavior(.onScrollDown)` while the 课程 tab is selected. No custom gesture or web-view
    /// scroll observation is added; if the system does not apply it to the WKWebView, it is left as is.
    var courseWebTabBarMinimize: Bool = true
    /// 1.3 Beta (38): 「灵动底栏图标」 (was 「Telegram 式底栏」 in 1.3 Beta (37); key kept) — the system tab bar's
    /// images are our part icons and play a clip on every tap (UI/AnimatedTabIcons.swift). Default on; off =
    /// the native SF Symbol images exactly as in 1.2 (36).
    var telegramTabBar: Bool = true
    /// 1.2 Beta (30): 「回到前台时显示欢迎」 — how long in the background before the 欢迎回来 page shows
    /// again (default 3 分钟 = the earlier fixed rule; 不显示 = never).
    var welcomeReturn: WelcomeReturn = .standard
    /// 1.3 Beta (45): 「进入应用时显示欢迎页」 — cold launch opens on the welcome page (default on).
    /// Off = cold launch goes straight to the workspace.
    var showWelcomeOnLaunch: Bool = true
    /// 1.3 Beta (45): 「显示「欢迎回来」提示」 — plays the intro phase when the welcome page appears
    /// (default on). Only available while `showWelcomeOnLaunch` is on; turning the welcome page off
    /// also turns this off, so the prompt can never exist without the welcome page.
    var showWelcomeIntro: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nickname = (try? c.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        pageAnimations = (try? c.decodeIfPresent(Bool.self, forKey: .pageAnimations)) ?? true
        animationSpeed = (try? c.decodeIfPresent(AnimationSpeed.self, forKey: .animationSpeed)) ?? .standard
        orbSpeed = (try? c.decodeIfPresent(WelcomeOrbSpeed.self, forKey: .orbSpeed)) ?? .standard
        background = (try? c.decodeIfPresent(BackgroundPreset.self, forKey: .background)) ?? .timeOfDay
        customTheme = (try? c.decodeIfPresent(CustomTheme.self, forKey: .customTheme)) ?? CustomTheme()
        backgroundFlow = (try? c.decodeIfPresent(Bool.self, forKey: .backgroundFlow)) ?? true
        tabBarMinimize = (try? c.decodeIfPresent(Bool.self, forKey: .tabBarMinimize)) ?? true
        courseWebTabBarMinimize = (try? c.decodeIfPresent(Bool.self, forKey: .courseWebTabBarMinimize)) ?? true
        telegramTabBar = (try? c.decodeIfPresent(Bool.self, forKey: .telegramTabBar)) ?? true
        welcomeReturn = (try? c.decodeIfPresent(WelcomeReturn.self, forKey: .welcomeReturn)) ?? .standard
        showWelcomeOnLaunch = (try? c.decodeIfPresent(Bool.self, forKey: .showWelcomeOnLaunch)) ?? true
        showWelcomeIntro = (try? c.decodeIfPresent(Bool.self, forKey: .showWelcomeIntro)) ?? true
    }
}

struct TabsConfig: Codable, Equatable {
    var active: UUID
    var items: [AccountTab]

    static func makeDefault() -> TabsConfig {
        let id = UUID()
        return TabsConfig(active: id, items: [AccountTab(id: id, name: "账号 1")])
    }
}

/// iOS-only runtime preferences (no desktop equivalent: screen idle and background audio).
struct DeviceConfig: Codable, Equatable {
    var keepScreenOn: Bool = true
    var backgroundAudio: Bool = true
    /// 后台保活（实验）: inaudible AudioContext in the course page + course media unmuted at 1%.
    var pageKeepAlive: Bool = true
    // 1.2 Beta (30) HARD RULE: the app sends no notifications at all — build 25's 「运行完成通知」
    // (`runNotification`) is gone; an old config's key is simply ignored.
    /// Build 25: 「网页可滚动修复」 — a small separate user script that lets locked-height course page
    /// containers / iframes scroll (default on; applies to course pages created after the change).
    var pageScrollFix: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keepScreenOn = (try? c.decodeIfPresent(Bool.self, forKey: .keepScreenOn)) ?? true
        backgroundAudio = (try? c.decodeIfPresent(Bool.self, forKey: .backgroundAudio)) ?? true
        pageKeepAlive = (try? c.decodeIfPresent(Bool.self, forKey: .pageKeepAlive)) ?? true
        pageScrollFix = (try? c.decodeIfPresent(Bool.self, forKey: .pageScrollFix)) ?? true
    }
}

/// Decodes a dictionary entry by entry so one malformed provider does not discard the others.
private struct LossyProviders: Decodable {
    var providers: [String: LLMProvider] = [:]
    var dropped: [String] = []

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        for key in c.allKeys {
            if let provider = try? c.decode(LLMProvider.self, forKey: key) {
                providers[key.stringValue] = provider
            } else {
                dropped.append(key.stringValue)
            }
        }
    }
}

struct AppConfigData: Codable {
    var version: String
    var tabs: TabsConfig
    var logLevel: String
    var options: OptionsConfig
    var general: GeneralConfig
    var device: DeviceConfig
    var welcome: WelcomeConfig = WelcomeConfig()
    /// 1.2 Beta (30): the switches of this build (Welcome/Features.swift).
    var features: FeaturesConfig = FeaturesConfig()
    var activeProvider: String
    var providers: [String: LLMProvider]

    enum CodingKeys: String, CodingKey {
        case version, tabs, logLevel, options, general, device, welcome, features, activeProvider, providers
    }

    init(version: String, tabs: TabsConfig, logLevel: String, options: OptionsConfig, general: GeneralConfig,
         device: DeviceConfig, activeProvider: String, providers: [String: LLMProvider]) {
        self.version = version
        self.tabs = tabs
        self.logLevel = logLevel
        self.options = options
        self.general = general
        self.device = device
        self.activeProvider = activeProvider
        self.providers = providers
    }

    /// Missing fields fall back to defaults like `#[serde(default)]`. A field that is present but
    /// malformed is recorded in `decodeIssues` instead of being silently replaced, so the store can
    /// pause saving (like a TOML parse error on desktop) rather than overwrite saved accounts or
    /// custom providers with defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppConfigData.makeDefault()
        var issues: [String] = []
        func field<T: Decodable>(_ type: T.Type, _ key: CodingKeys, _ fallback: T) -> T {
            guard c.contains(key) else { return fallback }
            do {
                return try c.decodeIfPresent(type, forKey: key) ?? fallback
            } catch {
                issues.append(key.rawValue)
                return fallback
            }
        }
        version = field(String.self, .version, "")
        tabs = field(TabsConfig.self, .tabs, defaults.tabs)
        logLevel = field(String.self, .logLevel, defaults.logLevel)
        options = field(OptionsConfig.self, .options, defaults.options)
        general = field(GeneralConfig.self, .general, defaults.general)
        device = field(DeviceConfig.self, .device, defaults.device)
        welcome = field(WelcomeConfig.self, .welcome, defaults.welcome)
        features = field(FeaturesConfig.self, .features, defaults.features)
        activeProvider = field(String.self, .activeProvider, defaults.activeProvider)
        if c.contains(.providers) {
            if let lossy = try? c.decode(LossyProviders.self, forKey: .providers) {
                providers = lossy.providers
                issues += lossy.dropped.map { "providers.\($0)" }
            } else {
                providers = defaults.providers
                issues.append(CodingKeys.providers.rawValue)
            }
        } else {
            providers = defaults.providers
        }
        decodeIssues = issues
    }

    /// Fields that were present but could not be decoded (not persisted).
    var decodeIssues: [String] = []

    static func defaultProviders() -> [String: LLMProvider] {
        guard let url = Resources.url("Data/providers.default.json"),
              let data = try? Data(contentsOf: url),
              let providers = try? JSONDecoder().decode([String: LLMProvider].self, from: data)
        else {
            logError("默认的服务商预设文件（providers.default.json）解析不了")
            return [:]
        }
        return providers
    }

    static func makeDefault() -> AppConfigData {
        AppConfigData(
            version: AppInfo.coreVersion,
            tabs: TabsConfig.makeDefault(),
            logLevel: "INFO",
            options: OptionsConfig(),
            general: GeneralConfig(),
            device: DeviceConfig(),
            activeProvider: "bigmodel",
            providers: defaultProviders()
        )
    }
}

enum AppInfo {
    /// The iOS app's own version (CFBundleShortVersionString, app + Live Activity): always 1.0
    /// (build 17). Shown in the UI only.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }
    /// 1.2 Beta (27): what the app shows wherever it names its version, e.g. 「1.2 Beta (27)」
    /// (CFBundleShortVersionString stays numeric, "1.2"). See `ReleaseHistory.displayVersion`.
    static var displayVersion: String {
        ReleaseHistory.displayVersion(marketing: version, build: build)
    }
    /// Build 26: short hash of the commit CI built this app from (Info.plist `UXSBuildCommit`, set
    /// from `git rev-parse --short=7 HEAD` by the workflow); empty in a local build.
    static var buildCommit: String {
        (Bundle.main.object(forInfoDictionaryKey: "UXSBuildCommit") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Version of the shared uXueScript scripts / config / provider presets this port is built from
    /// (upstream unraous/uxuescript v2.6.1 (928f780) since 1.3 Beta (38): its injected-script changes; v2.6.0 since build 25;
    /// v2.5.12 before; = config/build.json, CI-checked). Kept separate from the app version (build 17): the
    /// config file's `version` (built-in provider refresh on change) and the LLM User-Agent stay on
    /// the upstream version, exactly as before the app moved to 1.0.
    static let coreVersion = "2.6.1"
    static let homepage = "https://github.com/unraous/uxuescript"
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"
}

enum Resources {
    static func url(_ relative: String) -> URL? {
        guard let base = Bundle.main.resourceURL else { return nil }
        let url = base.appendingPathComponent("Bundled").appendingPathComponent(relative)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func text(_ relative: String) -> String? {
        guard let url = url(relative) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

enum ConfigStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("uXueScript", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    /// Port of `Config::parse`: fills in missing built-in providers, and on a version change
    /// refreshes built-in model presets while keeping the selected model by name.
    static func load() -> (AppConfigData, String?) {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (AppConfigData.makeDefault(), nil)
        }
        do {
            let data = try Data(contentsOf: url)
            var config = try JSONDecoder().decode(AppConfigData.self, from: data)
            let versionChanged = config.version != AppInfo.coreVersion
            for (id, preset) in AppConfigData.defaultProviders() {
                guard var provider = config.providers[id] else {
                    config.providers[id] = preset
                    continue
                }
                if versionChanged && !provider.isCustom {
                    let selected = provider.chosenModel.flatMap { index in
                        index >= 0 && index < provider.models.count ? provider.models[index] : nil
                    }
                    provider.chosenModel = selected.flatMap { preset.models.firstIndex(of: $0) } ?? preset.chosenModel
                    provider.models = preset.models
                    config.providers[id] = provider
                }
            }
            // startup_order: no duplicate ids; an unknown active tab falls back to the first one
            // instead of discarding every saved account.
            var seen = Set<UUID>()
            config.tabs.items = config.tabs.items.filter { seen.insert($0.id).inserted }
            if config.tabs.items.isEmpty {
                config.tabs = TabsConfig.makeDefault()
            } else if !config.tabs.items.contains(where: { $0.id == config.tabs.active }) {
                config.tabs.active = config.tabs.items[0].id
            }
            config.version = AppInfo.coreVersion
            if !config.decodeIssues.isEmpty {
                return (config, "config.json 中的 \(config.decodeIssues.joined(separator: "、")) 无法解析，本次运行已用默认值代替且暂停保存，请修复后重启")
            }
            return (config, nil)
        } catch {
            return (AppConfigData.makeDefault(), "config.json 解析失败，这次先用默认配置，保存也先暂停了；修好后再重启")
        }
    }

    static func save(_ config: AppConfigData) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: .atomic)
    }
}
