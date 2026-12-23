import Foundation

// 1.3 Beta (37, user 2026-12-23 「开工」 on the archived 12:58 item): 「Telegram 式底栏」 — our own bottom tab bar
// (UI/GlassTabBar.swift) on the system's public Liquid Glass (`.glassEffect(.regular.interactive())`,
// GlassEffectContainer + glassEffectID), replacing the native TabView bar while the switch is on (default on;
// off = the native TabView bar exactly as in 1.2 (36)). Pure rules here (Foundation only, unit-tested in
// WelcomeLogicTests): the tab list, geometry (which tab is under the finger, where the pill sits), the
// selection pill's jelly (two edges on two springs), the press / scrub states and 「滑动收纳底栏」 for the
// custom bar. Nothing here (or in the view) touches the 课程 web page: the bar is a sibling overlay of the
// TabView, like the native bar, and never animates or covers the web content beyond where the native bar sat.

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

    // Metrics approximating the iOS 26 iPhone tab bar (floating capsule): bar 62 pt high, 21 pt from the
    // screen sides, its bottom edge ~21 pt above the screen bottom on Face ID phones (home-indicator inset
    // 34 − 13); selection platter inset 4 pt inside the bar; icon ~25 pt, label 10 pt semibold. Estimated,
    // not measured against the system bar on a device (tune here).
    static let barHeight: Double = 62
    static let sideMargin: Double = 21
    static let pillInset: Double = 4
    static let iconSize: Double = 25
    static let minimizedSize: Double = 48

    /// Distance from the screen bottom to the bar's bottom edge for a given home-indicator inset.
    static func bottomGap(safeBottom: Double) -> Double {
        safeBottom > 0 ? max(8, safeBottom - 13) : 12
    }

    /// Height the pages keep free above the screen bottom (bar + its gap), so their last rows stay above it.
    static func reserved(safeBottom: Double) -> Double {
        barHeight + bottomGap(safeBottom: safeBottom) - safeBottom + 8
    }

    /// Tab under the finger (x in the bar's own coordinates), clamped to the bar.
    static func index(at x: Double, width: Double, count: Int = items.count) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let inner = width - 2 * pillInset
        let slot = inner / Double(count)
        let i = Int(((x - pillInset) / slot).rounded(.down))
        return min(count - 1, max(0, i))
    }

    /// Leading / trailing edge of the pill resting on tab `index`.
    static func pillEdges(index: Int, width: Double, count: Int = items.count) -> (lead: Double, trail: Double) {
        guard count > 0, width > 0 else { return (0, 0) }
        let inner = width - 2 * pillInset
        let slot = inner / Double(count)
        let lead = pillInset + slot * Double(min(count - 1, max(0, index)))
        return (lead, lead + slot)
    }

    /// Centre of the lens following the finger during a press / scrub (clamped so it stays on the bar).
    static func lensCentre(x: Double, width: Double, count: Int = items.count) -> Double {
        guard count > 0, width > 0 else { return 0 }
        let half = (width - 2 * pillInset) / Double(count) / 2
        return min(width - pillInset - half, max(pillInset + half, x))
    }
}

/// The selection pill's jelly: the edge on the side it travels to leads on a quick spring, the other edge
/// follows on a slower one, so the pill stretches over both tabs and then contracts (Telegram-style
/// liquid indicator). Both edges settle exactly on the target tab.
enum TabBarPill {
    /// Base spring responses (s) before 「舒缓动画节奏」 / 「动画速度」, close to SwiftUI's default
    /// `.spring()` (response 0.55, damping 0.825) but quicker, as the system bar feels; estimated, not
    /// measured from the system bar.
    static let leadResponse: Double = 0.30
    static let trailResponse: Double = 0.46
    static let leadDamping: Double = 0.78
    static let trailDamping: Double = 0.86

    struct Plan: Equatable {
        /// Which edge leads: true = the trailing (right) edge, i.e. moving right.
        let movingRight: Bool
        let lead: Double
        let trail: Double
    }

    static func plan(from: Int, to: Int, width: Double, count: Int = TabBarLayout.items.count) -> Plan {
        let edges = TabBarLayout.pillEdges(index: to, width: width, count: count)
        return Plan(movingRight: to >= from, lead: edges.lead, trail: edges.trail)
    }
}

/// Press / scrub of the custom bar (touch-down magnify, drag across tabs with the lens following the
/// finger, release snaps to the tab under it). Mirrors the iOS 26 bar: a touch that ends on a tab selects
/// it (a re-tap of the selected tab is still a "re-tap"), a touch that leaves the bar vertically by more
/// than `cancelDistance` cancels.
struct TabBarPress: Equatable {
    /// Lens magnification while pressed (system lens ~1.15–1.2×).
    static let magnify: Double = 1.18
    /// Horizontal travel after which the touch counts as a scrub (lens follows, no tap).
    static let scrubDistance: Double = 10
    /// Leaving the bar vertically by this much cancels the press (nothing selected).
    static let cancelDistance: Double = 70

    private(set) var active = false
    private(set) var startX: Double = 0
    private(set) var x: Double = 0
    private(set) var scrubbing = false
    private(set) var cancelled = false
    /// Tab under the finger now.
    private(set) var hover = 0

    mutating func changed(x: Double, y: Double, barHeight: Double, width: Double) {
        if !active {
            active = true
            startX = x
            scrubbing = false
            cancelled = false
        }
        self.x = x
        if abs(x - startX) > Self.scrubDistance { scrubbing = true }
        cancelled = y < -Self.cancelDistance || y > barHeight + Self.cancelDistance
        hover = TabBarLayout.index(at: x, width: width)
    }

    /// Finger lifted: the tab to select (nil = cancelled). Resets the press.
    mutating func ended(x: Double, y: Double, barHeight: Double, width: Double) -> Int? {
        changed(x: x, y: y, barHeight: barHeight, width: width)
        let result = cancelled ? nil : TabBarLayout.index(at: x, width: width)
        self = TabBarPress()
        return result
    }

    mutating func reset() { self = TabBarPress() }
}

/// 「滑动收纳底栏」 for the custom bar: scrolling a native page down by `collapseTravel` (once past
/// `topZone`) shrinks the bar to its round button; scrolling up by `expandTravel`, getting back near the
/// top, a tap on the button or switching tabs brings it back. The 课程 web page reports no scrolling (the
/// app observes nothing on the web view), so on 课程 the bar stays as it is.
struct TabBarMinimizeRule: Equatable {
    static let collapseTravel: Double = 28
    static let expandTravel: Double = 16
    static let topZone: Double = 40

    private(set) var minimized = false
    private var travel: Double = 0

    /// One scroll step: `offset` = distance scrolled from the top, `delta` = change since the last step
    /// (> 0 = content moves up = scrolling down). Disabled → never minimised.
    mutating func scrolled(offset: Double, delta: Double, enabled: Bool) {
        guard enabled else { minimized = false; travel = 0; return }
        if offset <= Self.topZone / 4 { minimized = false; travel = 0; return }
        if delta == 0 { return }
        if (delta > 0) != (travel > 0) { travel = 0 }
        travel += delta
        if !minimized && travel >= Self.collapseTravel && offset > Self.topZone { minimized = true; travel = 0 }
        if minimized && travel <= -Self.expandTravel { minimized = false; travel = 0 }
    }

    mutating func expand() { minimized = false; travel = 0 }
}
