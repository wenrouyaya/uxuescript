import SwiftUI
import UIKit

// MARK: Entrance (reveal) state of a workspace page

/// What a page tells its cards and rows about its entrance: whether they are in their final state
/// (`shown`), the entry token and the extra start delay of this entry.
struct PageRevealState: Equatable {
    var enabled = false
    var shown = true
    var token = 0
    var baseDelay: TimeInterval = 0
    /// 「动画速度」 multiplier of every element's delay and duration.
    var speed: Double = 1
    /// 1.2 (35): 「舒缓动画节奏」 (MotionTiming).
    var calm = true
}

private struct PageRevealKey: EnvironmentKey {
    static let defaultValue = PageRevealState()
}

extension EnvironmentValues {
    var pageReveal: PageRevealState {
        get { self[PageRevealKey.self] }
        set { self[PageRevealKey.self] = newValue }
    }

    /// 1.2 (31): text-heavy settings pages draw their rows without per-row blur / opacity layers and
    /// play the per-character title animation only on the first card's header, once per visit.
    var lightweightRows: Bool {
        get { self[LightweightRowsKey.self] }
        set { self[LightweightRowsKey.self] = newValue }
    }
}

private struct LightweightRowsKey: EnvironmentKey {
    static let defaultValue = false
}

/// One element of a page's entrance (build 12):
/// - `.card`: a glass card fades in, rises 14 pt and grows from 98.5 % (one opacity per card, no
///   blur — blurring Liquid Glass renders it offscreen);
/// - `.row`: a row inside a card only rises 6 pt (a transform; the card's fade carries it), so no
///   nested opacity / blur layers are animated;
/// - `.text`: section header / footer text outside the cards: fades and rises.
/// Hidden while the page's `shown` is false. When `shown` turns true every element animates with
/// its own delay (`.smooth`, ≤ 0.5 s in total); when it turns false they snap back at once (nil
/// animation), so a page that is left is reset instantly. No per-element geometry decides whether
/// an element animates (build 11's `onScreen` state could be stale on entry → no animation).
struct RevealItem: ViewModifier {
    enum Kind { case card, row, text }
    var kind: Kind
    var delay: TimeInterval

    @Environment(\.pageReveal) private var reveal
    /// 1.2 Beta (30): 「列表瀑布入场」 — rows also sharpen from a blur and fade in, one after another.
    @Environment(\.features) private var features
    @Environment(\.lightweightRows) private var lightweight

    func body(content: Content) -> some View {
        let hidden = reveal.enabled && !reveal.shown
        let cascade = features.listCascade
        // 1.2 (35): calmer, unified timing (MotionTiming) × 「动画速度」.
        let animation: Animation? = reveal.enabled && reveal.shown
            ? .smooth(duration: MotionTiming.duration(PageRevealTiming.duration, calm: reveal.calm, speed: reveal.speed))
                .delay(reveal.baseDelay + MotionTiming.stagger(delay, calm: reveal.calm, speed: reveal.speed))
            : nil
        switch kind {
        case .card:
            content
                .opacity(hidden ? 0 : 1)
                .scaleEffect(hidden ? PageRevealTiming.cardScale : 1, anchor: .top)
                .offset(y: hidden ? PageRevealTiming.cardOffset : 0)
                .animation(animation, value: reveal.shown)
        case .row:
            // 1.2 (35): every page again (b31's lightweight settings rows dropped the blur float-up): rows
            // rise, sharpen from a blur and fade in one after another (「列表瀑布入场」).
            content
                .offset(y: hidden ? PageRevealTiming.rowOffset : 0)
                .blur(radius: hidden && cascade ? 4 : 0)
                .opacity(hidden && cascade ? 0 : 1)
                .animation(animation, value: reveal.shown)
        case .text:
            // 1.2 (35): headers / footers / page titles sharpen from a blur on every page again.
            content
                .opacity(hidden ? 0 : 1)
                .offset(y: hidden ? PageRevealTiming.cardOffset : 0)
                .blur(radius: hidden ? PageRevealTiming.textBlur : 0)
                .animation(animation, value: reveal.shown)
        }
    }
}

extension View {
    func revealItem(_ kind: RevealItem.Kind, delay: TimeInterval) -> some View {
        modifier(RevealItem(kind: kind, delay: delay))
    }
}

/// Non-web workspace page (进度 / AI 设置 / 设置 / 日志): the static ambient background (the same
/// one behind every non-web page; the 课程 tab never gets it), soft scroll edge under the bars,
/// interactive keyboard dismiss, and the entrance (build 12):
/// - a page that is not in front waits in its start state (hidden). A tab switch resets the page it
///   leaves at once (it is off screen already); leaving for the welcome area resets it once the
///   welcome covers it;
/// - every entry gets a new token and sets `shown` in the SAME update as the switch (no run-loop
///   hops, so there is no blank frame before the entrance), and each element animates itself;
///   only a page that has never been laid out waits for its first layout;
/// - a quick switch away resets the page instantly and the next page starts its own entrance, so
///   entrances never overlap and no element is left half-faded;
/// - 「页面入场动画」 off or Reduce Motion: everything is always visible.
private struct WorkspacePage: ViewModifier {
    let tab: AppTab
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Start state before the first frame: hidden (the page is first built hidden, e.g. while the
    /// welcome area covers the workspace).
    @State private var shown = false
    @State private var token = 0
    @State private var laidOut = false
    @State private var baseDelay: TimeInterval = 0

    private var front: Bool { layer.layer == .workspace && app.selectedTab == tab }
    /// 1.2 (31): also off with 「全部动画」 off.
    private var enabled: Bool { app.config.features.animationSetting(app.config.welcome.pageAnimations, reduceMotion: reduceMotion) }

    func body(content: Content) -> some View {
        content
            // 1.2 Beta (30): 「标签页模糊过渡」 (native tabs only; the 课程 web tab never has this modifier).
            .modifier(TabBlurIn(front: front))
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .top)
            // Build 21: the background flows while this page is in front (`FlowGate`). Build 22:
            // `flows` keeps its timeline (paused on its pose) while another page is in front.
            .background { AmbientBackground(animated: front, flows: true) }
            // Build 18: the 「背景配色」 accent on the native pages (never on the 课程 web view).
            .paletteTint()
            .environment(\.pageReveal, PageRevealState(enabled: enabled, shown: shown, token: token,
                                                       baseDelay: baseDelay,
                                                       speed: app.config.welcome.animationSpeed.scale,
                                                       calm: app.config.features.calmMotion))
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width > 0 && proxy.size.height > 0
            } action: { hasSize in
                guard hasSize, !laidOut else { return }
                laidOut = true
                if front, !shown { reveal(token) }
            }
            .onAppear {
                if front { enter() }
            }
            .onChange(of: front) { _, isFront in
                if isFront { enter() } else { leave() }
            }
    }

    private func enter() {
        token += 1
        let expected = token
        // From the welcome area: its cards wait a moment for the welcome's fade.
        baseDelay = layer.justEnteredFromWelcome ? PageRevealTiming.afterWelcome : 0
        if shown {
            // Re-entered before the reset under the welcome ran: reset now, reveal next turn.
            hide()
            DispatchQueue.main.async { reveal(expected) }
        } else if laidOut {
            reveal(expected)
        }
        // Not laid out yet: the first layout (onGeometryChange) reveals it.
    }

    private func reveal(_ expected: Int) {
        guard expected == token, front, !shown else { return }
        // Each element carries its own animation (RevealItem); this transaction only sets state.
        shown = true
    }

    private func leave() {
        token += 1
        let expected = token
        if layer.layer == .welcome {
            // Still visible under the welcome area's cross-fade: reset once it is covered.
            DispatchQueue.main.asyncAfter(deadline: .now() + LayerTiming.hideUnderWelcome) {
                guard expected == token, !front else { return }
                hide()
            }
        } else {
            hide()
        }
    }

    private func hide() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shown = false }
    }
}

extension View {
    func workspacePage(_ tab: AppTab) -> some View { modifier(WorkspacePage(tab: tab)) }

    /// Build 21: the same entrance for every other native page (关于, 版本更新历史, the 课程 cover,
    /// the cover's 倍速 sheet): its `GlassSection`s / `revealItem`s float in (cards rise and fade,
    /// text sharpens from a blur) each time the page appears or `active` turns true. Never on the
    /// 课程 web view. Off with 「页面入场动画」 off or Reduce Motion.
    func pageEntrance(active: Bool = true) -> some View { modifier(NativePageEntrance(active: active)) }
}

/// Build 21 (user rule 2026-12-20: every native page gets the blur-in staggered entrance). Pages
/// that are not workspace tabs: hidden start state on appearance, revealed one run-loop turn later
/// (after the first layout, so the start state is drawn), reset instantly when the page goes away.
/// State is written only in appearance / change callbacks.
private struct NativePageEntrance: ViewModifier {
    var active: Bool
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var token = 0

    /// 1.2 (31): also off with 「全部动画」 off.
    private var enabled: Bool { app.config.features.animationSetting(app.config.welcome.pageAnimations, reduceMotion: reduceMotion) }

    func body(content: Content) -> some View {
        content
            .environment(\.pageReveal, PageRevealState(enabled: enabled, shown: shown, token: token, baseDelay: 0,
                                                       speed: app.config.welcome.animationSpeed.scale,
                                                       calm: app.config.features.calmMotion))
            .onAppear { if active { enter() } }
            .onDisappear(perform: leave)
            .onChange(of: active) { _, isActive in
                if isActive { enter() } else { leave() }
            }
    }

    private func enter() {
        token += 1
        let expected = token
        if shown { hide() }
        DispatchQueue.main.async {
            guard expected == token, !shown else { return }
            shown = true
        }
    }

    private func leave() {
        token += 1
        hide()
    }

    private func hide() {
        guard shown else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shown = false }
    }
}

// MARK: Glass sections

/// A row's trailing swipe action (like `swipeActions`), drawn by `GlassSection`.
struct RowSwipeAction: Identifiable {
    let id = UUID()
    var title: String
    var role: ButtonRole?
    var tint: Color?
    var action: () -> Void

    init(_ title: String, role: ButtonRole? = nil, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.tint = tint
        self.action = action
    }

    var color: Color { tint ?? (role == .destructive ? .red : .gray) }
}

extension ContainerValues {
    /// Where the hairline under a row starts (its text leading).
    @Entry var rowSeparatorLeading: CGFloat = RowMetrics.horizontalPadding
    /// Trailing swipe actions of a row; the first one sits at the trailing edge.
    @Entry var rowSwipeActions: [RowSwipeAction] = []
}

enum RowMetrics {
    static let horizontalPadding: CGFloat = 20
    static let verticalPadding: CGFloat = 8
    static let minHeight: CGFloat = 50
    /// Build 26: one icon column for every icon + text row (settings badges, 关于 features, list
    /// buttons with a symbol): a fixed 28 pt box, symbol centred in it, 14 pt to the text.
    static let iconColumn: CGFloat = 28
    /// 1.2 (33): layout box of a part-drawn icon inside the 28 pt badge (the drawing may overshoot it
    /// while it plays).
    static let partIconSize: CGFloat = 19
    /// 1.2 (35): part icons of badge-less rows (关于 uXueScript, 使用说明, 新建账号).
    static let plainPartIconSize: CGFloat = 22
    static let iconSpacing: CGFloat = 14
    /// Text leading of an icon row (padding + 28 pt icon column + 14 pt spacing).
    static let iconTextLeading: CGFloat = horizontalPadding + iconColumn + iconSpacing
    static let cornerRadius: CGFloat = 26
    static let sideMargin: CGFloat = 16
    static let swipeButtonWidth: CGFloat = 76
    /// Built-in inset of a `.menu` picker's button on its trailing side.
    static let menuTrailingInset: CGFloat = 10
}

extension View {
    /// The row's separator starts at the title of its `SettingsIcon`.
    func iconRow() -> some View { containerValue(\.rowSeparatorLeading, RowMetrics.iconTextLeading) }

    /// Trailing swipe actions of a row in a `GlassSection` (also offered as a context menu and as
    /// accessibility actions).
    func rowSwipeActions(_ actions: [RowSwipeAction]) -> some View {
        containerValue(\.rowSwipeActions, actions)
    }

    /// A tappable row: native-looking list button (tint, red when destructive, grey when disabled);
    /// the whole row highlights while pressed.
    func cellButton() -> some View { buttonStyle(CellButtonStyle()) }
}

/// One inset-grouped section: header text, ONE Liquid Glass card holding the rows (native padding,
/// hairline separators, no glass per row), footer text. The card floats in first, then its rows
/// one by one (`PageRevealTiming`).
struct GlassSection<Header: View, Content: View, Footer: View>: View {
    var order: Int
    var content: Content
    var header: Header
    var footer: Footer

    @StateObject private var swipe = SwipeCoordinator()
    @Environment(\.pageReveal) private var reveal
    @Environment(\.lightweightRows) private var lightweight

    init(order: Int, @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header,
         @ViewBuilder footer: () -> Footer) {
        self.order = order
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        let cardDelay = PageRevealTiming.cardDelay(section: order)
        VStack(alignment: .leading, spacing: 0) {
            header
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, RowMetrics.horizontalPadding)
                .padding(.bottom, 8)
                // 1.2 Beta (30): 「灵动文字动画」 on section headers (plays with the page entrance).
                // 1.2 (31): on lightweight (settings) pages only the first card's header, once per visit.
                // 1.2 (35): every card's header again (b31 kept only the first card's, once per visit).
                .livelyText(shown: !reveal.enabled || reveal.shown,
                            delay: reveal.baseDelay + MotionTiming.stagger(cardDelay, calm: reveal.calm, speed: reveal.speed))
                .revealItem(.text, delay: cardDelay)

            Group(subviews: content) { rows in
                if !rows.isEmpty {
                    let shape = RoundedRectangle(cornerRadius: RowMetrics.cornerRadius, style: .continuous)
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            GlassRow(row: row, last: index == rows.count - 1, swipe: swipe)
                                .revealItem(.row, delay: PageRevealTiming.rowDelay(section: order, row: index))
                        }
                    }
                    .clipShape(shape)
                    .glassEffect(.regular, in: shape)
                    .revealItem(.card, delay: cardDelay)
                }
            }

            footer
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, RowMetrics.horizontalPadding)
                .padding(.top, 8)
                .revealItem(.text, delay: PageRevealTiming.rowDelay(section: order, row: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.sideMargin)
        // 1.2 Beta (30): 「弹性滚动」 — this card's share of the scroll lag (0 when off).
        .modifier(ElasticCard(order: order))
        .onDisappear { swipe.open = nil }
    }
}

extension GlassSection where Header == Text?, Footer == Text? {
    init(_ title: String?, footer: String? = nil, order: Int, @ViewBuilder content: () -> Content) {
        self.order = order
        self.content = content()
        self.header = title.map { Text($0) }
        self.footer = footer.map { Text($0) }
    }
}

/// Which row of a section has its swipe actions open (one at a time).
final class SwipeCoordinator: ObservableObject {
    @Published var open: Subview.ID?
}

/// Pressed state of a tappable row (its `CellButtonStyle`), so the row can highlight as a whole.
private struct CellPressedKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

extension EnvironmentValues {
    fileprivate var cellPressed: Binding<Bool>? {
        get { self[CellPressedKey.self] }
        set { self[CellPressedKey.self] = newValue }
    }
}

/// One row inside a glass card: padding, min height, pressed highlight, separator, swipe actions.
private struct GlassRow: View {
    let row: Subview
    let last: Bool
    @ObservedObject var swipe: SwipeCoordinator

    @State private var pressed = false
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    private var actions: [RowSwipeAction] { row.containerValues.rowSwipeActions }
    private var actionsWidth: CGFloat { CGFloat(actions.count) * RowMetrics.swipeButtonWidth }

    var body: some View {
        let leading = row.containerValues.rowSeparatorLeading
        ZStack(alignment: .trailing) {
            rowContent
                .overlay {
                    if offset < 0 {
                        // Tapping the row while its actions are open closes them (like a list).
                        // The overlay must move with the row, leaving the revealed buttons clear.
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                    }
                }
                .offset(x: offset)
            // 1.7.2: keep the revealed buttons above the row's close-tap overlay so they receive taps.
            if !actions.isEmpty && offset < 0 {
                actionButtons
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !last {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 1 / max(displayScale, 1))
                    .padding(.leading, leading)
                    // Build 26: the hairline stops at the card's inner padding on the right too.
                    .padding(.trailing, RowMetrics.horizontalPadding)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .modifier(SwipeGestureModifier(enabled: !actions.isEmpty, onChange: dragged, onEnd: dragEnded))
        .onChange(of: swipe.open) { _, open in
            if open != row.id, offset != 0 { withAnimation(.snappy) { offset = 0 } }
        }
        .modifier(RowActionsMenu(actions: actions))
    }

    private var rowContent: some View {
        row
            .padding(.horizontal, RowMetrics.horizontalPadding)
            .padding(.vertical, RowMetrics.verticalPadding)
            .frame(maxWidth: .infinity, minHeight: RowMetrics.minHeight, alignment: .leading)
            .environment(\.cellPressed, $pressed)
            .background {
                if pressed { Color(.systemFill) }
            }
            .contentShape(Rectangle())
    }

    private var actionButtons: some View {
        HStack(spacing: 0) {
            ForEach(actions.reversed()) { item in
                Button {
                    close()
                    item.action()
                } label: {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(item.color)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: max(-offset, 0))
        .frame(maxHeight: .infinity)
    }

    private func dragged(_ translation: CGFloat) {
        let target = dragStart + translation
        if target > 0 {
            offset = 0
        } else if target < -actionsWidth {
            // Rubber band beyond the buttons.
            offset = -actionsWidth + (target + actionsWidth) * 0.25
        } else {
            offset = target
        }
    }

    private func dragEnded(_ translation: CGFloat, _ velocity: CGFloat) {
        let open = offset < -actionsWidth / 2 || velocity < -400
        let closing = velocity > 300
        withAnimation(.snappy) { offset = open && !closing ? -actionsWidth : 0 }
        dragStart = offset
        if offset < 0 { swipe.open = row.id } else if swipe.open == row.id { swipe.open = nil }
    }

    private func close() {
        withAnimation(.snappy) { offset = 0 }
        dragStart = 0
        if swipe.open == row.id { swipe.open = nil }
    }
}

/// The swipe actions are also reachable by a long press (context menu) and VoiceOver actions.
private struct RowActionsMenu: ViewModifier {
    let actions: [RowSwipeAction]

    func body(content: Content) -> some View {
        if actions.isEmpty {
            content
        } else {
            content
                .contextMenu {
                    ForEach(actions) { item in
                        Button(item.title, role: item.role, action: item.action)
                    }
                }
                .accessibilityActions {
                    ForEach(actions) { item in
                        Button(item.title, action: item.action)
                    }
                }
        }
    }
}

/// Horizontal swipe on a row (build 12: a plain SwiftUI drag, simultaneous with the scroll view;
/// build 11's bridged UIKit pan recognizer is gone). Only a mostly horizontal drag moves the row,
/// so vertical scrolling is never blocked.
private struct SwipeGestureModifier: ViewModifier {
    let enabled: Bool
    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat, CGFloat) -> Void

    @State private var horizontal: Bool?

    func body(content: Content) -> some View {
        if enabled {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .local)
                    .onChanged { value in
                        if horizontal == nil {
                            horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.3
                        }
                        if horizontal == true { onChange(value.translation.width) }
                    }
                    .onEnded { value in
                        if horizontal == true {
                            let velocity = value.predictedEndTranslation.width - value.translation.width
                            onEnd(value.translation.width, velocity * 4)
                        }
                        horizontal = nil
                    }
            )
        } else {
            content
        }
    }
}

/// Tappable rows (Button / Link) in a glass card: tinted (red for destructive, grey when disabled)
/// like a native list button, full-width hit area; the whole row highlights while pressed.
struct CellButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CellButtonLabel(configuration: configuration)
    }

    private struct CellButtonLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.cellPressed) private var cellPressed

        var body: some View {
            configuration.label
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onChange(of: configuration.isPressed) { _, isPressed in
                    cellPressed?.wrappedValue = isPressed && isEnabled
                }
        }

        private var foreground: AnyShapeStyle {
            if !isEnabled { return AnyShapeStyle(HierarchicalShapeStyle.tertiary) }
            if configuration.role == .destructive { return AnyShapeStyle(Color.red) }
            return AnyShapeStyle(TintShapeStyle())
        }
    }
}

/// Build 26: `Label` in a glass row (新建账号, 添加模型, …): the symbol centred in the shared
/// 28 pt icon column, 14 pt to the title, both vertically centred — so the text of every icon row
/// starts at `RowMetrics.iconTextLeading` whatever the symbol's own width. Pair with `.iconRow()`.
struct RowIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
            configuration.icon
                .frame(width: RowMetrics.iconColumn, alignment: .center)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

extension LabelStyle where Self == RowIconLabelStyle {
    static var rowIcon: RowIconLabelStyle { RowIconLabelStyle() }
}

/// `LabeledContent` inside a glass row (outside a Form): title leading, value trailing in secondary,
/// both vertically centred in the row (build 12: was first-baseline, which pushed icon rows off).
struct RowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 12) {
            configuration.label
                .foregroundStyle(.primary)
                .layoutPriority(1)
            configuration.content
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// `Toggle` inside a glass row (build 12): label leading, switch trailing, both vertically centred.
/// Outside a Form the default iOS 26 toggle laid the switch out below the label's first line (seen
/// on 设置 → 自动静音 / 使用旧版主页), so rows use this style instead.
struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 12) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: configuration.$isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A menu picker row like a Form's: title leading, current value + chevrons trailing.
struct MenuPickerRow<Value: Hashable, Options: View, RowLabel: View>: View {
    let title: String
    @Binding var selection: Value
    var options: Options
    var label: RowLabel

    var body: some View {
        HStack(spacing: 12) {
            label
            Spacer(minLength: 8)
            Picker(title, selection: $selection) { options }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                // The menu button has its own inset; pull its chevrons onto the same trailing edge
                // as checkmarks, switches and values (measured ≈ 11 pt off in build 11).
                .padding(.trailing, -RowMetrics.menuTrailingInset)
                .tint(Color.secondary)
        }
    }
}

extension MenuPickerRow {
    /// With a custom leading label (e.g. a `SettingsIcon`).
    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options,
         @ViewBuilder label: () -> RowLabel) {
        self.title = title
        self._selection = selection
        self.options = options()
        self.label = label()
    }
}

extension MenuPickerRow where RowLabel == Text {
    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self._selection = selection
        self.options = options()
        self.label = Text(title)
    }
}

/// Page body shared by 进度 / AI 设置 / 设置: a non-lazy vertical stack of glass sections, so every
/// row exists (and is laid out) before the entrance starts.
struct GlassPageStack<Content: View>: View {
    var content: Content
    /// 1.2 (31): settings pages build only the cards on screen (LazyVStack) and draw lightweight rows.
    var lazy: Bool
    /// 1.2 (31): whether the scroll view is moving (icons wait until it settles).
    @State private var moving = false
    /// 1.2 (33): the visible band of the scroll view — icons start only when they are really in it.
    @State private var viewport = IconViewport(top: 0, bottom: 0)

    init(lazy: Bool = false, @ViewBuilder content: () -> Content) {
        self.lazy = lazy
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            if lazy {
                LazyVStack(alignment: .leading, spacing: 28) {
                    content
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
                .environment(\.lightweightRows, true)
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    content
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        // 1.2 (34): the band is the scroll view's own frame in window coordinates — the same space the
        // icons measure in (b33 added the safe-area inset to a named-space origin; on pushed sub-pages
        // that put the band's top far below the bar and the first rows never started).
        .onGeometryChange(for: IconViewport.self) { proxy in
            let frame = proxy.frame(in: .global)
            return IconViewport(top: frame.minY, bottom: frame.maxY)
        } action: { band in
            if band != viewport { viewport = band }
        }
        .environment(\.iconViewport, viewport)
        .environment(\.scrollMoving, moving)
        .onScrollPhaseChange { _, phase in
            if moving != phase.isScrolling { moving = phase.isScrolling }
        }
        // 1.2 Beta (30): 「弹性滚动」 (Messages-style card lag; native pages only).
        .modifier(ElasticScroll())
        .labeledContentStyle(RowLabeledContentStyle())
        .toggleStyle(RowToggleStyle())
    }
}

/// 1.2 (31): a settings footer collapsed behind 「说明」 (tap to expand / collapse). The text itself is
/// the short `SettingsFooters` line; it is only laid out while open.
struct ExplainFooter: View {
    let text: String
    @State private var open = false
    @Environment(\.motionClock) private var clock

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.snappy(duration: clock.duration(0.25))) { open.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: open ? "chevron.up.circle" : "info.circle")
                    Text(open ? "收起说明" : "说明")
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "轻点收起" : "轻点展开说明")
            if open {
                Text(text)
                    .transition(.opacity)
            }
        }
    }
}

extension GlassSection where Header == Text?, Footer == ExplainFooter? {
    /// 1.2 (31): a settings card whose footer is collapsed behind 「说明」.
    init(_ title: String?, explain: String?, order: Int, @ViewBuilder content: () -> Content) {
        self.order = order
        self.content = content()
        self.header = title.map { Text($0) }
        self.footer = explain.map { ExplainFooter(text: $0) }
    }
}
