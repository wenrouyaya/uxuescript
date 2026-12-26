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
                Text(running ? "正在读取课程进度…" : "在「课程」页点「进入课程」，打开课程章节就能开始")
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
                Capsule().fill(.tint)
                    .frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 7)
        .animation(.snappy, value: value)
    }
}

/// 欢迎区的「今天」玻璃小组件（1.7 Beta）: 学习时长为主指标，右侧课程进度环；完成章节与自动答题
/// 作为次级数据；下方是当前 / 上次课程与章节进度。数据与 `TodaySummary` 完全同源，只重排层级。
struct WelcomeTodaySummary: View {
    @ObservedObject var session: AccountSession
    @ObservedObject private var store = DailyStatsStore.shared
    let now: Date
    let zero: Bool
    let title: String

    private static let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    private var weekdayText: String {
        let index = Calendar.current.component(.weekday, from: now) - 1
        return Self.weekdays[((index % 7) + 7) % 7]
    }

    var body: some View {
        let stats = store.today(session.id, now: now)
        let running = session.liveSnapshot.running
        let minutes = zero ? 0 : max(0, Int(stats.studySeconds / 60))
        let chapter = session.chapterTracker.chapter
        let course = running ? (session.progress.metadata?.title ?? stats.last?.course ?? "") : (stats.last?.course ?? "")
        let chapterTitle = running && !chapter.title.isEmpty ? chapter.title : (stats.last?.chapter ?? "")
        let done = running && chapter.total > 0 ? chapter.completed : (stats.last?.completed ?? 0)
        let total = running && chapter.total > 0 ? chapter.total : (stats.last?.total ?? 0)
        let fraction = total > 0 ? min(1, max(0, Double(done) / Double(total))) : 0

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                Spacer(minLength: 8)
                Text(weekdayText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    durationValue(minutes)
                    Text("学习时长")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(spacing: 5) {
                    progressRing(fraction: fraction, percent: progressPercent(total: total, fraction: fraction))
                    Text("课程进度")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 14)

            Divider()
                .padding(.top, 14)

            HStack(spacing: 0) {
                stat(value: zero ? 0 : stats.chapters, unit: "节", caption: "完成章节")
                Rectangle()
                    .fill(Color.primary.opacity(0.09))
                    .frame(width: 1, height: 34)
                    .padding(.horizontal, 18)
                stat(value: zero ? 0 : stats.questions, unit: "道", caption: "自动答题")
            }
            .padding(.vertical, 13)

            Divider()

            courseBlock(running: running, course: course, chapterTitle: chapterTitle,
                        done: done, total: total, fraction: fraction)
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func number(_ n: Int) -> some View {
        Text("\(n)")
            .font(.system(size: 50, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
    }

    private func unit(_ text: String) -> Text {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func durationValue(_ minutes: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if minutes >= 60 {
                number(minutes / 60)
                unit("时").padding(.trailing, 3)
                number(minutes % 60)
                unit("分")
            } else {
                number(minutes)
                unit("分")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }

    private func stat(value: Int, unit u: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(value)")
                    .font(.system(size: 25, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(u)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(caption)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progressPercent(total: Int, fraction: Double) -> String {
        guard total > 0 else { return "—" }
        return "\(Int((fraction * 100).rounded()))%"
    }

    private func progressRing(fraction: Double, percent: String) -> some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.6), value: fraction)
            Text(percent)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(width: 64, height: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("课程进度 \(percent)")
    }

    @ViewBuilder
    private func courseBlock(running: Bool, course: String, chapterTitle: String, done: Int, total: Int, fraction: Double) -> some View {
        let empty = course.isEmpty && chapterTitle.isEmpty && total == 0
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if running {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5, height: 5)
                        .shadow(color: Color.green.opacity(0.5), radius: 3)
                }
                Text(running ? "正在学习" : (empty ? "还没有学习记录" : "上次停在"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(running ? Color.green : Color.secondary)
                Spacer(minLength: 8)
                if total > 0 {
                    Text("章节 \(done)/\(total)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
            if empty {
                Text(running ? "正在读取课程进度…" : "在「课程」页点「进入课程」")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text([course, chapterTitle].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: false, vertical: true)
                if total > 0 {
                    ProgressBar(value: fraction)
                        .padding(.top, 9)
                }
            }
        }
    }
}
