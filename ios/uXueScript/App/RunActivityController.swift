import ActivityKit
import Foundation
import UIKit

/// What kind of task an account is running (the Live Activity's 类型).
enum LiveRunKind: String {
    case course = "课程"
    case work = "作业"
    case exam = "考试"
}

/// What one account shows right now, read from its `AccountSession` (`liveSnapshot`). `running`
/// is the same running state the 进度 tab labels 运行中, widened to the documents in between
/// (return trip of a task page, resume after it, paged exam reloads) and to 作业/考试 answering.
struct LiveRunSnapshot: Equatable {
    var running = false
    var kind: LiveRunKind = .course
    var course: String?
    var chapter = ChapterProgress()
    /// What last changed `chapter` (log only, not shown).
    var chapterSource: String?
    var step: String?
    var waitingConfirm = false
}

/// Drives the task Live Activity (Dynamic Island / Lock Screen).
///
/// * START: an account's `liveSnapshot.running` becomes true (checked on every status / page /
///   solve / prompt change through `refresh()`).
/// * Every account that runs at the same time joins one activity ("run"): the shown account is the
///   selected one if it runs, else the first running one in tab order, plus "等 N 个账号".
/// * END of one account: an explicit outcome (course `finish` → 已完成, `cancel` → 已停止,
///   the 作业/考试 page's result confirm → 已完成 / 失败, account closed → 已停止), or the
///   running state staying off for `endGrace` seconds (reloads between tasks do not count) →
///   已停止 after a toolbar navigation, else 已中断. When the last account ends, the activity
///   shows the final state for a while and ends.
/// * AI answering inside a run (`solve_questions`) adds question / batch progress; 测试连接 never
///   reaches this controller.
/// * All ActivityKit calls go through one serial queue; updates are throttled to ≥3 s, merged,
///   skipped when nothing visible changed, and refreshed every 10 min so a long video does not
///   look stale.
@MainActor
final class RunActivityController {
    static let shared = RunActivityController()

    enum Outcome {
        case completed
        case failed(String)
        case stopped(String?)
        case interrupted(String?)
    }

    private struct Job {
        let totalQuestions: Int
        let totalBatches: Int
        var doneBatches = 0
        var solvedQuestions = 0
        var failedBatches = 0
    }

    private struct AccountRun {
        let accountID: UUID
        var name: String
        var snapshot: LiveRunSnapshot
        var jobs: [UUID: Job] = [:]
        /// Questions answered by finished, successful solves.
        var solved = 0
        /// Failed batches of finished solves.
        var failedBatches = 0
        /// Solves that threw.
        var failedSolves = 0
        var firstError: String?
        var outcome: Outcome?
        /// Build 25: end-of-run summary inputs — chapters already finished when the run was first
        /// seen with a chapter count, and the skip counter at the start.
        var startCompleted: Int?
        var tallyAtStart = RunTally()
        var summaryTitle: String?
        var summaryLine: String?
        /// Outcome used when the running state stays off for the grace period.
        var stopReason: Outcome?

        var isLive: Bool { outcome == nil }
    }

    private typealias State = SolveActivityAttributes.ContentState
    private typealias TaskActivity = Activity<SolveActivityAttributes>

    private static let minimumUpdateInterval: TimeInterval = 3
    /// Running state must stay off this long before an account's run counts as ended (page loads
    /// between two tasks / after a return trip, like the keep-awake grace).
    private static let endGrace: TimeInterval = 15
    private static let finishedVisibleFor: TimeInterval = 4 * 60
    private static let stoppedVisibleFor: TimeInterval = 60
    private static let staleAfter: TimeInterval = 30 * 60
    private static let heartbeatInterval: TimeInterval = 10 * 60

    private weak var app: AppModel?
    private var runs: [UUID: AccountRun] = [:]
    private var jobOwner: [UUID: UUID] = [:]
    private var grace: [UUID: Task<Void, Never>] = [:]
    /// Accounts whose run just ended with an explicit outcome while their running signal was still
    /// on: no new run until the signal has been off once (no end → start flapping).
    private var waitForIdle: Set<UUID> = []
    private var lastEnded: UUID?

    private var runID = 0
    /// 1.2 Beta (30): the video each account's page plays (keep-alive heartbeat, 视频进度).
    private var videos: [UUID: LiveVideo] = [:]
    /// 1.2 Beta (30): when a toolbar / cover navigation (主页 / 刷新 / ‹ ›) last stopped an account's run.
    /// The page still reports 运行中 for a moment after the navigation (until the new document
    /// loads), which used to clear the 已停止 reason and end the run as 已中断 instead.
    private var stopMarkedAt: [UUID: Date] = [:]
    private static let stopMarkHold: TimeInterval = 8
    private var runStarted = Date()
    private var runActive = false
    /// Whether the current run already has (or had) an activity; a user-dismissed one is not recreated.
    private var runRequested = false
    private var current: (run: Int, activity: TaskActivity)?
    private var queue: Task<Void, Never>?
    private var lastPush = Date.distantPast
    private var lastSent: State?
    private var pendingPush: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    /// 1.2 (34) 「后台中断提示」: when the shown state last changed (real progress), and whether the app
    /// itself saw the run stall in the background (pushed as `backgroundPaused`).
    private var lastProgressAt = Date()
    private var backgroundPaused = false
    private var loggedDisabled = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RunActivityController.shared.applicationWillTerminate() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RunActivityController.shared.applicationDidBecomeActive() }
        })
    }

    // MARK: Lifecycle

    /// Called once from `AppModel.init`: remembers the model and ends activities left over from an
    /// earlier launch (crash, force quit, update).
    func attach(_ app: AppModel) {
        self.app = app
        // 1.2 Beta (30): the keep-alive heartbeat line (PageKeepAlive.receiveBeat, unchanged) carries the
        // page's video position; read it from the log instead of changing the web layer.
        AppLog.keepaliveTap = { line, date in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { RunActivityController.shared.noteBeat(line, at: date) }
            }
        }
        // 1.2 (33): the 作业 page's per-question fill count (work.js logs it after each filled question).
        AppLog.fillProgressTap = { line in
            guard let parsed = FillProgressMessage.parse(line) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { RunActivityController.shared.pageFillProgress(parsed) }
            }
        }
        enqueue {
            let stale = TaskActivity.activities
            guard !stale.isEmpty else { return }
            for activity in stale {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            logInfo("[灵动岛] 已结束上次运行遗留的 \(stale.count) 个实时活动")
        }
    }

    /// An activity can only be requested in the foreground; a run that became 运行中 in the
    /// background gets its activity when the app comes back (scenePhase .active / didBecomeActive).
    func applicationDidBecomeActive() {
        // 1.2 (34): back in front — the next update clears 「已暂停」 (also the stale state: new staleDate).
        lastProgressAt = Date()
        if backgroundPaused {
            backgroundPaused = false
            logInfo("[灵动岛] 回到前台，取消「已暂停」提示")
            if runActive && runRequested { sendUpdate(force: true) }
        }
        refresh()
        if runActive && !runRequested { startActivity() }
    }

    private func applicationWillTerminate() {
        pendingPush?.cancel()
        pendingPush = nil
        heartbeat?.cancel()
        heartbeat = nil
        let state: State? = runActive ? makeState(forced: .interrupted, detail: "应用已退出") : nil
        let activities = TaskActivity.activities
        runActive = false
        current = nil
        guard !activities.isEmpty else { return }
        // The process is about to exit: end the activities synchronously (bounded wait, so a slow
        // ActivityKit can never hang termination).
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            for activity in activities {
                if let state, activity.activityState == .active {
                    await activity.end(ActivityContent(state: state, staleDate: nil),
                                       dismissalPolicy: .after(Date().addingTimeInterval(120)))
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2)
    }

    // MARK: Account runs

    /// Re-reads every account's running state. Called on every course status, page load, exam
    /// state, solve start/end, prompt change and account change (via `AppModel.refreshRunningState`).
    func refresh() {
        guard let app else { return }
        // Accounts that were closed (or replaced by a reset) while running.
        for (id, run) in runs where run.isLive && app.sessions[id] == nil {
            endAccount(id, outcome: .stopped("账号已关闭"))
        }
        var changed = false
        for account in app.accounts {
            let id = account.id
            guard let session = app.sessions[id] else { continue }
            let snapshot = session.liveSnapshot
            if snapshot.running {
                if waitForIdle.contains(id) { continue }
                if var run = runs[id], run.isLive {
                    if let pending = grace.removeValue(forKey: id) {
                        pending.cancel()
                        logDebug("[灵动岛] \(account.name) 的任务继续运行")
                    }
                    run.name = account.name
                    // A navigation just stopped this run: the old document still reports 运行中 until
                    // the new one loads — keep the 已停止 reason (1.2 Beta (30) fix).
                    if let marked = stopMarkedAt[id], Date().timeIntervalSince(marked) < Self.stopMarkHold {
                        // keep run.stopReason
                    } else {
                        stopMarkedAt[id] = nil
                        run.stopReason = nil
                    }
                    run.snapshot = Self.merge(run.snapshot, snapshot)
                    // 1.2 (32): the page's confirm after filling → its answers count as filled.
                    if snapshot.waitingConfirm, snapshot.kind != .course, pageQuestions[id] != nil {
                        pageQuestions[id]?.pageConfirmed()
                    }
                    if run.startCompleted == nil && run.snapshot.chapter.total > 0 {
                        run.startCompleted = run.snapshot.chapter.completed
                    }
                    runs[id] = run
                    changed = true
                } else {
                    beginAccount(id, name: account.name, snapshot: snapshot)
                }
            } else {
                waitForIdle.remove(id)
                if var run = runs[id], run.isLive {
                    if run.snapshot.waitingConfirm {
                        run.snapshot.waitingConfirm = false
                        runs[id] = run
                        changed = true
                    }
                    scheduleGrace(id)
                }
            }
        }
        if changed { pushUpdate(immediately: false) }
    }

    /// A toolbar navigation (主页 / 刷新 / 后退 / 前进) of this account: if its run does not come
    /// back within the grace period, it ends as 已停止 rather than 已中断.
    func markStopped(_ id: UUID) {
        // 1.2 Beta (30): the 课程 cover goes back to idle at once (never stays on a stopped run).
        CoverRunBoard.shared.navigationStopped(id, at: Date())
        guard var run = runs[id], run.isLive else { return }
        run.stopReason = .stopped("已离开任务页面")
        stopMarkedAt[id] = Date()
        runs[id] = run
    }

    /// 1.2 Beta (30): one keep-alive heartbeat line (any account). Updates that account's video; a
    /// running activity shows it when 「视频进度」 is on.
    func noteBeat(_ line: String, at date: Date) {
        guard let parsed = LiveVideo.parseBeat(line, at: date), let app else { return }
        guard let id = app.accounts.first(where: { $0.name == parsed.account })?.id else { return }
        // 1.2 (34): a keep-alive beat of a running account means its page is alive (not suspended).
        if runs[id]?.isLive == true {
            lastProgressAt = date
            if backgroundPaused {
                backgroundPaused = false
                pushUpdate(immediately: true)
            }
        }
        let old = videos[id]
        if let video = parsed.video {
            videos[id] = video
        } else {
            videos[id] = nil
        }
        guard old != videos[id], runs[id]?.isLive == true, app.config.features.liveVideo else { return }
        pushUpdate(immediately: false)
    }

    /// An explicit result reported by the account's page.
    func accountEnded(_ id: UUID, outcome: Outcome) {
        endAccount(id, outcome: outcome)
    }

    private func beginAccount(_ id: UUID, name: String, snapshot: LiveRunSnapshot) {
        if snapshot.kind == .course { pageQuestions[id] = nil }
        if !runActive {
            // A new activity: forget the previous one's accounts (its activity is replaced on start).
            for task in grace.values { task.cancel() }
            grace.removeAll()
            runs.removeAll()
            jobOwner.removeAll()
            lastEnded = nil
            runID += 1
            runStarted = Date()
            lastProgressAt = Date()
            backgroundPaused = false
            runActive = true
            runRequested = false
            lastPush = .distantPast
            lastSent = nil
        }
        var account = AccountRun(accountID: id, name: name, snapshot: snapshot)
        account.tallyAtStart = RunTallyCounter.shared.current
        if snapshot.chapter.total > 0 { account.startCompleted = snapshot.chapter.completed }
        runs[id] = account
        // Build 22: the 课程 cover shows how long this run has been going (published next turn,
        // never inside a view update).
        let began = Date()
        DispatchQueue.main.async { CoverRunBoard.shared.began(id, at: began) }
        logInfo("[灵动岛] \(name) 的\(snapshot.kind.rawValue)任务运行中")
        if runRequested {
            pushUpdate(immediately: true)
        } else {
            startActivity()
        }
    }

    private func scheduleGrace(_ id: UUID) {
        guard grace[id] == nil else { return }
        grace[id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.endGrace * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.grace[id] = nil
            if let session = self.app?.sessions[id], session.liveSnapshot.running {
                self.refresh()
                return
            }
            guard let run = self.runs[id], run.isLive else { return }
            self.endAccount(id, outcome: run.stopReason ?? .interrupted("任务页面已结束"))
        }
    }

    private func endAccount(_ id: UUID, outcome: Outcome) {
        pageQuestions[id] = nil
        guard var run = runs[id], run.isLive else { return }
        grace.removeValue(forKey: id)?.cancel()
        // run.snapshot already holds the last running state (every status change refreshes);
        // the page may have moved on, so it is not re-read here.
        if app?.sessions[id]?.liveSnapshot.running == true { waitForIdle.insert(id) }
        run.snapshot.waitingConfirm = false
        if case .completed = outcome, run.snapshot.kind == .course {
            // The last `chapter` event is sent before its chapter is handled, so its count does
            // not include the chapter that was processed last (unless a catalog read already did).
            run.snapshot.chapter = ChapterTracker.finalChapter(run.snapshot.chapter)
        }
        run.outcome = outcome
        // Build 25: the run's summary (课程 cover + 日志), from state already here. 1.2 Beta (30): no
        // notification any more (the app sends none).
        let summary = Self.summaryInput(run, outcome: outcome)
        run.summaryTitle = RunSummary.title(summary)
        run.summaryLine = RunSummary.line(summary)
        runs[id] = run
        lastEnded = id
        // Build 22: the 课程 cover shows how the run ended (已完成 / 出错了) for a while.
        let coverOutcome: CoverRunOutcome
        switch outcome {
        case .completed: coverOutcome = .completed
        case .failed(let message): coverOutcome = .failed(message)
        case .interrupted(let reason): coverOutcome = .interrupted(reason)
        case .stopped: coverOutcome = .stopped
        }
        let ended = Date()
        let coverSummary = run.summaryTitle == nil ? nil : run.summaryLine
        DispatchQueue.main.async { CoverRunBoard.shared.ended(id, outcome: coverOutcome, at: ended, summary: coverSummary) }
        if let line = run.summaryLine, run.summaryTitle != nil {
            logInfo("[运行结束] \(app?.displayLabel(for: id) ?? run.name)：\(line)")
        }
        logInfo("[灵动岛] \(run.name) 的\(run.snapshot.kind.rawValue)任务结束：\(Self.describe(outcome))")
        if runs.values.contains(where: { $0.isLive }) {
            pushUpdate(immediately: true)
        } else {
            finishRun()
        }
    }

    private static func summaryInput(_ run: AccountRun, outcome: Outcome) -> RunSummary.Input {
        let ending: RunSummary.Ending
        switch outcome {
        case .completed: ending = .completed
        case .failed(let message): ending = .failed(message)
        case .interrupted(let reason): ending = .interrupted(reason)
        case .stopped: ending = .stopped
        }
        let chapter = run.snapshot.chapter
        let done = chapter.total > 0 ? chapter.completed - (run.startCompleted ?? chapter.completed) : 0
        let live = run.jobs.values.reduce(0) { $0 + $1.solvedQuestions }
        let liveFailed = run.jobs.values.reduce(0) { $0 + $1.failedBatches }
        return RunSummary.Input(kind: run.snapshot.kind.rawValue, ending: ending, chaptersDone: max(0, done),
                                answered: run.solved + live, failedBatches: run.failedBatches + liveFailed,
                                tally: RunTallyCounter.shared.current - run.tallyAtStart)
    }

    private static func merge(_ old: LiveRunSnapshot, _ new: LiveRunSnapshot) -> LiveRunSnapshot {
        var merged = new
        guard old.kind == new.kind else { return merged }
        // A page load in the middle of a run resets the page's progress until it reports again.
        // The chapter itself now survives page loads (AccountSession.chapterTracker); only an
        // entirely empty one falls back, and a new title is never replaced by the old one.
        if merged.course == nil { merged.course = old.course }
        if merged.chapter.title.isEmpty && merged.chapter.total == 0 {
            merged.chapter = old.chapter
            merged.chapterSource = old.chapterSource
        } else if merged.chapter.total == 0 {
            merged.chapter.total = old.chapter.total
            merged.chapter.completed = old.chapter.completed
        }
        if merged.step == nil { merged.step = old.step }
        return merged
    }

    private static func describe(_ outcome: Outcome) -> String {
        switch outcome {
        case .completed: return "已完成"
        case .failed(let message): return "失败（\(message)）"
        case .stopped(let reason): return "已停止\(reason.map { "（\($0)）" } ?? "")"
        case .interrupted(let reason): return "已中断\(reason.map { "（\($0)）" } ?? "")"
        }
    }

    // MARK: AI answering (called by SolveTracker)

    /// 1.2 (32, user IMG_0353 / 17:33 / 17:34): 「实时题号」 for 作业 — the questions of the page that
    /// asked (`solve_questions`, counted natively from the received question list), starting at 0
    /// filled; the answers handed back are counted as filled only when the page's own confirm shows
    /// (its fill is done — the page reports no per-question step). Build 31 showed nothing in the
    /// 「填写答案」 stage, and during the AI request the model's answer count (the total at once).
    /// Per account; dropped when its run begins or ends.
    private var pageQuestions: [UUID: PageFillCounter] = [:]

    func pageQuestionsReceived(accountID: UUID, total: Int) {
        guard total > 0 else { return }
        pageQuestions[accountID] = PageFillCounter(total: total)
        if runs[accountID]?.isLive != true { refresh() }
        pushUpdate(immediately: true)
    }

    func pageQuestionsAnswered(accountID: UUID, answered: Int) {
        pageQuestions[accountID]?.answersReturned(answered)
    }

    /// 1.2 (33): 「实时题号」 per filled question — the page's own message after each question it really
    /// filled (n from 0, +1 each). Updates are coalesced (≥ 0.5 s apart, the last one always sent); if
    /// no message arrives, the page's confirm still sets the count (b32 fallback).
    private var fillThrottle = FillProgressThrottle()
    private var fillTrailing: Task<Void, Never>?

    func pageFillProgress(_ message: FillProgressMessage.Parsed) {
        let id = message.account
        if pageQuestions[id] == nil {
            guard message.total > 0 else { return }
            pageQuestions[id] = PageFillCounter(total: message.total)
        }
        guard var counter = pageQuestions[id] else { return }
        let before = counter.filled
        counter.progress(filled: message.filled)
        pageQuestions[id] = counter
        if counter.filled == before && !counter.isComplete { return }
        pushFillProgress(final: counter.isComplete)
    }

    private func pushFillProgress(final: Bool) {
        guard let delay = fillThrottle.schedule(at: Date(), final: final) else { return }
        if delay <= 0 {
            fillTrailing?.cancel()
            fillTrailing = nil
            pushUpdate(immediately: true)
            return
        }
        fillTrailing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.fillTrailing = nil
            self.fillThrottle.fired(at: Date())
            self.pushUpdate(immediately: true)
        }
    }

    /// The solver is about to send the first batch. Returns nil when the account has no run.
    func solveStarted(accountID: UUID, questions: Int, batches: Int) -> UUID? {
        if runs[accountID]?.isLive != true { refresh() }
        guard var run = runs[accountID], run.isLive else { return nil }
        let id = UUID()
        run.jobs[id] = Job(totalQuestions: questions, totalBatches: batches)
        runs[accountID] = run
        jobOwner[id] = accountID
        logDebug("[灵动岛] \(run.name) 开始 AI 答题：\(questions) 题，\(batches) 批")
        pushUpdate(immediately: true)
        return id
    }

    func solveBatchFinished(_ jobID: UUID, answered: Int, failed: Bool) {
        guard let owner = jobOwner[jobID], var run = runs[owner], var job = run.jobs[jobID] else { return }
        job.doneBatches = min(job.totalBatches, job.doneBatches + 1)
        if failed { job.failedBatches += 1 } else { job.solvedQuestions += answered }
        run.jobs[jobID] = job
        runs[owner] = run
        pushUpdate(immediately: false)
    }

    /// `error` = the solve threw (its answers were not returned to the page).
    func solveFinished(_ jobID: UUID, error: String?) {
        guard let owner = jobOwner.removeValue(forKey: jobID), var run = runs[owner],
              let job = run.jobs.removeValue(forKey: jobID) else { return }
        if let error {
            run.failedSolves += 1
            if run.firstError == nil { run.firstError = error }
        } else {
            run.solved += job.solvedQuestions
        }
        run.failedBatches += job.failedBatches
        runs[owner] = run
        pushUpdate(immediately: false)
    }

    // MARK: State

    private static func short(_ text: String?, _ limit: Int) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    private func makeState(forced: State.Phase? = nil, detail forcedDetail: String? = nil) -> State? {
        let order = app?.accounts.map { $0.id } ?? []
        func rank(_ id: UUID) -> Int { order.firstIndex(of: id) ?? Int.max }
        let all = runs.values.sorted { rank($0.accountID) < rank($1.accountID) }
        let live = all.filter { $0.isLive }
        let isLive = !live.isEmpty && forced == nil
        let primary: AccountRun?
        if !live.isEmpty {
            let selected = app?.config.tabs.active
            primary = live.first(where: { $0.accountID == selected }) ?? live.first
        } else {
            primary = lastEnded.flatMap { runs[$0] } ?? all.first
        }
        guard let primary else { return nil }

        let phase: State.Phase
        var detail: String? = forcedDetail
        if let forced {
            phase = forced
        } else if isLive {
            phase = primary.snapshot.waitingConfirm ? .waiting : .running
        } else {
            var completed = 0
            var failure: String?
            var interrupted: (found: Bool, reason: String?) = (false, nil)
            var stopReason: String?
            for run in all {
                switch run.outcome {
                case .completed?: completed += 1
                case .failed(let message)?: if failure == nil { failure = message }
                case .interrupted(let reason)?: if !interrupted.found { interrupted = (true, reason) }
                case .stopped(let reason)?: if stopReason == nil { stopReason = reason }
                case nil: break
                }
            }
            if completed == all.count {
                let failures = all.contains { $0.failedBatches > 0 || $0.failedSolves > 0 }
                phase = failures ? .partial : .succeeded
                if failures { detail = all.compactMap { $0.firstError }.first }
            } else if let failure {
                phase = .failed
                detail = failure
            } else if interrupted.found {
                phase = .interrupted
                detail = interrupted.reason
            } else {
                phase = .stopped
                detail = stopReason
            }
        }

        // Running: the shown account's own numbers; final: the whole run.
        let counted = isLive ? [primary] : all
        let jobs = isLive ? Array(primary.jobs.values) : []
        let snapshot = primary.snapshot
        // 1.2 Beta (30): 分阶段图标 / 视频进度 / 任务点 / 今日 (only what is recorded).
        let features = app?.config.features ?? FeaturesConfig()
        let aiActive = !jobs.isEmpty
        var stage: LiveStage?
        if features.livePhaseIcons {
            switch phase {
            case .running: stage = LiveStage.running(kind: snapshot.kind.rawValue, step: snapshot.step, aiActive: aiActive)
            case .succeeded, .partial: stage = .done
            case .failed, .interrupted: stage = .error
            case .waiting, .stopped: stage = nil
            }
        }
        var video: LiveVideo?
        if features.liveVideo, phase == .running, snapshot.kind == .course, !aiActive,
           let candidate = videos[primary.accountID], candidate.isFresh(now: Date()) {
            video = candidate
        }
        let taskPoint = phase == .running ? Self.taskPoint(snapshot.step) : nil
        // 1.2 (32): the 作业 / 考试 page's own question list (never for 课程 / 章节测验 runs).
        let page = snapshot.kind != .course ? pageQuestions[primary.accountID] : nil
        // 1.2 (31): 「实时题号」 while answering. 1.2 (32): questions actually FILLED so far — the exam's
        // native state (step 「填写第 k/m 题」 → k−1) or the page's fill counter; never the AI count.
        let question = features.liveQuestion && (phase == .running || phase == .waiting)
            ? LiveQuestion.make(step: snapshot.step, pageFilled: page?.filled ?? 0, pageTotal: page?.total ?? 0)
            : nil
        let today = DailyStatsStore.shared.today(primary.accountID)
        let hasToday = today.chapters > 0 || today.questions > 0
        return State(
            phase: phase,
            title: primary.name,
            otherAccounts: max(0, (isLive ? live.count : all.count) - 1),
            kind: snapshot.kind.rawValue,
            course: Self.short(snapshot.course, 18),
            chapterDone: snapshot.chapter.completed,
            chapterTotal: snapshot.chapter.total,
            chapterTitle: Self.short(snapshot.chapter.title, 28),
            step: isLive ? Self.short(snapshot.step, 24) : nil,
            aiActive: !jobs.isEmpty,
            solvedQuestions: jobs.reduce(0) { $0 + $1.solvedQuestions },
            totalQuestions: jobs.reduce(0) { $0 + $1.totalQuestions },
            doneBatches: jobs.reduce(0) { $0 + $1.doneBatches },
            totalBatches: jobs.reduce(0) { $0 + $1.totalBatches },
            runSolved: counted.reduce(0) { $0 + $1.solved },
            failedBatches: counted.reduce(0) { $0 + $1.failedBatches } + jobs.reduce(0) { $0 + $1.failedBatches },
            failedSolves: counted.reduce(0) { $0 + $1.failedSolves },
            startedAt: runStarted,
            endedAt: phase == .running || phase == .waiting ? nil : Date(),
            detail: phase == .running || phase == .waiting ? nil : Self.short(detail, 60),
            stage: stage, video: video, taskPoint: taskPoint,
            todayChapters: hasToday ? today.chapters : nil,
            todayQuestions: hasToday ? today.questions : nil,
            question: question,
            pauseHint: features.liveBackgroundPause,
            backgroundPaused: features.liveBackgroundPause && backgroundPaused && (phase == .running || phase == .waiting))
    }

    /// 1.2 (34): whether 「后台中断提示」 is on (short stale date + 20 s heartbeat).
    private var pauseHintOn: Bool { app?.config.features.liveBackgroundPause ?? true }

    private func staleDate(for state: State) -> Date? {
        LivePause.staleDate(now: Date(), enabled: state.pauseHint, finished: state.isFinished, legacy: Self.staleAfter)
    }

    /// 「第 2 个 · 视频」 → 2.
    private static func taskPoint(_ step: String?) -> Int? {
        guard let step, step.hasPrefix("第 "), let end = step.range(of: " 个") else { return nil }
        return Int(step[step.index(step.startIndex, offsetBy: 2)..<end.lowerBound])
    }

    // MARK: ActivityKit (serialized)

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if !loggedDisabled {
                loggedDisabled = true
                logWarn("[灵动岛] 实时活动已在系统设置中关闭（设置 → uXueScript → 实时活动），不显示任务进度")
            }
            return
        }
        guard UIApplication.shared.applicationState != .background else {
            logDebug("[灵动岛] 应用在后台，回到前台后再显示任务进度")
            return
        }
        runRequested = true
        let run = runID
        enqueue { [weak self] in
            guard let self else { return }
            // Replace the previous run's finished activity and any orphan: never two at once.
            for activity in TaskActivity.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard self.runID == run, self.current == nil, let state = self.makeState() else { return }
            // Built after the wait so it includes everything that happened meanwhile; if the run
            // already finished, the final state is shown and ended right away.
            do {
                let activity = try TaskActivity.request(
                    attributes: SolveActivityAttributes(),
                    content: ActivityContent(state: state, staleDate: self.staleDate(for: state)),
                    pushType: nil)
                self.current = (run, activity)
                self.lastPush = Date()
                self.lastSent = state
                logInfo("[灵动岛] 已显示任务进度")
                if self.runActive {
                    self.scheduleHeartbeat()
                } else {
                    // Finished while the request was queued.
                    await self.end(activity, state: state)
                    self.current = nil
                }
            } catch {
                self.runRequested = false
                logWarn("[灵动岛] 实时活动启动失败: \(error.localizedDescription)")
            }
        }
    }

    private func pushUpdate(immediately: Bool) {
        guard runActive, runRequested else { return }
        let wait = Self.minimumUpdateInterval - Date().timeIntervalSince(lastPush)
        if immediately || wait <= 0 {
            pendingPush?.cancel()
            pendingPush = nil
            sendUpdate(force: false)
        } else if pendingPush == nil {
            // Trailing update: everything that changes meanwhile is merged into it.
            pendingPush = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.pendingPush = nil
                self.sendUpdate(force: false)
            }
        }
    }

    private func sendUpdate(force: Bool) {
        guard runActive, runRequested, let state = makeState() else { return }
        if !force, state == lastSent { return }
        // 1.2 (34): any change other than the pause flag itself is progress.
        if let last = lastSent {
            var a = last
            var b = state
            a.backgroundPaused = false
            b.backgroundPaused = false
            if a != b { lastProgressAt = Date() }
        }
        logChapterChange(state)
        lastSent = state
        lastPush = Date()
        scheduleHeartbeat()
        let run = runID
        enqueue { [weak self] in
            guard let self, let current = self.current, current.run == run,
                  current.activity.activityState == .active else { return }
            await current.activity.update(ActivityContent(state: state, staleDate: self.staleDate(for: state)))
        }
    }

    /// 保活 log line when the chapter the Live Activity shows changes, so the user can compare it
    /// with the page.
    private func logChapterChange(_ state: State) {
        guard state.isCourse, state.chapterTotal > 0 || state.chapterTitle != nil else { return }
        if let old = lastSent, old.chapterTitle == state.chapterTitle, old.chapterDone == state.chapterDone,
           old.chapterTotal == state.chapterTotal { return }
        let source = primarySnapshot?.chapterSource.map { "，来源：\($0)" } ?? ""
        let count = state.chapterTotal > 0 ? "\(state.chapterDone)/\(state.chapterTotal)" : "-/-"
        AppLog.shared.log(.info, "[\(state.title)] 灵动岛章节已更新 → \(count) · \(state.chapterTitle ?? "（无标题）")（\(state.phaseTitle)\(source)，应用\(AppStateText.current)）", target: "keepalive")
    }

    /// The account the activity shows (same choice as `makeState`).
    private var primarySnapshot: LiveRunSnapshot? {
        let order = app?.accounts.map { $0.id } ?? []
        let live = runs.values.filter { $0.isLive }.sorted { (order.firstIndex(of: $0.accountID) ?? Int.max) < (order.firstIndex(of: $1.accountID) ?? Int.max) }
        let selected = app?.config.tabs.active
        return (live.first(where: { $0.accountID == selected }) ?? live.first)?.snapshot
    }

    /// Re-sends the state now and then, so a long task point without progress events (a 40-min
    /// video) is not marked stale while the app is alive; a suspended app lets it go stale.
    /// 1.2 (34): with 「后台中断提示」 on, every 20 s (stale date 45 s), so a suspended app's activity goes
    /// stale (「已暂停」) within a minute; if the app still runs in the background but the page has made
    /// no progress for 45 s, it pushes the paused state itself.
    private func scheduleHeartbeat() {
        heartbeat?.cancel()
        let interval = LivePause.heartbeatInterval(enabled: pauseHintOn, legacy: Self.heartbeatInterval)
        heartbeat = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard let self, !Task.isCancelled, self.runActive else { return }
            self.heartbeat = nil
            self.checkBackgroundStall()
            self.sendUpdate(force: true)
        }
    }

    private func checkBackgroundStall() {
        guard pauseHintOn else {
            backgroundPaused = false
            return
        }
        let inBackground = UIApplication.shared.applicationState == .background
        let stalled = LivePause.stalled(inBackground: inBackground, lastProgress: lastProgressAt, now: Date(),
                                        requestInFlight: runs.values.contains { $0.isLive && !$0.jobs.isEmpty })
        if stalled != backgroundPaused {
            backgroundPaused = stalled
            if stalled { logInfo("[灵动岛] 后台 \(Int(LivePause.stallAfter)) 秒没有进度，实时活动显示「已暂停」") }
        }
    }

    private func finishRun() {
        pendingPush?.cancel()
        pendingPush = nil
        heartbeat?.cancel()
        heartbeat = nil
        let state = makeState()
        let run = runID
        runActive = false
        guard let state else { return }
        logInfo("[灵动岛] 任务结束：\(state.phaseTitle)，\(state.summary)")
        enqueue { [weak self] in
            guard let self, let current = self.current, current.run == run else { return }
            self.current = nil
            await self.end(current.activity, state: state)
        }
    }

    private func end(_ activity: TaskActivity, state: State) async {
        // 1.2 Beta (30) 「完成后自动收起」: a completed run updates SILENTLY to 已完成 (no
        // AlertConfiguration, no sound — the app sends no alerts or notifications) and ends 3 s later
        // with `.immediate`. Failed / stopped / interrupted endings keep the rule below.
        let completed = state.phase == .succeeded || state.phase == .partial
        if LiveEnding.quickEnds(succeeded: completed, enabled: app?.config.features.liveQuickEnd ?? true) {
            await activity.update(ActivityContent(state: state, staleDate: nil))
            try? await Task.sleep(nanoseconds: UInt64(LiveEnding.quickEndDelay * 1_000_000_000))
            await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            return
        }
        let visible: TimeInterval
        switch state.phase {
        case .succeeded, .partial, .failed: visible = Self.finishedVisibleFor
        default: visible = Self.stoppedVisibleFor
        }
        await activity.end(ActivityContent(state: state, staleDate: nil),
                           dismissalPolicy: .after(Date().addingTimeInterval(visible)))
    }
}

/// One `solve_questions` call. Joins its account's run only once the solver actually starts
/// calling the model, and always leaves it in `finish` (no-op if it never joined).
@MainActor
final class SolveTracker {
    private let accountID: UUID
    private var jobID: UUID?
    private var started = false
    private var done = false

    init(accountID: UUID) {
        self.accountID = accountID
    }

    var observer: SolveObserver {
        SolveObserver(
            // Main-actor closures: the solver awaits them, which hops to the main actor.
            started: { @MainActor [weak self] questions, batches in
                self?.started(questions: questions, batches: batches)
            },
            batchFinished: { @MainActor [weak self] answered, failed in
                self?.batchFinished(answered: answered, failed: failed)
            },
            // 1.2 Beta (27): lets the solver look up this account's page (DeepSeek web routing).
            accountID: accountID,
            // 1.2 (32): the page's question count / returned answers (「实时题号」 for 作业).
            received: { @MainActor [weak self] total in
                guard let self else { return }
                RunActivityController.shared.pageQuestionsReceived(accountID: self.accountID, total: total)
            },
            returned: { @MainActor [weak self] answered in
                guard let self else { return }
                RunActivityController.shared.pageQuestionsAnswered(accountID: self.accountID, answered: answered)
            })
    }

    private func started(questions: Int, batches: Int) {
        guard !started, !done else { return }
        started = true
        jobID = RunActivityController.shared.solveStarted(accountID: accountID, questions: questions, batches: batches)
    }

    private func batchFinished(answered: Int, failed: Bool) {
        guard let jobID, !done else { return }
        RunActivityController.shared.solveBatchFinished(jobID, answered: answered, failed: failed)
    }

    func finish(error: String?) {
        guard !done else { return }
        done = true
        if let jobID { RunActivityController.shared.solveFinished(jobID, error: error) }
    }
}
