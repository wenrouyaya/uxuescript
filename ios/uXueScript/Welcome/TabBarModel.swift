import Foundation

// 1.3 Beta (38): 「灵动底栏图标」 (was 「Telegram 式底栏」 in 1.3 Beta (37)). Build 37's own glass bar is gone:
// the workspace always uses the SYSTEM iOS 26 tab bar (TabView) — its Liquid Glass, selection lens (press,
// drag across the tabs, release), position above the home indicator, icon / label sizes, page bottom insets,
// 「滑动收纳底栏」 (.tabBarMinimizeBehavior) and keyboard behaviour are Apple's own, so they match every other
// iOS 26 app by construction. With the switch on (default) each tab's image is our part icon (TabBarIcons in
// PartIcons.swift: the same SF glyph the native bar shows, split into parts) and a selection or re-tap plays
// that tab's animation by swapping the tab image frame by frame (UI/AnimatedTabIcons.swift). Off = the
// native SF Symbol images exactly as in 1.2 (36). Pure rules here (Foundation only, unit-tested).

/// One tab of the workspace, in the order of 1.2 (36) (课程 进度 AI 设置 设置 日志).
struct TabBarItem: Equatable {
    let id: String
    let title: String
    /// Key of the tab's part icon (TabBarIcons in PartIcons.swift).
    let icon: String
}

enum TabBarLayout {
    static let items: [TabBarItem] = [
        TabBarItem(id: "course", title: "课程", icon: "tab.book"),
        TabBarItem(id: "progress", title: "进度", icon: "tab.chart"),
        TabBarItem(id: "ai", title: "AI 设置", icon: "tab.sparkles"),
        TabBarItem(id: "settings", title: "设置", icon: "tab.gear"),
        TabBarItem(id: "logs", title: "日志", icon: "tab.doc"),
    ]

    /// The SF Symbol each tab shows with the switch off (1.2 (36)); the system bar draws its fill variant,
    /// which is what the part icons' rest frames are traced from.
    static let systemImages: [String: String] = [
        "course": "book", "progress": "chart.bar", "ai": "sparkles", "settings": "gearshape", "logs": "doc.text",
    ]
}

/// Size of the image handed to the system tab bar. The glyph is drawn on a 24 pt grid (1 unit = 1 pt; the
/// native gear is 23.7 pt) centred in a 34 pt square, so the animation has 5 pt of room on every side and the
/// resting frame sits exactly where the system centres its own symbol image.
enum TabIconMetrics {
    static let iconSize: Double = 24
    static let imageSize: Double = 34
    /// Grid units of room around the 24 grid inside the image.
    static var margin: Double { (imageSize - iconSize) / 2 }
}

/// Which frame of a tab clip to show while it plays. 1.3 Beta (39): every frame of every clip is rendered once
/// ahead of time on a `fps` grid (ProMotion: 120) and playback only picks the cached image.
enum TabIconPlayback {
    static let fps: Double = 120

    /// Frames of a clip of `duration` seconds (icon time), frame 0 … last inclusive.
    static func frameCount(duration: Double) -> Int { max(1, Int((duration * fps).rounded(.up)) + 1) }

    /// Clip time (s, in icon time) for the wall-clock time since the tap; nil once the clip is over (the rest
    /// image is shown again). `timeScale` stretches the wall clock (「舒缓动画节奏」 × 「动画速度」).
    static func clipTime(elapsed: Double, duration: Double, timeScale: Double) -> Double? {
        let scale = max(0.3, timeScale)
        guard elapsed >= 0, duration > 0, elapsed < duration * scale else { return nil }
        return elapsed / scale
    }

    /// Cache key of a frame: the clip time rounded to the frame grid.
    static func frameIndex(_ t: Double) -> Int { Int((t * fps).rounded()) }

    static func frameTime(_ index: Int) -> Double { Double(index) / fps }
}
