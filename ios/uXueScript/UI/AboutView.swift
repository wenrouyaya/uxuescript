import SwiftUI

/// Build 18: 设置 → 关于 uXueScript. Icon, name and versions; what the app does; what changed
/// (build 19: a short 「本次更新」 + the 「版本更新历史」 page);
/// then the rows the old 关于 section had (author, project page, licence / disclaimer). Native
/// SwiftUI only; palette-aware (ambient background + accent).
struct AboutView: View {
    var body: some View {
        GlassPageStack {
            header
                .revealItem(.text, delay: 0)
            GlassSection("功能介绍", order: 1) {
                ForEach(AboutContent.features, id: \.title) { item in
                    AboutRow(symbol: item.symbol, title: item.title, detail: item.detail)
                }
            }
            // Build 19: only a short 「本次更新」 here; every build is on 「版本更新历史」.
            GlassSection("本次更新", order: 2) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ReleaseHistory.current.title).font(.headline)
                    ReleaseNotes(notes: Array(ReleaseHistory.current.notes.prefix(4)))
                }
                NavigationLink {
                    ReleaseHistoryView()
                } label: {
                    HStack {
                        Text("版本更新历史").foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text("\(ReleaseHistory.all.count) 个版本")
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
            }
            GlassSection("关于", footer: "uXueScript iOS 移植版，基于 unraous/uxuescript，以 GPL-3.0 协议发布。本工具仅供自动化测试与学习交流使用，请遵守相关法律法规及平台规定。", order: 3) {
                // Build 23: 免责声明与隐私 (native page).
                NavigationLink {
                    DisclaimerView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "hand.raised")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        Text("免责声明").foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
                LabeledContent("作者", value: "柔温温 · Hark")
                LabeledContent("脚本版本", value: AppInfo.coreVersion)
                Link(destination: URL(string: AppInfo.homepage)!) {
                    HStack {
                        Text("项目主页（GPL-3.0）")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        // Build 21: the same staggered blur-in entrance as the workspace pages.
        .pageEntrance()
        .navigationTitle("关于 uXueScript")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image("AboutIcon")
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .accessibilityHidden(true)
            Text("uXueScript")
                .font(.title2.weight(.bold))
            Text("版本 \(AppInfo.version) (\(AppInfo.build))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("脚本版本 \(AppInfo.coreVersion)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }
}

private struct AboutRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The text of the 关于 page (kept together so it is easy to update with each build).
enum AboutContent {
    struct Feature {
        let symbol: String
        let title: String
        let detail: String
    }


    static let features: [Feature] = [
        Feature(symbol: "book.pages", title: "课程封面与网页学习",
                detail: "「课程」页先显示封面：上次学到哪、今天的统计和快捷按钮；点「进入课程」就回到网页，网页一直在后台照常加载。"),
        Feature(symbol: "sparkles", title: "AI 答题",
                detail: "作业、考试和章节测验可以交给你在「AI 设置」里选的模型来作答，作答前会先确认。"),
        Feature(symbol: "chart.bar", title: "进度与今日统计",
                detail: "「进度」页显示每个账号的课程、章节和任务点，还有今天的学习时长、完成章节和自动答题数。"),
        Feature(symbol: "sun.horizon", title: "欢迎页",
                detail: "打开应用先看到时钟、欢迎语和今天的小结，点「进去看看」进入。"),
        Feature(symbol: "iphone.radiowaves.left.and.right", title: "灵动岛实时活动",
                detail: "运行时在灵动岛和锁屏显示当前章节和进度。"),
        Feature(symbol: "bolt", title: "后台保活（实验性）",
                detail: "尽量让网页在后台和锁屏时继续运行，iOS 不保证一定有效。"),
        Feature(symbol: "paintpalette", title: "配色",
                detail: "24 套柔和渐变配色（浅色柔和、深色），浅色模式显示柔和浅色、深色模式自动换成深色版本；还有纯白、纯黑、「随时间」「每日轮换」和「自定义」。背景会缓缓流动（可在设置里关闭），按钮和进度条跟着变色。"),
    ]
}

/// Build 23: 关于 → 免责声明. Build 24: the full 《免责声明与隐私政策》 (`DisclaimerContent`,
/// Welcome/Disclaimer.swift): title + intro, then one glass section per 一/二/三 with each numbered
/// item as a row (heading + paragraph). Static text, same glass page + entrance as the other 关于 pages.
struct DisclaimerView: View {
    var body: some View {
        GlassPageStack {
            DisclaimerSections()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        .pageEntrance()
        .navigationTitle("免责声明")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Build 25: the disclaimer text itself (title, intro, 一/二/三), shared by 关于 › 免责声明 (read-only,
/// no countdown) and the forced read on launch (DisclaimerGateView). Below it a caption that is not
/// part of the verbatim text: chapter quizzes are submitted automatically (upstream v2.6.0).
struct DisclaimerSections: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(DisclaimerContent.title)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text(DisclaimerContent.intro)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.horizontalPadding + RowMetrics.sideMargin)
        .padding(.top, 8)
        .textSelection(.enabled)
        .revealItem(.text, delay: 0)
        ForEach(Array(DisclaimerContent.sections.enumerated()), id: \.offset) { index, section in
            GlassSection(section.title, order: index + 1) {
                ForEach(section.items, id: \.title) { item in
                    DisclaimerItemRow(item: item)
                }
            }
        }
        Label {
            Text(RunNotices.autoSubmitNote)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.bubble")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.horizontalPadding + RowMetrics.sideMargin)
        .revealItem(.text, delay: PageRevealTiming.cardDelay(section: DisclaimerContent.sections.count + 1))
    }
}

/// One numbered item: sub-title as a heading, body as a paragraph.
private struct DisclaimerItemRow: View {
    let item: DisclaimerItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(item.body)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

/// Bullet lines of one build.
private struct ReleaseNotes: View {
    let notes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(.tint).frame(width: 5, height: 5)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    Text(note)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Build 20: one build's full record — commit, then 新增 / 改进 / 修复 / 已知问题 with their items.
private struct ReleaseDetail: View {
    let release: BuildRelease

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("提交 \(release.commit)")
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            ForEach(release.sections, id: \.kind) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.kind.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(section.kind == .known ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                    ReleaseNotes(notes: section.items)
                }
            }
        }
    }
}

/// Build 19: 关于 → 版本更新历史. Every iOS build, newest first, each a native DisclosureGroup
/// (version · build, date). Build 20: each opens to the build's detailed record (`ReleaseDetail`).
/// The current build starts open.
struct ReleaseHistoryView: View {
    @State private var open: Set<Int> = [ReleaseHistory.current.build]

    var body: some View {
        GlassPageStack {
            ForEach(Array(ReleaseHistory.all.enumerated()), id: \.element.build) { index, release in
                GlassSection(nil, order: index) {
                    DisclosureGroup(isExpanded: Binding(get: { open.contains(release.build) }, set: { value in
                        if value { open.insert(release.build) } else { open.remove(release.build) }
                    })) {
                        ReleaseDetail(release: release)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(release.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(release.dateText)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if index == 0 {
                                Text("当前版本")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        .pageEntrance()
        .navigationTitle("版本更新历史")
        .navigationBarTitleDisplayMode(.inline)
    }
}
