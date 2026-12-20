import SwiftUI
import UIKit

/// Build 14: creates the app model (and with it every account's WKWebView) exactly once, after
/// UIApplicationMain (gesture environment ready) and before SwiftUI evaluates any body. Build 13
/// let `UXSApp.body` be the first accessor of `AppModel.shared`; the model's initializer then
/// parked the web views in the window, which re-entered that body evaluation → recursive
/// dispatch_once → crash on launch.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        AppModel.bootstrap()
        return true
    }
}

@main
struct UXSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Not a stored property: AppModel is created by `AppDelegate` (`AppModel.bootstrap()`) before
    /// the scene builds its window content, so this only reads the existing instance.
    private var app: AppModel { AppModel.shared }
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Decide the first layer before the first frame, so the welcome page starts in its
        // 「欢迎回来」 intro phase instead of flashing its content first.
        //
        // Must NOT touch AppModel (or anything that creates a UIView) here: App.init runs inside
        // `App.main()` BEFORE UIApplicationMain (build 13). Runs are never restored across
        // launches, so `running` is always false at this point; RootView.onAppear calls launch
        // again (no-op).
        LayerModel.shared.launch(running: false)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                logInfo("应用进入后台\(app.isRunning ? "，任务仍在运行（依赖后台保活）" : "")")
                app.save()
                app.appDidEnterBackground()
                LayerModel.shared.didEnterBackground()
            case .active:
                app.appDidBecomeActive()
                app.refreshRunningState()
                // A run that became 运行中 while backgrounded gets its Live Activity now.
                RunActivityController.shared.applicationDidBecomeActive()
                // Idle and away for a while → welcome area; never while an account is 运行中.
                LayerModel.shared.didBecomeActive(running: app.anyRunning)
                // Back on a visible 课程 page (its web content may have been dropped meanwhile).
                app.webTabMaybeShown(layer: LayerModel.shared.layer)
            default:
                break
            }
        }
    }
}

/// Two layers: the 欢迎区 over the 工作区 (the tabs). The workspace is mounted from launch and
/// never removed, so switching layers never recreates sessions, web views, keep-alive, the Live
/// Activity or the chapter tracker, and keeps the selected tab and account. The welcome layer is
/// opaque and simply covers it.
struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let welcome = layer.layer == .welcome
        // The 课程 (web) tab gets no effects at all, not even during the transition. Only cheap
        // opacity / scale here: no blur on whole pages (build 8's animated page blur made every
        // switch render the full page offscreen).
        let effects = !reduceMotion && app.selectedTab != .course
        ZStack {
            // Build 16: one shared full-bleed background (the same ambient gradient, follows light /
            // dark) behind BOTH layers. While the welcome layer fades and the workspace scales
            // 0.96 → 1, the strips the scaled workspace does not cover (status bar / Dynamic Island
            // at the top, the home-indicator strip at the bottom) showed the hosting view's plain
            // system background — the white flash of build 15. Static (no drift), never hit-tested;
            // only the foreground layers cross-fade over it. Nothing on or around the 课程 web view
            // changes (it sits inside WorkspaceView, above this).
            AmbientBackground(animated: false)

            WorkspaceView()
                .scaleEffect(welcome && effects ? 0.96 : 1)
                .allowsHitTesting(!welcome)
                .accessibilityHidden(welcome)

            // Build 14: the welcome layer is mounted ONLY while it is in front (it fades out with
            // the layer animation, then leaves the hierarchy). Builds 8–13 kept it mounted, hidden
            // at opacity 0, for the whole session: its SwiftUI gestures (tap-to-skip on the intro,
            // buttons, card paging) are UIKit gesture recognizers on the ROOT hosting view, i.e. an
            // ancestor of the 课程 web view, so they took part in every touch on the page (suspect 3
            // of the 课程 tap crash; build 7 had no welcome layer). The workspace below stays
            // mounted and untouched, so web views, sessions and the selected tab are unaffected.
            if welcome {
                WelcomeView(active: true)
                    // Build 15: same fade + slight scale, and the welcome's own items (clock first)
                    // blur out / in with it (`WelcomeLayerTransition`; welcome content only).
                    .transition(WelcomeLayerTransition(motion: !reduceMotion))
                    .zIndex(1)
            }
        }
        .onAppear {
            LayerModel.shared.launch(running: app.anyRunning)
            // Build 14: the web stage enters the window one run-loop turn later, outside this
            // SwiftUI update (inserting into the window re-enters SwiftUI's update; see AppModel).
            DispatchQueue.main.async {
                MainActor.assumeIsolated { AppModel.shared.attachWebStage() }
            }
            app.webTabMaybeShown(layer: layer.layer)
            // Build 12: no launch pre-warm (build 11 selected every tab at launch, which mounted all
            // pages — with their keyboard toolbars and gesture recognizers — beside the 课程 web view
            // for the whole session; prime suspect in the build-11 tap crash on 课程). Pages are
            // built on first visit as in build 10; the new entrance does not need a pre-built page.
        }
        .onChange(of: layer.layer) { _, value in
            app.webTabMaybeShown(layer: value)
        }
        .onChange(of: app.selectedTab) { _, _ in
            app.webTabMaybeShown(layer: layer.layer)
        }
        .onChange(of: app.config.tabs.active) { _, _ in app.webTabMaybeShown(layer: layer.layer) }
    }
}

/// 工作区: the original tabs, unchanged behaviour.
struct WorkspaceView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        TabView(selection: $app.selectedTab) {
            CourseTabView()
                .tabItem { Label("课程", systemImage: "book") }
                .tag(AppTab.course)
            ProgressTabView()
                .tabItem { Label("进度", systemImage: "chart.bar") }
                .tag(AppTab.progress)
            AISettingsView()
                .tabItem { Label("AI 设置", systemImage: "sparkles") }
                .tag(AppTab.ai)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(AppTab.settings)
            LogView()
                .tabItem { Label("日志", systemImage: "doc.text") }
                .tag(AppTab.logs)
        }
        .overlay {
            if let session = app.activeSession {
                PromptLayer(session: session)
            }
        }
    }
}
