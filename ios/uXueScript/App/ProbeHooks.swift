#if DEBUG
import SwiftUI
import UIKit

/// SIMULATOR PROBE ONLY (branch ios-smoke-b31, Debug, env UXS_SMOKE=probe; never shipped).
/// Same measurement as the b30 probe (branch ios-probe-b30): 进度 (light page) vs 设置 — here the root
/// list and every sub-page — 「open」 (first 2 s), 「idle」 (3 s) and 「scroll」 (scripted 2.5 s scroll),
/// with default switches and with 「全部动画」 off. Results → Documents/smoke.txt.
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

    static func measure(_ label: String, counts: Bool = true) async {
        FrameProbe.shared.begin()
        await wait(2)
        say(FrameProbe.shared.report("\(label) open"))
        if counts {
            let c = SmokeHooksWindow.viewCount()
            say("PROBE \(label) uiviews=\(c.views) layers=\(c.layers)")
        }
        FrameProbe.shared.begin(); await wait(3)
        say(FrameProbe.shared.report("\(label) idle"))
        FrameProbe.shared.begin(); FrameProbe.shared.scroll(frames: 150); await wait(3)
        say(FrameProbe.shared.report("\(label) scroll"))
    }

    static func start(app: AppModel) {
        guard ProcessInfo.processInfo.environment["UXS_SMOKE"] == "probe" else { return }
        if let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("smoke.txt") { try? FileManager.default.removeItem(at: url) }
        say("probe launch build=\(AppInfo.build) display=\(AppInfo.displayVersion)")
        let base = app.config.features
        Task { @MainActor in
            await wait(5)
            DisclaimerGate.shared.agree()
            await wait(2)
            LayerModel.shared.enterWorkspace()
            await wait(2)
            FrameProbe.shared.begin()
            for (variant, master) in [("b31-defaults", true), ("b31-allMotionOff", false), ("b31-defaults-again", true)] {
                var f = base
                f.allMotion = master
                app.setFeatures(f)
                app.selectedTab = .progress
                await wait(2.5)
                FrameProbe.shared.begin(); await wait(3)
                say(FrameProbe.shared.report("\(variant) progress idle"))
                FrameProbe.shared.begin(); FrameProbe.shared.scroll(frames: 150); await wait(3)
                say(FrameProbe.shared.report("\(variant) progress scroll"))
                SettingsNavigation.shared.path = []
                app.selectedTab = .settings
                await measure("\(variant) settings root")
                let pages: [SettingsPage] = variant == "b31-defaults" ? SettingsPage.allCases : [.motion, .run]
                for page in pages {
                    SettingsNavigation.shared.path = [page]
                    await measure("\(variant) settings \(page.rawValue)")
                    SettingsNavigation.shared.path = []
                    await wait(1)
                }
            }
            app.setFeatures(base)
            say("PROBE done")
        }
    }
}
#endif
