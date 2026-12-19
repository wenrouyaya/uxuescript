import SwiftUI
import UIKit
import WebKit
import AVFoundation

extension UIColor {
    /// Behind the course pages before they paint: the desktop's light grey (#F2F4F7) in light mode,
    /// the grouped system background in dark mode (no white flash). Pages themselves are not recoloured.
    static var webStageBackground: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.systemGroupedBackground.resolvedColor(with: traits)
            }
            return UIColor(red: 242 / 255, green: 244 / 255, blue: 247 / 255, alpha: 1)
        }
    }
}

/// Holds every account's WKWebView in one container that always stays in the window.
/// WebKit throttles or suspends pages whose view is hidden or out of a window, which would
/// stall background accounts (the desktop disables background throttling). Inactive accounts
/// therefore sit behind the active one instead of being hidden, and when the 课程 tab is not on
/// screen the whole stage is parked at the back of the key window instead of being detached.
@MainActor
final class WebStage {
    static let shared = WebStage()

    /// Provisional size until the stage is laid out in the window (never zero: a page that starts
    /// loading in a zero-sized web view computes its layout for that size).
    nonisolated static let provisionalSize = CGSize(width: 390, height: 844)

    let container: UIView = {
        let view = UIView(frame: CGRect(origin: .zero, size: WebStage.provisionalSize))
        view.backgroundColor = .webStageBackground
        view.clipsToBounds = true
        return view
    }()

    private weak var host: UIView?
    private var windowWaiters: [(CGSize) -> Void] = []

    /// Runs `action` once the stage is in a window and has a real size (now, if it already is).
    func whenInWindow(_ action: @escaping (CGSize) -> Void) {
        windowWaiters.append(action)
        flushWindowWaiters()
    }

    private func flushWindowWaiters() {
        guard !windowWaiters.isEmpty else { return }
        // Next run-loop turn: the host has been laid out by then.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.container.window != nil, !self.container.bounds.isEmpty else { return }
                let waiters = self.windowWaiters
                self.windowWaiters = []
                for waiter in waiters { waiter(self.container.bounds.size) }
            }
        }
    }

    func sync(order: [UUID], active: UUID, sessions: [UUID: AccountSession]) {
        for view in container.subviews where view is WKWebView {
            if !sessions.values.contains(where: { $0.webView === view }) {
                view.removeFromSuperview()
            }
        }
        for id in order {
            guard let webView = sessions[id]?.webView else { continue }
            if webView.superview !== container {
                webView.frame = container.bounds.isEmpty ? CGRect(origin: .zero, size: Self.provisionalSize) : container.bounds
                webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                container.addSubview(webView)
            }
            webView.isHidden = false
        }
        if let activeView = sessions[active]?.webView {
            container.bringSubviewToFront(activeView)
        }
        if container.superview == nil { park() }
    }

    func attach(to host: UIView) {
        self.host = host
        container.removeFromSuperview()
        // The host is often still zero-sized when it enters the window; keep the current size
        // until its first layout (`layoutHost`) instead of shrinking the pages to nothing.
        if !host.bounds.isEmpty { container.frame = host.bounds }
        container.autoresizingMask = []
        host.addSubview(container)
        flushWindowWaiters()
    }

    func layoutHost(_ host: UIView) {
        guard self.host === host, container.superview === host, !host.bounds.isEmpty else { return }
        if container.frame != host.bounds { container.frame = host.bounds }
        flushWindowWaiters()
    }

    func detach(from host: UIView) {
        guard self.host === host else { return }
        self.host = nil
        park()
    }

    /// Keep the views in a window (behind all content) while the course tab is not shown.
    func park() {
        guard let window = Self.keyWindow() else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.container.window == nil, self.host == nil else { return }
                if Self.keyWindow() != nil { self.park() }
            }
            return
        }
        if container.superview === window { return }
        let size = container.bounds.size
        container.removeFromSuperview()
        container.frame = CGRect(origin: .zero, size: size.width < 1 || size.height < 1 ? window.bounds.size : size)
        container.autoresizingMask = []
        window.insertSubview(container, at: 0)
        flushWindowWaiters()
    }

    static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    }
}

final class WebStageHostView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        MainActor.assumeIsolated { WebStage.shared.layoutHost(self) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        MainActor.assumeIsolated {
            if window != nil {
                WebStage.shared.attach(to: self)
            } else {
                WebStage.shared.detach(from: self)
            }
        }
    }
}

struct WebStageView: UIViewRepresentable {
    func makeUIView(context: Context) -> WebStageHostView {
        let view = WebStageHostView()
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: WebStageHostView, context: Context) {}
}

/// Keeps the process alive in the background while a course or solve runs: a silent looping
/// AVAudioPlayer in the `.playback` category (mixed with others) plus UIBackgroundModes=audio.
/// iOS may still suspend WebKit's content process; see NOTES.md.
@MainActor
final class KeepAlive {
    static let shared = KeepAlive()
    private(set) var player: AVAudioPlayer?
    private(set) var wanted = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        // A phone call, Siri or an alarm interrupts the session and stops the player; without a
        // restart the process would quietly lose its background keep-alive. A media-services reset
        // invalidates the player outright. Each of these may also have suspended the pages'
        // AudioContexts (page keep-alive), so those are resumed as well.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let type = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            MainActor.assumeIsolated {
                if type == .ended {
                    KeepAlive.shared.restart(reason: "音频中断结束")
                    AppModel.shared.kickPageKeepAlive()
                } else if type == .began {
                    AppLog.shared.log(.warn, "音频会话被中断（来电 / Siri / 闹钟 / 其他应用）", target: "keepalive")
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            MainActor.assumeIsolated {
                // Category changes (WebKit adjusting the session) are frequent and harmless.
                guard reason != .categoryChange else { return }
                if KeepAlive.shared.wanted, KeepAlive.shared.player?.isPlaying != true {
                    KeepAlive.shared.restart(reason: "音频线路变化")
                }
                AppModel.shared.kickPageKeepAlive()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                KeepAlive.shared.restart(reason: "系统媒体服务重置")
                AppModel.shared.kickPageKeepAlive()
            }
        })
    }

    /// For the heartbeat log line.
    var statusText: String {
        guard wanted else { return "关" }
        return player?.isPlaying == true ? "播放中" : "已停止"
    }

    private func restart(reason: String) {
        guard wanted else { return }
        player?.stop()
        player = nil
        AppLog.shared.log(.info, "\(reason)，重新开启后台保活", target: "keepalive")
        setActive(true)
    }

    func setActive(_ active: Bool) {
        wanted = active
        if active {
            if let player {
                if player.isPlaying { return }
                // Stopped by an interruption we did not see end; start it again.
                self.player = nil
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
                let player = try AVAudioPlayer(data: Self.silentWAV())
                player.numberOfLoops = -1
                player.volume = 0
                player.prepareToPlay()
                player.play()
                self.player = player
                logDebug("后台保活已开启")
            } catch {
                logWarn("后台保活开启失败: \(error.localizedDescription)")
            }
        } else if let player {
            player.stop()
            self.player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            logDebug("后台保活已关闭")
        }
    }

    /// One second of 8 kHz mono 16-bit silence.
    private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 8000
        let samples = Int(sampleRate)
        let dataSize = UInt32(samples * 2)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(sampleRate)
        append(sampleRate * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
