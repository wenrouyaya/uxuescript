import Foundation
import Combine

// Build 18: pure rules of the native 「课程」 cover (unit-tested in WelcomeLogicTests; Foundation +
// Combine only). The cover sits in front of the 课程 web page; the web page underneath is never
// touched by showing or hiding it.

/// What a button on the cover or the 课程 toolbar does.
enum CourseWebAction: String, CaseIterable {
    /// 「进入课程」: only hides the cover. Sends nothing to the web page (no navigation, reload,
    /// JavaScript, scroll or relayout).
    case enter
    /// 学习通首页 / toolbar 回主页: navigates the page.
    case home
    /// 刷新网页 / toolbar 刷新: reloads the page.
    case reload
    /// Toolbar ‹ / ›: navigates the page.
    case back, forward
    /// 倍速: saves the config option only (the page reads it on its next load), never the page.
    case speed
}

enum CourseCoverRules {
    /// The action reloads or navigates the web page (interrupts a running task).
    static func touchesWeb(_ action: CourseWebAction) -> Bool {
        switch action {
        case .home, .reload, .back, .forward: return true
        case .enter, .speed: return false
        }
    }

    /// While 刷课 / AI is running (the toolbar's `liveSnapshot.running`), an action that touches the
    /// page asks first; everything else runs at once. Nothing is ever disabled for running.
    static func needsConfirm(_ action: CourseWebAction, running: Bool) -> Bool {
        running && touchesWeb(action)
    }

    static let confirmTitle = "AI 正在运行"
    static let cancelTitle = "取消"

    /// Build 25: every 「AI 正在运行」 message also says that the action button cancels the task
    /// (刷新网页 / 回到学习通首页 are how a running task is stopped).
    static func confirmMessage(_ action: CourseWebAction) -> String {
        let base = baseMessage(action)
        guard !base.isEmpty else { return base }
        return base + "\n\n点「\(confirmButton(action))」会取消当前正在运行的任务；想停止任务时也可以这样做。"
    }

    private static func baseMessage(_ action: CourseWebAction) -> String {
        switch action {
        case .reload: return "现在刷新网页会中断当前任务，确定要刷新吗？"
        case .home: return "现在回到主页会中断当前任务，确定要回到主页吗？"
        case .back: return "现在返回上一页会中断当前任务，确定要返回吗？"
        case .forward: return "现在前进到下一页会中断当前任务，确定要前进吗？"
        case .enter, .speed: return ""
        }
    }

    /// Build 22 (user): the cover's 学习通首页 / 刷新网页 also hide the cover and go straight to the
    /// web page, like 「进入课程」 — after their action (and after the 「AI 正在运行」 confirm; 取消
    /// stays on the cover). 倍速 opens its sheet and keeps the cover; the toolbar's ‹ › are not on it.
    static func hidesCover(_ action: CourseWebAction) -> Bool {
        switch action {
        case .enter, .home, .reload: return true
        case .back, .forward, .speed: return false
        }
    }

    static func confirmButton(_ action: CourseWebAction) -> String {
        switch action {
        case .reload: return "仍要刷新"
        case .home: return "仍要回到主页"
        case .back: return "仍要返回"
        case .forward: return "仍要前进"
        case .enter, .speed: return ""
        }
    }
}

/// Status pill on the cover's hero card.
enum CourseCoverStatus: Equatable {
    case running, loading, resumable, empty

    /// 运行中 beats 加载中 (a run reloads pages between tasks), 加载中 beats the record.
    static func of(running: Bool, loading: Bool, hasRecord: Bool) -> CourseCoverStatus {
        if running { return .running }
        if loading { return .loading }
        return hasRecord ? .resumable : .empty
    }

    var title: String {
        switch self {
        case .running: return "运行中"
        case .loading: return "加载中"
        case .resumable: return "可以继续"
        case .empty: return "还没有记录"
        }
    }
}

/// Where the account is / was: the same choice as the 进度 「今日学习」 card (`TodaySummary`):
/// live chapter tracker while running, else the stored last position.
struct CoverPosition: Equatable {
    var course: String
    var chapter: String
    var completed: Int
    var total: Int

    static func resolve(running: Bool, liveCourse: String?, liveChapter: String, liveCompleted: Int,
                        liveTotal: Int, last: LastPosition?) -> CoverPosition {
        let course = running ? (liveCourse ?? last?.course ?? "") : (last?.course ?? "")
        let chapter = running && !liveChapter.isEmpty ? liveChapter : (last?.chapter ?? "")
        let completed = running && liveTotal > 0 ? liveCompleted : (last?.completed ?? 0)
        let total = running && liveTotal > 0 ? liveTotal : (last?.total ?? 0)
        return CoverPosition(course: course, chapter: chapter, completed: max(0, completed), total: max(0, total))
    }

    var hasRecord: Bool { !(course.isEmpty && chapter.isEmpty && total == 0) }

    /// 0…1 (completed clamped to total).
    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(min(completed, total)) / Double(total)
    }

    /// Whole percent, rounded down (11 / 67 → 16 %; 100 % only when every chapter is done).
    var percent: Int { Int((fraction * 100).rounded(.down)) }

    var chapterLine: String { "章节 \(min(completed, total)) / \(total)" }
}

// MARK: Build 22 — run state on the cover

/// How an account's run ended (mirrors `RunActivityController.Outcome`, the Live Activity's end).
enum CoverRunOutcome: Equatable {
    case completed
    case failed(String)
    case interrupted(String?)
    case stopped
}

/// One account's latest run as the Live Activity controller saw it (start, end, outcome). Kept in
/// memory only; nothing is read from or sent to the page for it.
struct CoverRunRecord: Equatable {
    var startedAt: Date
    var endedAt: Date?
    var outcome: CoverRunOutcome?
    /// Build 25: the run's summary line (same as its end notification), e.g. 「完成 12 节，…」.
    var summary: String? = nil
}

/// Published copy of `CoverRunRecord`s, written by `RunActivityController` when a run starts or ends
/// (outside any view update), read by the cover.
final class CoverRunBoard: ObservableObject {
    static let shared = CoverRunBoard()

    @Published private(set) var records: [UUID: CoverRunRecord] = [:]
    /// 1.2 Beta (30): when 主页 / 刷新 / ‹ › last stopped this account's run (see `CoverRunRules`).
    @Published private(set) var navigationStops: [UUID: Date] = [:]

    init() {}

    func began(_ id: UUID, at date: Date) {
        let record = CoverRunRecord(startedAt: date)
        if records[id] != record { records[id] = record }
        if navigationStops[id] != nil { navigationStops[id] = nil }
    }

    /// 1.2 Beta (30): a toolbar / cover navigation stopped the run — the cover returns to idle at
    /// once: an ended run's banner is cleared and the old page's leftovers no longer count as 运行中.
    func navigationStopped(_ id: UUID, at date: Date) {
        navigationStops[id] = date
        if let record = records[id], record.outcome != nil { records[id] = nil }
    }

    func ended(_ id: UUID, outcome: CoverRunOutcome, at date: Date, summary: String? = nil) {
        var record = records[id] ?? CoverRunRecord(startedAt: date)
        guard record.outcome == nil else { return }
        record.endedAt = date
        record.outcome = outcome
        record.summary = summary
        records[id] = record
        if navigationStops[id] != nil { navigationStops[id] = nil }
    }

    func removeAll(except ids: Set<UUID>) {
        let kept = records.filter { ids.contains($0.key) }
        if kept.count != records.count { records = kept }
        let stops = navigationStops.filter { ids.contains($0.key) }
        if stops.count != navigationStops.count { navigationStops = stops }
    }
}

/// What the cover's hero shows about the script (pure, unit-tested).
enum CoverRunState: Equatable {
    /// Not running and nothing recent to report: the cover as before (上次停在 / 可以继续).
    case idle
    case running
    /// Running but waiting for the user to answer the page's confirm (the script holds).
    case paused
    /// The run (or the whole course) finished recently.
    case finished
    /// The run failed or was interrupted recently.
    case error(String)

    /// A finished / failed run stays on the cover this long, then the cover goes back to idle.
    static let recentWindow: TimeInterval = 2 * 3600
    /// 1.2 Beta (30, user 13:16): a cancelled / interrupted run is shown for a few seconds at most,
    /// then the cover is back to its normal idle look (a user-stopped run shows nothing at all).
    static let cancelledWindow: TimeInterval = 3

    static func of(running: Bool, waitingConfirm: Bool, courseFinished: Bool, record: CoverRunRecord?,
                   now: Date) -> CoverRunState {
        if running { return waitingConfirm ? .paused : .running }
        if let record, let outcome = record.outcome, let ended = record.endedAt,
           now.timeIntervalSince(ended) >= -60, now.timeIntervalSince(ended) < recentWindow {
            switch outcome {
            case .completed: return .finished
            case .failed(let message): return .error(message.isEmpty ? "任务失败" : message)
            case .interrupted(let reason):
                if now.timeIntervalSince(ended) < cancelledWindow {
                    return .error(reason.map { "任务已中断：\($0)" } ?? "任务已中断")
                }
            case .stopped: break
            }
        }
        return courseFinished ? .finished : .idle
    }

    /// Pill text (nil = idle keeps the cover's own pill).
    var title: String? {
        switch self {
        case .idle: return nil
        case .running: return "运行中"
        case .paused: return "已暂停"
        case .finished: return "已完成"
        case .error: return "出错了"
        }
    }

    var isLive: Bool { self == .running || self == .paused }

    /// The pulsing dot (off with Reduce Motion, by the view).
    var pulses: Bool { self == .running }

    /// Short line under the pill.
    var detail: String? {
        switch self {
        case .idle, .running: return nil
        case .paused: return "网页在等你确认，确认后接着运行"
        case .finished: return "这次的任务都完成了"
        case .error(let message): return message
        }
    }
}

/// 1.2 Beta (30): after 主页 / 刷新 / ‹ › stopped a run, only a fresh start counts as running on the
/// cover again (the course run reports 执行中 again, a task return trip, an exam). The old page's
/// leftovers — an answer request still in flight, the moment before the new document loads — do not
/// keep the cover on 运行中 / 「如需停止…」.
enum CoverRunRules {
    static func effectiveRunning(running: Bool, navigationStopped: Bool, freshStart: Bool) -> Bool {
        running && (!navigationStopped || freshStart)
    }

    /// When the cover must look again (a cancelled / interrupted banner expires), nil = nothing pending.
    static func nextRefresh(record: CoverRunRecord?, now: Date) -> TimeInterval? {
        guard let record, let ended = record.endedAt, case .interrupted? = record.outcome else { return nil }
        let left = CoverRunState.cancelledWindow - now.timeIntervalSince(ended)
        return left > 0 ? left + 0.1 : nil
    }
}

/// Where the running script is, for the cover (pure, unit-tested): from the Live Activity input
/// (`LiveRunSnapshot` fields) only.
struct CoverRunLine: Equatable {
    /// 「课程」/「作业」/「考试」 + the task step (「第 2 个 · 视频」, 「填写第 3/20 题」, 「AI 答题」).
    var kind: String
    var step: String?
    /// 「第 3/12 节」 (completed + 1 = the section being worked on, capped at total).
    var section: String?
    /// 0…1, nil when the chapter total is unknown.
    var fraction: Double?

    static func of(kind: String, step: String?, completed: Int, total: Int, finished: Bool) -> CoverRunLine {
        let cleanStep = step?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard total > 0 else {
            return CoverRunLine(kind: kind, step: cleanStep?.isEmpty == false ? cleanStep : nil, section: nil, fraction: nil)
        }
        let done = min(max(completed, 0), total)
        let current = finished ? done : min(done + 1, total)
        return CoverRunLine(kind: kind, step: cleanStep?.isEmpty == false ? cleanStep : nil,
                            section: "第 \(current)/\(total) 节", fraction: Double(done) / Double(total))
    }

    /// The step without its task type (「第 2 个」), or the whole step when it names no type
    /// (「AI 答题」, 「填写第 3/20 题」).
    var stepDetail: String? {
        guard let step else { return nil }
        guard let range = step.range(of: " · ") else { return step }
        let head = String(step[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        return head.isEmpty ? nil : head
    }

    /// The step's task type in words, from 「第 N 个 · 视频」 (nil when the step has none).
    var taskType: String? {
        guard let step, let range = step.range(of: " · ") else { return nil }
        let type = String(step[range.upperBound...])
        return type.isEmpty ? nil : type
    }
}

/// Shown / hidden state of the cover. Shown at launch; 「进入课程」 hides it, the toolbar's 封面
/// button shows it again. Nothing else reads or changes it (no AppModel access).
final class CourseCoverModel: ObservableObject {
    static let shared = CourseCoverModel()

    @Published private(set) var shown = true

    init() {}

    func enter() {
        if shown { shown = false }
    }

    func show() {
        if !shown { shown = true }
    }
}

/// 1.2 Beta (29): tapping the already-selected 「课程」 tab again brings the cover back — only while
/// nothing runs (a run keeps the page in front; re-tap does nothing then, as before), only when the
/// workspace is in front and the cover is not already shown. Nothing is sent to the web page.
enum CourseTabReselect {
    static func showsCover(reselectedCourse: Bool, running: Bool, coverShown: Bool, workspaceInFront: Bool) -> Bool {
        reselectedCourse && !running && !coverShown && workspaceInFront
    }
}

enum CourseCoverTiming {
    /// Cover fade-out on 「进入课程」 and fade-in from the toolbar.
    static let fadeOut: TimeInterval = 0.32
    static let fadeIn: TimeInterval = 0.28
}

/// Build 19: 设置 → 视频倍速 is the native SwiftUI `Slider` over the four stops. The slider
/// works on a Double; this maps it back to a stop index. Build 21: continuous slider + settle on release.
enum SpeedSliderMath {
    static var range: ClosedRange<Double> { 0...Double(CourseOptionStops.speedMaxIndex) }

    static func index(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return min(max(Int(value.rounded()), 0), CourseOptionStops.speedMaxIndex)
    }

    /// Build 21: the slider is continuous (no `step:`); the thumb follows the finger and settles on
    /// this stop when released.
    static func snapped(_ value: Double) -> Double { Double(index(value)) }

    /// True when the value sits exactly on a stop (nothing to settle).
    static func isStop(_ value: Double) -> Bool { value.isFinite && value == snapped(value) }

    /// How far past half-way (in stops) the thumb must go before the nearest stop changes while
    /// dragging, so a finger resting near the middle between two stops does not tick back and forth.
    static let hysteresis = 0.1

    /// Nearest stop while dragging: keeps `current` until the thumb is clearly closer to another
    /// stop (half a stop + hysteresis away). Past the ends the value is clamped, so it never changes there.
    static func nearest(_ value: Double, current: Int) -> Int {
        let last = CourseOptionStops.speedMaxIndex
        let current = min(max(current, 0), last)
        guard value.isFinite else { return current }
        let clamped = min(max(value, 0), Double(last))
        let rounded = index(clamped)
        guard rounded != current else { return current }
        return abs(clamped - Double(current)) >= 0.5 + hysteresis ? rounded : current
    }

    /// Horizontal fraction (0…1) of a stop's tick along the track, for the labels under it.
    static func fraction(of index: Int) -> Double {
        let count = CourseOptionStops.speedMaxIndex
        guard count > 0 else { return 0 }
        return Double(min(max(index, 0), count)) / Double(count)
    }
}

/// Build 21: one drag of the 倍速 slider. Tracks the nearest stop (for the label highlight) and counts
/// stop changes — the view gives one light selection haptic per change, never per value change and
/// never again while the thumb is held past an end.
struct SpeedSliderDrag: Equatable {
    private(set) var nearest: Int
    private(set) var ticks = 0

    init(start: Int) {
        nearest = min(max(start, 0), CourseOptionStops.speedMaxIndex)
    }

    /// Returns true when the nearest stop changed (one haptic).
    @discardableResult
    mutating func move(to value: Double) -> Bool {
        let next = SpeedSliderMath.nearest(value, current: nearest)
        guard next != nearest else { return false }
        nearest = next
        ticks += 1
        return true
    }

    /// Stop the thumb settles on when the finger lifts (plain rounding of where it is).
    func release(at value: Double) -> Int { SpeedSliderMath.index(value) }
}

/// Build 21: hairlines over the native 等待时间 wheel Picker. A static overlay cannot follow the rows
/// while they scroll on the wheel's curve, so the lines mark the top and bottom edges of the centre
/// selection band only (row pitch of the iOS 26 wheel ≈ 32 pt).
enum WaitWheelLines {
    static let rowHeight = 32.0

    /// Vertical offsets of the lines from the wheel's centre.
    static var offsets: [Double] { [-rowHeight / 2, rowHeight / 2] }
}

