import SwiftUI
import UIKit

/// Where the top bar's single leading button goes. The bar draws its own glass surface;
/// pages only pick the destination, so no page can add a second glass layer.
enum UXSTopLeading {
    case none
    case home
    case back(haptic: Bool)
}

/// One trailing action. Values are built through the factories below; `progress` is the
/// non-interactive loading state used by 学习总览. The bar caps the group at two items so
/// the trailing side is either one standalone circle or one shared two-button capsule.
struct UXSTopItem: Identifiable {
    enum Kind: Hashable {
        case share, clear, refresh, progress
    }

    let kind: Kind
    var isEnabled: Bool
    var action: () -> Void

    var id: Kind { kind }

    init(kind: Kind, isEnabled: Bool = true, action: @escaping () -> Void = {}) {
        self.kind = kind
        self.isEnabled = isEnabled
        self.action = action
    }

    static func share(isEnabled: Bool = true, action: @escaping () -> Void) -> UXSTopItem {
        UXSTopItem(kind: .share, isEnabled: isEnabled, action: action)
    }

    static func clear(isEnabled: Bool = true, action: @escaping () -> Void) -> UXSTopItem {
        UXSTopItem(kind: .clear, isEnabled: isEnabled, action: action)
    }

    static func refresh(isEnabled: Bool = true, action: @escaping () -> Void) -> UXSTopItem {
        UXSTopItem(kind: .refresh, isEnabled: isEnabled, action: action)
    }

    static var progress: UXSTopItem {
        UXSTopItem(kind: .progress, isEnabled: false)
    }
}

private enum UXSTopMetrics {
    static let button: CGFloat = 44
    static let minHeight: CGFloat = 48
    static let side: CGFloat = 14
    static let titlePadding: CGFloat = 58
    static let pillInset: CGFloat = 3
}

/// 1.4.2 (52): rewritten declarative Telegram-style floating glass top bar for the native
/// pages. The bar owns every glass surface and layout metric:
/// - leading: one standalone circular glass button (home / back) or nothing;
/// - trailing: zero items, one standalone glass button, or two bare icon buttons inside
///   one shared glass capsule.
/// The controls stay fixed where they are on page changes (no offset, scale, fade or
/// stagger entrance). Only the glyphs animate: the leading icon gives one small pulse when
/// a page comes in, and any button's glyph plays its keyframes on tap before the action
/// runs. 课程 web pages keep their own native toolbar and never use this bar.
struct UXSTopBar: View {
    let title: String
    let leading: UXSTopLeading
    let trailing: [UXSTopItem]
    @Environment(\.pageReveal) private var reveal
    @State private var entryPulse = 0

    init(_ title: String, leading: UXSTopLeading = .none, trailing: [UXSTopItem] = []) {
        assert(trailing.count <= 2, "UXSTopBar supports at most two trailing items")
        self.title = title
        self.leading = leading
        self.trailing = trailing
    }

    var body: some View {
        ZStack {
            Text(title)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, UXSTopMetrics.titlePadding)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                UXSTopLeadingView(leading: leading, entryPulse: entryPulse)
                Spacer(minLength: 0)
                trailingView
            }
        }
        .frame(minHeight: UXSTopMetrics.minHeight)
        .padding(.horizontal, UXSTopMetrics.side)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .onAppear {
            if reveal.enabled && reveal.shown { entryPulse += 1 }
        }
        .onChange(of: reveal.shown) { _, shown in
            if shown && reveal.enabled { entryPulse += 1 }
        }
    }

    @ViewBuilder
    private var trailingView: some View {
        if trailing.isEmpty {
            EmptyView()
        } else if trailing.count == 1 {
            UXSTopItemView(item: trailing[0], standalone: true)
        } else {
            HStack(spacing: 0) {
                ForEach(Array(trailing.prefix(2))) { item in
                    UXSTopItemView(item: item, standalone: false)
                }
            }
            .frame(height: UXSTopMetrics.button)
            .padding(.horizontal, UXSTopMetrics.pillInset)
            .glassCapsule(interactive: true)
        }
    }
}

/// Leading destination resolver: reads `dismiss` here so the action closure can just call
/// it while `UXSTopActionButton` stays a plain fixed-geometry button.
private struct UXSTopLeadingView: View {
    let leading: UXSTopLeading
    let entryPulse: Int
    @Environment(\.dismiss) private var dismiss

    @ViewBuilder
    var body: some View {
        switch leading {
        case .none:
            EmptyView()
        case .home:
            UXSTopActionButton(role: .home, standalone: true, entryPulse: entryPulse) {
                LayerModel.shared.showWelcome()
            }
        case .back(let haptic):
            UXSTopActionButton(role: .back, standalone: true, hapticEnabled: haptic, entryPulse: entryPulse) {
                dismiss()
            }
        }
    }
}

private enum UXSTopButtonRole: Equatable {
    case home, back, share, clear, refresh

    var symbol: String {
        switch self {
        case .home: return "house"
        case .back: return "chevron.backward"
        case .share: return "square.and.arrow.up"
        case .clear: return "trash"
        case .refresh: return "arrow.clockwise"
        }
    }

    var label: String {
        switch self {
        case .home: return "欢迎区"
        case .back: return "返回"
        case .share: return "分享日志"
        case .clear: return "清空日志"
        case .refresh: return "刷新"
        }
    }

    var haptic: UXSHapticStyle {
        switch self {
        case .home, .share: return .light
        case .back: return .soft
        case .clear: return .rigid
        case .refresh: return .medium
        }
    }

    var isDestructive: Bool { self == .clear }
}

private extension UXSTopItem.Kind {
    var role: UXSTopButtonRole {
        switch self {
        case .share: return .share
        case .clear: return .clear
        case .refresh, .progress: return .refresh
        }
    }
}

/// Renders one trailing item. `standalone` is true only when this is the whole trailing
/// side: then the item owns the one circular glass surface. Inside a two-item capsule it
/// is false, so the button draws only its glyph and the capsule's single glass shows.
private struct UXSTopItemView: View {
    let item: UXSTopItem
    let standalone: Bool

    @ViewBuilder
    var body: some View {
        if item.kind == .progress {
            ProgressView()
                .frame(width: UXSTopMetrics.button, height: UXSTopMetrics.button)
                .modifier(UXSTopSurface(standalone: standalone, interactive: false))
                .accessibilityLabel("正在刷新")
        } else {
            UXSTopActionButton(role: item.kind.role, isEnabled: item.isEnabled,
                               standalone: standalone, action: item.action)
        }
    }
}

/// A fixed-geometry top-bar button. The glass (when standalone) lives inside the label so
/// it stays exactly where it is; the button style adds no press scale or opacity. The
/// glyph swaps in `UXSTopIcon` keyframes and nothing else moves.
private struct UXSTopActionButton: View {
    let role: UXSTopButtonRole
    var isEnabled = true
    var standalone = true
    var hapticEnabled = true
    var entryPulse = 0
    let action: () -> Void
    @State private var replay = 0
    @State private var pendingWork: DispatchWorkItem?
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionClock) private var clock

    private var iconAnimates: Bool {
        features.motion(\.symbolMotion, reduceMotion: reduceMotion)
    }

    var body: some View {
        Button {
            performAction()
        } label: {
            UXSTopIcon(symbol: role.symbol, role: role, replay: replay, entryPulse: entryPulse)
                .frame(width: UXSTopMetrics.button, height: UXSTopMetrics.button)
                .contentShape(Circle())
                .modifier(UXSTopSurface(standalone: standalone, interactive: isEnabled))
        }
        .buttonStyle(UXSTopStaticButtonStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.36)
        .accessibilityLabel(role.label)
        .onDisappear {
            pendingWork?.cancel()
            pendingWork = nil
        }
    }

    /// The glyph keyframes start first; the navigation / alert / refresh / share action
    /// runs at their peak. When icon motion is off, the action fires immediately.
    private func performAction() {
        guard isEnabled, pendingWork == nil else { return }
        replay += 1
        if hapticEnabled { UXSHaptic.play(role.haptic) }
        guard iconAnimates else {
            action()
            return
        }
        let lead = UXSTopTiming.actionLead(isDestructive: role.isDestructive, calm: clock.calm, speed: clock.speed)
        guard lead > 0 else {
            action()
            return
        }
        let work = DispatchWorkItem {
            pendingWork = nil
            action()
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + lead, execute: work)
    }
}

private struct UXSTopSurface: ViewModifier {
    let standalone: Bool
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if standalone {
            content.glassCapsule(interactive: interactive)
        } else {
            content
        }
    }
}

/// No visual press state on the glass or layout: the icon itself carries the motion.
private struct UXSTopStaticButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct UXSTopIconPose {
    var scale = 1.0
    var y = 0.0
    var rotation = 0.0
}

private struct UXSTopEntryPose {
    var scale = 1.0
}

/// One drawn top-bar glyph. Tap keyframes (`replay`) are the role-specific bounce; the
/// entry keyframe (`entryPulse`, leading icon only) is a small scale pulse, never a move
/// of the button or its glass. Both are transforms only, with no SF Symbols effect.
private struct UXSTopIcon: View {
    let symbol: String
    let role: UXSTopButtonRole
    let replay: Int
    let entryPulse: Int
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionClock) private var clock

    private var animated: Bool {
        features.motion(\.symbolMotion, reduceMotion: reduceMotion)
    }

    private var pace: Double {
        max(0.3, MotionTiming.duration(1, calm: false, speed: clock.speed) * MotionTiming.iconPace(calm: clock.calm))
    }

    var body: some View {
        Group {
            if animated {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .keyframeAnimator(initialValue: UXSTopIconPose(), trigger: replay) { content, pose in
                        content
                            .scaleEffect(pose.scale)
                            .rotationEffect(.degrees(pose.rotation))
                            .offset(y: pose.y)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            SpringKeyframe(0.86, duration: 0.09 * pace, spring: .bouncy(duration: 0.25))
                            SpringKeyframe(role == .clear ? 1.1 : 1.14, duration: 0.16 * pace, spring: .bouncy(duration: 0.28))
                            SpringKeyframe(1, duration: 0.22 * pace, spring: .smooth(duration: 0.28))
                        }
                        KeyframeTrack(\.y) {
                            SpringKeyframe(role == .home ? -2.5 : -3.5, duration: 0.1 * pace, spring: .bouncy(duration: 0.24))
                            SpringKeyframe(0, duration: 0.24 * pace, spring: .smooth(duration: 0.28))
                        }
                        KeyframeTrack(\.rotation) {
                            SpringKeyframe(0, duration: 0.001, spring: .smooth(duration: 0.2))
                            SpringKeyframe(role == .clear ? -10 : 0, duration: 0.1 * pace, spring: .bouncy(duration: 0.25))
                            SpringKeyframe(role == .clear ? 8 : 0, duration: 0.16 * pace, spring: .bouncy(duration: 0.25))
                            SpringKeyframe(role == .clear ? -4 : 0, duration: 0.16 * pace, spring: .smooth(duration: 0.25))
                            SpringKeyframe(0, duration: 0.18 * pace, spring: .smooth(duration: 0.25))
                        }
                    }
                    .keyframeAnimator(initialValue: UXSTopEntryPose(), trigger: entryPulse) { content, pose in
                        content.scaleEffect(pose.scale)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            SpringKeyframe(1.10, duration: 0.12 * pace, spring: .bouncy(duration: 0.22))
                            SpringKeyframe(1, duration: 0.20 * pace, spring: .smooth(duration: 0.24))
                        }
                    }
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
            }
        }
    }
}

/// Floating glass search field under the top bar (日志). It is static like the top bar:
/// no entrance animation, no layout movement. Filtering and export logic stay unchanged.
struct UXSTopSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    UXSHaptic.play(.soft)
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空筛选")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .glassCapsule(interactive: true)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// System share sheet wrapper used by 日志's top-bar share item. On iPad the popover gets
/// an anchor inside its own view so presenting it never asks for a missing source view.
struct UXShareSheet: UIViewControllerRepresentable {
    let text: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {
        guard let popover = controller.popoverPresentationController else { return }
        popover.sourceView = controller.view
        popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = []
    }
}