import Foundation
import UIKit
import WebKit

// MARK: Runtime state ported from commands/chaoxing/status.rs, commands/task.rs and
// app/webview/course_views/{navigation,runtime}.rs

struct CourseMetadata: Equatable {
    var title: String
    var cover: String

    var json: JSON { .object(["title": .string(title), "cover": .string(cover)]) }
}

enum CoursePhase: String {
    case loading, executing, finished
}

struct TabProgress: Equatable {
    var total = 0
    var index = 0
}

struct TaskProgress: Equatable {
    var index = 0
    var category = ""
}

struct CourseProgress: Equatable {
    var state: CoursePhase = .loading
    var metadata: CourseMetadata? = nil
    var chapter = ChapterProgress()
    var tab = TabProgress()
    var task = TaskProgress()
}

/// Display names of course task point categories (进度 tab, Live Activity).
enum TaskCategory {
    static func name(_ category: String) -> String {
        switch category {
        case "Video": return "视频"
        case "Audio": return "音频"
        case "PDF": return "文档"
        case "Quiz": return "章节测验"
        case "Classroom": return "课堂回看"
        default: return category
        }
    }
}

/// `UrlStack`: the desktop keeps its own history of finished page loads for back/forward.
struct URLStack {
    private(set) var urls: [URL] = []
    private(set) var index = 0

    var current: URL? { index < urls.count ? urls[index] : nil }
    var canBack: Bool { index > 0 }
    var canForward: Bool { index + 1 < urls.count }

    mutating func push(_ url: URL) {
        if url.absoluteString == "about:blank" || current == url { return }
        if !urls.isEmpty { urls.removeSubrange(min(urls.count, index + 1)..<urls.count) }
        index = urls.count
        urls.append(url)
    }

    mutating func back() -> URL? {
        guard canBack else { return nil }
        index -= 1
        return current
    }

    mutating func forward() -> URL? {
        guard canForward else { return nil }
        index += 1
        return current
    }
}

/// `TaskSession`: kept across page loads of one account, cleared by toolbar navigation.
struct TaskSession {
    var courseActive = false
    var returnTrip: (back: URL, task: URL)? = nil
    var completedTask: URL? = nil
    var resume = false
    var exam: (key: String, value: JSON)? = nil

    mutating func clear() { self = TaskSession() }

    mutating func startCourse() { courseActive = true }

    mutating func resumeCourse() -> Bool {
        let resume = self.resume && courseActive
        self.resume = false
        courseActive = resume
        if !resume { completedTask = nil }
        return resume
    }
}

/// A pending course confirmation shown over the course page (replaces the chaoxing-mask WebView).
final class PromptRequest: Identifiable {
    let id = UUID()
    let message: String
    let title: String?
    let readSeconds: Int
    let confirmLabel: String
    let cancelLabel: String
    private var completion: ((Bool) -> Void)?

    init(message: String, title: String?, readSeconds: Int, confirmLabel: String?, cancelLabel: String?, completion: @escaping (Bool) -> Void) {
        self.message = message
        self.title = title
        self.readSeconds = readSeconds
        self.confirmLabel = confirmLabel ?? "Yes"
        self.cancelLabel = cancelLabel ?? "No"
        self.completion = completion
    }

    var isOpen: Bool { completion != nil }

    func finish(_ value: Bool) {
        let completion = self.completion
        self.completion = nil
        completion?(value)
    }
}

/// Weak proxy so WKUserContentController does not retain the session.
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// One course account: its WKWebView (own persistent data store), injection, bridge and runtime.
@MainActor
final class AccountSession: NSObject, ObservableObject, Identifiable {
    let id: UUID
    /// 1.4.5 (55): per-account manual 「识别本页题目并作答」 run state (status strip / reasoning / answers).
    let manualAnswer = ManualAnswerController()
    let webView: WKWebView
    weak var app: AppModel?

    @Published var progress = CourseProgress()
    /// Current chapter of the course run: survives the page loads of one run (`progress` does not)
    /// and is fed by the page's chapter events, catalog reads and chapter-quiz context
    /// (ChapterTracker.swift). The 进度 tab and the Live Activity both show this one.
    @Published private(set) var chapterTracker = ChapterTracker()
    /// `course_automation` answered "resume" for the page that is starting now.
    private var courseResuming = false
    /// Course (courseId) the chapter tracker belongs to: a 刷新 / new start of the SAME course keeps
    /// the tracker; another course starts empty.
    private var chapterCourseKey: String?
    private var lastCatalogProbe = Date.distantPast
    @Published private(set) var history = URLStack()
    @Published var prompt: PromptRequest?
    @Published var currentURL: URL?
    @Published var isLoading = false
    @Published var pageTitle = ""

    var task = TaskSession()
    var metadata: [String: CourseMetadata] = [:]
    private var queuedPrompt = false
    /// `solve_questions` calls of this account still waiting for the model.
    private(set) var solvingCount = 0
    /// A 作业 / 考试 answering run of the current document: from its `solve_questions` until the
    /// page's result confirm (or the document goes away).
    private var pageRun: LiveRunKind?
    /// Page-level background keep-alive + heartbeat diagnostics (PageKeepAlive.swift).
    let pageAudio = PageKeepAliveState()

    var label: String { "third-party-\(id.uuidString.lowercased())" }

    init(id: UUID, app: AppModel) {
        self.id = id
        self.app = app

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        let controller = WKUserContentController()
        configuration.userContentController = controller

        // Build 14: created exactly as in build 7 (last build with a working 课程 page on device).
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        // 1.5.1 (58): a manual 「识别本页题目并作答」 run drives the same Live Activity / keep-alive
        // as automatic tasks; every phase change refreshes the running state.
        manualAnswer.onChange = { [weak self] in
            self?.app?.refreshRunningState()
        }
        manualAnswer.onFinish = { [weak self] finish in
            self?.finishManualAnswer(finish)
        }

        controller.add(WeakMessageHandler(self), contentWorld: .page, name: Shim.handlerName)
        controller.add(WeakMessageHandler(self), contentWorld: .page, name: Shim.keepAliveHandlerName)
        installScripts(controller)

        webView.customUserAgent = AppInfo.desktopUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.backgroundColor = .webStageBackground
        webView.isOpaque = true
        webView.isInspectable = true
    }

    /// Order matters: bridge, console forwarding (main frame), then the desktop frame.js in every
    /// frame (course redirect, link/window.open handling, focus spoofing, classroom mute, course list
    /// metadata). The page keep-alive and media adapter go first so frame scripts see the patched
    /// volume / audioSession and the keep-alive's visibilitychange listener runs before focus.js.
    private func installScripts(_ controller: WKUserContentController) {
        func add(_ source: String, mainOnly: Bool) {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: mainOnly, in: .page))
        }
        add(Shim.pageKeepAlive, mainOnly: false)
        add(Shim.mediaVolumeAdapter, mainOnly: false)
        add(Shim.tauriBridge(label: label), mainOnly: true)
        if let log = ScriptLibrary.source("webview-log") {
            add(log, mainOnly: true)
        }
        if let frame = ScriptLibrary.source("frame") {
            add(frame, mainOnly: false)
        } else {
            logError("缺少内置脚本 frame.js")
        }
        // Build 25: separate scroll fix for locked-height course pages (Bridge/ScrollFix.swift).
        if app?.config.device.pageScrollFix ?? true {
            add(ScrollFix.source, mainOnly: false)
        }
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    // MARK: Toolbar navigation (commands/webview.rs + navigation.rs): clears the task session.

    func goHome(_ url: URL) {
        manualAnswer.cancel(reason: "已回到主页")
        RunActivityController.shared.markStopped(id)
        task.clear()
        load(url)
    }

    func reload() {
        manualAnswer.cancel(reason: "页面已刷新")
        RunActivityController.shared.markStopped(id)
        task.clear()
        if webView.url == nil, let current = history.current {
            load(current)
        } else {
            webView.reload()
        }
    }

    func goBack() {
        manualAnswer.cancel(reason: "页面已后退")
        RunActivityController.shared.markStopped(id)
        task.clear()
        guard let url = history.back() else { return }
        load(url)
    }

    func goForward() {
        manualAnswer.cancel(reason: "页面已前进")
        RunActivityController.shared.markStopped(id)
        task.clear()
        guard let url = history.forward() else { return }
        load(url)
    }

    // MARK: Prompts

    /// `confirm` command: one prompt per page; a second concurrent request returns false.
    /// The prompt waits while another account is shown and is cancelled when the page navigates.
    func requestConfirm(message: String, options: JSON?, completion: @escaping (Bool) -> Void) {
        noteResultConfirm(message)
        if let prompt, prompt.isOpen {
            logDebug("已忽略账号 [\(id)] 的重复课程确认请求")
            completion(false)
            return
        }
        let title = options?["title"]?.stringValue
        let readSeconds = options?["readSeconds"]?.intValue ?? 0
        let request = PromptRequest(
            message: message, title: title, readSeconds: max(0, readSeconds),
            confirmLabel: options?["confirmLabel"]?.stringValue,
            cancelLabel: options?["cancelLabel"]?.stringValue
        ) { [weak self] value in
            completion(value)
            guard let self else { return }
            if self.prompt?.isOpen == false { self.prompt = nil }
            RunActivityController.shared.refresh()
        }
        prompt = request
        app?.objectWillChange.send()
        RunActivityController.shared.refresh()
    }

    func cancelPrompt() {
        if let prompt {
            self.prompt = nil
            prompt.finish(false)
        }
    }

    /// The result confirm of work.js / exam.js ends that answering run (Live Activity): "答案已填写…"
    /// = done, "作业处理失败…" / "考试处理失败…" = failed. Other confirms (the start question,
    /// mid-run questions) only show as 等待确认.
    private func noteResultConfirm(_ message: String) {
        let page = URLClassifier.classify(webView.url)
        guard page == .work || page == .exam else { return }
        let outcome: RunActivityController.Outcome
        if message.hasPrefix("答案已填写") {
            outcome = .completed
        } else if message.hasPrefix("作业处理失败") || message.hasPrefix("考试处理失败") {
            outcome = .failed(message)
        } else {
            return
        }
        pageRun = nil
        RunActivityController.shared.accountEnded(id, outcome: outcome)
    }

    /// Live Activity input: whether this account is 运行中 and what it is doing.
    var liveSnapshot: LiveRunSnapshot {
        let courseRunning = progress.state == .executing || task.returnTrip != nil || (task.courseActive && task.resume)
        let examRunning = task.exam != nil
        let manual = manualLiveState
        var snapshot = LiveRunSnapshot()
        snapshot.running = courseRunning || examRunning || pageRun != nil || solvingCount > 0 || manual != nil
        snapshot.manual = manual
        if let manual {
            snapshot.kind = .manual
            snapshot.step = manual.statusText
        } else if examRunning {
            snapshot.kind = .exam
        } else if let pageRun {
            snapshot.kind = pageRun
        } else if courseRunning {
            snapshot.kind = .course
        } else {
            switch URLClassifier.classify(webView.url) {
            case .work: snapshot.kind = .work
            case .exam: snapshot.kind = .exam
            default: snapshot.kind = .course
            }
        }
        snapshot.waitingConfirm = manual == nil && prompt?.isOpen == true
        switch snapshot.kind {
        case .course:
            snapshot.course = progress.metadata?.title
            snapshot.chapter = chapterTracker.chapter
            snapshot.chapterSource = chapterTracker.source?.rawValue
            if !progress.task.category.isEmpty {
                snapshot.step = "第 \(progress.task.index + 1) 个 · \(TaskCategory.name(progress.task.category))"
            }
        case .exam:
            if solvingCount > 0 {
                snapshot.step = "AI 答题"
            } else if let state = task.exam?.value,
                      let phase = state["phase"]?.stringValue,
                      let index = state["index"]?.intValue,
                      let total = state["entries"]?.arrayValue?.count, total > 0 {
                snapshot.step = "\(phase == "collect" ? "采集" : "填写")第 \(min(index + 1, total))/\(total) 题"
            } else if pageRun != nil {
                snapshot.step = "填写答案"
            }
        case .work:
            snapshot.step = solvingCount > 0 ? "AI 答题" : "填写答案"
        case .manual:
            break
        }
        return snapshot
    }

    // MARK: Chapter (ChapterTracker.swift)

    /// Stores a new tracker state; a visible change is logged (保活 log) and pushed to the Live
    /// Activity.
    private func setChapter(_ tracker: ChapterTracker, changed: Bool) {
        let old = chapterTracker.chapter
        chapterTracker = tracker
        // 欢迎区 today's chapters: a finished count that grew within the same chapter list.
        let delta = AccountDailyStats.chapterDelta(oldCompleted: old.completed, oldTotal: old.total,
                                                   newCompleted: tracker.chapter.completed, newTotal: tracker.chapter.total)
        DailyStatsStore.shared.addChapters(id, delta)
        if changed { DailyStatsStore.shared.setLast(id, course: progress.metadata?.title, chapter: tracker.chapter) }
        progress.chapter = tracker.chapter
        guard changed else { return }
        AppLog.shared.log(.info, "[\(accountName)] 章节 → \(tracker.logText)（来源：\(tracker.source?.rawValue ?? "?")，应用\(AppStateText.current)）", target: "keepalive")
        RunActivityController.shared.refresh()
    }

    /// Re-reads the course catalog of the running course page (after tab / task point events and on
    /// every heartbeat), so the chapter follows the page even between two `chapter` events.
    func probeCatalog(force: Bool = false) {
        guard progress.state == .executing, URLClassifier.classify(webView.url) == .course else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastCatalogProbe) >= 2 else { return }
        lastCatalogProbe = now
        webView.evaluateJavaScript(ChapterTracker.catalogProbeScript) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self, self.progress.state == .executing,
                      let catalog = ChapterCatalog.parse(result) else { return }
                var tracker = self.chapterTracker
                let changed = tracker.applyCatalog(catalog)
                self.setChapter(tracker, changed: changed)
            }
        }
    }

    // MARK: Status (CourseRuntime::apply_status)

    func applyStatus(_ status: JSON) throws {
        guard let kind = status["kind"]?.stringValue else { throw QuizError("无效的课程状态") }
        let payload = status["payload"]
        switch kind {
        case "waiting":
            progress = CourseProgress()
            resetChapterIfOtherCourse()
        case "start":
            logInfo("账号 [\(id)] 课程任务开始")
            task.startCourse()
            var meta: CourseMetadata? = nil
            if let url = history.current,
               let courseId = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "courseId" })?.value {
                meta = metadata[courseId]
            }
            progress = CourseProgress(state: .executing, metadata: meta)
            // A resumed run (back from a task page) keeps its chapter; a new run of another course
            // starts empty (a 刷新 / restart of the same course keeps it).
            if !courseResuming { resetChapterIfOtherCourse() }
            courseResuming = false
            chapterCourseKey = currentCourseKey
            progress.chapter = chapterTracker.chapter
            DailyStatsStore.shared.setLast(id, course: meta?.title, chapter: chapterTracker.chapter)
        case "chapter":
            var tracker = chapterTracker
            let changed = tracker.applyEvent(
                title: payload?["title"]?.stringValue ?? "",
                index: payload?["index"]?.intValue ?? 0,
                completed: payload?["completed"]?.intValue ?? 0,
                total: payload?["total"]?.intValue ?? 0)
            setChapter(tracker, changed: changed)
            logDebug("账号 [\(id)] 章节索引 \(progress.chapter.index)，已完成 \(progress.chapter.completed)/\(progress.chapter.total)")
        case "tab":
            progress.tab = TabProgress(total: payload?["total"]?.intValue ?? 0, index: payload?["index"]?.intValue ?? 0)
            logTrace("账号 [\(id)] 章节页索引 \(progress.tab.index)，共 \(progress.tab.total) 页")
            probeCatalog()
        case "task":
            progress.task = TaskProgress(index: payload?["index"]?.intValue ?? 0, category: payload?["category"]?.stringValue ?? "")
            logTrace("账号 [\(id)] 任务点索引 \(progress.task.index)")
            probeCatalog()
        case "cancel":
            logInfo("账号 [\(id)] 课程任务取消")
            task.clear()
            progress = CourseProgress()
            chapterTracker.reset()
            chapterCourseKey = nil
            RunActivityController.shared.accountEnded(id, outcome: .stopped("已取消"))
            stopPageKeepAlive(reason: "课程任务取消")
        case "finish":
            logInfo("账号 [\(id)] 课程任务完成")
            task.clear()
            progress.state = .finished
            // The last chapter event precedes its chapter: count it now unless a catalog read did
            // (same rule as the Live Activity's final count).
            let lastChapter = chapterTracker.finalChapter()
            DailyStatsStore.shared.addChapters(id, lastChapter.completed - chapterTracker.chapter.completed)
            DailyStatsStore.shared.setLast(id, course: progress.metadata?.title, chapter: lastChapter)
            RunActivityController.shared.accountEnded(id, outcome: .completed)
            stopPageKeepAlive(reason: "课程任务完成")
        default:
            throw QuizError("未知的课程状态 \(kind)")
        }
        app?.refreshRunningState()
    }

    /// courseId of the current page (or the last finished one).
    private var currentCourseKey: String? {
        guard let url = history.current ?? webView.url else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "courseId" })?.value
    }

    private func resetChapterIfOtherCourse() {
        if let key = currentCourseKey, key == chapterCourseKey { return }
        chapterTracker.reset()
        chapterCourseKey = nil
    }

    // MARK: Script injection after load (core/script.rs load_on)

    fileprivate func pageFinished(_ url: URL?) {
        guard let url else { return }
        history.push(url)
        progress = CourseProgress()
        currentURL = url
        app?.refreshRunningState()

        let type = URLClassifier.classify(url)
        let state = app?.isActive(id) == true ? "前台" : "后台"
        let entry: String?
        switch type {
        case .course: entry = "core"
        case .work: entry = "work"
        case .exam: entry = "exam"
        case .login: entry = "click-auto-login"
        default: entry = nil
        }
        guard let entry else {
            logDebug("\(state)账号 [\(id)] 的 \(type.rawValue) 页面加载完成，\(type == .other ? "未匹配页面规则" : "无专用脚本")：\(url.absoluteString)")
            return
        }
        guard let source = ScriptLibrary.source(entry) else {
            logError("\(state)账号 [\(id)] 的 \(type.rawValue) 页面加载完成，脚本注入失败：缺少 \(entry).js")
            return
        }
        webView.evaluateJavaScript(source + "\n;undefined;") { [id] _, error in
            if let error {
                logError("\(state)账号 [\(id)] 的 \(type.rawValue) 页面加载完成，脚本注入失败：\(error.localizedDescription)")
            }
        }
        logDebug("\(state)账号 [\(id)] 的 \(type.rawValue) 页面加载完成，已提交脚本：\(url.absoluteString)")
    }
}

// MARK: Bridge commands (the `webview = "chaoxing"` command set)

extension AccountSession: WKScriptMessageHandler {
    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            if message.name == Shim.keepAliveHandlerName {
                guard message.frameInfo.isMainFrame else { return }
                self.receiveKeepAlive(message.body)
            } else {
                self.receive(body: message.body, isMainFrame: message.frameInfo.isMainFrame)
            }
        }
    }

    private func receive(body: Any, isMainFrame: Bool) {
        guard let dict = body as? [String: Any], let cmd = dict["cmd"] as? String else { return }
        let callID = dict["id"] as? String ?? ""
        let args: JSON
        if let text = dict["args"] as? String, let parsed = try? JSON.parse(text) {
            args = parsed
        } else {
            args = .null
        }
        guard isMainFrame else {
            reply(callID, error: "此 Webview 不能调用命令 \(cmd)")
            return
        }
        handle(cmd: cmd, args: args) { [weak self] result in
            switch result {
            case .success(let value): self?.reply(callID, value: value)
            case .failure(let error): self?.reply(callID, error: Solver.describe(error))
            }
        }
    }

    private func reply(_ id: String, value: JSON) {
        send(id, envelope: .object(["ok": value]))
    }

    private func reply(_ id: String, error: String) {
        send(id, envelope: .object(["error": .string(error)]))
    }

    private func send(_ id: String, envelope: JSON) {
        guard !id.isEmpty else { return }
        let idLiteral = JSON.string(id).serialized
        webView.evaluateJavaScript("window.__uxsBridgeReply && window.__uxsBridgeReply(\(idLiteral), \(envelope.serialized));undefined;", completionHandler: nil)
    }

    private func handle(cmd: String, args: JSON, done: @escaping (Result<JSON, Error>) -> Void) {
        guard let app else {
            done(.failure(QuizError("应用状态不可用")))
            return
        }
        switch cmd {
        case "options":
            let options = app.config.options
            done(.success(.object([
                "muteWebview": .bool(options.muteWebview),
                "lockSpeed": JSON.from(options.lockSpeed),
                "switchingCd": JSON.from(options.switchingCd),
                "autoDiscuss": .bool(options.autoDiscuss),
                "keepSpeedOnWatchDuration": .bool(options.keepSpeedOnWatchDuration),
                "autoSubmitWork": .bool(options.autoSubmitWork),
                "reviewBeforeSubmit": .bool(options.reviewBeforeSubmit),
                "answerUnmarkedQuiz": .bool(options.answerUnmarkedQuiz),
            ])))

        case "platform":
            done(.success(.string("ios")))

        case "plugin:log|log":
            let level = LogLevel(rawValue: args["level"]?.intValue ?? 3) ?? .info
            AppLog.shared.log(level, args["message"]?.stringValue ?? "", target: "webview")
            done(.success(.null))

        case "confirm":
            let message = args["message"]?.stringValue ?? ""
            let options = args["options"].flatMap { $0.isNull ? nil : $0 }
            requestConfirm(message: message, options: options) { value in done(.success(.bool(value))) }

        case "send_status":
            do {
                try applyStatus(args["status"] ?? .null)
                done(.success(.null))
            } catch {
                done(.failure(error))
            }

        case "insert_course_meta_map":
            guard let courseId = args["courseId"]?.stringValue,
                  let title = args["metadata"]?["title"]?.stringValue,
                  let cover = args["metadata"]?["cover"]?.stringValue else {
                done(.failure(QuizError("invalid args for command insert_course_meta_map")))
                return
            }
            metadata[courseId] = CourseMetadata(title: title, cover: cover)
            done(.success(.null))

        case "query_course_meta":
            let courseId = args["courseId"]?.stringValue ?? ""
            done(.success(metadata[courseId]?.json ?? .null))

        case "course_automation":
            let resume = task.resumeCourse()
            courseResuming = resume
            if resume { logDebug("[\(label)] 已恢复上次课程任务") }
            done(.success(.bool(resume)))

        case "navigate_to_task":
            guard let text = args["url"]?.stringValue, let url = URL(string: text), url.scheme != nil else {
                done(.failure(QuizError("relative URL without a base")))
                return
            }
            if URLClassifier.classify(url) == .unknown {
                done(.failure(QuizError("不支持的任务地址: \(url.absoluteString)")))
                return
            }
            guard let back = webView.url else {
                done(.failure(QuizError("无法读取当前页面地址")))
                return
            }
            task.returnTrip = (back: back, task: url)
            task.completedTask = nil
            task.resume = false
            task.exam = nil
            load(url)
            done(.success(.null))

        case "return_from_task":
            guard let trip = task.returnTrip else {
                done(.failure(QuizError("当前没有需要返回的任务")))
                return
            }
            task.returnTrip = nil
            // The page may finish loading before the reply, so issue the resume token first.
            task.resume = true
            task.completedTask = trip.task
            load(trip.back)
            done(.success(.null))

        case "take_completed_task":
            guard let text = args["url"]?.stringValue, let url = URL(string: text) else {
                done(.failure(QuizError("relative URL without a base")))
                return
            }
            if task.completedTask == url {
                task.completedTask = nil
                done(.success(.bool(true)))
            } else {
                done(.success(.bool(false)))
            }

        case "save_exam_state":
            guard let key = args["key"]?.stringValue, let value = args["value"], !value.isNull else {
                done(.failure(QuizError("invalid args for command save_exam_state")))
                return
            }
            task.exam = (key: key, value: value)
            app.refreshRunningState()
            done(.success(.null))

        case "read_exam_state":
            let key = args["key"]?.stringValue ?? ""
            if let exam = task.exam, exam.key == key {
                done(.success(exam.value))
            } else {
                done(.success(.null))
            }

        case "clear_exam_state":
            let key = args["key"]?.stringValue ?? ""
            if task.exam?.key == key { task.exam = nil }
            app.refreshRunningState()
            done(.success(.null))

        case "manual_answer_status":
            manualAnswer.handle(args: args, session: self)
            done(.success(.null))

        case "solve_questions":
            let allowPartial = args["allowPartial"]?.boolValue ?? false
            let folio: Folio
            do {
                folio = try FolioDecoder.decodeFolio(args["payload"] ?? .null)
            } catch {
                done(.failure(error))
                return
            }
            if URLClassifier.classify(webView.url) == .course && liveSnapshot.running {
                var tracker = chapterTracker
                let changed = tracker.applyQuizContext(folio.context.chapter)
                setChapter(tracker, changed: changed)
            }
            let snapshot = app.providerSnapshot()
            let activeID = app.config.activeProvider
            let general = app.config.general
            let started = Date()
            // Live Activity: a 作业/考试 page runs from here until its result confirm; the tracker
            // adds the answering progress once the solver starts calling the model.
            let manualRun = manualAnswer.isActive && !manualAnswer.isAuto
            switch URLClassifier.classify(webView.url) {
            case .work: if !manualRun { pageRun = .work }
            case .exam: if !manualRun { pageRun = .exam }
            default: break
            }
            let tracker = SolveTracker(accountID: id)
            var observer = tracker.observer
            let features = app.config.features
            observer.detailedReasoning = features.detailedReasoning
            // 1.5 (57): 手动识别走原控制器；其余自动任务在「自动答题过程提示」开启时投影到同一套悬浮层。
            var autoRunToken: String?
            if !manualAnswer.isActive && features.autoSolveStatus {
                let expectFill = args["payload"]?["origin"]?.stringValue != "discuss"
                autoRunToken = manualAnswer.beginAuto(
                    total: folio.questionCount,
                    detailed: features.detailedReasoning,
                    reasoning: features.autoSolveReasoning,
                    liveAnswers: features.liveBatchAnswers,
                    fillProgress: features.fillProgressDisplay,
                    expectPageFill: expectFill)
            }
            if manualAnswer.isActive && !manualAnswer.isAuto {
                let manual = manualAnswer
                let baseStarted = observer.started
                let baseBatch = observer.batchFinished
                observer.started = { @MainActor questions, batches in
                    await baseStarted(questions, batches)
                    manual.solverStarted(questions: questions, batches: batches)
                }
                observer.batchFinished = { @MainActor answered, failed in
                    await baseBatch(answered, failed)
                    manual.solverBatchFinished(answered: answered, failed: failed)
                }
                observer.reasoning = { @MainActor source, delta in
                    manual.appendReasoning(source: source, delta: delta)
                }
                if features.liveBatchAnswers {
                    observer.batchAnswers = { @MainActor source, items in
                        manual.recordBatchAnswers(source: source, items: items)
                    }
                }
                if features.detailedReasoning {
                    observer.contentStarted = { @MainActor source in
                        manual.contentStarted(source: source)
                    }
                }
            } else if let autoRunToken {
                let manual = manualAnswer
                let baseStarted = observer.started
                let baseBatch = observer.batchFinished
                observer.started = { @MainActor questions, batches in
                    await baseStarted(questions, batches)
                    guard manual.isActiveAuto(autoRunToken) else { return }
                    manual.solverStarted(questions: questions, batches: batches)
                }
                observer.batchFinished = { @MainActor answered, failed in
                    await baseBatch(answered, failed)
                    guard manual.isActiveAuto(autoRunToken) else { return }
                    manual.solverBatchFinished(answered: answered, failed: failed)
                }
                if features.autoSolveReasoning {
                    observer.reasoning = { @MainActor source, delta in
                        guard manual.isActiveAuto(autoRunToken) else { return }
                        manual.appendReasoning(source: source, delta: delta)
                    }
                }
                if features.liveBatchAnswers {
                    observer.batchAnswers = { @MainActor source, items in
                        guard manual.isActiveAuto(autoRunToken) else { return }
                        manual.recordBatchAnswers(source: source, items: items)
                    }
                }
                if features.detailedReasoning {
                    observer.contentStarted = { @MainActor source in
                        guard manual.isActiveAuto(autoRunToken) else { return }
                        manual.contentStarted(source: source)
                    }
                }
            }
            let launchedAutoToken = autoRunToken
            solvingCount += 1
            app.beginSolving()
            Task {
                do {
                    let answers = try await Solver.solve(snapshot, activeID: activeID, folio: folio, general: general, allowPartial: allowPartial, observer: observer)
                    logInfo("求解返回 \(answers.count) 条答案，耗时 \(Int(Date().timeIntervalSince(started) * 1000)) ms")
                    await MainActor.run {
                        tracker.finish(error: nil)
                        DailyStatsStore.shared.addQuestions(self.id, answers.count)
                        if self.manualAnswer.isActive {
                            self.manualAnswer.recordAnswers(answers)
                            if self.manualAnswer.isAuto {
                                if let autoRunToken = launchedAutoToken {
                                    self.manualAnswer.autoSolverReturned(token: autoRunToken, answerCount: answers.count)
                                }
                            } else {
                                self.manualAnswer.noteSolveReturned()
                            }
                        }
                        self.solvingCount = max(0, self.solvingCount - 1)
                        app.endSolving()
                        done(.success(.array(answers.map { $0.json })))
                    }
                } catch {
                    let message = Solver.describe(error)
                    logError("求解失败，耗时 \(Int(Date().timeIntervalSince(started) * 1000)) ms: \(message)")
                    await MainActor.run {
                        tracker.finish(error: message)
                        if self.manualAnswer.isAuto, let autoRunToken = launchedAutoToken,
                           self.manualAnswer.isActiveAuto(autoRunToken) {
                            self.manualAnswer.autoSolverFailed(token: autoRunToken, message: message)
                        }
                        self.solvingCount = max(0, self.solvingCount - 1)
                        app.endSolving()
                        done(.failure(error))
                    }
                }
            }

        default:
            done(.failure(QuizError("command \(cmd) not found")))
        }
    }
}

// MARK: Navigation (on_navigation + on_page_load)

extension AccountSession: WKNavigationDelegate {
    private static let passThroughSchemes: Set<String> = ["about", "blob", "data", "javascript"]

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let url = navigationAction.request.url
        let isMain = navigationAction.targetFrame?.isMainFrame ?? true
        let scheme = url?.scheme?.lowercased() ?? ""
        guard isMain, !Self.passThroughSchemes.contains(scheme) else {
            return .allow
        }
        let kind = URLClassifier.classify(url)
        let allowed = kind != .unknown
        logDebug("账号 [\(id)] \(allowed ? "放行" : "拦截")了 \(kind.rawValue) 页面的导航请求：\(url?.absoluteString ?? "")")
        if allowed && navigationAction.targetFrame == nil, let url {
            // A new-window request: open it in this account's view.
            load(url)
            return .cancel
        }
        return allowed ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if manualAnswer.isVisible {
            manualAnswer.cancel(reason: "页面已刷新或跳转")
        }
        isLoading = true
    }

    /// wry reports `PageLoadEvent::Started` on commit: only a document that actually replaces the
    /// page ends its confirmation. A provisional load that fails or turns into a download leaves
    /// the old page (and its pending prompt) in place.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        pageRun = nil
        cancelPrompt()
        RunActivityController.shared.refresh()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        pageTitle = webView.title ?? ""
        pageFinished(webView.url)
        // The new document normally asked for it with `hello`; send it again in case it did not.
        pushPageKeepAlive()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        logWarn("账号 [\(id)] 页面加载失败：\(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        logWarn("账号 [\(id)] 页面加载失败：\(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        logError("账号 [\(id)] 的网页进程被系统终止（可能内存不足），正在重新加载")
        AppLog.shared.log(.error, "[\(accountName)] ⚠️ 网页进程被系统终止（应用\(AppStateText.current)），正在重新加载", target: "keepalive")
        cancelPrompt()
        progress = CourseProgress()
        app?.refreshRunningState()
        if let url = history.current ?? webView.url {
            load(url)
        } else {
            webView.reload()
        }
    }
}

// MARK: Page dialogs and window.open

extension AccountSession: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, URLClassifier.classify(url) != .unknown {
            load(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            PagePanels.present(title: nil, message: message, buttons: [("确定", true)]) { _ in continuation.resume() }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            PagePanels.present(title: nil, message: message, buttons: [("取消", false), ("确定", true)]) { continuation.resume(returning: $0) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            PagePanels.prompt(message: prompt, defaultText: defaultText) { continuation.resume(returning: $0) }
        }
    }
}

/// UIAlertController presenter for the page's own alert/confirm/prompt.
@MainActor
enum PagePanels {
    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    static func present(title: String?, message: String, buttons: [(String, Bool)], completion: @escaping (Bool) -> Void) {
        guard let top = topController() else {
            completion(false)
            return
        }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (label, value) in buttons {
            alert.addAction(UIAlertAction(title: label, style: value ? .default : .cancel) { _ in completion(value) })
        }
        top.present(alert, animated: true)
    }

    static func prompt(message: String, defaultText: String?, completion: @escaping (String?) -> Void) {
        guard let top = topController() else {
            completion(nil)
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completion(nil) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { [weak alert] _ in
            completion(alert?.textFields?.first?.text ?? "")
        })
        top.present(alert, animated: true)
    }
}

/// Bundled copies of the desktop injected/ entries (built by ios/tools/build-injected.mjs).
enum ScriptLibrary {
    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    static func source(_ name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[name] { return cached }
        guard let text = Resources.text("Scripts/\(name).js") else { return nil }
        cache[name] = text
        return text
    }
}
