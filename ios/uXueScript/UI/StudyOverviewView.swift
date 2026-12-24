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
    @Namespace private var segmentNS
    @State private var kind: StudyOverviewKind = .course
    @State private var reading = false
    @State private var failed = false
    @State private var readToken = 0

    private var accountID: UUID? { app.activeSession?.id }
    /// 1.3 Beta (41): animations follow 「全部动画」 / 减弱动态效果 and 「动画速度」.
    private var animates: Bool { app.config.features.animates(reduceMotion: systemReduceMotion) }
    private var duration: TimeInterval { clock.duration(0.32) }
    /// 1.2 (31): measured list height → content-sized sheet (can still be pulled to full height).
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        NavigationStack {
            GlassPageStack {
                GlassSection(StudyOverviewText.unfinished, footer: StudyOverviewText.footer, order: 0) {
                    // 1.3 Beta (42): keep the segmented control and the dynamic list in ONE top-level
                    // view. GlassSection splits every top-level child into its own GlassRow through
                    // Group(subviews:), which dropped the .id / .transition / per-row state from the
                    // list and made a switch look like an instant frame. Inside this VStack SwiftUI
                    // animates the real views: the indicator slides, old rows fade out, new rows
                    // fade/rise in one after another.
                    VStack(alignment: .leading, spacing: 0) {
                        segmentControl
                        if let snapshot = accountID.flatMap({ store.snapshot($0) }) {
                            ZStack(alignment: .topLeading) {
                                overviewContent(snapshot)
                                    .id(kind)
                                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                            }
                            updatedRow(snapshot)
                        } else {
                            Text(StudyOverviewText.empty)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 12)
                        }
                        if failed {
                            failedRow
                        }
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, value in
                if value != contentHeight { contentHeight = value }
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
        .presentationDetents([.height(CGFloat(SheetFit.height(content: Double(contentHeight), chrome: 72, fallback: 360))), .large])
    }

    // 1.3 Beta (41): custom segmented control so the indicator slides (matched geometry);
    // 1.3 Beta (42): lives inside the card's single VStack so matchedGeometryEffect is not split into
    // separate GlassRows.
    private var segmentControl: some View {
        HStack(spacing: 4) {
            ForEach(StudyOverviewKind.allCases) { option in
                Button {
                    select(option)
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(option == kind ? .semibold : .regular))
                        .foregroundStyle(option == kind ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if option == kind {
                                Capsule()
                                    .fill(.ultraThinMaterial)
                                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6))
                                    .matchedGeometryEffect(id: "studyOverviewSegment", in: segmentNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == kind ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .padding(.top, 4)
        .padding(.bottom, 10)
        .animation(animates ? .snappy(duration: duration) : nil, value: kind)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func overviewContent(_ snapshot: StudyOverviewSnapshot) -> some View {
        let items = snapshot.items(kind)
        if items.isEmpty {
            Text(StudyOverviewText.nothingOpen)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    OverviewRow(item: item, showsSeparator: index < items.count - 1,
                                animates: animates, duration: duration,
                                delay: clock.stagger(0.045 * Double(min(index, 8))))
                }
            }
        }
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

    /// 1.3 Beta (41): keep the old rows in the hierarchy until the new ones fade in (SwiftUI's opacity
    /// transition), and let the segmented indicator slide via matchedGeometryEffect.
    /// 1.3 Beta (42): the whole animation rides one transaction — old rows fade out, the new list's rows
    /// fade/rise in with their own stagger, and the indicator slides on the same curve.
    private func select(_ option: StudyOverviewKind) {
        guard option != kind else { return }
        if animates {
            withAnimation(.snappy(duration: duration)) { kind = option }
        } else {
            kind = option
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
    var animates = false
    var duration: TimeInterval = 0.3
    var delay: TimeInterval = 0
    @Environment(\.displayScale) private var displayScale
    @State private var shown = false

    var body: some View {
        content
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) {
                if showsSeparator {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 1 / max(displayScale, 1))
                        .opacity(animates && !shown ? 0 : 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .opacity(animates && !shown ? 0 : 1)
            .offset(y: animates && !shown ? 10 : 0)
            .onAppear {
                guard !shown else { return }
                guard animates else { shown = true; return }
                // 1.3 Beta (42): let the first (hidden) frame be laid out before animating, otherwise
                // a row inserted inside the switch transaction can start already at its end state.
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: duration).delay(delay)) { shown = true }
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
