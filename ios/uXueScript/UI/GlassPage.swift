import SwiftUI
import UIKit

// MARK: Entrance (reveal) state of a workspace page

/// What a page tells its cards and rows about its entrance: whether they are in their final state
/// (`shown`), the entry token, and where the visible area ends (elements below it appear at once).
struct PageRevealState: Equatable {
    var enabled = false
    var shown = true
    var token = 0
    var viewportMaxY: CGFloat = .greatestFiniteMagnitude
}

private struct PageRevealKey: EnvironmentKey {
    static let defaultValue = PageRevealState()
}

extension EnvironmentValues {
    var pageReveal: PageRevealState {
        get { self[PageRevealKey.self] }
        set { self[PageRevealKey.self] = newValue }
    }
}

/// One element of a page's entrance: a glass card floats up 12 pt and fades in (no blur on the glass
/// itself — blurring a Liquid Glass shape renders it offscreen); a row inside follows (8 pt, light
/// 3 pt blur on its contents only). Explicit state only: hidden while the
/// page's `shown` is false, animated with its own delay when it turns true; elements that are below
/// the visible area at that moment appear at once.
struct RevealItem: ViewModifier {
    enum Kind { case card, row }
    var kind: Kind
    var delay: TimeInterval

    @Environment(\.pageReveal) private var reveal
    @State private var onScreen = true

    func body(content: Content) -> some View {
        let hidden = reveal.enabled && !reveal.shown
        let offset = kind == .card ? PageRevealTiming.cardOffset : PageRevealTiming.rowOffset
        let blur = kind == .card ? 0 : PageRevealTiming.rowBlur
        let maxY = reveal.viewportMaxY
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? offset : 0)
            .blur(radius: hidden ? blur : 0)
            .animation(reveal.enabled && onScreen
                       ? .spring(response: PageRevealTiming.response, dampingFraction: 0.88).delay(delay)
                       : nil,
                       value: reveal.shown)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .global).minY < maxY
            } action: { value in
                onScreen = value
            }
    }
}

extension View {
    func revealItem(_ kind: RevealItem.Kind, delay: TimeInterval) -> some View {
        modifier(RevealItem(kind: kind, delay: delay))
    }
}

/// Non-web workspace page (进度 / AI 设置 / 设置 / 日志): the static ambient background (the same
/// one behind every non-web page, so tab switches read as one surface; the 课程 tab never gets it),
/// soft scroll edge under the bars, interactive keyboard dismiss, and the entrance:
/// - the page waits in its start state (hidden) whenever it is not in front; a tab switch hides
///   the page it leaves at once (it is off screen already), a switch to the welcome area hides it
///   after the cross-fade, so it never vanishes while still visible;
/// - every entry (tab switch, or back from the welcome area) gets a new token and — after the
///   page's first layout pass and the next run-loop turn — sets `shown`, which each card / row
///   animates itself; a quick switch cancels the pending entrance (token), so nothing overlaps;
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
    @State private var viewportMaxY: CGFloat = .greatestFiniteMagnitude

    private var front: Bool { layer.layer == .workspace && app.selectedTab == tab }
    private var enabled: Bool { app.config.welcome.pageAnimations && !reduceMotion }

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .background { AmbientBackground(animated: false) }
            .environment(\.pageReveal, PageRevealState(enabled: enabled, shown: shown, token: token,
                                                       viewportMaxY: viewportMaxY))
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                viewportMaxY = frame.maxY
                if !laidOut, frame.width > 0, frame.height > 0 {
                    laidOut = true
                    if front { scheduleReveal() }
                }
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
        if shown { hide() }
        if laidOut { scheduleReveal() }
    }

    /// Two run-loop turns: the reset (and the first layout) is committed before the animation starts.
    private func scheduleReveal() {
        let expected = token
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                guard expected == token, front, !shown else { return }
                shown = true
            }
        }
    }

    private func leave() {
        token += 1
        let expected = token
        if layer.layer == .welcome {
            // Still visible under the welcome area's cross-fade: hide once it is covered.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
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
    /// Text leading of a `SettingsIcon` row (padding + 28 pt badge + 14 pt spacing).
    static let iconTextLeading: CGFloat = horizontalPadding + 28 + 14
    static let cornerRadius: CGFloat = 26
    static let sideMargin: CGFloat = 16
    static let swipeButtonWidth: CGFloat = 76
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
                .revealItem(.row, delay: cardDelay)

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
                .revealItem(.row, delay: PageRevealTiming.rowDelay(section: order, row: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.sideMargin)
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
            if !actions.isEmpty && offset < 0 {
                actionButtons
            }
            rowContent
                .offset(x: offset)
                .overlay {
                    if offset < 0 {
                        // Tapping the row while its actions are open closes them (like a list).
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                    }
                }
        }
        .overlay(alignment: .bottomLeading) {
            if !last {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 1 / max(displayScale, 1))
                    .padding(.leading, leading)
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

private struct SwipeGestureModifier: ViewModifier {
    let enabled: Bool
    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat, CGFloat) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.gesture(HorizontalPan(onChange: onChange, onEnd: onEnd))
        } else {
            content
        }
    }
}

/// A pan that only starts for a mostly horizontal drag, so vertical scrolling is never blocked.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onChange(translation)
        case .ended, .cancelled, .failed:
            onEnd(translation, recognizer.velocity(in: recognizer.view).x)
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        nonisolated func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            MainActor.assumeIsolated {
                guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
                let velocity = pan.velocity(in: pan.view)
                return abs(velocity.x) > abs(velocity.y) * 1.3
            }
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

/// `LabeledContent` inside a glass row (outside a Form): title leading, value trailing in secondary.
struct RowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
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
                .tint(Color.secondary)
        }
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

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 28) {
                content
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .labeledContentStyle(RowLabeledContentStyle())
    }
}
