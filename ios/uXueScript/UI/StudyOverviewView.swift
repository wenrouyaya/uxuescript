import SwiftUI

/// 1.2 (31, user 15:34): 「学习总览」 lives in the native 进度 tab — a labelled card shown while the switch
/// is on (default off); tapping it opens the overview page. (b30 had an icon-only button in the 课程
/// toolbar, behind the cover and easy to miss; it is gone.) Nothing is sent to the course web view.
/// 1.3 Beta (45): the overview is a native navigation push inside the 进度 tab's NavigationStack
/// instead of a sheet, so its list height never reflows a presentation detent.
struct StudyOverviewEntry: View {
    @EnvironmentObject private var app: AppModel
    let order: Int

    var body: some View {
        if app.config.features.studyOverview {
            GlassSection(StudyOverviewText.title, footer: StudyOverviewText.entryFooter, order: order) {
                NavigationLink {
                    StudyOverviewView()
                        .environmentObject(app)
                } label: {
                    HStack(spacing: 8) {
                        SettingsIcon(StudyOverviewText.title, symbol: "list.bullet.rectangle.portrait.fill", color: .indigo)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text(StudyOverviewText.entryValue)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
                .iconRow()
                .accessibilityIdentifier("studyOverviewEntry")
            }
        }
    }
}

/// 1.3 Beta (45): rewritten as a native pushed page inside the 进度 tab's NavigationStack.
/// No sheet, no presentation detents and no height locking: the list lives in a normal full-screen
/// scroll view. The segmented picker stays a real system control. List switches use two committed
/// layers: the old rows fade out while a freshly inserted new layer (initially transparent, 8 pt low)
/// fades and rises in from its own `onAppear`, so SwiftUI cannot coalesce the hidden start pose with
/// the animation start into a zero-frame jump.
struct StudyOverviewView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var store = StudyOverviewStore.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.motionClock) private var clock
    @Environment(\.displayScale) private var displayScale
    @State private var kind: StudyOverviewKind = .course
    @State private var reading = false
    @State private var failed = false
    @State private var readToken = 0

    // 1.3 Beta (45): the outgoing copy is only kept while the crossfade runs. The incoming layer is
    // keyed by `switchSerial`, so each switch creates a fresh view whose initial opacity is really 0
    // and whose own `onAppear` starts the animation after that first pose has been committed.
    @State private var outgoingItems: [StudyOverviewItem] = []
    @State private var outgoingEmpty = false
    @State private var switching = false
    @State private var switchSerial = 0
    @State private var switchToken = 0

    private var accountID: UUID? { app.activeSession?.id }
    /// 1.3 Beta (41): animations follow 「全部动画」 / 减弱动态效果 and 「动画速度」.
    private var animates: Bool { app.config.features.animates(reduceMotion: systemReduceMotion) }
    private var duration: TimeInterval { clock.duration(0.32) }

    private var kindBinding: Binding<StudyOverviewKind> {
        Binding(get: { kind }, set: { select($0) })
    }

    var body: some View {
        GlassPageStack {
            GlassSection(StudyOverviewText.unfinished, footer: StudyOverviewText.footer, order: 0) {
                // One top-level VStack keeps the native picker and the list in a single GlassRow.
                VStack(alignment: .leading, spacing: 0) {
                    Picker("项目类型", selection: kindBinding) {
                        ForEach(StudyOverviewKind.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("studyOverviewKind")

                    if let snapshot = accountID.flatMap({ store.snapshot($0) }) {
                        ZStack(alignment: .topLeading) {
                            if switching {
                                OverviewOutgoingLayer(items: outgoingItems,
                                                      empty: outgoingEmpty,
                                                      duration: duration,
                                                      animated: animates) {
                                    finishSwitch(switchToken)
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                            OverviewIncomingLayer(items: snapshot.items(kind),
                                                  duration: duration,
                                                  animated: animates)
                                .id(switchSerial)
                        }
                        updatedRow(snapshot)
                    } else {
                        emptyRow(StudyOverviewText.empty)
                    }
                    if failed { failedRow }
                }
            }
        }
        .background { AmbientBackground(animated: false) }
        .paletteTint()
        .pageEntrance()
        // 1.4.4 (54): pushed page uses the native inline navigation bar so iOS 26
        // content-area swipe-back and edge swipe-back are handled by the system again.
        .navigationTitle(StudyOverviewText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            // 1.4.5 (55): 系统导航栏右侧显示识别本页题目状态（与刷新按钮并排）。
            ToolbarItem(placement: .topBarTrailing) {
                if let session = app.activeSession {
                    ManualAnswerToolbarBadge(session: session)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if reading {
                    ProgressView()
                } else {
                    Button("刷新") {
                        UXSHaptic.play(.medium)
                        refresh()
                    }
                    .disabled(accountID == nil)
                }
            }
        }
        .uxsHaptic(.selection, trigger: kind)
        .uxsHaptic(.success, trigger: readToken)
    }

    // MARK: - Content

    private func emptyRow(_ text: String) -> some View {
        OverviewEmptyRow(text: text)
    }

    private func updatedRow(_ snapshot: StudyOverviewSnapshot) -> some View {
        VStack(spacing: 0) {
            hairline
            Text(StudyOverviewText.updated(snapshot.updatedAt) + (snapshot.skippedCourses > 0 ? "，\(snapshot.skippedCourses) 个列表未读到" : ""))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
    }

    private var failedRow: some View {
        VStack(spacing: 0) {
            hairline
            Label(StudyOverviewText.failed, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(height: 1 / max(displayScale, 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - Switching

    /// Capture the rows that are on screen, flip the native picker, then let the fresh incoming
    /// layer play its own fade / rise while the outgoing copy fades away.
    private func select(_ option: StudyOverviewKind) {
        guard option != kind else { return }
        let snapshot = accountID.flatMap { store.snapshot($0) }
        let oldItems = snapshot?.items(kind) ?? []
        let oldEmpty = oldItems.isEmpty

        switchToken += 1
        // Drop any still-running crossfade at once; the fresh layers start from clean state.
        switching = false
        outgoingItems = []
        outgoingEmpty = false

        kind = option
        switchSerial += 1

        guard animates, snapshot != nil else { return }
        outgoingItems = oldItems
        outgoingEmpty = oldEmpty
        switching = true
    }

    private func finishSwitch(_ token: Int) {
        guard token == switchToken, switching else { return }
        switching = false
        outgoingItems = []
        outgoingEmpty = false
    }

    private func refresh() {
        guard let id = accountID, !reading else { return }
        reading = true
        failed = false
        Task {
            let reader = StudyOverviewReader()
            let result = await reader.read(accountID: id)
            switch result {
            case .success(let snapshot):
                store.set(snapshot, for: id)
                readToken += 1
            case .failure(let error):
                failed = true
                logWarn("[学习总览] 读取失败，已放弃（\(error)）；之前的结果保持不变")
            }
            reading = false
        }
    }
}

// MARK: - List layers

private struct OverviewRows: View {
    let items: [StudyOverviewItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                OverviewRow(item: item, showsSeparator: index < items.count - 1)
            }
        }
    }
}

private struct OverviewEmptyRow: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }
}

/// The fresh layer whose initial hidden pose is its own state. Because the view is recreated with a
/// new identity on each switch, `progress` really starts at 0 and `onAppear` animates it to 1.
private struct OverviewIncomingLayer: View {
    let items: [StudyOverviewItem]
    let duration: TimeInterval
    let animated: Bool
    @State private var progress: Double = 0

    var body: some View {
        Group {
            if items.isEmpty {
                OverviewEmptyRow(text: StudyOverviewText.nothingOpen)
            } else {
                OverviewRows(items: items)
            }
        }
        .opacity(animated ? progress : 1)
        .offset(y: animated ? 8 * (1 - progress) : 0)
        .onAppear {
            guard animated else {
                progress = 1
                return
            }
            withAnimation(.easeOut(duration: duration).delay(duration * 0.06)) {
                progress = 1
            }
        }
    }
}

/// The previous list copy kept above the incoming layer only for the length of the crossfade.
private struct OverviewOutgoingLayer: View {
    let items: [StudyOverviewItem]
    let empty: Bool
    let duration: TimeInterval
    let animated: Bool
    let onFinished: () -> Void
    @State private var opacity: Double = 1
    @State private var finished = false

    var body: some View {
        Group {
            if empty {
                OverviewEmptyRow(text: StudyOverviewText.nothingOpen)
            } else {
                OverviewRows(items: items)
            }
        }
        .opacity(opacity)
        .offset(y: -4 * (1 - opacity))
        .onAppear {
            guard animated else {
                complete()
                return
            }
            withAnimation(.easeOut(duration: duration * 0.55),
                          completionCriteria: .logicallyComplete) {
                opacity = 0
            } completion: {
                complete()
            }
        }
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        onFinished()
    }
}

private struct OverviewRow: View {
    let item: StudyOverviewItem
    var showsSeparator = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        content
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) {
                if showsSeparator {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 1 / max(displayScale, 1))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(item.status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(item.status.contains("未") ? Color.orange : Color.secondary)
            }
            if let course = item.course {
                Text(course).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let progress = item.progress {
                HStack(spacing: 8) {
                    ProgressView(value: progress)
                    Text("\(Int((progress * 100).rounded(.down)))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .rollingNumber(progress)
                }
            }
            if let deadline = item.deadline {
                Label(deadline, systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
