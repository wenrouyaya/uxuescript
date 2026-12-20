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

/// Build 18: geometry of the glass segmented control (设置 → 视频倍速, cover 倍速 sheet).
enum GlassSegmentMath {
    /// Segment under an x position (taps), clamped to 0…count-1.
    static func index(at x: Double, width: Double, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let raw = Int((x / (width / Double(count))).rounded(.down))
        return min(max(raw, 0), count - 1)
    }

    /// Nearest stop to the thumb's centre (drag release / live highlight).
    static func nearest(center: Double, width: Double, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let segment = width / Double(count)
        let raw = Int((center / segment - 0.5).rounded())
        return min(max(raw, 0), count - 1)
    }

    /// Centre of a segment.
    static func center(of index: Int, width: Double, count: Int) -> Double {
        guard count > 0 else { return 0 }
        let segment = width / Double(count)
        return (Double(min(max(index, 0), count - 1)) + 0.5) * segment
    }

    /// The thumb's centre while dragging: stays inside the first / last segment's centre.
    static func clampCenter(_ center: Double, width: Double, count: Int) -> Double {
        guard count > 0 else { return 0 }
        let half = width / Double(count) / 2
        return min(max(center, half), width - half)
    }

    /// Stretch while moving (x grows, y shrinks by 45 % of it), from the drag velocity in pt/s.
    static func stretch(velocity: Double) -> Double {
        min(0.22, abs(velocity) / 4000)
    }

    /// The kick a tap gives the thumb before it springs to the new segment.
    static let tapStretch = 0.16
}

extension CourseOptionStops {
    /// Build 18: quick chips under 等待时间 (seconds; 0 = 不等待).
    static let waitChips: [Double] = [0, 1, 3, 5, 10]

    static func waitChipIndex(_ seconds: Double) -> Int { waitIndex(seconds > 0 ? seconds : nil) }

    static func waitChipLabel(_ seconds: Double) -> String {
        seconds == seconds.rounded() ? "\(Int(seconds)) 秒" : "\(seconds) 秒"
    }
}
