import Foundation
import WebKit

/// 1.2 (35) 「视频实时进度」: the video each account's course page plays right now, for the Live Activity
/// and the 进度 tab. Two native sources, both read-only:
/// * the keep-alive heartbeat (Bridge/Shim.swift `mediaSummary`, every 10 s, read from its log line —
///   unchanged since 1.2 Beta (30));
/// * `VideoProbe`: every 3 s while a course run is live, the app evaluates `LiveVideo.probeScript` in the
///   account's page (reads currentTime / duration / paused / playbackRate; changes nothing).
/// Between readings the position is estimated from the rate (`LiveVideo.estimatedPosition`).
@MainActor
final class LiveVideoBoard: ObservableObject {
    static let shared = LiveVideoBoard()

    @Published private(set) var videos: [UUID: LiveVideo] = [:]

    private init() {}

    /// Stores a reading if it is newer than the one held (heartbeat and probe may arrive out of order).
    func note(_ id: UUID, _ video: LiveVideo?) {
        guard let video else {
            if videos[id] != nil { videos[id] = nil }
            return
        }
        let merged = LiveVideo.newer(videos[id], video)
        if merged != videos[id] { videos[id] = merged }
    }

    func clear(_ id: UUID) {
        if videos[id] != nil { videos[id] = nil }
    }
}

/// Reads the playing video of one account's page (main frame + same-origin frames).
@MainActor
enum VideoProbe {
    static let interval: TimeInterval = 3

    static func read(_ webView: WKWebView, completion: @escaping @MainActor (LiveVideo?) -> Void) {
        webView.evaluateJavaScript(LiveVideo.probeScript) { result, _ in
            let json = result as? String
            let video = LiveVideo.parseProbe(json, at: Date())
            MainActor.assumeIsolated { completion(video) }
        }
    }
}
