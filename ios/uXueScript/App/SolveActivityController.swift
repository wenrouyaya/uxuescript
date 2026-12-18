import ActivityKit
import Foundation
import UIKit

/// Drives the AI-answering Live Activity (Dynamic Island / Lock Screen).
///
/// * A solve counts as started when `Solver.solveFolio` is about to send the first batch of a real
///   page request (`solve_questions`); the 测试连接 probe passes no tracker and never shows up here.
/// * Every solve that overlaps in time (any account) joins one "run" = one activity, so there is
///   never more than one activity and nothing is duplicated. The run ends when its last solve ends.
/// * All ActivityKit calls go through one serial queue so request / update / end keep their order;
///   progress updates are throttled (local updates still count against the system budget).
/// * Stale activities (previous launch, crash) are ended on launch; on termination the current one
///   is ended as "已中断".
///
/// The activity does not keep the app alive; the background-audio keep-alive does.
@MainActor
final class SolveActivityController {
    static let shared = SolveActivityController()

    private struct Job {
        let accountID: UUID
        let accountName: String
        let kind: String
        let totalQuestions: Int
        let totalBatches: Int
        var doneBatches = 0
        var solvedQuestions = 0
        var failedBatches = 0
        var finished = false
        var error: String?
    }

    private typealias SolveActivity = Activity<SolveActivityAttributes>

    /// Seconds between two progress updates of the same activity.
    private static let minimumUpdateInterval: TimeInterval = 3
    /// The finished state stays on the Lock Screen / Dynamic Island this long.
    private static let finishedVisibleFor: TimeInterval = 4 * 60
    /// Marks the running state stale if the app stops updating (killed, suspended).
    private static let staleAfter: TimeInterval = 30 * 60

    private var jobs: [UUID: Job] = [:]
    /// Job ids in start order (latest last), for the deep-link account.
    private var order: [UUID] = []
    private var runID = 0
    private var runStarted = Date()
    private var runActive = false
    /// Whether the current run already has (or had) an activity; a user-dismissed one is not recreated.
    private var runRequested = false
    private var current: (run: Int, activity: SolveActivity)?
    private var queue: Task<Void, Never>?
    private var lastPush = Date.distantPast
    private var pendingPush: Task<Void, Never>?
    private var loggedDisabled = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SolveActivityController.shared.applicationWillTerminate() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SolveActivityController.shared.applicationDidBecomeActive() }
        })
    }

    // MARK: Lifecycle

    /// Ends activities left over from an earlier launch (crash, force quit, update).
    func cleanUpOnLaunch() {
        enqueue {
            let stale = SolveActivity.activities
            guard !stale.isEmpty else { return }
            for activity in stale {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            logInfo("[灵动岛] 已结束上次运行遗留的 \(stale.count) 个实时活动")
        }
    }

    /// An activity can only be requested in the foreground; a run that began in the background gets
    /// its activity when the app comes back.
    private func applicationDidBecomeActive() {
        if runActive && !runRequested { startActivity() }
    }

    private func applicationWillTerminate() {
        pendingPush?.cancel()
        pendingPush = nil
        let state: SolveActivityAttributes.ContentState? = runActive ? makeState(phase: .interrupted) : nil
        let activities = SolveActivity.activities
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

    // MARK: Jobs (called by SolveTracker)

    func begin(accountID: UUID, accountName: String, kind: String, questions: Int, batches: Int) -> UUID {
        let id = UUID()
        if !runActive {
            // A new run: forget the previous run's jobs (its activity is replaced on start).
            jobs.removeAll()
            order.removeAll()
            runID += 1
            runStarted = Date()
            runActive = true
            runRequested = false
            lastPush = .distantPast
        }
        jobs[id] = Job(accountID: accountID, accountName: accountName, kind: kind,
                       totalQuestions: questions, totalBatches: batches)
        order.append(id)
        logDebug("[灵动岛] \(accountName) 开始\(kind)答题：\(questions) 题，\(batches) 批")
        if runRequested {
            pushUpdate(immediately: true)
        } else {
            startActivity()
        }
        return id
    }

    func batchFinished(_ id: UUID, answered: Int, failed: Bool) {
        guard var job = jobs[id], !job.finished else { return }
        job.doneBatches = min(job.totalBatches, job.doneBatches + 1)
        if failed { job.failedBatches += 1 } else { job.solvedQuestions += answered }
        jobs[id] = job
        pushUpdate(immediately: false)
    }

    /// `error` = the solve threw (its answers were not returned to the page).
    func finish(_ id: UUID, error: String?) {
        guard var job = jobs[id], !job.finished else { return }
        job.finished = true
        job.error = error
        jobs[id] = job
        if jobs.values.allSatisfy({ $0.finished }) {
            finishRun()
        } else {
            pushUpdate(immediately: true)
        }
    }

    // MARK: State

    private func makeState(phase forced: SolveActivityAttributes.ContentState.Phase? = nil) -> SolveActivityAttributes.ContentState {
        let all = order.compactMap { jobs[$0] }
        let accounts = Set(all.map { $0.accountID })
        let kinds = Set(all.map { $0.kind })
        let running = all.filter { !$0.finished }
        // A solve that threw returned no answers to its page: do not count them as solved.
        var answered = 0
        var solved = 0
        var totalQuestions = 0
        var doneBatches = 0
        var totalBatches = 0
        for job in all {
            answered += job.solvedQuestions
            if job.error == nil { solved += job.solvedQuestions }
            totalQuestions += job.totalQuestions
            doneBatches += job.doneBatches
            totalBatches += job.totalBatches
        }
        let failedBatches = all.reduce(0) { $0 + $1.failedBatches }
        let failedJobs = all.filter { $0.error != nil }
        let phase: SolveActivityAttributes.ContentState.Phase
        if let forced {
            phase = forced
        } else if !running.isEmpty {
            phase = .running
        } else if !all.isEmpty && failedJobs.count == all.count {
            phase = .failed
        } else if !failedJobs.isEmpty || failedBatches > 0 {
            phase = .partial
        } else {
            phase = .succeeded
        }
        let link = (running.last ?? all.last)?.accountID
        let title: String
        if accounts.count == 1, let name = all.first?.accountName {
            title = name
        } else {
            title = "\(accounts.count) 个账号"
        }
        var detail = failedJobs.first?.error
        if let text = detail, text.count > 60 { detail = String(text.prefix(60)) + "…" }
        return SolveActivityAttributes.ContentState(
            phase: phase,
            title: title,
            kind: kinds.count == 1 ? (kinds.first ?? "答题") : "多项任务",
            solvedQuestions: (phase == .running || phase == .interrupted) ? answered : solved,
            totalQuestions: totalQuestions,
            doneBatches: doneBatches,
            totalBatches: totalBatches,
            failedBatches: failedBatches,
            activeJobs: running.count,
            startedAt: runStarted,
            endedAt: phase == .running ? nil : Date(),
            detail: phase == .running ? nil : detail,
            accountID: link.map { $0.uuidString.lowercased() })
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
        let info = ActivityAuthorizationInfo()
        guard info.areActivitiesEnabled else {
            if !loggedDisabled {
                loggedDisabled = true
                logWarn("[灵动岛] 实时活动已在系统设置中关闭（设置 → uXueScript → 实时活动），不显示答题进度")
            }
            return
        }
        guard UIApplication.shared.applicationState != .background else {
            logDebug("[灵动岛] 应用在后台，回到前台后再显示答题进度")
            return
        }
        runRequested = true
        let run = runID
        enqueue { [weak self] in
            guard let self else { return }
            // Replace the previous run's finished activity and any orphan: never two at once.
            for activity in SolveActivity.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard self.runID == run, self.current == nil else { return }
            // Built after the wait so it includes everything that happened meanwhile; if the run
            // already finished, the final state is shown and the finish step ends it.
            let state = self.makeState()
            do {
                let activity = try SolveActivity.request(
                    attributes: SolveActivityAttributes(),
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)),
                    pushType: nil)
                self.current = (run, activity)
                self.lastPush = Date()
                logInfo("[灵动岛] 已显示答题进度")
                if !self.runActive {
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
            sendUpdate()
        } else if pendingPush == nil {
            pendingPush = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.pendingPush = nil
                self.sendUpdate()
            }
        }
    }

    private func sendUpdate() {
        guard runActive else { return }
        lastPush = Date()
        let state = makeState()
        let run = runID
        enqueue { [weak self] in
            guard let self, let current = self.current, current.run == run,
                  current.activity.activityState == .active else { return }
            await current.activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)))
        }
    }

    private func finishRun() {
        pendingPush?.cancel()
        pendingPush = nil
        let state = makeState()
        let run = runID
        runActive = false
        logInfo("[灵动岛] 答题结束：\(state.phaseTitle)，\(state.summary)")
        enqueue { [weak self] in
            guard let self, let current = self.current, current.run == run else { return }
            self.current = nil
            await self.end(current.activity, state: state)
        }
    }

    private func end(_ activity: SolveActivity, state: SolveActivityAttributes.ContentState) async {
        await activity.end(ActivityContent(state: state, staleDate: nil),
                           dismissalPolicy: .after(Date().addingTimeInterval(Self.finishedVisibleFor)))
    }
}

/// One `solve_questions` call. Joins the Live Activity only once the solver actually starts
/// calling the model, and always leaves it in `finish` (no-op if it never started).
@MainActor
final class SolveTracker {
    private let accountID: UUID
    private let accountName: String
    private let kind: String
    private var jobID: UUID?
    private var done = false

    init(accountID: UUID, accountName: String, kind: String) {
        self.accountID = accountID
        self.accountName = accountName
        self.kind = kind
    }

    /// Task type from the page that asked: chapter page (core.js), homework (work.js), exam (exam.js).
    static func kind(for url: URL?) -> String {
        switch URLClassifier.classify(url) {
        case .course: return "章节测验"
        case .work: return "作业"
        case .exam: return "考试"
        default: return "答题"
        }
    }

    var observer: SolveObserver {
        SolveObserver(
            // Main-actor closures: the solver awaits them, which hops to the main actor.
            started: { @MainActor [weak self] questions, batches in
                self?.started(questions: questions, batches: batches)
            },
            batchFinished: { @MainActor [weak self] answered, failed in
                self?.batchFinished(answered: answered, failed: failed)
            })
    }

    private func started(questions: Int, batches: Int) {
        guard jobID == nil, !done else { return }
        jobID = SolveActivityController.shared.begin(accountID: accountID, accountName: accountName,
                                                     kind: kind, questions: questions, batches: batches)
    }

    private func batchFinished(answered: Int, failed: Bool) {
        guard let jobID, !done else { return }
        SolveActivityController.shared.batchFinished(jobID, answered: answered, failed: failed)
    }

    func finish(error: String?) {
        guard !done else { return }
        done = true
        if let jobID { SolveActivityController.shared.finish(jobID, error: error) }
    }
}
