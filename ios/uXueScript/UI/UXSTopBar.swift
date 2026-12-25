import SwiftUI
import UIKit

/// 1.4 (50): Telegram-style floating glass top bar for the native pages. The system
/// navigation bar is hidden on these pages, so the leading home / back button, centred
/// title and trailing glass action pill are drawn here over the page's ambient background.
/// The 课程 web page keeps its own native `CourseToolbar` and is never touched by this.
struct UXSTopBar<Leading: View, Trailing: View>: View {
    let title: String
    private let leading: Leading
    private let trailing: Trailing
    @Environment(\.pageReveal) private var reveal

    init(_ title: String, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        let hidden = reveal.enabled && !reveal.shown
        // 1.4.1 (51): the controls pop in with the page entrance (transforms + opacity only;
        // no blur over Liquid Glass). Plays per entry like the title and cards around it.
        let entrance: Animation? = reveal.enabled && reveal.shown
            ? .smooth(duration: MotionTiming.duration(0.45, calm: reveal.calm, speed: reveal.speed))
                .delay(MotionTiming.stagger(0.04, calm: reveal.calm, speed: reveal.speed))
            : nil
        ZStack {
            Text(title)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 58)
                .livelyText()
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                leading
                Spacer(minLength: 0)
                trailing
            }
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.88 : 1)
            .offset(y: hidden ? -3 : 0)
            .animation(entrance, value: reveal.shown)
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

/// The trailing glass pill that groups the page's action buttons, matching the
/// screenshot's right-hand share / clear capsule. The pill owns the only glass surface;
/// its buttons draw bare icons so no second circle stacks inside the capsule.
struct UXSTopActionPill<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) { content }
            .frame(height: 44)
            .padding(.horizontal, 3)
            .glassCapsule(interactive: true)
    }
}

struct UXSTopHomeButton: View {
    var body: some View {
        UXSTopIconButton(symbol: "house", label: "欢迎区", role: .home) {
            LayerModel.shared.showWelcome()
        }
    }
}

struct UXSTopBackButton: View {
    var haptic = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        UXSTopIconButton(symbol: "chevron.backward", label: "返回", role: .back, haptic: haptic) {
            dismiss()
        }
    }
}

/// A top-bar button. Standalone controls get their own circular glass surface, applied
/// inside the button label so the press scale moves the glass and glyph together. Buttons
/// inside `UXSTopActionPill` pass `showsGlass: false` and rely on the pill's single surface.
struct UXSTopIconButton: View {
    enum Role {
        case home, back, share, trash, refresh, plain

        var haptic: UXSHapticStyle {
            switch self {
            case .home, .share, .plain: return .light
            case .back: return .soft
            case .trash: return .rigid
            case .refresh: return .medium
            }
        }
    }

    let symbol: String
    let label: String
    var role: Role = .plain
    var isEnabled = true
    var haptic = true
    var showsGlass = true
    let action: () -> Void
    @State private var replay = 0
    @State private var pendingWork: DispatchWorkItem?
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionClock) private var clock

    /// The icon keyframes are gated by the same switch as before.
    private var iconAnimates: Bool {
        features.motion(\.symbolMotion, reduceMotion: reduceMotion)
    }

    var body: some View {
        Button {
            performAction()
        } label: {
            UXSTopIcon(symbol: symbol, replay: replay, role: role)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .modifier(UXSTopButtonSurface(showsGlass: showsGlass, interactive: isEnabled))
        }
        .buttonStyle(UXSTopPressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.36)
        .accessibilityLabel(label)
        .onDisappear {
            pendingWork?.cancel()
            pendingWork = nil
        }
    }

    /// 1.4.1 (51): the old code ran the action in the same tap that started the keyframe, so
    /// navigation, the alert, the share sheet or the loading spinner removed the icon before
    /// any bounce was visible. Start the bounce first, then run the action at its peak; the
    /// short lead scales with the motion clock and is skipped entirely when motion is off.
    private func performAction() {
        guard isEnabled, pendingWork == nil else { return }
        replay += 1
        if haptic { UXSHaptic.play(role.haptic) }
        guard iconAnimates else {
            action()
            return
        }
        let lead = UXSTopTiming.actionLead(isDestructive: role == .trash, calm: clock.calm, speed: clock.speed)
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

/// Share uses the same top-bar button and bounce as the other actions; after the short lead
/// it presents the native system share sheet through `UXShareSheet`.
struct UXSTopShareButton: View {
    let item: String
    var isEnabled = true
    @State private var payload: SharePayload?

    var body: some View {
        UXSTopIconButton(symbol: "square.and.arrow.up", label: "分享日志", role: .share,
                         isEnabled: isEnabled, showsGlass: false) {
            payload = SharePayload(text: item)
        }
        .sheet(item: $payload) { payload in
            UXShareSheet(text: payload.text)
        }
    }

    private struct SharePayload: Identifiable {
        let id = UUID()
        let text: String
    }
}

private struct UXSTopButtonSurface: ViewModifier {
    let showsGlass: Bool
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if showsGlass {
            content.glassCapsule(interactive: interactive)
        } else {
            content
        }
    }
}

/// Press scale for every top-bar control; off with 「全部动画」 / 「减弱动态效果」. Because
/// the glass surface now lives inside the button label, a standalone button presses as one
/// piece instead of shrinking only its glyph.
private struct UXSTopPressStyle: ButtonStyle {
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let on = features.motion(\.pressBounce, reduceMotion: reduceMotion)
        configuration.label
            .scaleEffect(on && configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(on ? .spring(response: 0.22, dampingFraction: 0.7) : nil, value: configuration.isPressed)
    }
}

private struct UXSTopIconPose {
    var scale = 1.0
    var y = 0.0
    var rotation = 0.0
}

/// One drawn top-bar icon. Unlike SettingsIcon it is not gated by a scroll viewport:
/// it plays only on tap (`replay`), or stays still when 「图标动效」 / 「全部动画」 /
/// 「减弱动态效果」 is off. Transforms only — no SF Symbols effect.
struct UXSTopIcon: View {
    let symbol: String
    let replay: Int
    var role: UXSTopIconButton.Role = .plain
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionClock) private var clock

    private var animated: Bool { features.motion(\.symbolMotion, reduceMotion: reduceMotion) }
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
                            SpringKeyframe(role == .trash ? 1.1 : 1.14, duration: 0.16 * pace, spring: .bouncy(duration: 0.28))
                            SpringKeyframe(1, duration: 0.22 * pace, spring: .smooth(duration: 0.28))
                        }
                        KeyframeTrack(\.y) {
                            SpringKeyframe(role == .home ? -2.5 : -3.5, duration: 0.1 * pace, spring: .bouncy(duration: 0.24))
                            SpringKeyframe(0, duration: 0.24 * pace, spring: .smooth(duration: 0.28))
                        }
                        KeyframeTrack(\.rotation) {
                            SpringKeyframe(0, duration: 0.001, spring: .smooth(duration: 0.2))
                            SpringKeyframe(role == .trash ? -10 : 0, duration: 0.1 * pace, spring: .bouncy(duration: 0.25))
                            SpringKeyframe(role == .trash ? 8 : 0, duration: 0.16 * pace, spring: .bouncy(duration: 0.25))
                            SpringKeyframe(role == .trash ? -4 : 0, duration: 0.16 * pace, spring: .smooth(duration: 0.25))
                            SpringKeyframe(0, duration: 0.18 * pace, spring: .smooth(duration: 0.25))
                        }
                    }
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
            }
        }
    }
}

/// Floating glass search field under the top bar (日志). It replaces the system
/// `.searchable` field, so the filtering and export logic stay exactly where they were.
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

/// System share sheet wrapper for the top-bar share button. On iPad the popover gets an
/// anchor inside its own view so presenting it never asks for a missing source view.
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
