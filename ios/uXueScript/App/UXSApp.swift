import SwiftUI

@main
struct UXSApp: App {
    @StateObject private var app = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Decide the first layer before the first frame, so the welcome page starts in its
        // 「欢迎回来」 intro phase instead of flashing its content first.
        LayerModel.shared.launch(running: AppModel.shared.anyRunning)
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
            app.webTabMaybeShown(layer: layer.layer)
            prewarmPages()
        }
        .onChange(of: layer.layer) { _, value in app.webTabMaybeShown(layer: value) }
        .onChange(of: app.selectedTab) { _, _ in app.webTabMaybeShown(layer: layer.layer) }
        .onChange(of: app.config.tabs.active) { _, _ in app.webTabMaybeShown(layer: layer.layer) }
    }
}

extension RootView {
    /// While the welcome area (its 「欢迎回来」 intro) covers the workspace, select each non-web tab
    /// once without animation so its page is built and laid out before the user first enters it
    /// (a page built during its own entrance animation glitched the first time in build 10). Ends
    /// back on the tab that was selected, so the 课程 launch preload and its blank check behave as
    /// in build 10 (the web views stay parked in the window meanwhile). Stops as soon as the
    /// welcome area is left; does nothing when the app launched straight into the workspace.
    fileprivate func prewarmPages() {
        guard LayerModel.shared.layer == .welcome else { return }
        let model = app
        let original = model.selectedTab
        let tabs: [AppTab] = [.progress, .ai, .settings, .logs].filter { $0 != original } + [original]
        let start = 0.25, step = 0.08
        for (index, tab) in tabs.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + start + Double(index) * step) {
                guard LayerModel.shared.layer == .welcome, model.selectedTab != tab else { return }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { model.selectedTab = tab }
            }
        }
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
