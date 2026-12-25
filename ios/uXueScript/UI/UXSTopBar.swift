import SwiftUI

/// 1.4 (50): Telegram-style floating glass top bar for the native pages. The system
/// navigation bar is hidden on these pages, so the leading home / back button, centred
/// title and trailing glass action pill are drawn here over the page's ambient background.
/// The 课程 web page keeps its own native `CourseToolbar` and is never touched by this.
struct UXSTopBar<Leading: View, Trailing: View>: View {
    let title: String
    private let leading: Leading
    private let trailing: Trailing

    init(_ title: String, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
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
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

/// The trailing glass pill that groups the page's action buttons, matching the
/// screenshot's right-hand share / clear capsule.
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
    let action: () -> Void
    @State private var replay = 0

    var body: some View {
        Button {
            guard isEnabled else { return }
            replay += 1
            if haptic { UXSHaptic.play(role.haptic) }
            action()
        } label: {
            UXSTopIcon(symbol: symbol, replay: replay, role: role)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(UXSTopPressStyle())
        .glassCapsule(interactive: isEnabled)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.36)
        .accessibilityLabel(label)
    }
}

/// ShareLink gets the same press feedback and icon drawing as a plain top-bar action;
/// its label is not a custom Button, so the icon rests after the press instead of replaying.
struct UXSTopShareButton: View {
    let item: String
    var isEnabled = true

    var body: some View {
        ShareLink(item: item) {
            UXSTopIcon(symbol: "square.and.arrow.up", replay: 0, role: .share)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(UXSTopPressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.36)
        .accessibilityLabel("分享日志")
    }
}

/// Press scale for every top-bar control; off with 「全部动画」 / 「减弱动态效果」.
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