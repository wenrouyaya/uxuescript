import SwiftUI

/// 1.2 Beta (28): 设置 › 「使用说明」. One glass card per topic group (`UsageGuide.sections`), each a
/// native DisclosureGroup that starts closed, so the page stays short; same header style as 版本更新历史
/// (icon in the shared 28 pt column, title, chevron on one centre line). Static text only; the page
/// has the shared staggered blur-in entrance like every other full page.
struct UsageGuideView: View {
    @State private var open: Set<String> = []

    /// SMOKE ONLY (branch ios-smoke-b28): start with some groups open for the screenshots.
    init(open: Set<String> = []) { _open = State(initialValue: open) }

    var body: some View {
        GlassPageStack {
            Text(UsageGuide.intro)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowMetrics.horizontalPadding + RowMetrics.sideMargin)
                .revealItem(.text, delay: 0)
            ForEach(Array(UsageGuide.sections.enumerated()), id: \.element.title) { index, section in
                GlassSection(nil, order: index + 1) {
                    DisclosureGroup(isExpanded: Binding(get: { open.contains(section.title) }, set: { value in
                        if value { open.insert(section.title) } else { open.remove(section.title) }
                    })) {
                        GuideTopics(topics: section.topics)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 10)
                            .padding(.leading, RowMetrics.iconColumn + RowMetrics.iconSpacing)
                    } label: {
                        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
                            Image(systemName: section.symbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.tint)
                                .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn, alignment: .center)
                                .accessibilityHidden(true)
                            Text(section.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 8)
                        }
                    }
                    .disclosureGroupStyle(ReleaseDisclosureStyle())
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        .pageEntrance()
        .navigationTitle("使用说明")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The topics of one group: a short bold title, then its paragraph.
private struct GuideTopics: View {
    let topics: [GuideTopic]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(topics, id: \.title) { topic in
                VStack(alignment: .leading, spacing: 4) {
                    Text(topic.title)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(topic.body)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .textSelection(.enabled)
    }
}
