import Foundation
import UIKit
import WebKit

/// Per-account state of the page-level keep-alive (Shim.pageKeepAlive) and its heartbeat.
@MainActor
final class PageKeepAliveState {
    /// What the page was last told.
    var keepAlive = false
    var heartbeat = false
    /// Grace before turning off (the reload between two pages of one run is not running).
    var offTask: Task<Void, Never>?

    var lastBeat: Date?
    var lastSeq = 0
    var stalledLogged = false

    /// Counters for one stay in the background (logged as a summary when the app returns).
    struct BackgroundStats {
        var start: Date
        var beats = 0
        var maxGap: TimeInterval = 0
        var gaps = 0
        var gapSeconds: TimeInterval = 0
    }
    var background: BackgroundStats?
}

enum AppStateText {
    @MainActor
    static var current: String {
        let app = UIApplication.shared
        let base: String
        switch app.applicationState {
        case .active: base = "前台"
        case .inactive: base = "非活跃"
        case .background: base = "后台"
        @unknown default: base = "未知"
        }
        // Protected data becomes unavailable shortly after a passcode-locked device locks.
        return app.isProtectedDataAvailable ? base : base + "·锁屏"
    }
}

extension AccountSession {
    static let heartbeatGapLimit: TimeInterval = 20
    static let heartbeatStallLimit: TimeInterval = 30

    var accountName: String {
        app?.accounts.first(where: { $0.id == id })?.name ?? "账号"
    }

    private func kaLog(_ level: LogLevel, _ message: String) {
        AppLog.shared.log(level, "[\(accountName)] \(message)", target: "keepalive")
    }

    /// Called from `AppModel.refreshRunningState` / settings changes. While this account is
    /// 运行中: heartbeat on, page keep-alive on when the setting is on. Off after 15 s of not running.
    func updatePageKeepAlive(feature: Bool) {
        if liveSnapshot.running {
            pageAudio.offTask?.cancel()
            pageAudio.offTask = nil
            setPageKeepAlive(keepAlive: feature, heartbeat: true)
        } else if pageAudio.keepAlive || pageAudio.heartbeat {
            guard pageAudio.offTask == nil else { return }
            pageAudio.offTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.pageAudio.offTask = nil
                if self.liveSnapshot.running {
                    self.setPageKeepAlive(keepAlive: self.app?.config.device.pageKeepAlive ?? false, heartbeat: true)
                } else {
                    self.setPageKeepAlive(keepAlive: false, heartbeat: false)
                }
            }
        }
    }

    /// Course finished / cancelled / account closed: off at once.
    func stopPageKeepAlive(reason: String) {
        pageAudio.offTask?.cancel()
        pageAudio.offTask = nil
        if pageAudio.keepAlive || pageAudio.heartbeat {
            kaLog(.info, "\(reason)，停止网页保活与心跳")
        }
        setPageKeepAlive(keepAlive: false, heartbeat: false)
    }

    private func setPageKeepAlive(keepAlive: Bool, heartbeat: Bool) {
        let changed = keepAlive != pageAudio.keepAlive || heartbeat != pageAudio.heartbeat
        if keepAlive != pageAudio.keepAlive {
            kaLog(.info, keepAlive ? "网页保活开启（静音 AudioContext，视频 1% 音量）" : "网页保活关闭")
        }
        if heartbeat != pageAudio.heartbeat {
            if heartbeat {
                pageAudio.lastBeat = nil
                pageAudio.stalledLogged = false
                if UIApplication.shared.applicationState == .background {
                    pageAudio.background = .init(start: Date())
                }
            } else {
                pageAudio.lastBeat = nil
                pageAudio.background = nil
            }
        }
        pageAudio.keepAlive = keepAlive
        pageAudio.heartbeat = heartbeat
        if changed { pushPageKeepAlive() }
    }

    /// Sends the current state to the main frame (after every navigation, on `hello`).
    func pushPageKeepAlive() {
        let command = Shim.pageKeepAliveCommand(enabled: pageAudio.keepAlive, heartbeat: pageAudio.heartbeat)
        webView.evaluateJavaScript(command, completionHandler: nil)
    }

    /// Native audio interruption ended / route change / app state change: resume the page's
    /// AudioContexts (they may have been interrupted together with the app's session).
    func kickPageKeepAlive() {
        guard pageAudio.keepAlive else { return }
        webView.evaluateJavaScript(Shim.pageKeepAliveKick, completionHandler: nil)
    }

    // MARK: Messages from the page

    func receiveKeepAlive(_ body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "hello":
            if pageAudio.keepAlive || pageAudio.heartbeat { pushPageKeepAlive() }
        case "beat":
            receiveBeat(dict)
        case "ctx":
            let name = (dict["name"] as? String) == "media" ? "视频音频通道" : "保活 AudioContext"
            let from = dict["from"] as? String ?? "?"
            let to = dict["to"] as? String ?? "?"
            let level: LogLevel = to == "running" ? .info : .warn
            kaLog(level, "\(name) \(from) → \(to)\(to == "running" ? "" : "，尝试恢复")（应用\(AppStateText.current)）")
        case "osc":
            if dict["on"] as? Bool == true {
                kaLog(.info, "页面已创建保活 AudioContext（状态 \(dict["state"] as? String ?? "?")）")
            }
        case "media":
            kaLog(.info, "课程媒体已改为不静音、1% 音量（\(dict["frame"] as? String == "top" ? "主页面" : "子框架")）")
        case "session":
            kaLog(.info, "页面请求 ambient 音频会话，已改为 auto（ambient 不能后台播放）")
        case "vis":
            kaLog(.info, "页面可见性 → \(dict["vis"] as? String ?? "?")（应用\(AppStateText.current)）")
        case "error":
            kaLog(.warn, "\(dict["where"] as? String ?? "保活") 出错：\(dict["message"] as? String ?? "")")
        default:
            break
        }
    }

    private func receiveBeat(_ dict: [String: Any]) {
        guard pageAudio.heartbeat else { return }
        let now = Date()
        let seq = (dict["seq"] as? NSNumber)?.intValue ?? 0
        var gapNote = ""
        if let last = pageAudio.lastBeat {
            let gap = now.timeIntervalSince(last)
            if var stats = pageAudio.background {
                stats.beats += 1
                stats.maxGap = max(stats.maxGap, gap)
                if gap > Self.heartbeatGapLimit {
                    stats.gaps += 1
                    stats.gapSeconds += gap
                }
                pageAudio.background = stats
            }
            if gap > Self.heartbeatGapLimit {
                kaLog(.warn, "⚠️ 心跳中断 \(Int(gap.rounded())) 秒（\(Self.clock(last)) → \(Self.clock(now))），网页曾被系统暂停；应用\(AppStateText.current)")
            } else {
                gapNote = " · 间隔 \(Int(gap.rounded()))s"
            }
        } else if var stats = pageAudio.background {
            stats.beats += 1
            pageAudio.background = stats
        }
        if pageAudio.stalledLogged {
            kaLog(.info, "心跳已恢复")
        }
        pageAudio.lastBeat = now
        pageAudio.lastSeq = seq
        pageAudio.stalledLogged = false

        let ctx = dict["ctx"] as? String ?? "?"
        let vis = dict["vis"] as? String ?? "?"
        var parts = ["心跳 #\(seq)\(gapNote)",
                     "保活音频 \(Self.ctxText(ctx))",
                     "网页 \(vis == "visible" ? "可见" : vis == "hidden" ? "隐藏" : vis)",
                     "应用 \(AppStateText.current)",
                     "原生保活 \(KeepAlive.shared.statusText)"]
        if let media = dict["media"] as? String { parts.append("视频音频通道 \(Self.ctxText(media))") }
        if let video = dict["video"] as? [String: Any] { parts.append(Self.videoText(video)) }
        let state = ctx == "running" || ctx == "off" ? LogLevel.info : LogLevel.warn
        kaLog(state, parts.joined(separator: " · "))
        // Heartbeats keep coming while the page runs (also in the background): re-read the chapter.
        probeCatalog(force: true)
    }

    /// Native watchdog (AppModel, every 10 s): the page stopped beating while the app process runs.
    func checkHeartbeat(now: Date) {
        guard pageAudio.heartbeat, !pageAudio.stalledLogged, let last = pageAudio.lastBeat else { return }
        let silent = now.timeIntervalSince(last)
        guard silent > Self.heartbeatStallLimit else { return }
        pageAudio.stalledLogged = true
        kaLog(.warn, "⚠️ 已 \(Int(silent.rounded())) 秒没有心跳（最后一次 \(Self.clock(last))）：网页进程可能已被系统暂停，应用本身仍在运行（\(AppStateText.current)）")
    }

    func backgroundEntered() {
        guard pageAudio.heartbeat else { return }
        pageAudio.background = .init(start: Date())
        kaLog(.info, "应用进入后台，开始统计心跳（网页保活\(pageAudio.keepAlive ? "开" : "关")）")
    }

    func foregroundReturned() {
        guard let stats = pageAudio.background else { return }
        pageAudio.background = nil
        let now = Date()
        var maxGap = stats.maxGap
        var gaps = stats.gaps
        // A gap still open when the app returns counts too.
        if let last = pageAudio.lastBeat {
            let open = now.timeIntervalSince(last)
            maxGap = max(maxGap, open)
            if open > Self.heartbeatGapLimit { gaps += 1 }
        }
        let duration = now.timeIntervalSince(stats.start)
        let expected = Int(duration / 10)
        let verdict = gaps == 0 && maxGap <= Self.heartbeatGapLimit ? "✅ 网页一直在运行" : "❌ 网页被暂停过"
        kaLog(gaps == 0 ? .info : .warn,
              "后台统计：\(Self.duration(duration))，心跳 \(stats.beats) 次（应约 \(expected) 次），最长间隔 \(Int(maxGap.rounded())) 秒，中断 \(gaps) 次 —— \(verdict)")
    }

    // MARK: Formatting

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return total >= 60 ? "\(total / 60) 分 \(total % 60) 秒" : "\(total) 秒"
    }

    static func ctxText(_ state: String) -> String {
        switch state {
        case "running": return "运行(running)"
        case "suspended": return "挂起(suspended)"
        case "interrupted": return "被中断(interrupted)"
        case "closed": return "已关闭"
        case "off": return "关"
        case "none": return "未创建"
        default: return state
        }
    }

    static func videoText(_ video: [String: Any]) -> String {
        let count = (video["count"] as? NSNumber)?.intValue ?? 0
        guard count > 0, let first = video["first"] as? [String: Any] else { return "无视频" }
        let paused = first["paused"] as? Bool ?? true
        let time = (first["t"] as? NSNumber)?.intValue ?? 0
        let total = (first["d"] as? NSNumber)?.intValue ?? 0
        let muted = first["muted"] as? Bool ?? false
        let rate = (first["rate"] as? NSNumber)?.doubleValue ?? 1
        var text = "视频 \(paused ? "暂停" : "播放") \(time)/\(total)s"
        if rate != 1 { text += " ×\(String(format: "%g", rate))" }
        if muted { text += " 静音" }
        if count > 1 { text += "（共 \(count) 个）" }
        return text
    }
}
