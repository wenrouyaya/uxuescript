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
            SettingsIcon(entry.title, symbol: entry.symbol, color: FeatureColors.color(entry.color))
        }
        .iconRow()
    }
}

/// 设置 › 「动效与触感」 / 「实时活动」.
struct FeatureGroupSection: View {
    @EnvironmentObject private var app: AppModel
    let group: FeatureGroup
    let footer: String
    let order: Int

    var body: some View {
        GlassSection(group.title, footer: footer, order: order) {
            ForEach(FeatureCatalog.entries(in: group), id: \.id) { entry in
                FeatureToggleRow(entry: entry)
            }
        }
        .uxsHaptic(.selection, trigger: app.config.features)
    }
}

/// AI 设置 › 「本地答案缓存」: switch + 清空 (asks first). Only the count is shown, never answers.
struct AnswerCacheSection: View {
    @EnvironmentObject private var app: AppModel
    let order: Int
    @State private var count = 0
    @State private var confirming = false

    var body: some View {
        GlassSection(FeatureGroup.ai.title, footer: SettingsFooters.answerCache, order: order) {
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
            Button("清空答案缓存", role: .destructive) { confirming = true }
                .disabled(count == 0)
                .cellButton()
        }
        .onAppear(perform: reload)
        .onChange(of: app.config.features.answerCache) { _, _ in reload() }
        .alert("清空答案缓存？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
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
