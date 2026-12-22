#if DEBUG
import SwiftUI
import UIKit

/// SIMULATOR PROBE ONLY (branch ios-probe-b30, Debug, env UXS_SMOKE=probe; never shipped).
/// Bisects the 设置 frame cost of build 30: for each configuration it opens 进度 (light page) and
/// 设置, then measures 「open」 (first 2 s), 「idle」 (3 s, nothing touched) and 「scroll」 (scripted
/// scroll, 3 s) with FrameProbe. Results → Documents/smoke.txt.
@MainActor
enum ProbeHooks {
    static func say(_ s: String) {
        let line = "SMOKE \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime)) \(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("smoke.txt") else { return }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    static func wait(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1_000_000_000)) }

    struct Variant { let name: String; let apply: (inout FeaturesConfig, inout WelcomeConfig) -> Void }

    static func start(app: AppModel) {
        guard ProcessInfo.processInfo.environment["UXS_SMOKE"] == "probe" else { return }
        if let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("smoke.txt") { try? FileManager.default.removeItem(at: url) }
        say("probe launch build=\(AppInfo.build) display=\(AppInfo.displayVersion)")
        let baseF = app.config.features
        let baseW = app.config.welcome
        let variants: [Variant] = [
            Variant(name: "b30-defaults") { _, _ in },
            Variant(name: "b30-noLivelyText") { f, _ in f.livelyText = false },
            Variant(name: "b30-noListCascade") { f, _ in f.listCascade = false },
            Variant(name: "b30-noElastic") { f, _ in f.elasticScroll = false },
            Variant(name: "b30-noTabBlur") { f, _ in f.tabBlur = false },
            Variant(name: "b30-noBackgroundFlow") { _, w in w.backgroundFlow = false },
            Variant(name: "b30-noEntrance") { _, w in w.pageAnimations = false },
            Variant(name: "b30-allMotionOff") { f, w in
                for e in FeatureCatalog.entries where e.isMotion { f[keyPath: e.key] = false }
                w.backgroundFlow = false; w.pageAnimations = false
            },
            Variant(name: "b30-defaults-again") { _, _ in },
        ]
        Task { @MainActor in
            await wait(5)
            DisclaimerGate.shared.agree()
            await wait(2)
            LayerModel.shared.enterWorkspace()
            await wait(2)
            FrameProbe.shared.begin()
            for v in variants {
                var f = baseF, w = baseW
                v.apply(&f, &w)
                app.setFeatures(f)
                app.setWelcome(w)
                app.selectedTab = .progress
                await wait(2.5)
                FrameProbe.shared.begin(); await wait(3)
                say(FrameProbe.shared.report("\(v.name) progress idle"))
                FrameProbe.shared.begin(); FrameProbe.shared.scroll(frames: 150); await wait(3)
                say(FrameProbe.shared.report("\(v.name) progress scroll"))
                FrameProbe.shared.begin()
                app.selectedTab = .settings
                await wait(2)
                say(FrameProbe.shared.report("\(v.name) settings open"))
                let c = SmokeHooksWindow.viewCount()
                say("PROBE \(v.name) settings uiviews=\(c.views) layers=\(c.layers)")
                FrameProbe.shared.begin(); await wait(3)
                say(FrameProbe.shared.report("\(v.name) settings idle"))
                FrameProbe.shared.begin(); FrameProbe.shared.scroll(frames: 150); await wait(3)
                say(FrameProbe.shared.report("\(v.name) settings scroll"))
            }
            app.setFeatures(baseF); app.setWelcome(baseW)
            say("PROBE done")
        }
    }
}
#endif
