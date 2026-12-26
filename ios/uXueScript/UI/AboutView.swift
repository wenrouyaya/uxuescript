import SwiftUI

/// Build 18: 设置 → 关于 uXueScript. Icon, name and versions; what the app does; what changed
/// (build 19: a short 「本次更新」 + the 「版本更新历史」 page);
/// then the rows the old 关于 section had (author, project page, licence / disclaimer). Native
/// SwiftUI only; palette-aware (ambient background + accent).
struct AboutView: View {
    /// Build 26: how far the page has scrolled under the navigation bar (pt, 0 at rest). The header
    /// icon fades out before it reaches the bar, and the bar title only appears once the header
    /// has scrolled away — so icon and title never draw over each other.
    @State private var scrolled: CGFloat = 0

    private var headerOpacity: Double {
        let fade = (scrolled - AboutHeaderMetrics.fadeStart) / AboutHeaderMetrics.fadeLength
        return Double(1 - min(max(fade, 0), 1))
    }

    private var showsBarTitle: Bool { scrolled > AboutHeaderMetrics.titleAfter }

    var body: some View {
        GlassPageStack {
            header
                .opacity(headerOpacity)
                .revealItem(.text, delay: 0)
            GlassSection("功能介绍", order: 1) {
                ForEach(AboutContent.features, id: \.title) { item in
                    AboutRow(symbol: item.symbol, title: item.title, detail: item.detail)
                        .iconRow()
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
                    HStack(spacing: RowMetrics.iconSpacing) {
                        TappableAnimatedSymbol(symbol: SettingsSymbols.symbol("releaseHistory"), id: "about.releaseHistory")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.tint)
                            .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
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
            GlassSection("关于", footer: "基于 unraous/uxuescript，遵循 GPL-3.0 协议；仅供学习交流与自动化测试，请遵守平台规范。", order: 3) {
                // Build 23: 免责声明与隐私 (native page).
                NavigationLink {
                    DisclaimerView()
                } label: {
                    HStack(spacing: RowMetrics.iconSpacing) {
                        TappableAnimatedSymbol(symbol: "hand.raised", id: "about.disclaimer")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.tint)
                            .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
                        Text("免责声明").foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
                LabeledContent("作者", value: "wenrouyaya")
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
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            // Quantised to 4 pt so scrolling does not re-render the page every frame.
            ((geometry.contentOffset.y + geometry.contentInsets.top) / 4).rounded() * 4
        } action: { _, value in
            if value != scrolled { scrolled = value }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        // Build 21: the same staggered blur-in entrance as the workspace pages.
        .pageEntrance()
        .pageVisitScope()
        // Build 26: the big header names the page; the bar shows the title once it has scrolled away.
        .navigationTitle(showsBarTitle ? "关于 uXueScript" : "")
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
            Text("版本 \(AppInfo.displayVersion)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("脚本版本 \(AppInfo.coreVersion)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)
        // Build 26: clear space under the navigation bar at rest (the icon overlapped the title).
        .padding(.top, AboutHeaderMetrics.topPadding)
        .padding(.horizontal, RowMetrics.sideMargin)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Build 26: geometry of the 关于 header (pt).
enum AboutHeaderMetrics {
    static let topPadding: CGFloat = 20
    /// Icon fade: starts once the page has scrolled this far, fully gone `fadeLength` later
    /// (before the 96 pt icon reaches the bar).
    static let fadeStart: CGFloat = 8
    static let fadeLength: CGFloat = 72
    /// Bar title appears once the name line has scrolled under the bar.
    static let titleAfter: CGFloat = 150
}

private struct AboutRow: View {
    let symbol: String
    let title: String
    let detail: String

    /// Build 26: the symbol sits in the shared 28 × 28 icon column, centred on the title line (one
    /// HStack, centre-aligned), whatever its own width (chart / Dynamic Island symbols are wider);
    /// the detail starts under the title (`RowMetrics.iconColumn + iconSpacing`). The separator
    /// starts at the text too (`.iconRow()` where the row is used).
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
                TappableAnimatedSymbol(symbol: symbol, id: "about." + title)
                    .font(.system(size: 17, weight: .semibold))
                    .imageScale(.medium)
                    .foregroundStyle(.tint)
                    .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn, alignment: .center)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold))
            }
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, RowMetrics.iconColumn + RowMetrics.iconSpacing)
        }
        .padding(.vertical, 2)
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
                detail: "封面即总览 · 进度一目了然。上次进度、今日统计与快捷按钮集中展示；点「进入课程」回到网页，后台持续加载。"),
        Feature(symbol: "sparkles", title: "AI 答题",
                detail: "模型就位 · 一键作答。作业、考试与章节测验交由已配置模型完成，开始前先确认。"),
        Feature(symbol: "checkmark.seal", title: "答案自查与提交前复核",
                detail: "提交前逐题校验 · 核对有据。作答前核对选项、题属与空数，不过关再问一次，仍不过关留给用户处理；自动提交前可先展开复核。"),
        Feature(symbol: "bubble.left.and.bubble.right", title: "讨论任务点自动回帖",
                detail: "讨论自动回帖 · 简洁有序。已有回复则复用最新一条，无人回复则由模型生成简短回答；同一话题不重复回帖，默认关闭。"),
        Feature(symbol: "chart.bar", title: "进度与今日统计",
                detail: "进度一屏可见 · 今日记录可查。按账号汇总课程、章节与任务点，记录今日学习时长、完成章节与自动答题数。"),
        Feature(symbol: "sun.horizon", title: "欢迎页",
                detail: "打开即见 · 今日有序。时钟、欢迎语与今日小结同屏呈现，点「进去看看」直达工作区。"),
        Feature(symbol: "iphone.radiowaves.left.and.right", title: "灵动岛实时活动",
                detail: "灵动岛随行 · 进度在线。运行期间，章节与进度在灵动岛和锁屏同步呈现。"),
        Feature(symbol: "bolt", title: "后台保活（实验性）",
                detail: "后台保活 · 实时探针 · 状态在线。尽量延续网页在后台与锁屏运行；iOS 系统限制始终存在，不作绝对承诺。"),
        Feature(symbol: "paintpalette", title: "配色",
                detail: "多套配色 · 一键切换。自带 \(ThemeCatalog.fixedThemeCount) 套配色：\(ThemeCatalog.gradientThemeCount) 套柔和渐变与纯白、纯黑；浅色柔和、深色自动适配，另支持「随时间」「每日轮换」与「自定义」。"),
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
        // 1.2 Beta (27): one line for the experimental DeepSeek web page (the v5 text is unchanged).
        Label {
            Text(RunNotices.deepseekWebNote)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "globe")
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

/// Bullet lines of one build. Build 26: each dot is centred on the FIRST line of its item (it sat on
/// the baseline before, so it looked low): the dot's centre is placed half a cap height above the
/// text's first baseline (the optical middle of the line for CJK and Latin text), with a fixed
/// indent so every item's text starts at the same x.
private struct ReleaseNotes: View {
    let notes: [String]

    /// Half the cap height of `.subheadline` (SF 15 pt: ≈ 10.6 pt), scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .subheadline) private var lineMiddle: CGFloat = 5.3

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(.tint).frame(width: 5, height: 5)
                        .frame(width: 8, alignment: .center)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + lineMiddle }
                        .accessibilityHidden(true)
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
            Text("提交 \(ReleaseHistory.shownCommit(for: release, runningBuild: Int(AppInfo.build), runningCommit: AppInfo.buildCommit))")
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            ForEach(release.sections, id: \.kind) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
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
                        // Build 26: one centred line — title, date, 「当前版本」 tag and the chevron
                        // (`ReleaseDisclosureStyle`) share the same vertical centre.
                        HStack(alignment: .center, spacing: 8) {
                            Text(release.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .layoutPriority(1)
                            Text(release.dateText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 8)
                            if index == 0 {
                                Text("当前版本")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .fixedSize()
                            }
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
        .navigationTitle("版本更新历史")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Build 26: 版本更新历史 card header — label and chevron on one centre line, the chevron in a fixed
/// box at the row's trailing padding (same as the leading padding). Tapping the header toggles.
struct ReleaseDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { configuration.isExpanded.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    configuration.label
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 0 : -90))
                        .frame(width: 16, height: 16, alignment: .center)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "已展开" : "已收起")
            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}
