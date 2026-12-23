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
                // Build 20: 随时间 / 每日轮换 may have moved on while the app was away.
                ThemeStore.shared.refresh()
                // Build 22: no layer fade can still be running; never leave the flow held.
                BackgroundFlow.shared.sceneBecameActive()
                app.refreshRunningState()
                // A run that became 运行中 while backgrounded gets its Live Activity now.
                RunActivityController.shared.applicationDidBecomeActive()
                // Idle and away for a while → welcome area; never while an account is 运行中.
                // 1.2 Beta (30): 「回到前台时显示欢迎」 (设置 › 欢迎区与外观, default 3 分钟).
                LayerModel.shared.didBecomeActive(running: app.anyRunning,
                                                  threshold: app.config.welcome.welcomeReturn.seconds)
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
    /// Build 25: the forced 《免责声明与隐私政策》 read (shown above both layers until agreed).
    @ObservedObject private var disclaimer = DisclaimerGate.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !app.config.features.animates(reduceMotion: systemReduceMotion) }
    /// Build 19: the system colour scheme, handed down as `systemDark`. Build 20: nothing in the app
    /// sets a colour scheme any more, so this is always the system's; it feeds `ThemeStore`.
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let welcome = layer.layer == .welcome
        ZStack {
            // Build 16: one shared full-bleed background (the same ambient gradient, follows light /
            // dark) behind BOTH layers, static (no drift), never hit-tested. Nothing on or around the
            // 课程 web view changes (it sits inside WorkspaceView, above this).
            AmbientBackground(animated: false)

            // Build 17: the workspace no longer scales (0.96 → 1) during the cross-fade. Scaling the
            // whole TabView (tab bar glass, the page's glass cards, its own entrance running at the
            // same time) re-rendered the full workspace every frame of the fade; it now stays still
            // and only the welcome layer (the foreground) fades + scales. Without the scale there
            // are no uncovered strips at the top / bottom either.
            WorkspaceView()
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
                    // Build 18: palette accent (the welcome is a sibling of the workspace, not an
                    // ancestor of the 课程 web view).
                    .paletteTint()
                    // Build 15: fade + slight scale. Build 17: only the big clock (a small flattened
                    // text layer) still blurs with it; no blur on the glass items, and the welcome's
                    // drifting background holds still during the fade (`WelcomeLayerTransition`).
                    .transition(WelcomeLayerTransition(motion: !reduceMotion))
                    .zIndex(1)
            }

            // Build 25: forced disclaimer read (disclaimerSeen = 0), after the launch intro. An opaque
            // sibling above everything, mounted only while shown; the layers below keep running.
            if disclaimer.showing {
                DisclaimerGateView()
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .environment(\.systemDark, scheme == .dark)
        // 1.2 Beta (30): the build's switches for every native view (Motion.swift).
        .environment(\.features, app.config.features)
        // 1.2 (35): 「舒缓动画节奏」 × 「动画速度」 for every native animation.
        .environment(\.motionClock, MotionClock(calm: app.config.features.calmMotion, speed: app.config.welcome.animationSpeed.scale))
        .onAppear {
            // Build 20: the theme is resolved here, once per change, from the SYSTEM scheme (this
            // view is above every themed subtree and nothing sets a colour scheme anywhere).
            ThemeStore.shared.update(welcome: app.config.welcome, systemDark: scheme == .dark)
            BackgroundFlow.shared.set(enabled: app.config.features.animationSetting(app.config.welcome.backgroundFlow, reduceMotion: false))
            LayerModel.shared.launch(running: app.anyRunning)
            // Build 25: the forced disclaimer comes up once the 「欢迎回来」 intro is over (one
            // run-loop turn later, outside this update).
            LayerModel.shared.whenIntroIdle {
                DispatchQueue.main.async { DisclaimerGate.shared.arm() }
            }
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
            // Build 21: backgrounds hold still during the cross-fade.
            BackgroundFlow.shared.layerChanged()
        }
        .onChange(of: app.selectedTab) { _, _ in
            app.webTabMaybeShown(layer: layer.layer)
        }
        .onChange(of: app.config.tabs.active) { _, _ in app.webTabMaybeShown(layer: layer.layer) }
        .onChange(of: app.config.welcome) { _, welcome in
            ThemeStore.shared.update(welcome: welcome, systemDark: scheme == .dark)
            BackgroundFlow.shared.set(enabled: app.config.features.animationSetting(welcome.backgroundFlow, reduceMotion: false))
        }
        // 1.2 (31): 「全部动画」 also stops / restarts the background flow.
        .onChange(of: app.config.features.allMotion) { _, _ in
            BackgroundFlow.shared.set(enabled: app.config.features.animationSetting(app.config.welcome.backgroundFlow, reduceMotion: false))
        }
        .onChange(of: scheme) { _, value in
            ThemeStore.shared.update(welcome: app.config.welcome, systemDark: value == .dark)
        }
    }
}

/// 工作区: the original tabs, unchanged behaviour.
struct WorkspaceView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !app.config.features.animates(reduceMotion: systemReduceMotion) }

    /// 1.2 Beta (29): the selection binding also sees a tap on the tab that is already selected
    /// (setter called with the current value). Re-tapping 「课程」 while idle brings the cover back,
    /// exactly like the 课程 toolbar's cover button (only the cover fades in; the web page is not
    /// reloaded, navigated or touched). Any other tap sets the tab as before.
    private var selection: Binding<AppTab> {
        Binding(get: { app.selectedTab }, set: { tab in
            guard tab == app.selectedTab else {
                app.selectedTab = tab
                return
            }
            let cover = CourseCoverModel.shared
            if CourseTabReselect.showsCover(reselectedCourse: tab == .course, running: app.anyRunning || app.isRunning,
                                            coverShown: cover.shown,
                                            workspaceInFront: LayerModel.shared.layer == .workspace) {
                logInfo("再次点击「课程」：回到课程封面")
                withAnimation(reduceMotion ? .linear(duration: 0.15) : .easeInOut(duration: CourseCoverTiming.fadeIn)) {
                    cover.show()
                }
            }
        })
    }

    /// 1.3 Beta (37): 「Telegram 式底栏」 (设置 › 欢迎区与外观, default on).
    private var customBar: Bool { app.config.welcome.telegramTabBar }

    /// Order of the custom bar (TabBarLayout.items): 课程 进度 AI 设置 设置 日志.
    private static let barOrder: [AppTab] = [.course, .progress, .ai, .settings, .logs]

    var body: some View {
        TabView(selection: selection) {
            // Build 18: the unchanged CourseTabView with the native cover as a sibling above it
            // (CourseCoverView.swift). Nothing is applied to the web layer.
            // 1.3 Beta (37): `workspaceTabChrome` (UI/GlassTabBar.swift) on each tab's root — with the custom bar
            // on it hides the native bar and keeps the bar's height free (an empty inset when off). On 课程 it
            // sits on the container only; the web stage ignores the bottom container safe area as before.
            CourseTabContainer()
                .workspaceTabChrome(custom: customBar)
                .tabItem { Label("课程", systemImage: "book") }
                .tag(AppTab.course)
            ProgressTabView()
                .workspaceTabChrome(custom: customBar)
                .tabItem { Label("进度", systemImage: "chart.bar") }
                .tag(AppTab.progress)
            AISettingsView()
                .workspaceTabChrome(custom: customBar)
                .tabItem { Label("AI 设置", systemImage: "sparkles") }
                .tag(AppTab.ai)
            SettingsView()
                .workspaceTabChrome(custom: customBar)
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(AppTab.settings)
            LogView()
                .workspaceTabChrome(custom: customBar)
                .tabItem { Label("日志", systemImage: "doc.text") }
                .tag(AppTab.logs)
        }
        // 1.2 Beta (29): 「滑动收纳底栏」 (设置 › 欢迎区与外观, default on). iOS 26 system behaviour on
        // this outer TabView only — no gesture recognizer, overlay or scroll observation of our own;
        // whether the 课程 web page's own scroll view triggers it is up to the system.
        .tabBarMinimizeBehavior(app.config.welcome.tabBarMinimize ? .onScrollDown : .automatic)
        // 1.3 Beta (37): the custom Liquid Glass bar — a sibling overlay of the TabView (like the native bar),
        // below the course prompts. Taps go through the same `selection` setter as a native tab tap.
        .background { TabBarSafeAreaReader() }
        .overlay(alignment: .bottom) {
            if customBar {
                GlassTabBarHost(selected: Self.barOrder.firstIndex(of: app.selectedTab) ?? 0,
                                select: { index in selection.wrappedValue = Self.barOrder[index] },
                                minimizeOnScroll: app.config.welcome.tabBarMinimize)
            }
        }
        .overlay {
            if let session = app.activeSession {
                PromptLayer(session: session)
            }
        }
        // 1.2 Beta (27): the DeepSeek 网页版 hint (「切回 API」), inline, mounted only while shown.
        // 1.2 Beta (30): hosted so 「提示模糊弹入」 can transition it (the banner view itself is unchanged).
        .overlay(alignment: .top) {
            TopHintHost()
        }
    }
}
