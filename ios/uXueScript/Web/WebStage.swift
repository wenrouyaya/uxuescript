import SwiftUI
import UIKit
import WebKit
import AVFoundation
import MediaPlayer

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

    let container: UIView = {
        let view = UIView()
        view.backgroundColor = .webStageBackground
        view.clipsToBounds = true
        return view
    }()

    private weak var host: UIView?

    func sync(order: [UUID], active: UUID, sessions: [UUID: AccountSession]) {
        for view in container.subviews where view is WKWebView {
            if !sessions.values.contains(where: { $0.webView === view }) {
                view.removeFromSuperview()
            }
        }
        for id in order {
            guard let webView = sessions[id]?.webView else { continue }
            if webView.superview !== container {
                webView.frame = container.bounds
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
        container.frame = host.bounds
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(container)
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
        container.frame = CGRect(origin: .zero, size: size == .zero ? window.bounds.size : size)
        container.autoresizingMask = []
        window.insertSubview(container, at: 0)
    }

    static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    }
}

final class WebStageHostView: UIView {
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
/// AVAudioPlayer on a real playback audio session. 1.7.7 (83): behaves like a music app instead of a
/// muted loop — non-zero output volume, Now Playing / control-center play-pause, background re-assert,
/// automatic recovery after interruption or session changes, and real state pushed to the Live Activity.
@MainActor
final class KeepAlive {
    static let shared = KeepAlive()

    struct AudioNotice: Equatable {
        var alert: String?
        var compact: String?
        var needsForeground = false
    }

    private(set) var player: AVAudioPlayer?
    private(set) var wanted = false
    private(set) var interrupted = false
    private(set) var userPaused = false
    private(set) var notice = AudioNotice()

    private var observers: [NSObjectProtocol] = []
    private var watchdog: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var noticeToken = 0
    private var fastRetryCount = 0
    private var commandTargets: [(MPRemoteCommand, Any)] = []

    private init() {
        setupRemoteCommands()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { note in
            MainActor.assumeIsolated { KeepAlive.shared.handleInterruption(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                            object: nil, queue: .main) { note in
            MainActor.assumeIsolated { KeepAlive.shared.handleRouteChange(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                            object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAlive.shared.handleMediaServicesReset() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                            object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAlive.shared.handleDidEnterBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                            object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAlive.shared.foregroundBecameActive() }
        })
    }

    /// Whether the background audio session is really alive right now.
    var isHolding: Bool {
        guard wanted, !interrupted, !userPaused, let player, player.isPlaying else { return false }
        return sessionMatches()
    }

    var statusText: String {
        if !wanted { return "关" }
        if interrupted { return "被系统中断" }
        if userPaused { return "已暂停" }
        if notice.needsForeground { return "已断开" }
        if let player, player.isPlaying { return "播放中" }
        return "已停止"
    }

    func setActive(_ active: Bool) {
        if active == wanted {
            if active, !isHolding, !interrupted, !userPaused {
                recover(reason: "运行中复核")
            }
            return
        }
        wanted = active
        if active {
            interrupted = false
            userPaused = false
            fastRetryCount = 0
            noticeToken += 1
            notice = AudioNotice()
            startWatchdog()
            AppLog.shared.log(.info, "后台保活启动：标准后台音频会话", target: "keepalive")
            recover(reason: "开始后台保活")
        } else {
            watchdog?.cancel()
            watchdog = nil
            retryTask?.cancel()
            retryTask = nil
            noticeToken += 1
            player?.stop()
            player = nil
            notice = AudioNotice()
            RunActivityController.shared.setBackgroundAudioNotice(alert: nil, compact: nil, needsForeground: false)
            updateNowPlaying()
            configureRemoteCommands()
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            AppLog.shared.log(.info, "后台保活已关闭", target: "keepalive")
        }
    }

    /// Called by MixPlayback when the experimental mixing switch changes ownership of the audio session.
    func mixPlaybackChanged(active: Bool) {
        guard wanted else {
            updateNowPlaying()
            configureRemoteCommands()
            return
        }
        recover(reason: active ? "混音播放开启" : "混音播放关闭")
        updateNowPlaying()
        configureRemoteCommands()
        if !active { kickPageKeepAlive() }
    }

    func foregroundBecameActive() {
        guard wanted else { return }
        if userPaused {
            updateNotice(AudioNotice(alert: LiveAudioNotice.paused, compact: LiveAudioNotice.pausedCompact),
                         message: "回到前台：后台音频由控制中心暂停，实时活动保持提示", warning: false)
            return
        }
        if interrupted {
            updateNotice(AudioNotice(alert: LiveAudioNotice.interrupted, compact: LiveAudioNotice.interruptedCompact))
            return
        }
        recover(reason: "回到前台")
        kickPageKeepAlive()
    }

    // MARK: Recovery

    private func recover(reason: String) {
        guard wanted, !interrupted, !userPaused else { return }
        retryTask?.cancel()
        retryTask = nil
        if attemptPlay(reason: reason) {
            fastRetryCount = 0
            let hadIssue = notice.alert != nil || notice.needsForeground
            if hadIssue {
                showRecoveredNotice(reason: reason)
            } else {
                updateNotice(AudioNotice())
                updateNowPlaying()
                configureRemoteCommands()
            }
            return
        }
        fastRetryCount += 1
        if fastRetryCount <= 3 {
            updateNotice(AudioNotice(alert: LiveAudioNotice.recovering, compact: LiveAudioNotice.recoveringCompact),
                         message: "\(reason)：后台音频中断，正在恢复 ", warning: true)
            let delay = 0.5 * Double(fastRetryCount)
            retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled, self.wanted else { return }
                self.retryTask = nil
                self.recover(reason: "自动恢复重试")
            }
        } else {
            reportFailure(reason: reason)
        }
        updateNowPlaying()
        configureRemoteCommands()
    }

    private func reportFailure(reason: String) {
        let inBackground = UIApplication.shared.applicationState == .background
        let alert = inBackground ? LiveAudioNotice.failed : LiveAudioNotice.failedActive
        let compact = inBackground ? LiveAudioNotice.failedCompact : LiveAudioNotice.failedActiveCompact
        updateNotice(AudioNotice(alert: alert, compact: compact, needsForeground: true),
                     message: "\(reason)：后台音频恢复失败，实时活动提示用户回到前台继续 ", warning: true)
    }

    private func showRecoveredNotice(reason: String) {
        let token = updateNotice(AudioNotice(alert: LiveAudioNotice.recovered,
                                             compact: LiveAudioNotice.recoveredCompact),
                                 message: "\(reason)：后台音频已恢复，实时活动已同步")
        guard token != 0 else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.noticeToken == token, self.wanted, self.isHolding else { return }
            self.updateNotice(AudioNotice())
        }
    }

    /// One real play attempt. Returns true only when the session is active and the player is playing.
    private func attemptPlay(reason: String) -> Bool {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = MixPlayback.shared.isActive ? [.mixWithOthers] : []
        do {
            if session.category != .playback || session.mode != .default || session.categoryOptions != options {
                try session.setCategory(.playback, mode: .default, options: options)
            }
            try session.setActive(true)
            if let player, player.isPlaying { return true }
            if let player {
                player.prepareToPlay()
                if player.play() && player.isPlaying { return true }
                player.stop()
                self.player = nil
            }
            let player = try AVAudioPlayer(data: Self.silentWAV())
            player.numberOfLoops = -1
            // Silent PCM with full output volume: volume 0 let iOS treat the loop as muted and pause it
            // on background entry, which then took the course video down with it.
            player.volume = 1.0
            player.prepareToPlay()
            guard player.play(), player.isPlaying else {
                AppLog.shared.log(.debug, "后台保活播放器未启动（\(reason)）", target: "keepalive")
                return false
            }
            self.player = player
            return true
        } catch {
            AppLog.shared.log(.debug, "后台保活音频会话失败（\(reason)）：\(error.localizedDescription)", target: "keepalive")
            return false
        }
    }

    private func sessionMatches() -> Bool {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = MixPlayback.shared.isActive ? [.mixWithOthers] : []
        return session.category == .playback && session.mode == .default && session.categoryOptions == options
    }

    private func handleDidEnterBackground() {
        guard wanted else { return }
        recover(reason: "应用进入后台")
        updateNowPlaying()
        configureRemoteCommands()
        kickPageKeepAlive()
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            guard wanted else { return }
            interrupted = true
            retryTask?.cancel()
            retryTask = nil
            fastRetryCount = 0
            updateNotice(AudioNotice(alert: LiveAudioNotice.interrupted,
                                     compact: LiveAudioNotice.interruptedCompact),
                         message: "音频被系统中断，等待中断结束后自动恢复", warning: true)
            updateNowPlaying()
        case .ended:
            guard wanted else { return }
            interrupted = false
            recover(reason: "音频中断结束")
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard wanted else { return }
        if !interrupted, !userPaused, !isHolding {
            recover(reason: "音频线路变化")
        }
        updateNowPlaying()
        configureRemoteCommands()
        kickPageKeepAlive()
    }

    private func handleMediaServicesReset() {
        guard wanted else { return }
        player?.stop()
        player = nil
        recover(reason: "系统媒体服务重置")
    }

    // MARK: Watchdog

    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, !Task.isCancelled, self.wanted else { return }
                if self.interrupted || self.userPaused { continue }
                self.updateNowPlaying()
                if self.isHolding { continue }
                if self.fastRetryCount > 3 || self.notice.needsForeground {
                    if self.attemptPlay(reason: "后台守护重试") {
                        self.fastRetryCount = 0
                        self.showRecoveredNotice(reason: "后台守护重试")
                        self.kickPageKeepAlive()
                    } else {
                        self.updateNowPlaying()
                    }
                } else {
                    self.recover(reason: "后台守护发现播放器停止")
                }
            }
        }
    }

    // MARK: Control Center / Now Playing

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let play = center.playCommand.addTarget { _ in
            Task { @MainActor in KeepAlive.shared.handleRemotePlay() }
            return .success
        }
        let pause = center.pauseCommand.addTarget { _ in
            Task { @MainActor in KeepAlive.shared.handleRemotePause() }
            return .success
        }
        let toggle = center.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in KeepAlive.shared.handleRemoteToggle() }
            return .success
        }
        commandTargets.append((center.playCommand, play))
        commandTargets.append((center.pauseCommand, pause))
        commandTargets.append((center.togglePlayPauseCommand, toggle))
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        if MixPlayback.shared.isActive { return }
        let active = wanted
        center.playCommand.isEnabled = active
        center.pauseCommand.isEnabled = active
        center.togglePlayPauseCommand.isEnabled = active
        let unused: [MPRemoteCommand] = [center.stopCommand, center.nextTrackCommand,
                                         center.previousTrackCommand, center.skipForwardCommand,
                                         center.skipBackwardCommand, center.changePlaybackPositionCommand]
        for command in unused { command.isEnabled = false }
    }

    private func updateNowPlaying() {
        let infoCenter = MPNowPlayingInfoCenter.default()
        if MixPlayback.shared.isActive { return }
        guard wanted else {
            infoCenter.nowPlayingInfo = nil
            return
        }
        let playing = player?.isPlaying == true && !userPaused && !interrupted
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: "uXueScript",
            MPMediaItemPropertyArtist: "后台保活",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
        infoCenter.nowPlayingInfo = info
    }

    private func handleRemotePlay() {
        guard wanted else { return }
        userPaused = false
        interrupted = false
        recover(reason: "控制中心播放")
        kickPageKeepAlive()
    }

    private func handleRemotePause() {
        guard wanted else { return }
        userPaused = true
        retryTask?.cancel()
        retryTask = nil
        fastRetryCount = 0
        player?.pause()
        updateNotice(AudioNotice(alert: LiveAudioNotice.paused, compact: LiveAudioNotice.pausedCompact),
                     message: "控制中心暂停后台音频，实时活动已同步")
        updateNowPlaying()
    }

    private func handleRemoteToggle() {
        if userPaused { handleRemotePlay() } else { handleRemotePause() }
    }

    // MARK: Live Activity bridge

    @discardableResult
    private func updateNotice(_ next: AudioNotice, message: String? = nil, warning: Bool = false) -> Int {
        guard next != notice else { return noticeToken }
        notice = next
        noticeToken += 1
        if let message {
            AppLog.shared.log(warning ? .warn : .info, message, target: "keepalive")
        }
        RunActivityController.shared.setBackgroundAudioNotice(alert: next.alert, compact: next.compact,
                                                             needsForeground: next.needsForeground)
        return noticeToken
    }

    private func kickPageKeepAlive() {
        AppModel.shared.kickPageKeepAlive()
    }

    /// 8 kHz mono 16-bit silent PCM, one second loop (zero samples; output volume stays 1.0).
    private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 8_000
        let samples = 8_000
        let dataSize = UInt32(samples * 2)
        var data = Data()
        func le32(_ value: UInt32) {
            data.append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
                                     UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)])
        }
        func le16(_ value: UInt16) {
            data.append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
        }
        data.append(contentsOf: Array("RIFF".utf8)); le32(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); le32(16)
        le16(1); le16(1); le32(sampleRate); le32(sampleRate * 2); le16(2); le16(16)
        data.append(contentsOf: Array("data".utf8)); le32(dataSize)
        data.append(Data(count: samples * 2))
        return data
    }
}
