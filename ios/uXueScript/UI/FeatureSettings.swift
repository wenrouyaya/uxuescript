import SwiftUI

// 1.2 Beta (30): settings rows of the build's switches, all from `FeatureCatalog` (title, icon,
// default; the detail of each is in 设置 › 使用说明).

enum FeatureColors {
    static func color(_ name: String) -> Color {
        switch name {
        case "indigo": return .indigo
        case "blue": return .blue
        case "teal": return .teal
        case "purple": return .purple
        case "orange": return .orange
        case "cyan": return .cyan
        case "green": return .green
        case "pink": return .pink
        case "yellow": return .yellow
        case "brown": return .brown
        case "red": return .red
        default: return .gray
        }
    }
}

/// One switch row of `FeaturesConfig`.
struct FeatureToggleRow: View {
    @EnvironmentObject private var app: AppModel
    let entry: FeatureEntry

    var body: some View {
        Toggle(isOn: Binding(get: { app.config.features[keyPath: entry.key] }, set: { value in
            var features = app.config.features
            features[keyPath: entry.key] = value
            app.setFeatures(features)
        })) {
            SettingsIcon(entry.title, symbol: entry.symbol, color: FeatureColors.color(entry.color),
                         replay: app.config.features[keyPath: entry.key] ? 1 : 0)
        }
        .iconRow()
        // 1.2 (31): while 「全部动画」 is off its sub-switches are greyed out; their values are kept.
        .disabled(!app.config.features.subSwitchEnabled(entry.key))
        .opacity(app.config.features.subSwitchEnabled(entry.key) ? 1 : 0.5)
        .uxsHaptic(trigger: app.config.features[keyPath: entry.key]) { _, new in new ? .light : .soft }
        .accessibilityIdentifier("feature.\(entry.id)")
    }
}

/// AI 设置 › 「本地答案缓存」: switch + 清空 (asks first). Only the count is shown, never answers.
struct AnswerCacheSection: View {
    @EnvironmentObject private var app: AppModel
    let order: Int
    /// 1.3 Beta (39) AI 设置 drawer: folded = the title row with on/off + count (the parent animates).
    var open: Bool = true
    /// 1.3 (46): the parent's open counter; passed to the title icon so each open replays it.
    var replay: Int = 0
    var toggle: (() -> Void)?
    @State private var count = 0
    @State private var confirming = false

    var body: some View {
        GlassSection(toggle == nil ? FeatureGroup.ai.title : nil, footer: open ? SettingsFooters.answerCache : nil, order: order) {
            if let toggle {
                DrawerHeaderRow(title: AIDrawer.cache.title,
                                summary: app.config.features.answerCache ? "开 · \(count) 题" : "关",
                                open: open, symbol: "clock.arrow.circlepath", color: .brown, replay: replay, toggle: toggle)
            }
            if open {
            ForEach(FeatureCatalog.entries(in: .ai), id: \.id) { entry in
                FeatureToggleRow(entry: entry)
            }
            LabeledContent {
                Text("\(count) 题")
                    .monospacedDigit()
                    .rollingNumber(Double(count))
            } label: {
                SettingsIcon("已缓存", symbol: "tray.full.fill", color: .gray)
            }
            .iconRow()
            Button("清空答案缓存", role: .destructive) {
                UXSHaptic.play(.rigid)
                confirming = true
            }
                .disabled(count == 0)
                .cellButton()
            }
        }
        .environment(\.rowIconNamespace, AIDrawer.cache.iconNamespace)
        .onAppear(perform: reload)
        .onChange(of: app.config.features.answerCache) { _, _ in reload() }
        .alert("清空答案缓存？", isPresented: $confirming) {
            Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
            Button("清空", role: .destructive) {
                UXSHaptic.play(.heavy)
                AnswerCache.shared.clear()
                logInfo("[答案缓存] 用户已清空本机答案缓存")
                reload()
            }
        } message: {
            Text("本机保存的 \(count) 题答案会全部删除，之后遇到这些题会重新询问模型。")
        }
    }

    private func reload() {
        let value = AnswerCache.shared.count
        if count != value { count = value }
    }
}
