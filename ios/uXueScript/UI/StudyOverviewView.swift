import SwiftUI

/// 1.2 (31, user 15:34): 「学习总览」 lives in the native 进度 tab — a labelled card shown while the switch
/// is on (default off); tapping it opens the overview sheet. (b30 had an icon-only button in the 课程
/// toolbar, behind the cover and easy to miss; it is gone.) Nothing is sent to the course web view.
struct StudyOverviewEntry: View {
    @EnvironmentObject private var app: AppModel
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var showing = false
    @Namespace private var zoom

    var body: some View {
        if app.config.features.studyOverview {
            let zoomOn = app.config.features.motion(\.zoomTransition, reduceMotion: systemReduceMotion)
            GlassSection(StudyOverviewText.title, footer: StudyOverviewText.entryFooter, order: order) {
                Button {
                    showing = true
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
                .zoomSource(zoomOn, id: "overview", in: zoom)
            }
            .sheet(isPresented: $showing) {
                StudyOverviewView()
                    .environmentObject(app)
                    .zoomTransition(zoomOn, id: "overview", in: zoom)
            }
            .uxsHaptic(.selection, trigger: showing)
        }
    }
}

struct StudyOverviewView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var store = StudyOverviewStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.motionClock) private var clock
    @Environment(\.displayScale) private var displayScale
    @State private var kind: StudyOverviewKind = .course
    @State private var reading = false
    @State private var failed = false
    @State private var readToken = 0

    // 1.3 Beta (43): explicit frame-driven transition. The 41/42 versions relied on SwiftUI's implicit
    // transaction (withAnimation / .transition / matchedGeometryEffect) inside the sheet card; changing
    // the list height in the same frame also changed `.presentationDetents`, so the system relaid the
    // sheet out at once and swallowed the transition (still a 0-frame jump). Now TimelineView drives
    // the old fade, the staggered new rows and the segment capsule from elapsed time, and the sheet
    // height stays locked until the clip has finished.
    @State private var outgoingItems: [StudyOverviewItem] = []
    @State private var outgoingEmpty = false
    @State private var switching = false
    @State private var switchStart = Date()
    @State private var switchTotal: TimeInterval = 0
    @State private var transitionID = 0
    @State private var segmentFrom: StudyOverviewKind = .course
    @State private var segmentTo: StudyOverviewKind = .course
    @State private var lockedHeight: CGFloat = 0
    @State private var settledHeight: CGFloat = 0
    /// 1.2 (31): measured list height → content-sized sheet (can still be pulled to full height).
    @State private var contentHeight: CGFloat = 0

    private var accountID: UUID? { app.activeSession?.id }
    /// 1.3 Beta (41): animations follow 「全部动画」 / 减弱动态效果 and 「动画速度」.
    private var animates: Bool { app.config.features.animates(reduceMotion: systemReduceMotion) }
    private var duration: TimeInterval { clock.duration(0.32) }

    var body: some View {
        NavigationStack {
            GlassPageStack {
                GlassSection(StudyOverviewText.unfinished, footer: StudyOverviewText.footer, order: 0) {
                    // 1.3 Beta (43): one top-level VStack keeps everything in a single GlassRow.
                    // TimelineView(.animation) ticks at the display rate only while switching; when it
                    // is paused every row/capsule is rendered at progress 1 (the settled pose).
                    VStack(alignment: .leading, spacing: 0) {
                        TimelineView(.animation(minimumInterval: 1.0 / 120, paused: !switching)) { context in
                            let elapsed = elapsedSeconds(at: context.date)
                            VStack(alignment: .leading, spacing: 0) {
                                segmentControl(elapsed: elapsed)
                                if let snapshot = accountID.flatMap({ store.snapshot($0) }) {
                                    ZStack(alignment: .topLeading) {
                                        if switching {
                                            if outgoingEmpty {
                                                emptyRow(StudyOverviewText.nothingOpen,
                                                         opacity: 1 - smooth(elapsed / max(0.01, duration * 0.5)),
                                                         offsetY: -4 * smooth(elapsed / max(0.01, duration * 0.5)))
                                                    .allowsHitTesting(false)
                                                    .accessibilityHidden(true)
                                            } else {
                                                rowList(outgoingItems, elapsed: elapsed, outgoing: true)
                                                    .allowsHitTesting(false)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        newContent(snapshot, elapsed: elapsed)
                                    }
                                    updatedRow(snapshot)
                                } else {
                                    emptyRow(StudyOverviewText.empty, opacity: 1, offsetY: 0)
                                }
                                if failed {
                                    failedRow
                                }
                            }
                        }
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, value in
                if value != contentHeight { contentHeight = value }
                if !switching && abs(value - settledHeight) > 0.5 { settledHeight = value }
            }
            .background { AmbientBackground(animated: false) }
            .paletteTint()
            .pageEntrance()
            .navigationTitle(StudyOverviewText.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if reading {
                        ProgressView()
                    } else {
                        Button("刷新") { refresh() }
                            .disabled(accountID == nil)
                    }
                }
            }
            .uxsHaptic(.selection, trigger: kind)
            .uxsHaptic(.success, trigger: readToken)
        }
        // While the clip runs the detent stays on the pre-switch height; it updates only after the
        // old rows are gone, so the system's height re-layout cannot interrupt the animation.
        .presentationDetents([.height(CGFloat(SheetFit.height(content: Double(switching ? lockedHeight : settledHeight), chrome: 72, fallback: 360))), .large])
    }

    // MARK: - Frame-driven clips

    private func elapsedSeconds(at date: Date) -> TimeInterval {
        switching ? max(0, date.timeIntervalSince(switchStart)) : switchTotal + 1
    }

    private func clamp(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    /// Gentle ease-out for each row fading/rising in.
    private func easeOut(_ value: Double) -> Double {
        let t = clamp(value)
        return 1 - pow(1 - t, 3)
    }

    /// Smoothstep for fades, the old rows and the segment capsule.
    private func smooth(_ value: Double) -> Double {
        let t = clamp(value)
        return t * t * (3 - 2 * t)
    }

    private func rowAppear(_ elapsed: TimeInterval, index: Int) -> Double {
        let delay = clock.stagger(0.045 * Double(min(index, 8)))
        return easeOut((elapsed - delay) / max(0.01, duration))
    }

    private func indicatorPosition(elapsed: TimeInterval) -> CGFloat {
        let from = StudyOverviewKind.allCases.firstIndex(of: segmentFrom) ?? 0
        let to = StudyOverviewKind.allCases.firstIndex(of: segmentTo) ?? 0
        let p = switching ? smooth(elapsed / max(0.01, duration * 0.72)) : 1
        return CGFloat(from) + CGFloat(to - from) * CGFloat(p)
    }

    private func segmentControl(elapsed: TimeInterval) -> some View {
        let position = indicatorPosition(elapsed: elapsed)
        return HStack(spacing: 4) {
            ForEach(StudyOverviewKind.allCases) { option in
                Button {
                    select(option)
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(option == kind ? .semibold : .regular))
                        .foregroundStyle(option == kind ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == kind ? [.isSelected] : [])
            }
        }
        .background {
            GeometryReader { geo in
                let count = CGFloat(StudyOverviewKind.allCases.count)
                let gap: CGFloat = 4
                let width = max(0, (geo.size.width - gap * (count - 1)) / count)
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6))
                    .frame(width: width, height: geo.size.height)
                    .offset(x: position * (width + gap))
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .padding(.top, 4)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func newContent(_ snapshot: StudyOverviewSnapshot, elapsed: TimeInterval) -> some View {
        let items = snapshot.items(kind)
        if items.isEmpty {
            emptyRow(StudyOverviewText.nothingOpen,
                     opacity: switching ? easeOut(elapsed / max(0.01, duration)) : 1,
                     offsetY: switching ? 8 * (1 - easeOut(elapsed / max(0.01, duration))) : 0)
        } else {
            rowList(items, elapsed: elapsed, outgoing: false)
        }
    }

    private func rowList(_ items: [StudyOverviewItem], elapsed: TimeInterval, outgoing: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let oldFade = 1 - smooth(elapsed / max(0.01, duration * 0.5))
                let appear = switching && !outgoing ? rowAppear(elapsed, index: index) : 1
                OverviewRow(item: item, showsSeparator: index < items.count - 1,
                            opacity: outgoing ? oldFade : appear,
                            offsetY: outgoing ? -4 * (1 - oldFade) : 8 * (1 - appear))
            }
        }
    }

    private func emptyRow(_ text: String, opacity: Double, offsetY: Double) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .opacity(opacity)
            .offset(y: offsetY)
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

    /// 1.3 Beta (43): no withAnimation / matchedGeometryEffect / transition. Capture the old rows,
    /// flip `kind`, then let the TimelineView progress run to `switchTotal`; the height is only released
    /// after the clip ends.
    private func select(_ option: StudyOverviewKind) {
        guard option != kind else { return }
        transitionID += 1
        let token = transitionID
        let snapshot = accountID.flatMap { store.snapshot($0) }
        let oldItems = snapshot?.items(kind) ?? []
        let newItems = snapshot?.items(option) ?? []
        let oldKind = kind
        kind = option
        guard animates else {
            switching = false
            outgoingItems = []
            outgoingEmpty = false
            segmentFrom = option
            segmentTo = option
            switchTotal = 0
            return
        }
        outgoingItems = oldItems
        outgoingEmpty = oldItems.isEmpty
        segmentFrom = oldKind
        segmentTo = option
        lockedHeight = max(settledHeight, contentHeight)
        switchStart = Date()
        let maxDelay = clock.stagger(0.045 * Double(min(max(newItems.count - 1, 0), 8)))
        let total = duration + maxDelay + 0.05
        switchTotal = total
        switching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + total) {
            guard transitionID == token else { return }
            switching = false
            outgoingItems = []
            outgoingEmpty = false
            segmentFrom = option
            segmentTo = option
            DispatchQueue.main.async {
                guard transitionID == token else { return }
                if abs(contentHeight - settledHeight) > 0.5 { settledHeight = contentHeight }
                lockedHeight = settledHeight
            }
        }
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

private struct OverviewRow: View {
    let item: StudyOverviewItem
    var showsSeparator = false
    var opacity: Double = 1
    var offsetY: Double = 0
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        content
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) {
                if showsSeparator {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 1 / max(displayScale, 1))
                        .opacity(opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .opacity(opacity)
            .offset(y: offsetY)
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
