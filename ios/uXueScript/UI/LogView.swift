import SwiftUI

/// Replaces the desktop log files view: page console output (`[webview:...]`) and host logs.
struct LogView: View {
    @ObservedObject private var log = AppLog.shared
    @State private var filter = ""
    @State private var source: Source = .all

    /// 全部 / 网页（页面 console）/ 保活（后台心跳诊断）.
    enum Source: String, CaseIterable, Identifiable {
        case all = "全部", webview = "网页", keepalive = "保活"
        var id: String { rawValue }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private var visible: [LogEntry] {
        log.entries.reversed().filter { entry in
            (source == .all || entry.target == source.target)
                && (filter.isEmpty || entry.message.localizedCaseInsensitiveContains(filter))
        }
    }

    var body: some View {
        NavigationStack {
            List(visible) { entry in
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
                }
                .listRowBackground(GlassRowBackground())
            }
            .listStyle(.plain)
            .workspacePage()
            .searchable(text: $filter, prompt: "筛选日志")
            .navigationTitle("日志")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    WelcomeButton()
                    Picker("来源", selection: $source) {
                        ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: exportText) { Image(systemName: "square.and.arrow.up") }
                    Button { log.clear() } label: { Image(systemName: "trash") }
                }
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
}

private extension LogView.Source {
    var target: String { self == .webview ? "webview" : "keepalive" }
}
