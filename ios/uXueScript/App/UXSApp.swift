import SwiftUI

@main
struct UXSApp: App {
    /// Not a stored property (build 13): the model — and with it every account's WKWebView — is
    /// first created when the scene builds its window content, which UIKit does after
    /// UIApplicationMain has set up the gesture environment. AppModel.shared lives for the whole
    /// process, so nothing here needs SwiftUI to own or observe it.
    private var app: AppModel { AppModel.shared }
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Decide the first layer before the first frame, so the welcome page starts in its
        // 「欢迎回来」 intro phase instead of flashing its content first.
        //
        // Build 13: must NOT touch AppModel (or anything that creates a UIView) here. App.init runs
        // inside `App.main()` BEFORE UIApplicationMain, i.e. before UIKit's gesture environment
        // exists. Builds 9–12 created every account's WKWebView here (via AppModel.shared), so the
        // web views' built-in gesture recognizers (WKScrollView's) were registered with a nil
        // gesture environment / delayed-touch dispatcher; with the iOS 26 deployment target
        // (build 11+) the first touch UIKit delays on the loaded, scrollable page then inserted
        // nil → NSInvalidArgumentException in -[UIGestureRecognizer _delayTouchesForEvent:inPhase:].
        // Runs are never restored across launches, so `running` is always false at this point
        // (AppModel.anyRunning starts false); RootView.onAppear calls launch again (no-op).
        // AppModel.shared is first created inside the WindowGroup content, once UIKit is up.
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
            WorkspaceView()
                .scaleEffect(welcome && effects ? 0.96 : 1)
                .allowsHitTesting(!welcome)
                .accessibilityHidden(welcome)

            WelcomeView(active: welcome)
                .opacity(welcome ? 1 : 0)
                .scaleEffect(welcome || reduceMotion ? 1 : 1.04)
                .allowsHitTesting(welcome)
                .accessibilityHidden(!welcome)
        }
        .onAppear {
            LayerModel.shared.launch(running: app.anyRunning)
            KeyboardDismissTap.shared.install()
            updateKeyboardTap()
            app.webTabMaybeShown(layer: layer.layer)
            // Build 12: no launch pre-warm (build 11 selected every tab at launch, which mounted all
            // pages — with their keyboard toolbars and gesture recognizers — beside the 课程 web view
            // for the whole session; prime suspect in the build-11 tap crash on 课程). Pages are
            // built on first visit as in build 10; the new entrance does not need a pre-built page.
        }
        .onChange(of: layer.layer) { _, value in
            app.webTabMaybeShown(layer: value)
            updateKeyboardTap()
        }
        .onChange(of: app.selectedTab) { _, _ in
            app.webTabMaybeShown(layer: layer.layer)
            updateKeyboardTap()
        }
        .onChange(of: app.config.tabs.active) { _, _ in app.webTabMaybeShown(layer: layer.layer) }
    }
}

extension RootView {
    /// The window's tap-to-dismiss-keyboard recognizer is enabled only on the native pages.
    fileprivate func updateKeyboardTap() {
        KeyboardDismissTap.shared.setEnabled(layer.layer == .workspace && app.selectedTab != .course)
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
        .minimizingTabBar()
        .overlay {
            if let session = app.activeSession {
                PromptLayer(session: session)
            }
        }
    }
}
