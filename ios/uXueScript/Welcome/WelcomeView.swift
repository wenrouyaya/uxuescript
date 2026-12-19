import SwiftUI

/// 欢迎区: date, live clock, greeting, account chip + switcher, a swipeable 「今天」 card per account
/// and the button into the workspace. Shows only the app's own labels (「账号 N」 or the user's
/// 备注), never the 学习通 name or phone number.
struct WelcomeView: View {
    /// The welcome layer is in front (drives the background drift).
    var active: Bool

    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @State private var offset: CGFloat = 0
    @State private var page: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 = big clock, 1 = collapsed into the small header.
    private var collapse: CGFloat { min(1, max(0, (offset - 30) / 90)) }

    var body: some View {
        ZStack(alignment: .top) {
            AmbientBackground(animated: active)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    GeometryReader { geo in
                        let y = geo.frame(in: .named("welcomeScroll")).minY
                        Color.clear
                            .onAppear { offset = -y }
                            .onChange(of: y) { _, value in offset = -value }
                    }
                    .frame(height: 0)

                    header
                        .opacity(1 - collapse)
                        .scaleEffect(1 - 0.12 * collapse, anchor: .topLeading)
                        .blur(radius: reduceMotion ? 0 : 6 * collapse)
                        .padding(.horizontal, 24)

                    accountRow
                        .padding(.horizontal, 24)
                        .padding(.top, 28)

                    cards
                        .padding(.top, 14)

                    dots
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)

                    Spacer(minLength: 160)
                }
                .padding(.top, 36)
            }
            .coordinateSpace(name: "welcomeScroll")
            .scrollIndicators(.hidden)

            compactHeader
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .onAppear { page = app.config.tabs.active }
        .onChange(of: app.config.tabs.active) { _, id in
            if page != id { withAnimation(.snappy) { page = id } }
        }
        .onChange(of: page) { _, id in
            // Swiping the cards switches the account (the workspace shows it too).
            if let id, !app.isActive(id) { app.select(id) }
        }
    }

    // MARK: Header

    private var header: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.dateText(context.date))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(Self.clockText(context.date))
                    .font(.system(size: 88, weight: .semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                Text(GreetingPicker.compose(layer.greetingLine, nickname: app.config.welcome.nickname))
                    .font(.title2.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
    }

    /// The big clock, collapsed: a small centred time over a progressive blur at the top edge.
    private var compactHeader: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.clockText(context.date))
                .font(.headline)
                .monospacedDigit()
                .padding(.top, 6)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
                .background { EdgeBlur(edge: .top).ignoresSafeArea(edges: .top) }
        }
        .opacity(collapse)
        .allowsHitTesting(false)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    static func clockText(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: Accounts

    private var shownID: UUID? { page ?? app.config.tabs.active }

    private var accountRow: some View {
        HStack {
            if let id = shownID, let session = app.sessions[id] {
                AccountChip(session: session, number: app.accountNumber(id), label: app.displayLabel(for: id))
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(app.accounts) { account in
                    Button {
                        app.select(account.id)
                    } label: {
                        if app.isActive(account.id) {
                            Label(app.displayLabel(for: account.id), systemImage: "checkmark")
                        } else {
                            Text(app.displayLabel(for: account.id))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("切换账号")
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
            }
            .disabled(app.accounts.count < 2)
        }
    }

    private var cards: some View {
        let blurSides = !reduceMotion
        return TimelineView(.everyMinute) { context in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(app.accounts) { account in
                        Group {
                            if let session = app.sessions[account.id] {
                                TodayCard(session: session, now: context.date)
                            } else {
                                Color.clear.frame(height: 1)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                .blur(radius: phase.isIdentity || !blurSides ? 0 : 4)
                                .opacity(phase.isIdentity ? 1 : 0.7)
                        }
                        .id(account.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            if app.accounts.count > 1 {
                ForEach(app.accounts) { account in
                    Capsule()
                        .fill(Color.primary.opacity(account.id == shownID ? 0.55 : 0.2))
                        .frame(width: account.id == shownID ? 18 : 7, height: 7)
                }
            }
        }
        .animation(.snappy, value: shownID)
        .accessibilityHidden(true)
    }

    // MARK: Bottom

    private var bottomBar: some View {
        VStack(spacing: 10) {
            Button {
                layer.enterWorkspace()
            } label: {
                Text(app.anyRunning ? "回去看看 →" : "进去看看 →")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .glassCapsule(tint: .accentColor, interactive: true)

            Text("v\(AppInfo.version) (\(AppInfo.build)) · 后台保活 \(app.keepAliveEnabled ? "已开启" : "已关闭")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 6)
        .background { EdgeBlur(edge: .bottom).ignoresSafeArea(edges: .bottom) }
    }
}

/// 「账号 1」 + 空闲 / 运行中.
private struct AccountChip: View {
    @ObservedObject var session: AccountSession
    let number: Int
    let label: String

    var body: some View {
        let running = session.liveSnapshot.running
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor.opacity(0.85)))
            Text(label)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Text(running ? "运行中" : "空闲")
                .font(.caption.weight(.medium))
                .foregroundStyle(running ? Color.green : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill((running ? Color.green : Color.secondary).opacity(0.15)))
        }
        .padding(.leading, 5)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .glassCapsule()
        .animation(.snappy, value: running)
    }
}

/// 「今天」: today's study time, chapters, auto-answered questions, and where the account is / was.
private struct TodayCard: View {
    @ObservedObject var session: AccountSession
    @ObservedObject private var store = DailyStatsStore.shared
    let now: Date

    var body: some View {
        let stats = store.today(session.id, now: now)
        let running = session.liveSnapshot.running
        VStack(alignment: .leading, spacing: 14) {
            Text("今天")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                stat(AccountDailyStats.durationText(stats.studySeconds), "学习时长")
                Spacer(minLength: 8)
                stat("\(stats.chapters) 节", "完成章节")
                Spacer(minLength: 8)
                stat("\(stats.questions) 道", "自动答题")
            }
            Divider()
            position(stats: stats, running: running)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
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
                    .font(.headline)
                Text(running ? "正在读取课程进度…" : "进去后在「课程」页打开课程章节即可开始")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(running ? "正在学习" : "上次停在")
                    .font(.headline)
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
                        .padding(.top, 4)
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
                Capsule().fill(Color.green)
                    .frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: value)
    }
}
