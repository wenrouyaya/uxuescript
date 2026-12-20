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

/// Build 19: 设置 → 视频倍速 is the native SwiftUI `Slider` over the four stops (step 1). The slider
/// works on a Double; this maps it back to a stop index.
enum SpeedSliderMath {
    static var range: ClosedRange<Double> { 0...Double(CourseOptionStops.speedMaxIndex) }

    static func index(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return min(max(Int(value.rounded()), 0), CourseOptionStops.speedMaxIndex)
    }

    /// Horizontal fraction (0…1) of a stop's tick along the track, for the labels under it.
    static func fraction(of index: Int) -> Double {
        let count = CourseOptionStops.speedMaxIndex
        guard count > 0 else { return 0 }
        return Double(min(max(index, 0), count)) / Double(count)
    }
}

