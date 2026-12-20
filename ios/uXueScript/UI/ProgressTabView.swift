import SwiftUI
import UIKit

/// Replaces TheCourseDashboard / TheTaskProgress: 「今日学习」 (the welcome area's 「今天」 data for
/// the selected account) on top, then per-account progress pushed by send_status, each in one glass
/// card on the shared static background.
struct ProgressTabView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        NavigationStack {
            GlassPageStack {
                if let session = app.activeSession {
                    GlassSection(nil, order: 0) {
                        TodayStudyRow(session: session,
                                      label: app.accounts.count > 1 ? app.displayLabel(for: session.id) : nil)
                    }
                }
                ForEach(Array(app.accounts.enumerated()), id: \.element.id) { index, account in
                    if let session = app.sessions[account.id] {
                        GlassSection(order: index + 1) {
                            AccountProgressView(session: session)
                        } header: {
                            HStack {
                                Text(account.name)
                                if app.isActive(account.id) {
                                    Label("当前", systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.tint)
                                }
                            }
                        } footer: {
                            EmptyView()
                        }
                    }
                }
                GlassSection(nil, order: app.accounts.count + 1) {
                    Text("在「课程」页点「进入课程」，打开学习通的课程章节后会先确认再开始；作业和考试页面也会分别弹出答题确认。运行时尽量让应用留在前台，或在设置里开启后台保活（实验性）。运行中刷新网页或回主页前会先问你。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .workspacePage(.progress)
            .navigationTitle("进度")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WelcomeButton() }
            }
        }
        // Build 19: the theme's text appearance for this tab (navigation bar too).
        .themeScheme()
    }
}

/// 「今日学习」: the same numbers as the welcome area's 「今天」 card. Build 17: they no longer roll
/// up from 0 on every page entrance (the device recording of build 16 showed them mid-roll,
/// 「1 分 / 2 道」, right as the workspace appeared from the welcome); they fade in with the card at
/// their real values and only roll when a value really changes.
private struct TodayStudyRow: View {
    @ObservedObject var session: AccountSession
    let label: String?

    var body: some View {
        // One stack, so the glass section sees a single row.
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                TodaySummary(session: session, now: context.date, zero: false,
                             title: "今日学习", label: label)
            }
        }
        .padding(.vertical, 12)
    }
}

private struct AccountProgressView: View {
    @ObservedObject var session: AccountSession
    @State private var cover: UIImage?
    @State private var coverURL: String?

    private var stateText: String {
        switch session.progress.state {
        case .loading: return "等待开始"
        case .executing: return "运行中"
        case .finished: return "已完成"
        }
    }

    var body: some View {
        let progress = session.progress
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let cover {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image(systemName: "book.closed").font(.title).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 72, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(.tertiarySystemFill)))

                VStack(alignment: .leading, spacing: 4) {
                    Text(progress.metadata?.title ?? (session.pageTitle.isEmpty ? "未在课程中" : session.pageTitle))
                        .font(.headline)
                        .lineLimit(2)
                    Text(stateText)
                        .font(.subheadline)
                        .foregroundStyle(progress.state == .executing ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
            }

            if progress.state != .loading {
                // Same source as the Live Activity (kept across page loads of the run).
                let chapter = session.chapterTracker.chapter
                if chapter.total > 0 {
                    ProgressView(value: Double(chapter.completed), total: Double(max(chapter.total, 1))) {
                        Text("章节 \(chapter.completed)/\(chapter.total) 已完成")
                            .font(.caption)
                    }
                }
                if !chapter.title.isEmpty {
                    LabeledContent("当前章节", value: chapter.title)
                }
                if progress.tab.total > 0 {
                    LabeledContent("页签", value: "\(progress.tab.index + 1)/\(progress.tab.total)")
                }
                if !progress.task.category.isEmpty {
                    LabeledContent("任务点", value: "第 \(progress.task.index + 1) 个 · \(TaskCategory.name(progress.task.category))")
                }
            }
            if let url = session.currentURL {
                Text(url.host ?? url.absoluteString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .task(id: progress.metadata?.cover) {
            await loadCover(progress.metadata?.cover)
        }
    }

    /// `load_course_cover`: downloaded through the Chaoxing image client (referer, host rules).
    private func loadCover(_ url: String?) async {
        guard let url, url != coverURL else { return }
        coverURL = url
        do {
            let (_, data) = try await ImageDownloader.download(url)
            cover = UIImage(data: data)
        } catch {
            logWarn("课程封面加载失败: \(Solver.describe(error))")
            cover = nil
        }
    }
}
