import SwiftUI

/// Replaces the desktop log files view: page console output (`[webview:...]`) and host logs.
struct LogView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var log = AppLog.shared
    @State private var filter = ""
    @State private var source: Source = .all
    @State private var confirmingClear = false
    @State private var sharePayload: SharePayload?

    /// 全部 / 网页（页面 console）/ 保活（后台心跳诊断）.
    enum Source: String, CaseIterable, Identifiable {
        case all = "全部", webview = "网页", keepalive = "保活"
        var id: String { rawValue }
    }

    private var visible: [LogEntry] {
        log.entries.reversed().filter { entry in
            (source == .all || entry.target == source.target)
                && (filter.isEmpty || entry.message.localizedCaseInsensitiveContains(filter))
        }
    }

    /// The page draws at most this many of the newest matching lines (one glass card around a lazy
    /// stack); 分享 still exports everything the filter matches.
    private static let pageLimit = 1000

    var body: some View {
        let lines = visible
        let shownLines = Array(lines.prefix(Self.pageLimit))
        NavigationStack {
            VStack(spacing: 0) {
                UXSTopBar("日志", leading: .home, trailing: [
                    .share(isEnabled: !log.entries.isEmpty) {
                        sharePayload = SharePayload(text: exportText)
                    },
                    .clear(isEnabled: !log.entries.isEmpty) {
                        confirmingClear = true
                    },
                ])
                UXSTopSearchField(placeholder: "筛选日志", text: $filter)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("来源", selection: $source) {
                            ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal, RowMetrics.sideMargin)
                        .revealItem(.text, delay: 0)

                        LogCard(entries: shownLines, color: color)
                            .padding(.horizontal, RowMetrics.sideMargin)
                            .revealItem(.card, delay: PageRevealTiming.cardStep)

                        if lines.count > shownLines.count {
                            Text("只显示最新 \(Self.pageLimit) 条（共 \(lines.count) 条），点分享可以导出全部。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, RowMetrics.sideMargin + RowMetrics.horizontalPadding)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .workspacePage(.logs)
            // 1.4.5 (55): 日志页顶栏被分享/清空占用，识别本页题目胶囊落在底部标签栏上方。
            .overlay(alignment: .bottom) {
                if let session = app.activeSession {
                    ManualAnswerDock(session: session, placement: .bottomCenter)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $sharePayload) { payload in
                UXShareSheet(text: payload.text)
            }
            .alert("清空日志？", isPresented: $confirmingClear) {
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("清除", role: .destructive) {
                    UXSHaptic.play(.heavy)
                    log.clear()
                }
            } message: {
                Text("所有日志都会被删除，无法恢复；需要的话先用分享导出。")
            }
        }
    }

    /// Shares what the current filter shows (e.g. only the keep-alive lines after a test).
    private var exportText: String {
        source == .all && filter.isEmpty ? log.exportText() : log.exportText(Array(visible.reversed()))
    }

    private func color(_ level: LogLevel) -> Color {
        switch level {
        case .error: return .red
        case .warn: return .orange
        case .info: return .blue
        default: return .secondary
        }
    }

    private struct SharePayload: Identifiable {
        let id = UUID()
        let text: String
    }
}

/// One Liquid Glass card around a lazy stack of log lines with hairline separators; the first
/// lines of an entrance follow the card in, lines scrolled in later appear at once.
private struct LogCard: View {
    let entries: [LogEntry]
    let color: (LogLevel) -> Color
    @Environment(\.displayScale) private var displayScale

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RowMetrics.cornerRadius, style: .continuous)
        LazyVStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text("暂无日志")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, RowMetrics.horizontalPadding)
                    .frame(maxWidth: .infinity, minHeight: RowMetrics.minHeight, alignment: .leading)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                line(entry, last: index == entries.count - 1)
                    .revealItem(.row, delay: PageRevealTiming.rowDelay(section: 1, row: min(index, 12)))
            }
        }
        .padding(.vertical, 4)
        .glassEffect(.regular, in: shape)
    }

    private func line(_ entry: LogEntry, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(Self.timeFormatter.string(from: entry.date))
                Text(entry.level.name).foregroundStyle(color(entry.level))
                Text(entry.target)
            }
            .font(.caption2.monospaced())
            .foregroundStyle(.secondary)
            Text(entry.message)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, RowMetrics.horizontalPadding)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 1 / max(displayScale, 1))
                    .padding(.horizontal, RowMetrics.horizontalPadding)
                    .accessibilityHidden(true)
            }
        }
    }
}

private extension LogView.Source {
    var target: String { self == .webview ? "webview" : "keepalive" }
}
