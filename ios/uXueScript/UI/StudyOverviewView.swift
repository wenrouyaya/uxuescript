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

/// 1.3 Beta (44): rewritten around native SwiftUI controls. The tab menu is a real system
/// `Picker(.segmented)` (no custom hit-testing / GeometryReader indicator / 120 Hz timeline), and the
/// list change is a small explicit crossfade on persistent containers (old list fading out, new list
/// fading / rising in). The sheet detent is kept on a separate state that only changes after the clip,
/// so the system sheet resize never cancels the transition.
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

    // 1.3 Beta (44): explicit crossfade state. Persistent containers + `withAnimation` on opacity /
    // offset keep this cheap (two view layers, no per-frame re-render loop, no row timers).
    @State private var outgoingItems: [StudyOverviewItem] = []
    @State private var outgoingEmpty = false
    @State private var outgoingOpacity: Double = 1
    @State private var contentOpacity: Double = 1
    @State private var contentOffset: CGFloat = 0
    @State private var switching = false
    @State private var switchToken = 0
    /// 1.2 (31): measured list height → content-sized sheet (can still be pulled to full height).
    @State private var contentHeight: CGFloat = 0
    /// 1.3 Beta (44): the height the sheet detent is actually using; changed only after a transition.
    @State private var detentHeight: CGFloat = 0

    private var accountID: UUID? { app.activeSession?.id }
    /// 1.3 Beta (41): animations follow 「全部动画」 / 减弱动态效果 and 「动画速度」.
    private var animates: Bool { app.config.features.animates(reduceMotion: systemReduceMotion) }
    private var duration: TimeInterval { clock.duration(0.32) }

    private var kindBinding: Binding<StudyOverviewKind> {
        Binding(get: { kind }, set: { select($0) })
    }

    var body: some View {
        NavigationStack {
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
                                    outgoingLayer
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                                newContent(snapshot)
                                    .opacity(contentOpacity)
                                    .offset(y: contentOffset)
                            }
                            updatedRow(snapshot)
                        } else {
                            emptyRow(StudyOverviewText.empty)
                        }
                        if failed { failedRow }
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, value in
                if value != contentHeight { contentHeight = value }
                // Only follow normal height changes while no transition owns the sheet.
                if !switching && abs(value - detentHeight) > 0.5 { detentHeight = value }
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
        // The detent value is intentionally independent from `switching`: it stays exactly where it
        // was during the crossfade and moves only after the transition has finished.
        .presentationDetents([.height(CGFloat(SheetFit.height(content: Double(detentHeight), chrome: 72, fallback: 360))), .large])
    }

    // MARK: - Content

    private var outgoingLayer: some View {
        Group {
            if outgoingEmpty {
                emptyRow(StudyOverviewText.nothingOpen)
            } else {
                rowList(outgoingItems)
            }
        }
        .opacity(outgoingOpacity)
        .offset(y: -4 * (1 - outgoingOpacity))
    }

    @ViewBuilder
    private func newContent(_ snapshot: StudyOverviewSnapshot) -> some View {
        let items = snapshot.items(kind)
        if items.isEmpty {
            emptyRow(StudyOverviewText.nothingOpen)
        } else {
            rowList(items)
        }
    }

    private func rowList(_ items: [StudyOverviewItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                OverviewRow(item: item, showsSeparator: index < items.count - 1)
            }
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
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

    /// 1.3 Beta (44): flip the kind at once, render the first frame with the new list at opacity 0
    /// and the old list as an overlay, then let two native eased animations crossfade them. No
    /// SwiftUI `transition` / `matchedGeometryEffect` / timeline loop is involved.
    private func select(_ option: StudyOverviewKind) {
        guard option != kind else { return }
        let snapshot = accountID.flatMap { store.snapshot($0) }
        let oldItems = snapshot?.items(kind) ?? []
        let oldEmpty = oldItems.isEmpty

        switchToken += 1
        let token = switchToken
        // Snap anything still in flight before starting the new selection.
        switching = false
        outgoingItems = []
        outgoingEmpty = false
        outgoingOpacity = 1
        contentOpacity = 1
        contentOffset = 0

        kind = option
        guard animates, snapshot != nil else { return }

        let d = duration
        outgoingItems = oldItems
        outgoingEmpty = oldEmpty
        contentOpacity = 0
        contentOffset = 8
        switching = true

        // Let SwiftUI commit the new list in its hidden pose first; otherwise the first rendered
        // frame can already be the end pose (the old zero-frame switch).
        DispatchQueue.main.async {
            guard switchToken == token else { return }
            withAnimation(.easeOut(duration: d * 0.5)) {
                outgoingOpacity = 0
            }
            withAnimation(.easeOut(duration: d).delay(d * 0.08)) {
                contentOpacity = 1
                contentOffset = 0
            }
        }

        let total = d * 1.1 + 0.03
        DispatchQueue.main.asyncAfter(deadline: .now() + total) {
            guard switchToken == token else { return }
            switching = false
            outgoingItems = []
            outgoingEmpty = false
            outgoingOpacity = 1
            contentOpacity = 1
            contentOffset = 0
            // Release the sheet height after the new list is the only layer left.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                guard switchToken == token, !switching, contentHeight > 0 else { return }
                if abs(detentHeight - contentHeight) > 0.5 { detentHeight = contentHeight }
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
