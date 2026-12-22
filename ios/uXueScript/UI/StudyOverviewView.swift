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
    @State private var kind: StudyOverviewKind = .course
    @State private var reading = false
    @State private var failed = false
    @State private var readToken = 0

    private var accountID: UUID? { app.activeSession?.id }
    /// 1.2 (31): measured list height → content-sized sheet (can still be pulled to full height).
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        NavigationStack {
            GlassPageStack {
                GlassSection(StudyOverviewText.unfinished, footer: StudyOverviewText.footer, order: 0) {
                    Picker("类型", selection: $kind) {
                        ForEach(StudyOverviewKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if let snapshot = accountID.flatMap({ store.snapshot($0) }) {
                        let items = snapshot.items(kind)
                        if items.isEmpty {
                            Text(StudyOverviewText.nothingOpen).foregroundStyle(.secondary)
                        } else {
                            ForEach(items) { item in
                                OverviewRow(item: item)
                            }
                        }
                        Text(StudyOverviewText.updated(snapshot.updatedAt) + (snapshot.skippedCourses > 0 ? "，\(snapshot.skippedCourses) 个列表未读到" : ""))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(StudyOverviewText.empty)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if failed {
                        Label(StudyOverviewText.failed, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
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

    var body: some View {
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
        .padding(.vertical, 4)
    }
}
