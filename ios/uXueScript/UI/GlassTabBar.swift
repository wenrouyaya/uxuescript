import SwiftUI
import UIKit
import Combine

// 1.3 Beta (37): 「Telegram 式底栏」 (设置 › 欢迎区与外观, default on) — our own bottom tab bar on the system's
// public Liquid Glass, replacing the native TabView bar while on (off = the native bar exactly as in
// 1.2 (36)). Pure rules: Welcome/TabBarModel.swift; tab icons: TabBarIcons (Welcome/PartIcons.swift).
//
// - The bar capsule is `.glassEffect(.regular.interactive())` inside a GlassEffectContainer with a
//   glassEffectID, so it morphs between the full bar and the round 「滑动收纳底栏」 button.
// - The selection platter slides as a jelly (its two edges on two springs, Telegram-style) and squashes
//   while the selected tab is pressed.
// - Touch-down shows a magnifying glass lens (`.glassEffect(.clear.interactive())`, its own
//   GlassEffectContainer + glassEffectID) over the touched tab; dragging across the bar scrubs: the lens
//   follows the finger and the tab under it is magnified; release selects the tab under the finger (a
//   touch dragged far off the bar cancels), the lens dissolves and the platter springs over.
// - Every tap (re-taps included) plays the tab's own part-icon choreography (paths + transforms only, no
//   SF Symbols effect — build 31 crashed RenderBox with symbol effects); the icon views never take touches.
// - 减弱动态效果 / 「全部动画」 off: no icon motion, no lens magnification, the platter cross-fades.
//   「舒缓动画节奏」 / 「动画速度」 scale every duration (MotionClock).
// - The bar is a sibling overlay of the TabView (WorkspaceView), like the native bar: nothing is applied
//   to the 课程 web view, no UIKit gesture recognizer is added (one SwiftUI DragGesture on the bar only),
//   no scroll observation of the web view (on 课程 the bar does not minimise).

/// Shared state of the custom bar: 「滑动收纳底栏」 (fed by the native pages' scroll views), the keyboard
/// and the home-indicator inset (for the pages' bottom spacer).
@MainActor
final class TabBarChrome: ObservableObject {
    static let shared = TabBarChrome()

    @Published private(set) var minimized = false
    @Published private(set) var keyboardShown = false
    @Published private(set) var safeBottom: CGFloat = 34
    private var rule = TabBarMinimizeRule()
    private var enabled = true

    func setEnabled(_ on: Bool) {
        enabled = on
        if !on { expand() }
    }

    func scrolled(offset: Double, delta: Double) {
        rule.scrolled(offset: offset, delta: delta, enabled: enabled)
        if rule.minimized != minimized { minimized = rule.minimized }
    }

    func expand() {
        rule.expand()
        if minimized { minimized = false }
    }

    func setKeyboard(_ shown: Bool) {
        if keyboardShown != shown { keyboardShown = shown }
    }

    func setSafeBottom(_ value: CGFloat) {
        // Only the home-indicator inset (a raised keyboard also shows up as a bottom inset; ignored).
        guard value >= 0, value <= 50 else { return }
        if abs(safeBottom - value) > 0.5 { safeBottom = value }
    }
}

/// Reports a native page's scrolling to 「滑动收纳底栏」 of the custom bar (GlassPageStack, 日志). Reads the
/// scroll view's own geometry only.
private struct TabBarScrollReport: ViewModifier {
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Double.self) { geometry in
            Double(geometry.contentOffset.y + geometry.contentInsets.top)
        } action: { old, new in
            TabBarChrome.shared.scrolled(offset: new, delta: new - old)
        }
    }
}

/// Per tab (WorkspaceView): with the custom bar the native bar is hidden and the page keeps the bar's
/// height free at the bottom (none while the keyboard is up). Off → exactly the 1.2 (36) tab.
/// On 课程 this sits on the container hosting the bar (CourseTabContainer); the web stage already ignores the
/// bottom container safe area (CourseTabView), so the web page's frame is the same as under the native bar.
private struct WorkspaceTabChrome: ViewModifier {
    let custom: Bool

    func body(content: Content) -> some View {
        // Same view identity on and off (switching never rebuilds a tab, e.g. the 课程 web stage); off is
        // `.automatic` + an empty inset = the plain 1.2 (36) tab.
        content
            .toolbarVisibility(custom ? .hidden : .automatic, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if custom { TabBarSpacer() }
            }
    }
}

private struct TabBarSpacer: View {
    @ObservedObject private var chrome = TabBarChrome.shared

    var body: some View {
        Color.clear
            .frame(height: chrome.keyboardShown ? 0 : CGFloat(TabBarLayout.reserved(safeBottom: Double(chrome.safeBottom))))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    func reportsTabBarScroll() -> some View { modifier(TabBarScrollReport()) }
    func workspaceTabChrome(custom: Bool) -> some View { modifier(WorkspaceTabChrome(custom: custom)) }
}

/// The bar, placed by WorkspaceView as a bottom overlay of the TabView.
struct GlassTabBarHost: View {
    /// Index into TabBarLayout.items of the selected tab.
    let selected: Int
    /// Same path as a native tab tap (the TabView selection setter: a re-tap of 课程 shows the cover).
    let select: (Int) -> Void
    /// 「滑动收纳底栏」.
    let minimizeOnScroll: Bool
    @ObservedObject private var chrome = TabBarChrome.shared

    var body: some View {
        GlassTabBar(selected: selected, select: select, minimized: chrome.minimized && minimizeOnScroll)
            .padding(.horizontal, CGFloat(TabBarLayout.sideMargin))
            .padding(.bottom, CGFloat(TabBarLayout.bottomGap(safeBottom: Double(chrome.safeBottom))))
            .opacity(chrome.keyboardShown ? 0 : 1)
            .allowsHitTesting(!chrome.keyboardShown)
            .ignoresSafeArea(.container, edges: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .paletteTint()
            .onAppear { chrome.setEnabled(minimizeOnScroll) }
            .onChange(of: minimizeOnScroll) { _, on in chrome.setEnabled(on) }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                chrome.setKeyboard(true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                chrome.setKeyboard(false)
            }
    }
}

/// Measures the home-indicator inset for the bar's position and the pages' spacer (a zero-size reader
/// behind the TabView).
struct TabBarSafeAreaReader: View {
    var body: some View {
        // Full-bleed reader: its insets are the screen's (keyboard ignored too), whatever the TabView's frame.
        Color.clear
            .ignoresSafeArea()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.bottom
            } action: { bottom in
                TabBarChrome.shared.setSafeBottom(bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GlassTabBar: View {
    let selected: Int
    let select: (Int) -> Void
    let minimized: Bool

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var features
    @Environment(\.motionClock) private var clock
    @Namespace private var glass

    @State private var width: CGFloat = 0
    /// Platter edges (jelly: each on its own spring).
    @State private var lead: CGFloat = 0
    @State private var trail: CGFloat = 0
    @State private var press = TabBarPress()
    @State private var lensX: CGFloat = 0
    @State private var plays = Array(repeating: 0, count: TabBarLayout.items.count)

    private var items: [TabBarItem] { TabBarLayout.items }
    private var animates: Bool { features.animates(reduceMotion: systemReduceMotion) }
    private var barHeight: CGFloat { CGFloat(TabBarLayout.barHeight) }
    private var inset: CGFloat { CGFloat(TabBarLayout.pillInset) }
    private var slot: CGFloat { width > 0 ? (width - 2 * inset) / CGFloat(items.count) : 0 }
    private var pressing: Bool { press.active && !press.cancelled }
    /// Icon clip pace: 「舒缓动画节奏」 × 「动画速度」 (same rule as the settings icons).
    private var iconTimeScale: Double {
        MotionTiming.duration(1, calm: false, speed: clock.speed) * MotionTiming.iconPace(calm: clock.calm)
    }

    private func spring(_ response: Double, _ damping: Double) -> Animation {
        .spring(response: clock.duration(response), dampingFraction: damping)
    }

    var body: some View {
        GlassEffectContainer(spacing: 16) {
            if minimized {
                minimizedButton
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("uxs.tabbar", in: glass)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                fullBar
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("uxs.tabbar", in: glass)
            }
        }
        // The lens is its own glass layer above the bar (a separate GlassEffectContainer, so it does not melt
        // into the bar's glass); it never takes touches.
        .overlay(alignment: .leading) {
            if !minimized { lens }
        }
        .animation(animates ? spring(0.42, 0.8) : .easeInOut(duration: 0.2), value: minimized)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("标签栏")
    }

    // MARK: Full bar

    private var fullBar: some View {
        ZStack(alignment: .leading) {
            if animates {
                // Jelly platter.
                Capsule()
                    .fill(platterStyle)
                    .frame(width: max(0, trail - lead), height: barHeight - 2 * inset)
                    .scaleEffect(x: squashed ? 1.06 : 1, y: squashed ? 0.88 : 1)
                    .offset(x: lead)
                    .animation(spring(0.28, 0.62), value: squashed)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    cell(index)
                }
            }
            .padding(.horizontal, inset)
        }
        .frame(height: barHeight)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
            placePlatter()
        }
        .onChange(of: selected) { old, new in movePlatter(from: old, to: new) }
        .gesture(drag)
    }

    private var squashed: Bool { animates && pressing && press.hover == selected && !press.scrubbing }

    /// The system bar's selected-tab platter: a faint fill of the label colour (adapts to dark mode).
    private var platterStyle: Color { Color.primary.opacity(0.09) }

    private func cell(_ index: Int) -> some View {
        let item = items[index]
        let isSelected = index == selected
        let magnified = animates && pressing && press.hover == index
        return VStack(spacing: 1) {
            if let icon = TabBarIcons.played[item.icon] {
                PartIconView(icon: icon, size: CGFloat(TabBarLayout.iconSize), plays: plays[index], animated: animates,
                             timeScale: iconTimeScale)
            }
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(isSelected ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(HierarchicalShapeStyle.primary))
        .frame(maxWidth: .infinity)
        .frame(height: barHeight - 2 * inset)
        .background {
            // 减弱动态效果: the platter cross-fades between tabs instead of sliding.
            if !animates && isSelected {
                Capsule().fill(platterStyle).transition(.opacity)
            }
        }
        .animation(animates ? nil : .easeInOut(duration: 0.2), value: selected)
        .scaleEffect(magnified ? CGFloat(TabBarPress.magnify) : 1)
        .animation(spring(0.24, 0.7), value: magnified)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { tapped(index) }
        .accessibilityShowsLargeContentViewer {
            Text(item.title)
        }
    }

    // MARK: Lens (touch-down magnifier, follows the finger while scrubbing)

    @ViewBuilder
    private var lens: some View {
        GlassEffectContainer(spacing: 10) {
            if pressing && slot > 0 {
                Capsule()
                    .fill(Color.clear)
                    .frame(width: slot + 6, height: barHeight - 2)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .glassEffectID("uxs.tabbar.lens", in: glass)
                    .scaleEffect(animates ? CGFloat(TabBarPress.magnify) : 1)
                    .position(x: lensX, y: barHeight / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: max(width, 1), height: barHeight)
        .animation(animates ? spring(0.3, 0.72) : .easeInOut(duration: 0.15), value: pressing)
        .animation(animates ? .interactiveSpring(response: 0.18, dampingFraction: 0.86) : nil, value: lensX)
        .allowsHitTesting(false)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                press.changed(x: Double(value.location.x), y: Double(value.location.y), barHeight: Double(barHeight), width: Double(width))
                let x = press.scrubbing
                    ? TabBarLayout.lensCentre(x: press.x, width: Double(width))
                    : slotCentre(press.hover)
                lensX = CGFloat(x)
            }
            .onEnded { value in
                let target = press.ended(x: Double(value.location.x), y: Double(value.location.y), barHeight: Double(barHeight), width: Double(width))
                if let target {
                    lensX = CGFloat(slotCentre(target))
                    tapped(target)
                }
            }
    }

    private func slotCentre(_ index: Int) -> Double {
        let edges = TabBarLayout.pillEdges(index: index, width: Double(width))
        return (edges.lead + edges.trail) / 2
    }

    private func tapped(_ index: Int) {
        if animates { plays[index] += 1 }
        TabBarChrome.shared.expand()
        select(index)
    }

    // MARK: Platter

    private func placePlatter() {
        let edges = TabBarLayout.pillEdges(index: selected, width: Double(width))
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            lead = CGFloat(edges.lead)
            trail = CGFloat(edges.trail)
        }
    }

    private func movePlatter(from old: Int, to new: Int) {
        guard width > 0 else { return }
        guard animates else { placePlatter(); return }
        let plan = TabBarPill.plan(from: old, to: new, width: Double(width))
        let quick = spring(TabBarPill.leadResponse, TabBarPill.leadDamping)
        let slow = spring(TabBarPill.trailResponse, TabBarPill.trailDamping)
        if plan.movingRight {
            withAnimation(quick) { trail = CGFloat(plan.trail) }
            withAnimation(slow) { lead = CGFloat(plan.lead) }
        } else {
            withAnimation(quick) { lead = CGFloat(plan.lead) }
            withAnimation(slow) { trail = CGFloat(plan.trail) }
        }
    }

    // MARK: Minimised (「滑动收纳底栏」)

    private var minimizedButton: some View {
        Button {
            TabBarChrome.shared.expand()
        } label: {
            Group {
                if let icon = TabBarIcons.played[items[selected].icon] {
                    PartIconView(icon: icon, size: CGFloat(TabBarLayout.iconSize), plays: 0, animated: false)
                }
            }
            .foregroundStyle(.tint)
            .frame(width: CGFloat(TabBarLayout.minimizedSize), height: CGFloat(TabBarLayout.minimizedSize))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开标签栏，当前：\(items[selected].title)")
    }
}
