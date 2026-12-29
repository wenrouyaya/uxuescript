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

/// 1.5 (57): one streamed reasoning section (per batch) for the detailed view.
struct ManualAnswerReasoningBlock: Identifiable, Equatable {
    let source: String
    var text: String
    var id: String { source }
}

/// 1.5.1 (58): how a manual run ended — the session turns it into the Live Activity's final state.
enum ManualAnswerFinish: Equatable {
    case completed(filled: Int, total: Int, skipped: Int)
    case partial(filled: Int, total: Int, skipped: Int, message: String)
    case failed(message: String, filled: Int, total: Int, skipped: Int)
    case stopped(reason: String, filled: Int, total: Int, skipped: Int)
    case discarded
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
    /// 1.5 (57): true while a normal (automatic) task is projected through this controller.
    @Published private(set) var isAuto = false
    /// 1.5 (57): switches snapshotted at run start.
    @Published private(set) var detailedReasoning = true
    @Published private(set) var reasoningEnabled = true
    @Published private(set) var showLiveAnswers = true
    @Published private(set) var showFillProgress = true
    @Published private(set) var expectPageFill = false
    /// 1.5 (57): model started writing answers / per-batch reasoning blocks / page skipped count.
    @Published private(set) var answering = false
    @Published private(set) var reasoningBlocks: [ManualAnswerReasoningBlock] = []
    @Published private(set) var skippedCount = 0
    /// 1.7.6 (82): real-time tool stage (web search / dynamic font decoding) shown in the status strip.
    @Published private(set) var toolStatus: AIToolStatus?

    private(set) var token = ""
    private var pendingReasoning = ""
    private var pendingBlocks: [(String, String)] = []
    private var lastReasoningSource = ""
    private var flushScheduled = false
    private var autoDismissTask: Task<Void, Never>?
    private var autoFillTimeoutTask: Task<Void, Never>?
    private var toolToken = 0

    /// 1.5.1 (58): phase changes of a manual run (refresh the Live Activity / keep-alive).
    var onChange: (() -> Void)?
    /// 1.5.1 (58): the manual run reached a final state.
    var onFinish: ((ManualAnswerFinish) -> Void)?

    private func notifyChange() {
        guard !isAuto else { return }
        onChange?()
    }

    private func finish(_ outcome: ManualAnswerFinish) {
        guard !isAuto else { return }
        onFinish?(outcome)
    }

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
        cancelAutoTasks()
        token = runToken
        isAuto = false
        reasoningEnabled = true
        detailedReasoning = session.app?.config.features.detailedReasoning ?? true
        showLiveAnswers = session.app?.config.features.liveBatchAnswers ?? true
        showFillProgress = true
        expectPageFill = false
        answering = false
        reasoningBlocks = []
        skippedCount = 0
        pendingBlocks = []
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
        notifyChange()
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
                self.notifyChange()
                self.finish(.failed(message: message, filled: self.filled, total: self.total, skipped: self.skippedCount))
                self.offerReturn(session)
            }
        }
    }

    /// Native-side dismissal of the completion / partial / failed panel; filled answers stay on the page.
    func dismiss() {
        guard !isActive else { return }
        guard !isAuto else { autoDismiss(); return }
        cancelAutoTasks()
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        lastReasoningSource = ""
        startedAt = nil
        finishedAt = nil
    }

    /// 1.5 (57): auto runs never wait for a submit click — they clear themselves when finished.
    private func autoDismiss() {
        cancelAutoTasks()
        isAuto = false
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        pendingBlocks = []
        lastReasoningSource = ""
        flushScheduled = false
        startedAt = nil
        finishedAt = nil
        total = 0
        filled = 0
        batchDone = 0
        batchTotal = 0
        self.reasoning = ""
        reasoningBlocks = []
        answers = []
        skipped = []
        skippedCount = 0
        failure = ""
        answering = false
    }

    /// Page navigation / refresh cancels the run (including a completion bar whose filled answers
    /// just went away): late solver or script callbacks are ignored.
    func cancel(reason: String) {
        guard phase != .idle, phase != .submitted else { return }
        let wasManualActive = !isAuto && isActive
        let stoppedFilled = filled
        let stoppedTotal = total
        let stoppedSkipped = skippedCount
        logInfo("[识别本页题目] 已停止：\(reason)")
        cancelAutoTasks()
        isAuto = false
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        pendingBlocks = []
        lastReasoningSource = ""
        startedAt = nil
        finishedAt = nil
        total = 0
        filled = 0
        batchDone = 0
        batchTotal = 0
        reasoning = ""
        reasoningBlocks = []
        answers = []
        skipped = []
        skippedCount = 0
        failure = ""
        answering = false
        notifyChange()
        if wasManualActive {
            finish(.stopped(reason: reason, filled: stoppedFilled, total: stoppedTotal, skipped: stoppedSkipped))
        }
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
        guard !isAuto else { return }
        guard let incoming = args["token"]?.stringValue, !token.isEmpty, incoming == token else { return }
        guard let event = args["event"]?.stringValue else { return }
        switch event {
        case "identified":
            total = args["total"]?.intValue ?? total
            if phase == .detecting { phase = .thinking }
            notifyChange()
        case "filling":
            total = args["total"]?.intValue ?? total
            filled = args["filled"]?.intValue ?? filled
            if isActive { phase = .filling }
            notifyChange()
        case "completed":
            total = args["total"]?.intValue ?? total
            filled = args["filled"]?.intValue ?? filled
            skipped = []
            skippedCount = 0
            flushReasoning()
            phase = .completed
            finishedAt = Date()
            logInfo("[识别本页题目] 已填写 \(filled) 道题，等待确认提交")
            notifyChange()
            finish(.completed(filled: filled, total: total, skipped: 0))
            offerReturn(session)
        case "partial":
            total = args["total"]?.intValue ?? total
            filled = args["filled"]?.intValue ?? filled
            skipped = args["skipped"]?.arrayValue?.compactMap(\.stringValue) ?? []
            skippedCount = skipped.count
            failure = args["failed"]?.stringValue ?? ""
            flushReasoning()
            phase = .partial
            finishedAt = Date()
            logWarn("[识别本页题目] 已填写 \(filled) 道题，需人工处理 \(skipped.count) 道，未自动提交")
            notifyChange()
            finish(.partial(filled: filled, total: total, skipped: skippedCount, message: failure))
            offerReturn(session)
        case "failed":
            failure = args["message"]?.stringValue ?? "作答没有完成"
            flushReasoning()
            phase = .failed
            finishedAt = Date()
            logError("[识别本页题目] 失败：\(failure)")
            notifyChange()
            finish(.failed(message: failure, filled: filled, total: total, skipped: skippedCount))
            offerReturn(session)
        case "no_questions":
            resetQuietly()
            finish(.discarded)
        default:
            break
        }
    }

    private func resetQuietly() {
        cancelAutoTasks()
        isAuto = false
        phase = .idle
        expanded = false
        awaitingReturn = false
        token = ""
        pendingReasoning = ""
        pendingBlocks = []
        lastReasoningSource = ""
        reasoningBlocks = []
        startedAt = nil
        finishedAt = nil
        toolToken += 1
        toolStatus = nil
        notifyChange()
    }

    private func offerReturn(_ session: AccountSession) {
        if session.app?.returnToCourseForManualAnswer(session) == true {
            awaitingReturn = false
        } else {
            awaitingReturn = true
        }
    }

    // MARK: Tool stages (1.7.6)

    /// Updates the tool stage; outcomes clear themselves (in-progress stages also have a safety timeout)
    /// so the status never stays stuck after completion, failure or fallback.
    func setToolStatus(_ status: AIToolStatus?) {
        toolToken += 1
        let token = toolToken
        toolStatus = status
        guard let status else { return }
        let delay: TimeInterval = status.isInProgress ? 30 : 4
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, self.toolToken == token else { return }
            self.toolStatus = nil
        }
    }

    // MARK: Native solver progress

    func solverStarted(questions: Int, batches: Int) {
        guard isActive else { return }
        batchTotal = batches
        batchDone = 0
        if total == 0 { total = questions }
        if phase == .detecting || phase == .filling { phase = .thinking }
        notifyChange()
    }

    func solverBatchFinished(answered: Int, failed: Bool) {
        guard isActive else { return }
        batchDone = min(batchTotal, batchDone + 1)
    }

    func noteSolveReturned() {
        guard isActive, !isAuto else { return }
        flushReasoning()
        if phase == .thinking {
            phase = .filling
            notifyChange()
        }
    }

    func recordAnswers(_ items: [AnswerItem]) {
        guard phase != .idle, phase != .submitted else { return }
        var merged = answers
        for item in items where !merged.contains(where: { $0.index == item.index }) {
            merged.append(item)
        }
        if merged.count != answers.count { answers = merged }
    }

    /// 1.5 (57): per-batch answers arrive as soon as that batch passed the self-check.
    func recordBatchAnswers(source: String, items: [AnswerItem]) {
        guard isActive || phase == .completed || phase == .partial else { return }
        recordAnswers(items)
    }

    /// 1.5 (57): detailed stream only — the model moved from thinking to writing answers.
    func contentStarted(source: String) {
        guard isActive, detailedReasoning else { return }
        if !answering { answering = true }
    }

    func appendReasoning(source: String, delta: String) {
        guard isActive, reasoningEnabled, !delta.isEmpty else { return }
        if phase == .detecting {
            phase = .thinking
            notifyChange()
        }
        if detailedReasoning {
            pendingBlocks.append((source, delta))
        } else {
            if source != lastReasoningSource {
                lastReasoningSource = source
                pendingReasoning += (pendingReasoning.isEmpty ? "" : "\n\n") + source + "\n"
            }
            pendingReasoning += delta
        }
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
        if detailedReasoning {
            guard !pendingBlocks.isEmpty else { return }
            var blocks = reasoningBlocks
            for (source, delta) in pendingBlocks {
                if let index = blocks.firstIndex(where: { $0.source == source }) {
                    blocks[index].text += delta
                } else {
                    blocks.append(ManualAnswerReasoningBlock(source: source, text: delta))
                }
            }
            pendingBlocks.removeAll()
            // 1.5 (57): keep up to 60 000 characters, dropping the oldest text first.
            var totalChars = blocks.reduce(0) { $0 + $1.source.count + $1.text.count + 1 }
            while totalChars > 60_000, !blocks.isEmpty {
                let overflow = totalChars - 60_000
                if blocks[0].text.count <= overflow {
                    totalChars -= blocks[0].source.count + blocks[0].text.count + 1
                    blocks.removeFirst()
                } else {
                    blocks[0].text = String(blocks[0].text.dropFirst(overflow))
                    totalChars = 60_000
                }
            }
            reasoningBlocks = blocks
            reasoning = blocks.map { "\($0.source)\n\($0.text)" }.joined(separator: "\n\n")
            return
        }
        guard !pendingReasoning.isEmpty else { return }
        let combined = reasoning + pendingReasoning
        pendingReasoning = ""
        reasoning = combined.count > 12_000 ? String(combined.suffix(10_000)) : combined
    }

    // MARK: 1.5 (57) automatic answer run

    /// Starts projecting a normal `solve_questions` run (作业 / 考试 / 章节测验 / 讨论回帖).
    /// Returns the run token; late callbacks from an older run are ignored.
    @discardableResult
    func beginAuto(total: Int, detailed: Bool, reasoning: Bool, liveAnswers: Bool,
                   fillProgress: Bool, expectPageFill: Bool) -> String {
        cancelAutoTasks()
        let runToken = UUID().uuidString
        token = runToken
        isAuto = true
        phase = .thinking
        self.total = max(0, total)
        filled = 0
        batchDone = 0
        batchTotal = 0
        self.reasoning = ""
        reasoningBlocks = []
        answers = []
        skipped = []
        skippedCount = 0
        failure = ""
        expanded = false
        awaitingReturn = false
        startedAt = Date()
        finishedAt = nil
        detailedReasoning = detailed
        reasoningEnabled = reasoning
        showLiveAnswers = liveAnswers
        showFillProgress = fillProgress
        self.expectPageFill = expectPageFill
        answering = false
        pendingReasoning = ""
        pendingBlocks = []
        lastReasoningSource = ""
        flushScheduled = false
        return runToken
    }

    func isActiveAuto(_ runToken: String) -> Bool {
        isAuto && isActive && token == runToken
    }

    /// Solver returned the full answer list; the page script now fills it (or the 讨论 reply is ready).
    func autoSolverReturned(token runToken: String, answerCount: Int) {
        guard isActiveAuto(runToken) else { return }
        flushReasoning()
        if !showFillProgress {
            autoDismiss()
            return
        }
        if expectPageFill {
            phase = .filling
            scheduleAutoFillTimeout(token: runToken)
        } else {
            filled = max(filled, answerCount)
            phase = .completed
            finishedAt = Date()
            scheduleAutoDismiss(after: 3)
        }
    }

    func autoSolverFailed(token runToken: String, message: String) {
        guard isActiveAuto(runToken) else { return }
        flushReasoning()
        failure = message
        phase = .failed
        finishedAt = Date()
        scheduleAutoDismiss(after: 6)
    }

    /// `[uxs:autoFill]` from questions/page.js (filled / total / skipped / done).
    func autoFillProgress(filled count: Int, total pageTotal: Int, skipped: Int, done: Bool) {
        if !isAuto {
            guard isActive else { return }
            var changed = false
            if pageTotal > 0 && total == 0 { total = pageTotal; changed = true }
            if count > filled { filled = min(count, max(total, count)); changed = true }
            if skipped > skippedCount { skippedCount = skipped; changed = true }
            if phase == .thinking && count > 0 { phase = .filling; changed = true }
            if changed { notifyChange() }
            return
        }
        guard isAuto, showFillProgress, phase == .filling else { return }
        if pageTotal > 0 { total = pageTotal }
        if count > filled { filled = min(count, max(total, count)) }
        if skipped > skippedCount { skippedCount = skipped }
        guard done else { return }
        autoFillTimeoutTask?.cancel()
        phase = skipped > 0 ? .partial : .completed
        finishedAt = Date()
        scheduleAutoDismiss(after: 4)
    }

    private func scheduleAutoFillTimeout(token runToken: String) {
        autoFillTimeoutTask?.cancel()
        autoFillTimeoutTask = Task { @MainActor [weak self] in
            // 1.7.4 (80)：页面没有回传整次完成时只收起过程提示，不把「本页填完」当成整次完成。
            try? await Task.sleep(nanoseconds: 300_000_000_000)
            guard !Task.isCancelled, let self, self.isActiveAuto(runToken), self.phase == .filling else { return }
            self.autoDismiss()
        }
    }

    private func scheduleAutoDismiss(after seconds: Double) {
        autoDismissTask?.cancel()
        autoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.isAuto, !self.isActive else { return }
            self.autoDismiss()
        }
    }

    private func cancelAutoTasks() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        autoFillTimeoutTask?.cancel()
        autoFillTimeoutTask = nil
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
