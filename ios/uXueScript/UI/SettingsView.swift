import SwiftUI

/// Replaces TheCourseConfigPanel + TheGeneralPanel + the account tab strip.
///
/// 1.2 (31, user 2026-12-22 15:28): the root of 设置 is a short list of rows that open grouped
/// sub-pages (账号 · 运行 · AI / 动画 · 实时活动 · 欢迎区与外观 / 隐私与数据 · 关于; `SettingsLayout`).
/// b30 laid out every one of its ~60 rows, 9 footers and 9 animated headers at once in one
/// non-lazy stack; the root now draws 8 rows, and each sub-page is a lazy stack (only the cards on
/// screen exist) with lightweight rows and its footers collapsed behind 「说明」. Stored keys and
/// defaults are unchanged.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var navigation = SettingsNavigation.shared

    var body: some View {
        NavigationStack(path: $navigation.path) {
            GlassPageStack(lazy: true) {
                ForEach(Array(SettingsPage.rootGroups.enumerated()), id: \.offset) { index, pages in
                    GlassSection(SettingsPage.rootTitles[index], explain: index == SettingsPage.rootGroups.count - 1 ? SettingsPageFooters.root : nil,
                                 order: index) {
                        ForEach(pages) { page in
                            SettingsNavRow(page: page, value: summary(page))
                        }
                    }
                }
                if let warning = app.loadWarning {
                    Text(warning)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, RowMetrics.sideMargin + RowMetrics.horizontalPadding)
                }
            }
            .workspacePage(.settings)
            .pageVisitScope()
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WelcomeButton() }
            }
            .navigationDestination(for: SettingsPage.self) { page in
                SettingsPageView(page: page)
            }
        }
        // 1.3 (46): entering a sub-page is a light tap; going back is softer (no gesture on the row).
        .uxsHaptic(trigger: navigation.path.count) { old, new in new > old ? .light : .soft }
    }

    /// Small trailing value of a root row (only where it says something useful at a glance).
    private func summary(_ page: SettingsPage) -> String? {
        switch page {
        case .account: return "\(app.accounts.count) 个"
        case .motion: return app.config.features.allMotion ? nil : "已关闭"
        case .about: return AppInfo.displayVersion
        default: return nil
        }
    }
}

/// 1.2 (31): the open sub-page of 设置 (also lets the simulator smoke open a page directly).
@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var path: [SettingsPage] = []
}

/// One root row: animated icon badge, title, optional value, chevron.
struct SettingsNavRow: View {
    let page: SettingsPage
    var value: String?

    var body: some View {
        NavigationLink(value: page) {
            HStack(spacing: 8) {
                SettingsIcon(page.title, symbol: page.symbol, color: FeatureColors.color(page.color))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .cellButton()
        .iconRow()
        .accessibilityIdentifier("settings.\(page.rawValue)")
    }
}

/// Shared frame of every sub-page: lazy lightweight stack, static background, the shared entrance,
/// one visit per appearance (icons / first title play once per visit).
struct SettingsSubPage<Content: View>: View {
    let page: SettingsPage
    var content: Content

    init(_ page: SettingsPage, @ViewBuilder content: () -> Content) {
        self.page = page
        self.content = content()
    }

    var body: some View {
        GlassPageStack(lazy: true) {
            content
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        .pageEntrance()
        .pageVisitScope()
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Routes a page value to its view.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .account: AccountSettingsPage()
        case .run: RunSettingsPage()
        case .ai: AutomationSettingsPage()
        case .motion: MotionSettingsPage()
        case .liveActivity: LiveActivitySettingsPage()
        case .welcome: WelcomeSettingsPage()
        case .privacy: PrivacySettingsPage()
        case .about: AboutSettingsPage()
        }
    }
}

/// Like an iOS Settings / Clock date row: title (icon badge) on the left, the current value on
/// the right (accent colour while open). Tapping toggles the inline content under it.
struct ExpandValueRow<Accessory: View>: View {
    let title: String
    let symbol: String
    let color: Color
    let value: String
    let open: Bool
    let toggle: () -> Void
    var accessory: Accessory
    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, symbol: String, color: Color, value: String, open: Bool, toggle: @escaping () -> Void,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.value = value
        self.open = open
        self.toggle = toggle
        self.accessory = accessory()
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                SettingsIcon(title, symbol: symbol, color: color)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(open ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText())
                    .animation(features.animates(reduceMotion: reduceMotion) ? .snappy : nil, value: value)
                accessory
            }
        }
        .cellButton()
        .uxsHaptic(trigger: open) { _, new in new ? .light : .soft }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint(open ? "轻点收起" : "轻点展开选择")
        .iconRow()
    }
}

extension ExpandValueRow where Accessory == EmptyView {
    init(title: String, symbol: String, color: Color, value: String, open: Bool, toggle: @escaping () -> Void) {
        self.init(title: title, symbol: symbol, color: color, value: value, open: open, toggle: toggle) { EmptyView() }
    }
}

/// Chevron row (使用说明 / 版本更新历史 / 免责声明 / 关于 uXueScript).
struct ChevronLabel<RowLabel: View>: View {
    var label: RowLabel

    init(@ViewBuilder _ label: () -> RowLabel) { self.label = label() }

    var body: some View {
        HStack {
            label.foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
    }
}
