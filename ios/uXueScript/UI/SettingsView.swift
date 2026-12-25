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
    @ObservedObject private var layer = LayerModel.shared
    /// 1.3 (47): explicit visit token for the settings root. Bumped when the settings tab comes to
    /// the front again or a pushed page pops back, so icon playback never depends on onAppear.
    @State private var rootEntryToken = 0

    var body: some View {
        NavigationStack(path: $navigation.path) {
            VStack(spacing: 0) {
                UXSTopBar("设置", leading: .home)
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
            }
            .workspacePage(.settings)
            // 1.4.5 (55): 设置首页顶栏右侧空闲区放识别本页题目胶囊；推入子页后改由系统导航栏右侧显示。
            .overlay(alignment: .topTrailing) {
                if navigation.path.isEmpty, let session = app.activeSession {
                    ManualAnswerDock(session: session, placement: .topBarTrailing)
                }
            }
            .pageVisitScope(trigger: rootEntryToken)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsPage.self) { page in
                SettingsPageView(page: page)
                    .environment(\.settingsEntryToken, navigation.entryToken)
            }
        }
        // 1.3 (46): entering a sub-page is a light tap; going back is softer (no gesture on the row).
        .uxsHaptic(trigger: navigation.path.count) { old, new in new > old ? .light : .soft }
        // 1.3 (47): give every push / return a fresh visit. On push the sub-page also receives the
        // new token through the environment; on pop the root icons are reset and gated again.
        .onChange(of: navigation.path) { old, new in
            if new.count > old.count {
                navigation.bumpEntry()
            } else if new.isEmpty && !old.isEmpty {
                rootEntryToken += 1
            }
        }
        .onChange(of: app.selectedTab) { _, tab in
            if tab == .settings { rootEntryToken += 1 }
        }
        .onChange(of: layer.layer) { _, value in
            if value == .workspace && app.selectedTab == .settings { rootEntryToken += 1 }
        }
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
    /// 1.3 (47): increments only when a new settings sub-page is pushed. Sub-pages use it as their
    /// page-visit trigger (pops must not trigger a second playback while sliding back).
    @Published private(set) var entryToken = 0

    func bumpEntry() { entryToken += 1 }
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
    @EnvironmentObject private var app: AppModel
    let page: SettingsPage
    var content: Content
    @Environment(\.settingsEntryToken) private var entryToken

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
        .pageVisitScope(trigger: entryToken)
        // 1.4.4 (54): pushed pages keep the system navigation bar so iOS 26 content-area
        // swipe-back and edge swipe-back both work. The root 设置 page keeps its custom bar.
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // 1.4.5 (55): 系统导航栏右侧空闲位显示识别本页题目状态。
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let session = app.activeSession {
                    ManualAnswerToolbarBadge(session: session)
                }
            }
        }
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
        .accessibilityHint(open ? "点一下收起" : "点一下展开选择")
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
