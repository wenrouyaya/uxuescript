import SwiftUI
import WebKit

/// 1.3 Beta (39) 「识别本页题目并作答」: a 课程 toolbar button, shown while 「其他任务点里的题也作答（实验）」 is on.
/// 1.4.5 (55): a tap starts a native `ManualAnswerController` run: the floating status strip reports
/// 识别中 / AI 思考中 (with streamed reasoning when the provider returns any) / 填写中; finishing
/// returns to the 课程 web page and asks whether to submit. Nothing is drawn inside the web page.
struct ManualAnswerButton: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    init(session: AccountSession) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
    }

    var body: some View {
        if app.config.options.answerOtherTasks {
            Button {
                manual.start(session: session)
            } label: {
                Image(systemName: "text.viewfinder")
            }
            .accessibilityLabel("识别本页题目并作答")
            .disabled(session.liveSnapshot.running || manual.isActive)
        }
    }
}

/// 1.4.5 (55): state of one account's manual 「识别本页题目并作答」 run. Kept per `AccountSession`,
/// so switching accounts never crosses runs; views only project this state (top strip on 课程,
/// compact docking pill on the other pages).
@MainActor
final class ManualAnswerController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case detecting
        case thinking
        case filling
        case completed
        case partial
        case failed
        case submitted
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var total = 0
    @Published private(set) var filled = 0
    @Published private(set) var batchDone = 0
    @Published private(set) var batchTotal = 0
    @Published private(set) var reasoning = ""
    @Published private(set) var answers: [AnswerItem] = []
    @Published private(set) var skipped: [String] = []
    @Published private(set) var failure = ""
    @Published var expanded = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var finishedAt: Date?
    /// Completion is waiting for the user to come back to the 课程 page (a native prompt is open,
    /// another account is active, or the workspace is behind the welcome layer).
    @Published private(set) var awaitingReturn = false

    private(set) var token = ""
    private var pendingReasoning = ""
    private var lastReasoningSource = ""
    private var flushScheduled = false

    var isActive: Bool {
        phase == .detecting || phase == .thinking || phase == .filling
    }

    var isVisible: Bool {
        phase != .idle && phase != .submitted
    }

    // MARK: Actions

    /// Starts one run: immediately enters 识别中, then runs the bundled `manual-answer.js` once in
    /// the account's main frame. The script reports progress back through `manual_answer_status`.
    func start(session: AccountSession) {
        guard !isActive else { return }
        guard let source = ScriptLibrary.source("manual-answer") else {
            logError("缺少内置脚本 manual-answer.js")
            return
        }
        let runToken = UUID().uuidString
        token = runToken
        phase = .detecting
        total = 0
        filled = 0
        batchDone = 0
        batchTotal = 0
        reasoning = ""
        pendingReasoning = ""
        lastReasoningSource = ""
        flushScheduled = false
        answers = []
        skipped = []
        failure = ""
        expanded = false
        awaitingReturn = false
        startedAt = Date()
        finishedAt = nil
        logInfo("[识别本页题目] 开始识别当前页面")
        let tokenLiteral = JSON.string(runToken).serialized
        let script = "window.__uxsManualAnswerToken = \(tokenLiteral);\nwindow.__uxsManualAnswerSubmit = null;\n" + source + "\n;undefined;"
        session.webView.evaluateJavaScript(script) { [weak self, weak session] _, error in
            guard let error else { return }
            let message = error.localizedDescription
            Task { @MainActor [weak self, weak session] in
                guard let self, let session, self.token == runToken else { return }
                logError("「识别本页题目并作答」脚本执行失败：\(message)")
                self.failure = message
                self.phase = .failed
                self.finishedAt = Date()
                self.offerReturn(session)
            }
        }
    }

    /// Native-side dismissal of the completion / partial / failed panel; filled answers stay on the page.
    func dismiss() {
        guard !isActive else { return }
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        lastReasoningSource = ""
        startedAt = nil
        finishedAt = nil
    }

    /// Page navigation / refresh cancels the run (including a completion bar whose filled answers
    /// just went away): late solver or script callbacks are ignored.
    func cancel(reason: String) {
        guard phase != .idle, phase != .submitted else { return }
        logInfo("[识别本页题目] 已停止：\(reason)")
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        lastReasoningSource = ""
        startedAt = nil
        finishedAt = nil
        total = 0
        filled = 0
        batchDone = 0
        batchTotal = 0
        reasoning = ""
        answers = []
        skipped = []
        failure = ""
    }

    /// The completion panel's 提交 button: runs the page's submit closure (existing review / submit
    /// helpers). Only available after a clean completed run and only from the 课程 page.
    func submit(session: AccountSession) {
        guard phase == .completed else { return }
        phase = .submitted
        expanded = false
        awaitingReturn = false
        logInfo("[识别本页题目] 用户选择提交，开始提交前复核")
        session.webView.evaluateJavaScript("window.__uxsManualAnswerSubmit && window.__uxsManualAnswerSubmit(); undefined;") { [weak self] _, error in
            guard let error else { return }
            let message = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                logError("「识别本页题目并作答」提交失败：\(message)")
                self.phase = .completed
                self.failure = message
            }
        }
    }

    /// From another tab's compact pill when completion could not switch back automatically.
    func retryReturn(session: AccountSession) {
        guard !isActive else { return }
        if session.app?.returnToCourseForManualAnswer(session) == true {
            awaitingReturn = false
        }
    }

    // MARK: Script status (bridge `manual_answer_status`)

    func handle(args: JSON, session: AccountSession) {
        guard let incoming = args["token"]?.stringValue, !token.isEmpty, incoming == token else { return }
        guard let event = args["event"]?.stringValue else { return }
        switch event {
        case "identified":
            total = args["total"]?.intValue ?? total
            if phase == .detecting { phase = .thinking }
        case "filling":
            if isActive { phase = .filling }
        case "completed":
            total = args["total"]?.intValue ?? total
            filled = args["filled"]?.intValue ?? filled
            flushReasoning()
            phase = .completed
            finishedAt = Date()
            logInfo("[识别本页题目] 已填写 \(filled) 道题，等待确认提交")
            offerReturn(session)
        case "partial":
            total = args["total"]?.intValue ?? total
            filled = args["filled"]?.intValue ?? filled
            skipped = args["skipped"]?.arrayValue?.compactMap(\.stringValue) ?? []
            failure = args["failed"]?.stringValue ?? ""
            flushReasoning()
            phase = .partial
            finishedAt = Date()
            logWarn("[识别本页题目] 已填写 \(filled) 道题，需人工处理 \(skipped.count) 道，未自动提交")
            offerReturn(session)
        case "failed":
            failure = args["message"]?.stringValue ?? "作答没有完成"
            flushReasoning()
            phase = .failed
            finishedAt = Date()
            logError("[识别本页题目] 失败：\(failure)")
            offerReturn(session)
        case "no_questions":
            resetQuietly()
        default:
            break
        }
    }

    private func resetQuietly() {
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        lastReasoningSource = ""
        startedAt = nil
        finishedAt = nil
    }

    private func offerReturn(_ session: AccountSession) {
        if session.app?.returnToCourseForManualAnswer(session) == true {
            awaitingReturn = false
        } else {
            awaitingReturn = true
        }
    }

    // MARK: Native solver progress

    func solverStarted(questions: Int, batches: Int) {
        guard isActive else { return }
        batchTotal = batches
        batchDone = 0
        if total == 0 { total = questions }
        if phase == .detecting || phase == .filling { phase = .thinking }
    }

    func solverBatchFinished(answered: Int, failed: Bool) {
        guard isActive else { return }
        batchDone = min(batchTotal, batchDone + 1)
    }

    func noteSolveReturned() {
        guard isActive else { return }
        flushReasoning()
        if phase == .thinking { phase = .filling }
    }

    func recordAnswers(_ items: [AnswerItem]) {
        guard phase != .idle, phase != .submitted else { return }
        for item in items where !answers.contains(where: { $0.index == item.index }) {
            answers.append(item)
        }
    }

    func appendReasoning(source: String, delta: String) {
        guard isActive, !delta.isEmpty else { return }
        if phase == .detecting { phase = .thinking }
        if source != lastReasoningSource {
            lastReasoningSource = source
            pendingReasoning += (pendingReasoning.isEmpty ? "" : "\n\n") + source + "\n"
        }
        pendingReasoning += delta
        if !flushScheduled {
            flushScheduled = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.flushReasoning()
            }
        }
    }

    private func flushReasoning() {
        flushScheduled = false
        guard !pendingReasoning.isEmpty else { return }
        let combined = reasoning + pendingReasoning
        pendingReasoning = ""
        reasoning = combined.count > 12_000 ? String(combined.suffix(10_000)) : combined
    }
}

/// 1.4.5 (55): completion auto-return. Only switches tabs when the workspace is really in front
/// and no native prompt is open; the 课程 cover is dismissed on the way so the web page and its
/// completion bar are visible. Returns false when the caller should keep the compact 「已作答 ·
/// 去提交」 pill on the current page instead.
extension AppModel {
    @MainActor
    func returnToCourseForManualAnswer(_ session: AccountSession) -> Bool {
        guard LayerModel.shared.layer == .workspace, activeSession === session else { return false }
        if let prompt = session.prompt, prompt.isOpen { return false }
        if selectedTab != .course { selectedTab = .course }
        let cover = CourseCoverModel.shared
        if cover.shown {
            withAnimation(.easeOut(duration: CourseCoverTiming.fadeOut)) {
                cover.enter()
            }
        }
        return true
    }
}
