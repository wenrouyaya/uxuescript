import SwiftUI
import UIKit
import WebKit

/// 1.2 Beta (27): the experimental 「DeepSeek 网页版」 page. A SECOND web view, completely separate
/// from the 学习通 course web views (WebStage / AccountSession are not used or touched): its own
/// persistent data store (the user logs in once; the login stays on the device), the DeepSeek
/// adapter scripts from injected/deepseek-web (Nuwanda218, GPL-3.0) in an isolated script world,
/// and the request handshake of the desktop host (src-tauri/src/app/webview/deepseek/request.rs):
/// bind → snapshot → start → read … → ack, one request at a time, request token, ~90 s timeout.
///
/// Every JavaScript call has its own timeout and every request resolves exactly once (`generate`
/// returns one value on every path). Nothing here retries on its own: a failure ends that batch.
/// Created lazily (first open of the page or first web-mode solve), never at launch.
@MainActor
final class DeepSeekWeb: NSObject, ObservableObject {
    static let shared = DeepSeekWeb()

    /// Fixed id of the DeepSeek data store (never an account id; kept by the profile cleanup).
    static let dataStoreID = UUID(uuidString: "D5EE0B27-1A2B-4C3D-8E9F-0DEE95EE0027")!
    static let home = URL(string: "https://chat.deepseek.com/")!
    private static let sessionPathKey = "uxs.deepseekWeb.sessionPath"
    /// Per-request timeout handed to the adapter; the host waits 5 s longer (desktop: +5 s).
    static let requestTimeoutMs = 90_000

    @Published private(set) var mode: SolverMode
    @Published private(set) var loaded = false
    @Published private(set) var auth: DeepSeekAuth?
    @Published private(set) var snapshot: DeepSeekSnapshot?
    /// Quarantine: the last batch may have reached DeepSeek without a result; no further request
    /// until the user checks the page and reloads it (desktop: until restart).
    @Published private(set) var paused = false
    /// A request is running.
    @Published private(set) var working = false
    /// The native hint for the last failed batch (banner with 「切回 API」).
    @Published var notice: DeepSeekFailure?

    private(set) var webView: WKWebView?
    private var hostContainer: UIView?
    /// Document epoch: +1 on every main-frame navigation start / process end. A request belongs to
    /// one epoch; a change interrupts it.
    private var epoch = 0
    private var boundEpoch = -1
    private let nonce = UUID().uuidString
    private var counter = 0
    private var authID: Int?
    private var authRevision: Int?
    private var authPending = false
    private var statusViewers = 0
    private var statusTask: Task<Void, Never>?
    private var loadedAt: Date?
    // One conversation at a time: FIFO gate for `generate`.
    private var gateTaken = false
    private var waiters: [(id: UUID, resume: (Bool) -> Void)] = []

    private override init() {
        mode = SolverMode.decode(UserDefaults.standard.string(forKey: SolverMode.defaultsKey))
        super.init()
    }

    // MARK: Mode

    func setMode(_ value: SolverMode) {
        guard value != mode else { return }
        mode = value
        UserDefaults.standard.set(value.rawValue, forKey: SolverMode.defaultsKey)
        logInfo("答题方式：\(value.title)")
        if value == .api {
            notice = nil
            teardown()
        }
    }

    /// One line for AI 设置 and the page header.
    var statusLine: String {
        guard webView != nil else { return "未打开（点这里打开并登录）" }
        return DeepSeekStatusText.line(auth: auth, snapshot: snapshot, loaded: loaded, paused: paused)
    }

    // MARK: Web view

    private func makeWebView() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.dataStoreID)
        // Desktop layout, like the desktop host the adapter's selectors were written for.
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let controller = WKUserContentController()
        if let adapter = Resources.text("Scripts/deepseek-web-adapter.js") {
            // Desktop: initialization script, top chat.deepseek.com document only.
            let source = "if (window.top === window && window.location.origin === 'https://chat.deepseek.com') {\n\(adapter)\n}"
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true, in: .defaultClient))
        } else {
            logError("DeepSeek 网页版：缺少 deepseek-web-adapter.js")
        }
        configuration.userContentController = controller
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = AppInfo.desktopUserAgent
        view.navigationDelegate = self
        view.uiDelegate = self
        view.isOpaque = false
        webView = view
        logInfo("DeepSeek 网页版：已创建独立页面")
        return view
    }

    /// Opens the page (the remembered conversation, else the home page) if it is not open yet.
    func open() {
        let view = makeWebView()
        if view.url == nil && !view.isLoading {
            var url = Self.home
            if let path = UserDefaults.standard.string(forKey: Self.sessionPathKey),
               DeepSeekStatusText.isChatPath(path),
               let remembered = URL(string: "https://chat.deepseek.com\(path)") {
                url = remembered
            }
            view.load(URLRequest(url: url))
        }
        if hostContainer == nil { schedulePark() }
    }

    /// 「重新载入」: also lifts the pause (the user has looked at the page).
    func reload() {
        paused = false
        notice = nil
        guard let webView else { open(); return }
        if webView.url == nil { open() } else { webView.reload() }
        logInfo("DeepSeek 网页版：重新载入页面")
    }

    /// Drops the web view (switch to API / sign-out). Its data store (login) stays unless cleared.
    private func teardown() {
        statusTask?.cancel()
        statusTask = nil
        epoch += 1
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.removeFromSuperview()
        }
        webView = nil
        loaded = false
        auth = nil
        snapshot = nil
        authID = nil
        authRevision = nil
        authPending = false
    }

    /// 「重新登录」 / 「退出登录」: clears the DeepSeek login on this device. 退出登录 also switches back
    /// to the API; 重新登录 opens the login page again.
    func signOut(thenOpen: Bool) async {
        teardown()
        paused = false
        notice = nil
        UserDefaults.standard.removeObject(forKey: Self.sessionPathKey)
        let store = WKWebsiteDataStore(forIdentifier: Self.dataStoreID)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        logInfo("DeepSeek 网页版：已清除本机登录状态")
        if thenOpen {
            open()
        } else {
            setMode(.api)
        }
    }

    /// 恢复出厂设置: back to API, login cleared.
    func resetForFactory() async {
        await signOut(thenOpen: false)
        UserDefaults.standard.removeObject(forKey: SolverMode.defaultsKey)
        mode = .api
    }

    // MARK: Hosting (the sheet) and parking (in the window, behind everything, while solving)

    func host(in container: UIView) {
        let view = makeWebView()
        hostContainer = container
        view.removeFromSuperview()
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isUserInteractionEnabled = true
        view.accessibilityElementsHidden = false
        container.addSubview(view)
        open()
    }

    func unhost(from container: UIView) {
        guard hostContainer === container else { return }
        hostContainer = nil
        schedulePark()
    }

    /// Keeps the page in the window (WebKit throttles web views outside a window) behind the root
    /// view, not hit-testable — like the course stage, but its own view. Always one run-loop turn
    /// later, never inside a SwiftUI update.
    private func schedulePark() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.park() }
        }
    }

    private func park() {
        guard let webView, hostContainer == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first else { return }
        if webView.superview !== window {
            webView.removeFromSuperview()
            window.insertSubview(webView, at: 0)
        }
        webView.frame = window.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
    }

    // MARK: JavaScript (isolated world, own timeout, resolves once)

    private func eval(_ script: String, timeout: TimeInterval = 3) async -> String? {
        guard let webView else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let once = Once(continuation)
            MainActor.assumeIsolated {
                webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                    switch result {
                    case .success(let value): once.resume(value as? String)
                    case .failure: once.resume(nil)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { once.resume(nil) }
        }
    }

    private func token(_ epoch: Int) -> String { "\(nonce):document:\(epoch)" }

    /// The desktop evaluates the bootstrap after each page load, then binds the document token.
    private func installBootstrap() async {
        guard boundEpoch != epoch, let source = Resources.text("Scripts/deepseek-web-bootstrap.js") else { return }
        let current = epoch
        let script = "(() => { try { if (window.top === window && window.location.origin === 'https://chat.deepseek.com') {\n\(source)\n} return 'ok'; } catch (e) { return 'failed'; } })()"
        let installed = await eval(script, timeout: 5)
        guard current == epoch else { return }
        let bound = await eval(DeepSeekBridge.bind(token(current)))
        guard current == epoch else { return }
        boundEpoch = current
        if installed != "ok" || !(bound?.contains("\"bound\":true") ?? false) {
            logWarn("DeepSeek 网页版：适配脚本安装 \(installed ?? "无响应")，绑定 \(bound ?? "无响应")")
        }
    }

    /// Reads the snapshot and the login check once (also remembers the open conversation).
    func refreshStatus() async {
        guard webView != nil, loaded else { return }
        if boundEpoch != epoch { await installBootstrap() }
        let next = DeepSeekSnapshot.parse(await eval(DeepSeekBridge.snapshot))
        if next != snapshot { snapshot = next }
        if let path = webView?.url?.path, DeepSeekStatusText.isChatPath(path) {
            if UserDefaults.standard.string(forKey: Self.sessionPathKey) != path {
                UserDefaults.standard.set(path, forKey: Self.sessionPathKey)
            }
        }
        // Login: start a check per document and whenever the stored credential changed.
        if let next, authID == nil || authRevision != next.authenticationRevision {
            authRevision = next.authenticationRevision
            authID = DeepSeekAuth.startedID(await eval(DeepSeekBridge.startAuthentication))
            authPending = authID != nil
            if auth == nil { auth = .checking }
        } else if let id = authID, authPending {
            if let value = DeepSeekAuth.parse(await eval(DeepSeekBridge.readAuthentication(id)), id: id), value != .checking {
                authPending = false
                if value != auth {
                    auth = value
                    logInfo("DeepSeek 网页版登录状态：\(value.rawValue)")
                }
            }
        }
    }

    /// The sheet shows live status while it is open (1 s), nothing polls otherwise.
    func beginStatusUpdates() {
        statusViewers += 1
        guard statusTask == nil else { return }
        statusTask = Task { @MainActor [weak self] in
            while let self, self.statusViewers > 0, !Task.isCancelled {
                await self.refreshStatus()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func endStatusUpdates() {
        statusViewers = max(0, statusViewers - 1)
        if statusViewers == 0 {
            statusTask?.cancel()
            statusTask = nil
        }
    }

    // MARK: One conversation at a time

    private func acquire(timeout: TimeInterval) async -> Bool {
        if !gateTaken {
            gateTaken = true
            return true
        }
        let id = UUID()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = Once(continuation)
            MainActor.assumeIsolated {
                self.waiters.append((id: id, resume: { once.resume($0) }))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                MainActor.assumeIsolated {
                    guard let index = self.waiters.firstIndex(where: { $0.id == id }) else { return }
                    self.waiters.remove(at: index)
                    once.resume(false)
                }
            }
        }
    }

    private func release() {
        if waiters.isEmpty {
            gateTaken = false
        } else {
            let next = waiters.removeFirst()
            next.resume(true)
        }
    }

    // MARK: Requests

    /// Waits (≤ 25 s) for a ready conversation; opens / parks the page if needed.
    private func ensureReady() async -> Result<DeepSeekSnapshot, DeepSeekFailure> {
        if paused { return .failure(.quarantined) }
        open()
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            await refreshStatus()
            if let snapshot, snapshot.ready { return .success(snapshot) }
            if auth == .unauthenticated { return .failure(.notLoggedIn) }
            if let snapshot, snapshot.phase == "failed", snapshot.errorCode != "PAGE_NOT_READY" || snapshot.pageNotReadyTimedOut {
                return .failure(DeepSeekFailure.notReady(snapshot, auth: auth))
            }
            if let snapshot, auth == .authenticated, !snapshot.pathBindable,
               let loadedAt, Date().timeIntervalSince(loadedAt) > 5 {
                return .failure(.noConversation)
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return .failure(DeepSeekFailure.notReady(snapshot, auth: auth))
    }

    /// Sends one prompt and returns the formal reply text — or why not. Exactly one result.
    func generate(_ text: String) async -> Result<String, DeepSeekFailure> {
        guard mode == .deepseekWeb else { return .failure(.adapter("MODE_OFF")) }
        guard await acquire(timeout: 120) else { return .failure(.busy) }
        working = true
        let result = await run(text)
        working = false
        release()
        return result
    }

    private func run(_ text: String) async -> Result<String, DeepSeekFailure> {
        let started = Date()
        let snapshot: DeepSeekSnapshot
        switch await ensureReady() {
        case .success(let value): snapshot = value
        case .failure(let failure): return .failure(failure)
        }
        let document = epoch
        counter += 1
        let identity = DeepSeekIdentity(documentToken: token(document), bindingGeneration: snapshot.generation,
                                        requestId: "\(nonce):request:\(counter)")
        let start = DeepSeekStartAck.parse(await eval(DeepSeekBridge.call("start", identity.envelope(text: text, timeoutMs: Self.requestTimeoutMs)), timeout: 5))
        switch start {
        case .accepted(let accepted) where accepted == identity:
            break
        case .rejected(let code):
            // A synchronous rejection proves generate() was never called.
            if code == "QUARANTINED" { paused = true }
            return .failure(DeepSeekFailure.from(code: code))
        default:
            // Unknown whether the page started it: cancel, and pause like the desktop.
            await cancel(identity)
            paused = true
            return .failure(.adapter("START_UNCONFIRMED"))
        }
        logDebug("DeepSeek 网页版：已发送一批题（\(text.count) 字）")
        let deadline = started.addingTimeInterval(Double(Self.requestTimeoutMs) / 1000 + 5)
        var silent = 0
        while Date() < deadline {
            if epoch != document {
                paused = true
                return .failure(.pageChanged)
            }
            switch DeepSeekPoll.parse(await eval(DeepSeekBridge.call("read", identity.json)), expected: identity) {
            case .pending:
                silent = 0
            case .completed(let content):
                let confirmed = DeepSeekPoll.confirmed(await eval(DeepSeekBridge.call("ack", identity.json)))
                guard confirmed, epoch == document else {
                    paused = true
                    return .failure(.pageChanged)
                }
                logDebug("DeepSeek 网页版：收到回答（\(content.count) 字，\(Int(Date().timeIntervalSince(started))) 秒）")
                return .success(content)
            case .terminalFailure(let code, let status, let notSent):
                _ = await eval(DeepSeekBridge.call("ack", identity.json))
                if !notSent || status == "uncertain" { paused = true }
                return .failure(DeepSeekFailure.from(code: code))
            case .interrupted(let code):
                _ = await eval(DeepSeekBridge.call("ack", identity.json))
                paused = true
                return .failure(DeepSeekFailure.from(code: code))
            case .rejected:
                paused = true
                return .failure(.pageChanged)
            case .invalid:
                silent += 1
                if silent >= 8 {
                    await cancel(identity)
                    paused = true
                    return .failure(.pageChanged)
                }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        await cancel(identity)
        paused = true
        return .failure(.timeout)
    }

    private func cancel(_ identity: DeepSeekIdentity) async {
        _ = await eval(DeepSeekBridge.call("cancel", identity.json))
    }

    /// Shows the hint (banner over the workspace, no animation) while web mode is still on.
    func post(_ failure: DeepSeekFailure) {
        guard mode == .deepseekWeb else { return }
        notice = failure
    }
}

// MARK: Navigation

extension DeepSeekWeb: WKNavigationDelegate, WKUIDelegate {
    private static let passThrough: Set<String> = ["about", "blob", "data", "javascript"]

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        // Web pages only: no app links / other URL schemes are ever opened from here.
        if scheme == "https" || scheme == "http" || Self.passThrough.contains(scheme) { return .allow }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        epoch += 1
        loaded = false
        snapshot = nil
        authID = nil
        authRevision = nil
        authPending = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        loaded = true
        loadedAt = Date()
        Task { @MainActor in await self.refreshStatus() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        loaded = true
        logWarn("DeepSeek 网页版加载失败：\(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        loaded = true
        logWarn("DeepSeek 网页版打开失败：\(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        epoch += 1
        loaded = false
        snapshot = nil
        logWarn("DeepSeek 网页版页面进程已结束，重新载入")
        webView.reload()
    }

    /// `target=_blank` / window.open: open in the same page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

/// Resumes a continuation exactly once (late completions / timeouts are ignored). Thread-safe.
private final class Once<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
