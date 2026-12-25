import Foundation

// 1.2 (35): the Live Activity follows the REAL run state (user 2026-12-23: after a task finished, or after
// the user stopped it, the activity kept showing 「执行中」 until the app was force-quit).
//
// Root causes (1.2 (34)):
//  * `liveSnapshot.running` also stays true for state that outlives pages — a return trip that never came
//    back, a resume token nobody took, a saved exam state, a 作业 / 考试 page run without a result confirm,
//    an AI request still in flight after the user stopped. Each of these could keep the run "running"
//    forever, and the run only ended 15 s after `running` turned false.
//  * The 15 s end grace was a `Task.sleep`: when the page stopped, the background keep-alive also stopped
//    15 s later (AppModel idleOff), the app was suspended at the same moment and the timer never fired.
//  * A finished run ended through the serial ActivityKit queue without a background task, so a
//    suspension right after the end could leave the last 「执行中」 update on screen.
//
// Pure rules (Foundation only, unit-tested in Tests/LiveRunStateTests): which signals keep an account
// running, when an idle account's run ends (wall-clock, re-checked every 2 s, on every run-state change,
// on entering the background and on returning to the foreground), how long a final state stays, and which
// system activities are orphans.

/// What one account shows at one moment (read from its session by RunActivityController).
struct LiveAccountSignals: Equatable {
    /// The session's own `liveSnapshot.running`.
    var reported = false
    /// The course page's script reports 执行中 (reset on every page load: reliable).
    var courseExecuting = false
    /// An AI request of this account is in flight.
    var solving = false
    /// A confirm of the page is open (等待确认).
    var promptOpen = false
    /// The account's page is loading (between two documents of one run).
    var loading = false
    /// 1.5.1 (58): a manual 「识别本页题目并作答」 run is active.
    var manualActive = false
}

/// Per-account wall-clock state machine.
struct LiveAccountTracker: Equatable {
    /// Last time anything visible about the account changed (a progress signal).
    var lastSignal: Date
    /// Since when the account has not been running (nil = running).
    var idleSince: Date?
    /// A toolbar / cover navigation (主页 / 刷新 / ‹ ›) stopped the account's run at this time.
    var stoppedAt: Date?
    /// Signature of the last observation (any change = a progress signal).
    var lastKey: String?
    /// After a stop: the old page's 执行中 went away once (so a later 执行中 is a fresh start).
    var resetSinceStop = false

    init(now: Date) {
        lastSignal = now
    }

    enum Decision: Equatable {
        /// Really running.
        case running
        /// Not running, the run is still within its grace period.
        case idle
        /// The run ends now (`stopped`: the user stopped it).
        case end(stopped: Bool)
    }

    /// One observation. `key` changes whenever the account's state changes (step, chapter, page, …).
    /// `immediate`: the app is just entering the background (it may be suspended any moment), an idle
    /// run ends without its grace.
    mutating func observe(_ signals: LiveAccountSignals, key: String, now: Date, immediate: Bool = false) -> Decision {
        if key != lastKey {
            lastKey = key
            lastSignal = now
        }
        // After a stop the old document still says 执行中 until the new one loads; only 执行中 seen after
        // that reset is a fresh start.
        if stoppedAt != nil {
            if !signals.courseExecuting {
                resetSinceStop = true
            } else if resetSinceStop {
                stoppedAt = nil
                resetSinceStop = false
            }
        }
        if LiveRunRules.running(signals, lastSignal: lastSignal, stoppedAt: stoppedAt, now: now) {
            idleSince = nil
            return .running
        }
        let since = idleSince ?? now
        idleSince = since
        if LiveRunRules.shouldEnd(idleSince: since, stopped: stoppedAt != nil, now: now, immediate: immediate) {
            return .end(stopped: stoppedAt != nil)
        }
        return .idle
    }

    /// The user stopped this account's run (toolbar / cover navigation).
    mutating func markStopped(at now: Date) {
        stoppedAt = now
        resetSinceStop = false
    }

    /// The page asked for answers again after a stop (a new 作业 / 考试 run).
    mutating func freshStart(at now: Date) {
        stoppedAt = nil
        resetSinceStop = false
        lastSignal = now
    }
}

enum LiveRunRules {
    /// State that outlives pages (return trip, resume token, exam state, page run) keeps an account running
    /// only while something about it keeps changing.
    static let quietLimit: TimeInterval = 90
    /// An idle account's run ends this long after it stopped running (reloads between two task pages are
    /// `loading`, so they never reach it).
    static let endGrace: TimeInterval = 8
    /// … and this soon after the user stopped it.
    static let stopGrace: TimeInterval = 2
    /// How often the controller re-checks while a run is live.
    static let reconcileInterval: TimeInterval = 2
    /// Final states (已停止 / 已中断 / 失败, and 已完成 with 「完成后自动收起」 on after its 3 s) leave the
    /// Lock Screen / Dynamic Island this soon.
    static let finalVisible: TimeInterval = 5
    /// 已完成 with 「完成后自动收起」 off (the user asked to keep it).
    static let keptVisible: TimeInterval = 4 * 60

    /// Whether the account really runs.
    static func running(_ s: LiveAccountSignals, lastSignal: Date, stoppedAt: Date?, now: Date) -> Bool {
        guard s.reported else { return false }
        // After a stop nothing of the stopped run counts (the old document's 执行中 until it is replaced, an
        // AI request still in flight, the old page's state); `observe` clears the stop on a fresh start.
        if stoppedAt != nil { return false }
        // The course script says 执行中, or the page waits for the user: always running.
        if s.courseExecuting || s.promptOpen { return true }
        if s.manualActive { return true }
        if s.solving || s.loading { return true }
        // Leftover state: running only while it keeps changing.
        return now.timeIntervalSince(lastSignal) < quietLimit
    }

    /// Whether an idle account's run ends now. `immediate` (entering the background: the app may be
    /// suspended any moment and no timer would fire) ends it at once.
    static func shouldEnd(idleSince: Date, stopped: Bool, now: Date, immediate: Bool) -> Bool {
        if immediate { return true }
        return now.timeIntervalSince(idleSince) >= (stopped ? stopGrace : endGrace)
    }

    /// Whether these signals may START a run (an existing run is kept alive by `running`). State left over
    /// from an earlier run (a return trip, a resume token, an exam state) never starts one by itself.
    static func canStart(_ s: LiveAccountSignals) -> Bool {
        s.reported && (s.courseExecuting || s.solving || s.promptOpen || s.manualActive)
    }

    enum FinalKind: Equatable {
        case completed, failed, stopped, interrupted
    }

    /// Seconds the final state stays after `end` (0 = `.immediate`).
    static func dismissal(_ kind: FinalKind, quickEnd: Bool) -> TimeInterval {
        switch kind {
        case .completed: return quickEnd ? 0 : keptVisible
        case .failed, .stopped, .interrupted: return finalVisible
        }
    }

    /// System activities no run owns (left over from an earlier launch, a replaced run, a crash).
    static func orphans(_ activityIDs: [String], owned: String?) -> [String] {
        activityIDs.filter { $0 != owned }
    }

    /// Signature of what the account shows; any change counts as a progress signal.
    static func signature(running: Bool, kind: String, step: String?, chapterTitle: String, chapterDone: Int, chapterTotal: Int,
                          waiting: Bool, url: String?, signals: LiveAccountSignals) -> String {
        [running ? "1" : "0", kind, step ?? "-", chapterTitle, "\(chapterDone)/\(chapterTotal)", waiting ? "w" : "-", url ?? "-",
         signals.courseExecuting ? "c" : "-", signals.solving ? "s" : "-", signals.loading ? "l" : "-"].joined(separator: "|")
    }
}
