import Foundation
import Combine

enum LogLevel: Int, Comparable, CaseIterable {
    case trace = 1, debug = 2, info = 3, warn = 4, error = 5

    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var name: String {
        switch self {
        case .trace: return "TRACE"
        case .debug: return "DEBUG"
        case .info: return "INFO"
        case .warn: return "WARN"
        case .error: return "ERROR"
        }
    }
}

struct LogEntry: Identifiable {
    let id: Int
    let date: Date
    let level: LogLevel
    let target: String
    let message: String
}

/// Replaces tauri-plugin-log: keeps an in-memory ring for the 日志 tab and appends
/// every line to Documents/logs/<launch time>.log (visible in the Files app).
final class AppLog: ObservableObject {
    static let shared = AppLog()

    /// 1.2 Beta (30): receives every `keepalive` line (the heartbeat carries the page's video position
    /// for the Live Activity's 视频进度). Set once by RunActivityController.
    static var keepaliveTap: ((String, Date) -> Void)?

    /// 1.2 (33): receives the 作业 page's `[uxs:fillProgress] …` lines (per-question fill count for the
    /// Live Activity's 实时题号). Set once by RunActivityController.
    static var fillProgressTap: ((String) -> Void)?
    /// 1.5 (57): receives `[uxs:autoFill] …` lines from questions/page.js (自动答题填写进度).
    static var autoFillTap: ((String) -> Void)?

    /// 1.3 Beta (39): receives the course script's `[uxs:flags?]` request (tasks.js asks for the
    /// 「其他任务点里的题也作答」 switch); the app answers by writing `window.__uxsFlags` (App/PageFlags.swift).
    static var flagRequestTap: (() -> Void)?

    @Published private(set) var entries: [LogEntry] = []

    private let queue = DispatchQueue(label: "top.wenrouyaya.uxs.log")
    private var nextID = 0
    private var handle: FileHandle?
    private let lock = NSLock()
    private var minimumLevel: LogLevel = .info
    private let maxEntries = 3000
    let fileURL: URL?

    private static let lineFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private init() {
        let fileManager = FileManager.default
        if let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            let dir = documents.appendingPathComponent("logs", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            let nameFormatter = DateFormatter()
            nameFormatter.locale = Locale(identifier: "en_US_POSIX")
            nameFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let url = dir.appendingPathComponent("\(nameFormatter.string(from: Date())).log")
            fileManager.createFile(atPath: url.path, contents: nil)
            handle = try? FileHandle(forWritingTo: url)
            fileURL = url
        } else {
            fileURL = nil
        }
    }

    /// INFO / DEBUG / ERROR as in the desktop General panel; app logs below it are dropped.
    func setMinimumLevel(_ name: String) {
        let level: LogLevel
        switch name.uppercased() {
        case "TRACE": level = .trace
        case "DEBUG": level = .debug
        case "ERROR": level = .error
        case "WARN": level = .warn
        default: level = .info
        }
        lock.lock()
        minimumLevel = level
        lock.unlock()
    }

    /// `webview` logs are always kept (the desktop logger sets the webview target to Trace), and so
    /// are `keepalive` diagnostics (background keep-alive heartbeat).
    func log(_ level: LogLevel, _ message: String, target: String = "uxs") {
        lock.lock()
        let minimum = minimumLevel
        lock.unlock()
        if target != "webview" && target != "keepalive" && level < minimum { return }
        // Build 25: the course script's 「…自动跳过…」 errors count toward the end-of-run summary.
        if target == "webview" && level == .error { RunTallyCounter.shared.note(message) }
        let date = Date()
        if target == "keepalive", let tap = AppLog.keepaliveTap { tap(message, date) }
        if target == "webview", message.hasPrefix("[uxs:fillProgress] "), let tap = AppLog.fillProgressTap { tap(message) }
        if target == "webview", message.hasPrefix(AutoFillMessage.prefix), let tap = AppLog.autoFillTap { tap(message) }
        if target == "webview", message.hasPrefix("[uxs:flags?]"), let tap = AppLog.flagRequestTap { tap() }
        let line = "[\(AppLog.lineFormatter.string(from: date)) \(level.name) \(target)] \(message)\n"
        queue.async { [weak self] in
            self?.handle?.write(Data(line.utf8))
        }
        #if DEBUG
        print(line, terminator: "")
        #endif
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.nextID += 1
            self.entries.append(LogEntry(id: self.nextID, date: date, level: level, target: target, message: message))
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
        }
    }

    func clear() {
        DispatchQueue.main.async { self.entries.removeAll() }
    }

    func exportText() -> String {
        exportText(entries)
    }

    func exportText(_ entries: [LogEntry]) -> String {
        entries.map { "[\(AppLog.lineFormatter.string(from: $0.date)) \($0.level.name) \($0.target)] \($0.message)" }
            .joined(separator: "\n")
    }
}

func logTrace(_ message: @autoclosure () -> String) { AppLog.shared.log(.trace, message()) }
func logDebug(_ message: @autoclosure () -> String) { AppLog.shared.log(.debug, message()) }
func logInfo(_ message: @autoclosure () -> String) { AppLog.shared.log(.info, message()) }
func logWarn(_ message: @autoclosure () -> String) { AppLog.shared.log(.warn, message()) }
func logError(_ message: @autoclosure () -> String) { AppLog.shared.log(.error, message()) }
