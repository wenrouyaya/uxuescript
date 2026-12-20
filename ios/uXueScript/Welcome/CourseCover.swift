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

    static func confirmMessage(_ action: CourseWebAction) -> String {
        switch action {
        case .reload: return "现在刷新网页会中断当前任务，确定要刷新吗？"
        case .home: return "现在回到主页会中断当前任务，确定要回到主页吗？"
        case .back: return "现在返回上一页会中断当前任务，确定要返回吗？"
        case .forward: return "现在前进到下一页会中断当前任务，确定要前进吗？"
        case .enter, .speed: return ""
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

