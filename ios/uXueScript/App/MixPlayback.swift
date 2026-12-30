import AVFoundation
import Foundation
import MediaPlayer

/// 1.2 (35) 「混音播放（实验）」 (default off, 设置 › 运行): while a task runs, the course video's audio is
/// played like a music app's 「允许与其他应用同时播放」 — the session stays `.playback` + `.mixWithOthers`, the
/// app publishes no Now Playing info and its remote commands (play / pause / skip) are disabled, so the
/// video should not show in the system media controls / Dynamic Island media and is not paused from there.
/// WebKit may set its own category when a video starts: route-change (category change), interruption and
/// media-services-reset notifications re-assert it (rate-limited, `MixPlaybackPolicy.Limiter`), plus a
/// 10 s check. Every call is `try?` / optional (no force unwraps), on the main actor; observers exist only
/// while active. With the switch off this never runs (`MixPlaybackPolicy.transition` → `.none`), so the
/// app behaves exactly as 1.2 (34). WebStage.swift (KeepAlive) is unchanged.
@MainActor
final class MixPlayback {
    static let shared = MixPlayback()

    private(set) var isActive = false
    private var observers: [NSObjectProtocol] = []
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private var limiter = MixPlaybackPolicy.Limiter()
    private var check: Task<Void, Never>?

    private init() {}

    func update(active: Bool) {
        switch MixPlaybackPolicy.transition(wasActive: isActive, nowActive: active) {
        case .none: return
        case .activate: activate()
        case .deactivate: deactivate()
        }
    }

    private func activate() {
        isActive = true
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MixPlayback.shared.reassert(reason: "音频线路或类别变化") }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MixPlayback.shared.reassert(reason: "音频中断") }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MixPlayback.shared.reassert(reason: "系统媒体服务重置") }
        })
        disableRemoteCommands()
        reassert(reason: "开始运行")
        KeepAlive.shared.mixPlaybackChanged(active: true)
        check = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(MixPlaybackPolicy.checkInterval * 1_000_000_000))
                guard let self, !Task.isCancelled, self.isActive else { return }
                self.reassert(reason: nil)
            }
        }
        AppLog.shared.log(.info, "混音播放（实验）已开启：视频声音与其他应用混合，不进入系统正在播放", target: "keepalive")
    }

    private func deactivate() {
        isActive = false
        check?.cancel()
        check = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        restoreRemoteCommands()
        KeepAlive.shared.mixPlaybackChanged(active: false)
        AppLog.shared.log(.info, "混音播放（实验）已关闭", target: "keepalive")
    }

    /// Puts the session back to `.playback` + `.mixWithOthers` if it drifted, and clears Now Playing.
    private func reassert(reason: String?) {
        guard isActive else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        let session = AVAudioSession.sharedInstance()
        let mixes = session.categoryOptions.contains(.mixWithOthers)
        guard MixPlaybackPolicy.needsReassert(active: isActive, category: session.category.rawValue, mixesWithOthers: mixes) else { return }
        guard limiter.allow(at: Date()) else { return }
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            if let reason { logDebug("混音播放：\(reason)，已恢复与其他应用混合播放") }
        } catch {
            logWarn("混音播放：恢复音频类别失败：\(error.localizedDescription)")
        }
    }

    private var commands: [MPRemoteCommand] {
        let center = MPRemoteCommandCenter.shared()
        return [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.stopCommand,
                center.nextTrackCommand, center.previousTrackCommand, center.skipForwardCommand,
                center.skipBackwardCommand, center.changePlaybackPositionCommand]
    }

    private func disableRemoteCommands() {
        for command in commands {
            // A handler that refuses, so a stray command can never pause the video.
            let target = command.addTarget { _ in .commandFailed }
            commandTargets.append((command, target))
            command.isEnabled = false
        }
    }

    private func restoreRemoteCommands() {
        for (command, target) in commandTargets {
            command.removeTarget(target)
            command.isEnabled = true
        }
        commandTargets.removeAll()
    }
}
