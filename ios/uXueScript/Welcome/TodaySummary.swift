import SwiftUI

/// Today's summary of one account — 「今天」 on the welcome area, 「今日学习」 at the top of 进度:
/// tiles like Fitness / Health (large rounded value, small caption), then where the account is /
/// was. Content only: the caller draws its single glass card. `zero` shows 0s so the values roll up
/// on each reveal. `label` is the app's own 「账号 N」 / 备注 only, never a 学习通 name.
struct TodaySummary: View {
    @ObservedObject var session: AccountSession
    @ObservedObject private var store = DailyStatsStore.shared
    let now: Date
    let zero: Bool
    let title: String
    let label: String?

    init(session: AccountSession, now: Date, zero: Bool, title: String, label: String? = nil) {
        self.session = session
        self.now = now
        self.zero = zero
        self.title = title
        self.label = label
    }

    var body: some View {
        let stats = store.today(session.id, now: now)
        let running = session.liveSnapshot.running
        let minutes = zero ? 0 : max(0, Int(stats.studySeconds / 60))
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.headline)
                Spacer(minLength: 8)
                if let label, !label.isEmpty {
                    Text(label)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                tile(durationValue(minutes), "学习时长")
                tile(value(zero ? 0 : stats.chapters, unit: "节"), "完成章节")
                tile(value(zero ? 0 : stats.questions, unit: "道"), "自动答题")
            }
            Divider()
            position(stats: stats, running: running)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ value: Text, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func number(_ n: Int) -> Text {
        Text("\(n)").font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
    }

    private func unit(_ u: String) -> Text {
        Text(u).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func value(_ n: Int, unit u: String) -> Text {
        Text("\(number(n))\(unit(" " + u))")
    }

    /// Same numbers as `AccountDailyStats.durationText`, with small units.
    private func durationValue(_ minutes: Int) -> Text {
        if minutes >= 60 {
            return Text("\(number(minutes / 60))\(unit(" 时 "))\(number(minutes % 60))\(unit(" 分"))")
        }
        return Text("\(number(minutes))\(unit(" 分"))")
    }

    @ViewBuilder
    private func position(stats: AccountDailyStats, running: Bool) -> some View {
        let chapter = session.chapterTracker.chapter
        let course = running ? (session.progress.metadata?.title ?? stats.last?.course ?? "") : (stats.last?.course ?? "")
        let title = running && !chapter.title.isEmpty ? chapter.title : (stats.last?.chapter ?? "")
        let done = running && chapter.total > 0 ? chapter.completed : (stats.last?.completed ?? 0)
        let total = running && chapter.total > 0 ? chapter.total : (stats.last?.total ?? 0)
        if course.isEmpty && title.isEmpty && total == 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(running ? "正在学习" : "还没有学习记录")
                    .font(.subheadline.weight(.semibold))
                Text(running ? "正在读取课程进度…" : "进去后在「课程」页打开课程章节即可开始")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(running ? "正在学习" : "上次停在")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text([course, title].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.body)
                    .lineLimit(2)
                if total > 0 {
                    let step = running && !session.progress.task.category.isEmpty
                        ? " · 任务点 第 \(session.progress.task.index + 1) 个" : ""
                    Text("章节 \(done)/\(total)\(step)")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    ProgressBar(value: Double(done) / Double(max(total, 1)))
                        .padding(.top, 8)
                }
            }
        }
    }
}

private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.accentColor)
                    .frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: value)
    }
}
