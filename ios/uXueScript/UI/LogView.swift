import SwiftUI

/// Replaces the desktop log files view: page console output (`[webview:...]`) and host logs.
struct LogView: View {
    @ObservedObject private var log = AppLog.shared
    @State private var filter = ""
    @State private var webviewOnly = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private var visible: [LogEntry] {
        log.entries.reversed().filter { entry in
            (!webviewOnly || entry.target == "webview")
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
            }
            .listStyle(.plain)
            .searchable(text: $filter, prompt: "筛选日志")
            .navigationTitle("日志")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Toggle(isOn: $webviewOnly) { Image(systemName: "globe") }
                        .toggleStyle(.button)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: log.exportText()) { Image(systemName: "square.and.arrow.up") }
                    Button { log.clear() } label: { Image(systemName: "trash") }
                }
            }
        }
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
