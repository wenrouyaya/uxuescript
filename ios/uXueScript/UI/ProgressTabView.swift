import SwiftUI
import UIKit

/// Replaces TheCourseDashboard / TheTaskProgress: 「今日学习」 (the welcome area's 「今天」 data for
/// the selected account) on top, then per-account progress pushed by send_status, each in one glass
/// card on the shared static background.
struct ProgressTabView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                UXSTopBar("进度", leading: .home)
                GlassPageStack {
                    if let session = app.activeSession {
                        GlassSection(nil, order: 0) {
                            TodayStudyRow(session: session,
                                          label: app.accounts.count > 1 ? app.displayLabel(for: session.id) : nil)
                        }
                    }
                    // 1.2 (31, user): 「学习总览」 card (only while its switch is on; was the 课程 toolbar icon).
                    StudyOverviewEntry(order: 1)
                    ForEach(Array(app.accounts.enumerated()), id: \.element.id) { index, account in
                        if let session = app.sessions[account.id] {
                            GlassSection(order: index + 2) {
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
                    GlassSection(nil, order: app.accounts.count + 2) {
                        Text(SettingsFooters.progressHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .workspacePage(.progress)
            // 1.4.5 (55): 识别本页题目紧凑胶囊放在固定顶栏右侧空闲区。
            .overlay(alignment: .topTrailing) {
                if let session = app.activeSession {
                    ManualAnswerDock(session: session, placement: .topBarTrailing)
                }
            }
            .pageVisitScope()
            .toolbar(.hidden, for: .navigationBar)
        }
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
    @EnvironmentObject private var app: AppModel
    @Environment(\.motionClock) private var clock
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
                        // 1.2 (35): the count rolls when it changes (「数字滚动」).
                        Text("章节 \(chapter.completed)/\(chapter.total) 已完成")
                            .font(.caption)
                            .rollingNumber(Double(chapter.completed))
                    }
                    .animation(.smooth(duration: clock.duration(0.5)), value: chapter.completed)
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
                // 1.2 (35) 「视频实时进度」.
                if app.config.features.liveVideoRealtime, progress.state == .executing {
                    VideoProgressRow(accountID: session.id)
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
            logWarn("课程封面没加载出来：\(Solver.describe(error))")
            cover = nil
        }
    }
}

/// 1.2 (35) 「视频实时进度」: the playing video of this account (LiveVideoBoard), 「视频 03:12 / 15:40」 and a
/// bar; between two readings the position advances at the 倍速 every second (TimelineView), frozen while
/// paused. Hidden when no fresh reading exists.
private struct VideoProgressRow: View {
    let accountID: UUID
    @ObservedObject private var board = LiveVideoBoard.shared

    var body: some View {
        if let video = board.videos[accountID] {
            TimelineView(.periodic(from: video.at, by: 1)) { context in
                if video.isFresh(now: context.date) {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: video.fraction(at: context.date))
                            .tint(.blue)
                        HStack {
                            Text(video.progressText(at: context.date))
                                .monospacedDigit()
                            Spacer(minLength: 4)
                            Text([video.rateText, video.paused ? "已暂停" : video.remainingText].compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                }
            }
        }
    }
}
