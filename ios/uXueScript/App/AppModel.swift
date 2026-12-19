import Foundation
import SwiftUI
import UIKit
import WebKit

struct ProviderItem: Identifiable {
    let id: String
    let provider: LLMProvider
}

enum AppTab: Hashable {
    case course, progress, ai, settings, logs
}

/// Host state: configuration (commands/config*), accounts (commands/tabs + course_views),
/// and the iOS lifecycle pieces (screen idle, background audio).
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var config: AppConfigData
    @Published private(set) var sessions: [UUID: AccountSession] = [:]
    @Published var selectedTab: AppTab = .course
    @Published private(set) var solving = 0
    /// Any account 运行中 (same signal as the Live Activity); drives the welcome area.
    @Published private(set) var anyRunning = false
    let loadWarning: String?

    static let accountLimit = 10

    private init() {
        let (config, warning) = ConfigStore.load()
        self.config = config
        self.loadWarning = warning
        AppLog.shared.setMinimumLevel(config.logLevel)
        if let warning { logWarn(warning) }
        logInfo("uXueScript iOS \(AppInfo.version) 启动，恢复 \(config.tabs.items.count) 个账号")
        // Build 13 (课程 tap crash): the web views below must be created after UIApplicationMain
        // (see UXSApp.init). Diagnostic only, logged in 日志 → 网页.
        if !Self.uiApplicationExists() {
            AppLog.shared.log(.warn, "网页视图在 UIApplication 启动前创建（手势环境未就绪，点击可能崩溃）", target: "webview")
        } else {
            AppLog.shared.log(.info, "网页视图创建于 UIApplication 启动之后（手势环境就绪）", target: "webview")
        }
        for tab in config.tabs.items {
            sessions[tab.id] = AccountSession(id: tab.id, app: self)
        }
        // Build 14: NO view-hierarchy work here (no WebStage.sync / park / window access). Build 13
        // parked the web stage in the window from this initializer, which ran inside the first
        // SwiftUI update: inserting into the window re-entered that update (safe area → status bar
        // → SwiftUI preferences → UXSApp.body → AppModel.shared) and crashed on launch with
        // "dispatch_once … trying to lock recursively". The stage is put in the window by
        // `attachWebStage()` once the window exists (RootView.onAppear, next run-loop turn).
        if !Self.bootstrapping {
            AppLog.shared.log(.warn, "AppModel 未经启动引导创建（应由 AppDelegate 在启动完成时创建）", target: "webview")
        }
        // Live Activity: remembers the model; activities left over from an earlier launch
        // (crash / force quit) are ended now.
        RunActivityController.shared.attach(self)
    }

    /// Whether UIApplicationMain has created the UIApplication yet (`+[UIApplication
    /// sharedApplication]` is nil before it; `UIApplication.shared` would trap in Swift).
    private static func uiApplicationExists() -> Bool {
        let selector = NSSelectorFromString("sharedApplication")
        guard let method = class_getClassMethod(UIApplication.self, selector) else { return true }
        typealias Getter = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let getter = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        return getter(UIApplication.self, selector) != nil
    }

    // MARK: Launch order (build 14)

    /// True only while `bootstrap()` creates the model (diagnostic: anything else creating it first
    /// is logged).
    private static var bootstrapping = false
    private static var launch = LaunchGate()

    /// Creates the model exactly once, from `AppDelegate.application(_:didFinishLaunchingWithOptions:)`:
    /// after UIApplicationMain (gesture environment ready) and outside any SwiftUI body evaluation.
    /// No views are put in a window here.
    static func bootstrap() {
        guard launch.bootstrap() else { return }
        bootstrapping = true
        _ = shared
        bootstrapping = false
    }

    /// Puts the web stage (every account's WKWebView) in the window and schedules the launch
    /// preload. Called from RootView.onAppear, one run-loop turn later (outside the SwiftUI update),
    /// once the window exists. Idempotent.
    func attachWebStage() {
        guard Self.launch.attachStage(windowReady: WebStage.keyWindow() != nil) else {
            if !Self.launch.stageAttached {
                // No window yet: try again next turn.
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.attachWebStage() }
                }
            }
            return
        }
        WebStage.shared.sync(order: config.tabs.items.map { $0.id }, active: config.tabs.active, sessions: sessions)
        // First loads wait until the web stage is in the window with a real size: loading into a
        // zero-sized, window-less WKWebView left 学习通's home page laid out wrongly until 回主页
        // (see NOTES.md, build 8).
        let initial = config.tabs.items.map { $0.id }
        WebStage.shared.whenInWindow { [weak self] _ in
            // Build 12: not while the 「欢迎回来」 intro animates (starting the WebContent processes
            // and laying the web views out cost main-thread time that froze the intro for a frame).
            LayerModel.shared.whenIntroIdle { [weak self] in
                guard let self else { return }
                self.preloadHome(initial)
                Task { await self.cleanupDataStores() }
            }
        }
    }

    /// Launch preload: every account loads its 学习通 home (what 回主页 does), behind the welcome area.
    private func preloadHome(_ initial: [UUID]) {
        // Preload: every account loads its 学习通 home now (what 回主页 does), behind the welcome
        // area, so 课程 already shows it when entered.
        WebStage.shared.relayout()
        for id in initial {
            guard let session = sessions[id] else { continue }
            AppLog.shared.log(.info, "[\(session.accountName)] 启动预加载主页（\(WebStage.describe(session.webView))）", target: "webview")
            let started = Date()
            session.onNextFinish = { [weak self, weak session] in
                guard let self, let session else { return }
                self.preloadFinished(session, seconds: Date().timeIntervalSince(started))
            }
            courseGoHome(session)
        }
    }

    // MARK: Persistence

    func save() {
        if let loadWarning {
            logError("\(loadWarning)：未保存")
            return
        }
        do {
            try ConfigStore.save(config)
        } catch {
            logError("保存配置失败: \(error.localizedDescription)")
        }
    }

    private func mutate(_ change: (inout AppConfigData) -> Void) {
        var copy = config
        change(&copy)
        config = copy
        save()
    }

    // MARK: Accounts

    var homeURL: URL {
        URL(string: config.general.oldHome ? "https://i.mooc.chaoxing.com/" : "https://i.chaoxing.com/")!
    }

    var activeSession: AccountSession? { sessions[config.tabs.active] }

    var accounts: [AccountTab] { config.tabs.items }

    func isActive(_ id: UUID) -> Bool { config.tabs.active == id }

    func select(_ id: UUID) {
        guard sessions[id] != nil, config.tabs.active != id else { return }
        mutate { $0.tabs.active = id }
        WebStage.shared.sync(order: config.tabs.items.map { $0.id }, active: id, sessions: sessions)
        objectWillChange.send()
        // The Live Activity shows the selected account when it runs.
        RunActivityController.shared.refresh()
    }

    /// Lowest unused "账号 N", like the desktop tab strip (TheAccordionTabs addTab).
    func nextAccountName() -> String {
        let names = Set(config.tabs.items.map { $0.name })
        var serial = 1
        while names.contains("账号 \(serial)") { serial += 1 }
        return "账号 \(serial)"
    }

    func openAccount(name: String) throws {
        guard config.tabs.items.count < Self.accountLimit else {
            throw QuizError("最多打开 \(Self.accountLimit) 个标签页")
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let id = UUID()
        let session = AccountSession(id: id, app: self)
        sessions[id] = session
        mutate {
            $0.tabs.items.append(AccountTab(id: id, name: trimmed.isEmpty ? nextAccountName() : trimmed))
            $0.tabs.active = id
        }
        WebStage.shared.sync(order: config.tabs.items.map { $0.id }, active: id, sessions: sessions)
        session.load(homeURL)
        autoHomed.insert(id)
        logInfo("已新建账号 [\(id)]，当前共 \(config.tabs.items.count) 个账号")
    }

    func rename(_ id: UUID, to name: String) {
        mutate { config in
            if let index = config.tabs.items.firstIndex(where: { $0.id == id }) {
                config.tabs.items[index].name = name
            }
        }
        logInfo("已更新账号 [\(id)] 的标签名称")
    }

    /// 备注 shown on the welcome area (blank = 「账号 N」).
    func setNote(_ id: UUID, to note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { config in
            if let index = config.tabs.items.firstIndex(where: { $0.id == id }) {
                config.tabs.items[index].note = trimmed.isEmpty ? nil : trimmed
            }
        }
    }

    /// 1-based position in the account list.
    func accountNumber(_ id: UUID) -> Int {
        (config.tabs.items.firstIndex(where: { $0.id == id }) ?? 0) + 1
    }

    /// Welcome-area label: the user's 备注, else 「账号 N」 by position. Never anything read from
    /// the 学习通 page (privacy).
    func displayLabel(for id: UUID) -> String {
        if let note = config.tabs.items.first(where: { $0.id == id })?.note?
            .trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return note
        }
        return "账号 \(accountNumber(id))"
    }

    func setWelcome(_ welcome: WelcomeConfig) {
        mutate { $0.welcome = welcome }
    }

    var keepAliveEnabled: Bool { config.device.pageKeepAlive || config.device.backgroundAudio }

    // MARK: 课程 page: 回主页, preload at launch, auto 回主页 on first show, blank check (builds 10/12)

    /// The 课程 toolbar's house button (「回主页」). Every automatic 回主页 calls exactly this
    /// function too (same session, same web view, main actor), so it does what the button does.
    func courseGoHome(_ session: AccountSession) {
        session.goHome(homeURL)
    }

    /// Accounts that already got this launch's automatic 回主页 on their first visible 课程 page
    /// (accounts created / reset during this launch load their home anyway and are added here).
    private var autoHomed: Set<UUID> = []


    /// Accounts whose blank check waits for the current load to end.
    private var pendingBlankCheck: [UUID: Bool] = [:]
    /// Automatic 回主页 repairs per account this launch (capped, so a page that is blank for a
    /// real reason — offline — never loops).
    private var blankRepairs: [UUID: Int] = [:]
    private static let blankRepairLimit = 3
    /// Bumped on every show of the 课程 tab: a check scheduled for an earlier show is dropped.
    private var showGeneration = 0

    /// The 课程 tab of `session` is what the user sees right now.
    private func courseVisible(_ session: AccountSession) -> Bool {
        LayerModel.shared.layer == .workspace && selectedTab == .course && activeSession === session
            && UIApplication.shared.applicationState != .background
    }

    /// Called whenever the 课程 tab may have become visible (layer, tab, account changed, back in the
    /// foreground). Lays the web view out again and checks that the page is not blank; a blank page
    /// gets 回主页 once (never while that account is 运行中). It no longer reloads a good page.
    func webTabMaybeShown(layer: AppLayer) {
        guard layer == .workspace, selectedTab == .course, let session = activeSession else { return }
        showGeneration += 1
        let webView = session.webView
        WebStage.shared.relayout()
        AppLog.shared.log(.info, "[\(session.accountName)] 显示课程页（\(WebStage.describe(webView))；\(session.isLoading ? "仍在加载" : "已加载")：\(Self.shortURL(webView.url))）", target: "webview")
        if !autoHomed.contains(session.id) {
            autoHomed.insert(session.id)
            scheduleAutoHome(session, attempt: 0)
            return
        }
        if session.isLoading {
            pendingBlankCheck[session.id] = true
        } else {
            scheduleBlankCheck(session, after: 0.35, mayRepair: true)
        }
    }

    /// Build 12: the first time each account's 课程 page is really on screen this launch, press
    /// 「回主页」 for the user — the toolbar button's own function (`courseGoHome`), once the web view
    /// is in the window with a non-zero size (waits up to ~1 s for that), on the main actor. Skipped
    /// (logged) while that account is 运行中 or has an open confirm, since 回主页 would stop the run.
    private func scheduleAutoHome(_ session: AccountSession, attempt: Int) {
        let generation = showGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0.25 : 0.2)) { [weak self, weak session] in
            MainActor.assumeIsolated {
                guard let self, let session else { return }
                let name = session.accountName
                guard generation == self.showGeneration, self.courseVisible(session) else {
                    // Left 课程 before it fired: try again on the next show.
                    self.autoHomed.remove(session.id)
                    AppLog.shared.log(.info, "[\(name)] 自动回主页：课程页已不在最前，下次显示时再执行", target: "webview")
                    return
                }
                WebStage.shared.relayout()
                let webView = session.webView
                let size = webView.bounds.size
                if (webView.window == nil || size.width < 1 || size.height < 1) && attempt < 5 {
                    self.scheduleAutoHome(session, attempt: attempt + 1)
                    return
                }
                if session.liveSnapshot.running || session.prompt?.isOpen == true {
                    AppLog.shared.log(.info, "[\(name)] 首次显示课程页：账号运行中或有确认框，跳过自动回主页（\(WebStage.describe(webView))）", target: "webview")
                    if session.isLoading {
                        self.pendingBlankCheck[session.id] = true
                    } else {
                        self.scheduleBlankCheck(session, after: 0.35, mayRepair: true)
                    }
                    return
                }
                AppLog.shared.log(.info, "[\(name)] 首次显示课程页，自动回主页（与工具栏「回主页」按钮相同；本次启动只做一次；\(WebStage.describe(webView))，之前：\(Self.shortURL(webView.url))）", target: "webview")
                self.courseGoHome(session)
                // Check once when that load ends, without another automatic repair.
                self.pendingBlankCheck[session.id] = false
            }
        }
    }

    /// A load of `session` ended (finished or failed).
    func pageLoadEnded(_ session: AccountSession) {
        guard let mayRepair = pendingBlankCheck.removeValue(forKey: session.id) else { return }
        scheduleBlankCheck(session, after: 0.35, mayRepair: mayRepair)
    }

    private func scheduleBlankCheck(_ session: AccountSession, after delay: TimeInterval, mayRepair: Bool, repainted: Bool = false) {
        let generation = showGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak session] in
            MainActor.assumeIsolated {
                guard let self, let session, generation == self.showGeneration, self.courseVisible(session) else { return }
                self.runBlankCheck(session, mayRepair: mayRepair, repainted: repainted)
            }
        }
    }

    private func runBlankCheck(_ session: AccountSession, mayRepair: Bool, repainted: Bool) {
        if session.isLoading {
            pendingBlankCheck[session.id] = mayRepair
            return
        }
        let generation = showGeneration
        session.measurePage { [weak self, weak session] metrics in
            guard let self, let session, generation == self.showGeneration, self.courseVisible(session) else { return }
            let name = session.accountName
            let summary = Self.describe(metrics)
            switch metrics.verdict {
            case .ok:
                AppLog.shared.log(.info, "[\(name)] 课程页检查：正常（\(summary)）", target: "webview")
            case .notPainted where !repainted:
                AppLog.shared.log(.warn, "[\(name)] 课程页检查：页面有内容但屏幕上是一片空白（\(summary)），重新布局网页视图后再查", target: "webview")
                WebStage.shared.repaint(session.webView)
                self.scheduleBlankCheck(session, after: 0.6, mayRepair: mayRepair, repainted: true)
            case .emptyDocument, .notPainted:
                self.repairBlank(session, summary: summary, mayRepair: mayRepair)
            }
        }
    }

    private func repairBlank(_ session: AccountSession, summary: String, mayRepair: Bool) {
        let name = session.accountName
        if session.liveSnapshot.running || session.prompt?.isOpen == true {
            AppLog.shared.log(.info, "[\(name)] 课程页检查：空白（\(summary)），但账号运行中，不自动回主页", target: "webview")
            return
        }
        let used = blankRepairs[session.id, default: 0]
        guard mayRepair, used < Self.blankRepairLimit else {
            AppLog.shared.log(.warn, "[\(name)] 课程页检查：仍为空白（\(summary)），本次不再自动回主页（已自动 \(used) 次）；可点「回主页」或「刷新」", target: "webview")
            return
        }
        blankRepairs[session.id] = used + 1
        AppLog.shared.log(.warn, "[\(name)] 课程页检查：空白（\(summary)），自动回主页（与「回主页」按钮相同；本次启动第 \(used + 1) 次）", target: "webview")
        courseGoHome(session)
        // Check once more when that load ends, without another repair.
        pendingBlankCheck[session.id] = false
    }

    /// The launch preload finished. Build 9 followed it with a second, automatic 回主页 while the
    /// welcome was in front; that reload doubled the time until the page was ready, so whoever
    /// entered 课程 within a few seconds landed on a reloading (white) document. Build 10 loads
    /// once and only records the result; the blank check repairs a page that really is blank.
    private func preloadFinished(_ session: AccountSession, seconds: TimeInterval) {
        session.measurePage { metrics in
            AppLog.shared.log(.info, "[\(session.accountName)] 启动预加载完成（\(String(format: "%.1f", seconds)) 秒；\(Self.describe(metrics))）", target: "webview")
        }
    }

    static func shortURL(_ url: URL?) -> String {
        guard let url else { return "无地址" }
        if url.absoluteString == "about:blank" { return "about:blank" }
        return (url.host ?? "") + url.path
    }

    static func describe(_ metrics: PageMetrics) -> String {
        var parts = ["地址 \(shortURL(metrics.url.flatMap(URL.init(string:))))"]
        if metrics.scriptFailed {
            parts.append("页面脚本无响应")
        } else {
            parts.append("文字 \(metrics.text)、图片 \(metrics.images)、框架 \(metrics.frames)、媒体 \(metrics.media)、\(metrics.readyState)")
        }
        if metrics.lastLoadFailed { parts.append("上次加载失败") }
        if let share = metrics.uniformShare {
            parts.append("屏幕单色占比 \(String(format: "%.1f", share * 100))%")
        } else {
            parts.append("屏幕未采样")
        }
        return parts.joined(separator: "，")
    }

    /// Closing the active account selects its right neighbour, else the left one.
    func close(_ id: UUID) throws {
        guard let index = config.tabs.items.firstIndex(where: { $0.id == id }) else {
            throw QuizError("标签页 [\(id)] 未登记")
        }
        guard config.tabs.items.count > 1 else { throw QuizError("不能关闭最后一个标签页") }
        let next: UUID
        if config.tabs.items[index].id != config.tabs.active {
            next = config.tabs.active
        } else if index + 1 < config.tabs.items.count {
            next = config.tabs.items[index + 1].id
        } else {
            next = config.tabs.items[index - 1].id
        }
        let session = sessions.removeValue(forKey: id)
        DailyStatsStore.shared.remove(id)
        studyMarks[id] = nil
        session?.stopPageKeepAlive(reason: "账号已关闭")
        session?.cancelPrompt()
        session?.webView.stopLoading()
        session?.webView.removeFromSuperview()
        mutate {
            $0.tabs.items.remove(at: index)
            $0.tabs.active = next
        }
        WebStage.shared.sync(order: config.tabs.items.map { $0.id }, active: next, sessions: sessions)
        refreshRunningState()
        logInfo("已关闭账号 [\(id)]，剩余 \(config.tabs.items.count) 个账号，当前选中账号 [\(next)]")
        Task {
            // WebKit can keep the store busy briefly after the view goes away.
            for delay in [0, 300, 1000] {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
                do {
                    try await WKWebsiteDataStore.remove(forIdentifier: id)
                    return
                } catch {
                    if delay == 1000 { logWarn("[profiles] [\(id)] 清理失败: \(error.localizedDescription)") }
                }
            }
        }
    }

    /// Removes data stores of accounts that are no longer configured (save_on_exit cleanup).
    private func cleanupDataStores() async {
        guard loadWarning == nil else { return }
        let all: [UUID] = await withCheckedContinuation { (continuation: CheckedContinuation<[UUID], Never>) in
            WKWebsiteDataStore.fetchAllDataStoreIdentifiers { ids in
                continuation.resume(returning: ids)
            }
        }
        // Read the live account list after the fetch: an account opened meanwhile must be kept.
        let keep = Set(config.tabs.items.map { $0.id }).union(sessions.keys)
        var removed = 0
        for id in all where !keep.contains(id) && sessions[id] == nil {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                removed += 1
            } catch {
                logWarn("[profiles] [\(id)] 清理失败: \(error.localizedDescription)")
            }
        }
        logInfo("[profiles] 配置账号 \(keep.count)，已清理 \(removed)")
    }

    /// `clear_webview_data` (factory = false) and `factory_reset` (factory = true).
    func reset(factory: Bool) async throws {
        // Desktop `Config::reset` refuses to write while saving is paused; do not delete the
        // accounts' data when the new account list cannot be saved.
        if let loadWarning { throw QuizError(loadWarning) }
        let old = sessions
        for session in old.values {
            session.cancelPrompt()
            session.webView.stopLoading()
            session.webView.removeFromSuperview()
        }
        sessions = [:]
        studyMarks = [:]
        DailyStatsStore.shared.removeAll()
        let tabs = TabsConfig.makeDefault()
        if factory {
            var fresh = AppConfigData.makeDefault()
            fresh.tabs = tabs
            config = fresh
            KeyStore.removeAll()
            AppLog.shared.setMinimumLevel(fresh.logLevel)
        } else {
            var copy = config
            copy.tabs = tabs
            config = copy
        }
        save()
        let id = tabs.active
        let session = AccountSession(id: id, app: self)
        sessions[id] = session
        WebStage.shared.sync(order: [id], active: id, sessions: sessions)
        session.load(homeURL)
        autoHomed.insert(id)
        // Defer removal until the old web views are released.
        try? await Task.sleep(nanoseconds: 500_000_000)
        for oldID in old.keys {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: oldID)
            } catch {
                logWarn("[profiles] [\(oldID)] 清理失败: \(error.localizedDescription)")
            }
        }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: Date(timeIntervalSince1970: 0))
        refreshRunningState()
        logInfo(factory ? "已恢复出厂设置" : "已清除网页数据")
    }

    // MARK: Options (commands/config.rs)

    func setOptions(_ options: OptionsConfig) {
        mutate { $0.options = options }
        logInfo("成功设置配置信息: \(options)")
    }

    func setGeneral(_ general: GeneralConfig) {
        mutate { $0.general = general }
        logInfo("通用配置已更新: \(general)")
    }

    func setDevice(_ device: DeviceConfig) {
        mutate { $0.device = device }
        applyRunningStateNow()
    }

    func setLogLevel(_ level: String) {
        mutate { $0.logLevel = level }
        AppLog.shared.setMinimumLevel(level)
    }

    // MARK: Providers (commands/config/llm.rs)

    /// Sorted built-ins first, then by name (`providers` command).
    var sortedProviders: [ProviderItem] {
        config.providers.map { ProviderItem(id: $0.key, provider: $0.value) }.sorted { left, right in
            if left.provider.isCustom != right.provider.isCustom { return !left.provider.isCustom }
            return left.provider.name < right.provider.name
        }
    }

    var activeProviderID: String { config.activeProvider }
    var activeProvider: LLMProvider? { config.providers[config.activeProvider] }

    /// Keys are stored under the provider id (the `providers` dictionary key), never its name.
    func apiKey(for id: String) -> String? { KeyStore.get(id) }

    func apiKeySource(for id: String) -> KeyStore.Source { KeyStore.lookup(id).source }

    func providerSnapshot() -> ProviderSnapshot? {
        let id = config.activeProvider
        guard let provider = config.providers[id] else { return nil }
        let (key, source) = KeyStore.lookup(id)
        if key == nil {
            if id != "ollama" { logWarn("AI Provider [\(id)] 未配置 API Key，请求将不带身份验证") }
        } else {
            logDebug("AI Provider [\(id)] 使用\(source.title)中的 API Key")
        }
        return ProviderSnapshot(id: id, provider: provider, apiKey: key)
    }

    static func validateKey(_ raw: String) throws -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        guard value.allSatisfy({ $0.isASCII }) else { throw QuizError("API Key 必须为 ASCII 字符") }
        guard value.utf8.count >= 12 else { throw QuizError("API Key 长度不能少于 12 个字符") }
        return value
    }

    func switchProvider(_ name: String) throws {
        let normalized = name.trimmingCharacters(in: .whitespaces).lowercased()
        // An exact id wins, so a custom provider whose name equals a built-in id cannot be
        // confused with it (dictionary order is unstable).
        let exact = config.providers[name] != nil ? name : nil
        guard let id = exact ?? config.providers.first(where: { $0.key.lowercased() == normalized || $0.value.name.lowercased() == normalized })?.key else {
            throw QuizError("找不到 ID 为 [\(name)] 的大模型提供商")
        }
        mutate { $0.activeProvider = id }
        logInfo("成功切换 AI Provider 到 [\(id)]")
    }

    func switchModel(_ index: Int) {
        mutate { config in
            guard var provider = config.providers[config.activeProvider] else {
                logWarn("当前 AI Provider [\(config.activeProvider)] 不存在，无法切换模型")
                return
            }
            if index >= 0 && index < provider.models.count {
                provider.chosenModel = index
                logInfo("AI Provider [\(provider.name)] 已切换至模型 [\(provider.models[index])]（索引：\(index)）")
            } else {
                provider.chosenModel = nil
                logWarn("无法切换 AI Provider [\(provider.name)] 的模型：索引 [\(index)] 超出 \(provider.models.count) 个模型的范围，已清空模型选择")
            }
            config.providers[config.activeProvider] = provider
        }
    }

    /// Saves (or clears, for an empty key) the API key of provider `id` (default: the active one).
    /// Throws on validation errors, an unknown provider, or when no key store accepted the change.
    func setKey(_ key: String, for id: String? = nil) throws {
        let value = try Self.validateKey(key)
        let target = id ?? config.activeProvider
        guard config.providers[target] != nil else {
            throw QuizError("AI Provider [\(target)] 不存在，未保存 API Key")
        }
        defer { objectWillChange.send() }
        try KeyStore.set(value, for: target)
        logInfo("已更新 AI Provider [\(target)] 的 API 密钥配置，已配置: \(value != nil)")
    }

    /// `upsert_provider`: custom providers are keyed by name. The built-in Ollama endpoint may also
    /// be edited on iOS, because localhost is not reachable from a phone.
    func upsertProvider(_ input: LLMProvider) throws {
        var provider = input
        provider.name = provider.name.trimmingCharacters(in: .whitespaces)
        if provider.name.isEmpty { throw QuizError("AI Provider 名称不能为空") }
        if !provider.isCustom { throw QuizError("只能新增或更新自定义 AI Provider") }
        if let existing = config.providers[provider.name], !existing.isCustom {
            throw QuizError("内置 AI Provider [\(provider.name)] 不允许覆盖")
        }
        let updated = config.providers[provider.name] != nil
        mutate { $0.providers[provider.name] = provider }
        logInfo(updated ? "成功更新 AI Provider: \(provider.name)" : "成功添加 AI Provider: \(provider.name)")
    }

    func setOllamaEndpoint(_ url: String) {
        mutate { config in
            config.providers["ollama"]?.baseUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func removeProvider(_ name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { throw QuizError("AI Provider 名称不能为空") }
        guard let provider = config.providers[trimmed] else { throw QuizError("AI Provider [\(trimmed)] 不存在") }
        if !provider.isCustom { throw QuizError("内置 AI Provider [\(trimmed)] 不允许移除") }
        mutate { $0.providers.removeValue(forKey: trimmed) }
        do {
            try KeyStore.set(nil, for: trimmed)
        } catch {
            logWarn("移除 AI Provider [\(trimmed)] 的 API Key 失败: \(Solver.describe(error))")
        }
        objectWillChange.send()
        logInfo("成功移除自定义 AI Provider: \(trimmed)")
    }

    /// Edits a custom provider in place under its existing id (protocol, endpoint, models), so the
    /// API key stored under that id stays attached even if the id and the name ever differ.
    func updateCustomProvider(_ id: String, _ change: (inout LLMProvider) -> Void) throws {
        guard var provider = config.providers[id] else { throw QuizError("AI Provider [\(id)] 不存在") }
        guard provider.isCustom else { throw QuizError("只能修改自定义 AI Provider") }
        change(&provider)
        mutate { $0.providers[id] = provider }
        logInfo("成功更新 AI Provider: \(id)")
    }

    /// Rename = upsert under the new name, move the key (the target's own key is replaced, like the
    /// desktop where the key is part of the provider), switch if selected, remove the old one.
    func renameProvider(_ id: String, to newName: String) throws {
        guard var provider = config.providers[id], provider.isCustom else { throw QuizError("只能重命名自定义 AI Provider") }
        let name = newName.trimmingCharacters(in: .whitespaces)
        if name == id {
            if provider.name != name { try updateCustomProvider(id) { $0.name = name } }
            return
        }
        let key = KeyStore.get(id)
        let wasActive = config.activeProvider == id
        provider.name = name
        try upsertProvider(provider)
        // On failure the old provider (and its key) stay, so nothing is lost.
        try KeyStore.set(key, for: name)
        if wasActive { try switchProvider(name) }
        try removeProvider(id)
    }

    func fetchOllamaModels() async throws {
        guard let base = config.providers["ollama"]?.baseUrl else { throw QuizError("找不到 Ollama 提供商") }
        let models = await Solver.fetchOllamaModels(baseURL: base)
        if models.isEmpty { throw QuizError("未能从 Ollama 服务 [\(base)] 获取到可用模型列表") }
        mutate { config in
            config.providers["ollama"]?.models = models
            config.providers["ollama"]?.chosenModel = 0
        }
        logInfo("Ollama 模型列表已更新，共 \(models.count) 个模型")
    }

    /// `healthy`: probe the active provider with a fixed short-answer question.
    func testConnection() async throws {
        let started = Date()
        let snapshot = providerSnapshot()
        let active = config.activeProvider
        let general = config.general
        beginSolving()
        defer { endSolving() }
        do {
            try await Solver.checkModel(snapshot, activeID: active, general: general)
            logInfo("模型连接测试成功，耗时 \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        } catch {
            logWarn("模型连接测试失败，耗时 \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            throw error
        }
    }

    // MARK: Running state → screen idle and background audio

    func beginSolving() {
        solving += 1
        refreshRunningState()
    }

    func endSolving() {
        solving = max(0, solving - 1)
        refreshRunningState()
    }

    /// A course run spans several documents: every page load resets `progress` to loading, and a
    /// task page opened with navigate_to_task (classroom replay) or a paged exam between reloads
    /// sends no course status. The task session's return trip / exam state mark those as running.
    var isRunning: Bool {
        solving > 0 || sessions.values.contains {
            $0.progress.state == .executing || $0.task.returnTrip != nil || $0.task.exam != nil
        }
    }

    private var idleOff: Task<Void, Never>?

    /// Turning on is immediate; turning off waits a little so the reload between two pages of one
    /// run does not let the screen lock or stop the background audio session.
    func refreshRunningState() {
        RunActivityController.shared.refresh()
        updatePageKeepAlive()
        let running = solving > 0 || sessions.values.contains { $0.liveSnapshot.running }
        if anyRunning != running { anyRunning = running }
        sampleStudy(force: false)
        if isRunning {
            idleOff?.cancel()
            idleOff = nil
            applyRunning(true)
        } else if idleOff == nil {
            idleOff = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.idleOff = nil
                self.applyRunning(self.isRunning)
            }
        }
    }

    /// Settings changes apply at once.
    func applyRunningStateNow() {
        idleOff?.cancel()
        idleOff = nil
        applyRunning(isRunning)
        updatePageKeepAlive()
    }

    // MARK: Page keep-alive (PageKeepAlive.swift)

    private func updatePageKeepAlive() {
        for session in sessions.values {
            session.updatePageKeepAlive(feature: config.device.pageKeepAlive)
        }
        startHeartbeatWatchdog()
    }

    /// Resume the pages' AudioContexts (audio interruption ended, route change, app state change).
    func kickPageKeepAlive() {
        for session in sessions.values { session.kickPageKeepAlive() }
    }

    func appDidEnterBackground() {
        sampleStudy(force: true)
        DailyStatsStore.shared.saveNow()
        for session in sessions.values { session.backgroundEntered() }
        kickPageKeepAlive()
    }

    func appDidBecomeActive() {
        for session in sessions.values { session.foregroundReturned() }
        kickPageKeepAlive()
    }

    private var heartbeatWatchdog: Task<Void, Never>?

    /// Logs a page that stopped sending heartbeats while the app process still runs.
    private func startHeartbeatWatchdog() {
        guard heartbeatWatchdog == nil, sessions.values.contains(where: { $0.pageAudio.heartbeat }) else { return }
        heartbeatWatchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self else { return }
                let active = self.sessions.values.filter { $0.pageAudio.heartbeat }
                if active.isEmpty {
                    self.heartbeatWatchdog = nil
                    return
                }
                let now = Date()
                for session in active { session.checkHeartbeat(now: now) }
            }
        }
    }

    // MARK: Today's study time (welcome card), from the app's own 运行中 state only

    private var studyMarks: [UUID: Date] = [:]
    private var studyTicker: Task<Void, Never>?

    /// Adds the time since the previous sample to each account that was 运行中 then. Runs on every
    /// change of the set of running accounts and every 15 s while any account runs.
    func sampleStudy(force: Bool) {
        let now = Date()
        let running = Set(sessions.compactMap { $0.value.liveSnapshot.running ? $0.key : nil })
        guard force || running != Set(studyMarks.keys) else { return }
        for (id, mark) in studyMarks where sessions[id] != nil {
            DailyStatsStore.shared.addStudy(id, from: mark, to: now)
        }
        studyMarks = Dictionary(uniqueKeysWithValues: running.map { ($0, now) })
        if studyMarks.isEmpty {
            studyTicker?.cancel()
            studyTicker = nil
        } else if studyTicker == nil {
            studyTicker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    guard let self, !Task.isCancelled else { return }
                    self.sampleStudy(force: true)
                }
            }
        }
    }

    private func applyRunning(_ running: Bool) {
        UIApplication.shared.isIdleTimerDisabled = running && config.device.keepScreenOn
        KeepAlive.shared.setActive(running && config.device.backgroundAudio)
    }
}
