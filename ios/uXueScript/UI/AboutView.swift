import SwiftUI

/// Build 18: 设置 → 关于 uXueScript. Icon, name and versions; what the app does; what changed;
/// then the rows the old 关于 section had (author, project page, licence / disclaimer). Native
/// SwiftUI only; palette-aware (ambient background + accent).
struct AboutView: View {
    var body: some View {
        GlassPageStack {
            header
            GlassSection("功能介绍", order: 1) {
                ForEach(AboutContent.features, id: \.title) { item in
                    AboutRow(symbol: item.symbol, title: item.title, detail: item.detail)
                }
            }
            ForEach(Array(AboutContent.releases.enumerated()), id: \.element.title) { index, release in
                GlassSection(index == 0 ? "更新内容" : nil, order: index + 2) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(release.title).font(.headline)
                            Spacer(minLength: 8)
                            if index == 0 {
                                Text("当前版本")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                        ForEach(release.notes, id: \.self) { note in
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
            GlassSection("关于", footer: "uXueScript iOS 移植版，基于 unraous/uxuescript，以 GPL-3.0 协议发布。本工具仅供自动化测试与学习交流使用，请遵守相关法律法规及平台规定。", order: AboutContent.releases.count + 2) {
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
            Text("正式版 \(AppInfo.version)（build \(AppInfo.build)）")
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

    struct Release {
        let title: String
        let notes: [String]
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
                detail: "8 套背景配色，外加「随时间」和「每日轮换」，按钮和进度条的颜色也会跟着变。"),
    ]

    static let releases: [Release] = [
        Release(title: "1.0（build 18）", notes: [
            "新的「课程」封面：上次停在哪、今天统计、快捷按钮，「进入课程」不会动网页",
            "AI 运行中刷新网页、回主页或前进后退前先确认",
            "视频倍速改成玻璃分段选择，可点可拖",
            "等待时间滚轮加上 0 / 1 / 3 / 5 / 10 秒快捷选择",
            "8 套配色，按钮和进度条跟着变色",
            "更多欢迎语：按时段、周末、考试季和今天的进度变化",
            "删除、清除类操作每次都先确认",
            "说明文字全面更新，新增本页",
        ]),
        Release(title: "1.0（build 17）", notes: [
            "欢迎页 → 工作区的过渡更顺滑，不再跳动",
            "倍速和等待时间改用滚轮选择",
            "改名为正式版 1.0",
        ]),
        Release(title: "更早", notes: [
            "欢迎页、大时钟和欢迎语，开场「欢迎回来」",
            "Liquid Glass 界面、进度页「今日学习」",
            "灵动岛实时活动、后台保活（实验性）",
            "多账号、课程网页与 AI 答题",
        ]),
    ]
}
