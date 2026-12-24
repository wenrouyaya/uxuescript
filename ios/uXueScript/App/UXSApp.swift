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
        // 1.3 Beta (45): choose the launch layer here, after the config has loaded and before the
        // first scene body is built. Turning the launch welcome page off starts directly in the
        // workspace (no welcome page or intro frame flashes).
        let welcome = AppModel.shared.config.welcome
        LayerModel.shared.launch(running: false,
                                 showWelcomePage: welcome.showWelcomeOnLaunch,
                                 showWelcomeIntro: welcome.showWelcomeOnLaunch && welcome.showWelcomeIntro)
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
        // 1.3 Beta (45): the launch layer is decided by AppDelegate after the config has loaded,
        // before the first scene body is built. No model / view work belongs in App.init.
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
                let welcome = app.config.welcome
                LayerModel.shared.didBecomeActive(running: app.anyRunning,
                                                  threshold: welcome.welcomeReturn.seconds,
                                                  showIntro: welcome.showWelcomeOnLaunch && welcome.showWelcomeIntro)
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
            let welcome = app.config.welcome
            LayerModel.shared.launch(running: app.anyRunning,
                                     showWelcomePage: welcome.showWelcomeOnLaunch,
                                     showWelcomeIntro: welcome.showWelcomeOnLaunch && welcome.showWelcomeIntro)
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

    /// 1.3 Beta (38): 「灵动底栏图标」 frames (UI/AnimatedTabIcons.swift). 1.3 Beta (39): not observed here —
    /// each tab label observes only its own channel, so this view is not recomputed per frame.
    private var tabIcons: TabIconAnimator { TabIconAnimator.shared }
    @Environment(\.motionClock) private var clock

    /// 1.2 Beta (29): the selection binding also sees a tap on the tab that is already selected
    /// (setter called with the current value). Re-tapping 「课程」 while idle brings the cover back,
    /// exactly like the 课程 toolbar's cover button (only the cover fades in; the web page is not
    /// reloaded, navigated or touched). Any other tap sets the tab as before.
    /// 1.3 Beta (38): every call (tap, re-tap, a drag that ends on a tab) also plays that tab's icon clip.
    private var selection: Binding<AppTab> {
        Binding(get: { app.selectedTab }, set: { tab in
            playTabIcon(tab)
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

    /// 1.3 Beta (38): 「灵动底栏图标」 (设置 › 欢迎区与外观, default on; key `telegramTabBar` kept from 37).
    private var animatedIcons: Bool { app.config.welcome.telegramTabBar }
    /// The clip may play: switch on, 「全部动画」 on, system 减弱动态效果 off.
    private var iconsPlay: Bool { animatedIcons && !reduceMotion }

    private static func item(_ tab: AppTab) -> TabBarItem {
        let id: String
        switch tab {
        case .course: id = "course"
        case .progress: id = "progress"
        case .ai: id = "ai"
        case .settings: id = "settings"
        case .logs: id = "logs"
        }
        return TabBarLayout.items.first { $0.id == id } ?? TabBarLayout.items[0]
    }

    private func playTabIcon(_ tab: AppTab) {
        guard iconsPlay else { return }
        tabIcons.play(Self.item(tab).icon,
                      timeScale: MotionTiming.duration(1, calm: false, speed: clock.speed) * MotionTiming.iconPace(calm: clock.calm))
    }

    /// The tab's label. Switch on: the part icon's current frame as a template image — swapped only through
    /// this SwiftUI label (never by touching UITabBarItem, which breaks the selection styling mid-animation
    /// on iOS 27). Switch off: exactly the 1.2 (36) `Label(title, systemImage:)`.
    @ViewBuilder
    private func tabLabel(_ tab: AppTab) -> some View {
        let item = Self.item(tab)
        if animatedIcons {
            AnimatedTabLabel(title: item.title, channel: tabIcons.channel(item.icon))
        } else {
            Label(item.title, systemImage: TabBarLayout.systemImages[item.id] ?? "circle")
        }
    }

    var body: some View {
        TabView(selection: selection) {
            // Build 18: the unchanged CourseTabView with the native cover as a sibling above it
            // (CourseCoverView.swift). Nothing is applied to the web layer.
            CourseTabContainer()
                .tabItem { tabLabel(.course) }
                .tag(AppTab.course)
            ProgressTabView()
                .tabItem { tabLabel(.progress) }
                .tag(AppTab.progress)
            // 1.3 (46): the page-visit scope sits above AISettingsView so its drawer toggle can read
            // the same visit object the row icons use (before, it read the parent's nil).
            AISettingsView()
                .pageVisitScope()
                .tabItem { tabLabel(.ai) }
                .tag(AppTab.ai)
            SettingsView()
                .tabItem { tabLabel(.settings) }
                .tag(AppTab.settings)
            LogView()
                .tabItem { tabLabel(.logs) }
                .tag(AppTab.logs)
        }
        // 1.2 Beta (29): 「滑动收纳底栏」 (设置 › 欢迎区与外观, default on). 1.3 Beta (41): while the 课程 tab
        // is selected, 「上滑课程网页时底栏自动收起」 (default on) decides instead. iOS 26 system behaviour
        // on this outer TabView only — no gesture recognizer, overlay or scroll observation of our own;
        // whether the 课程 web page's own scroll view triggers it is up to the system. If the system does
        // not apply it to the WKWebView, it is left as is (no custom gesture that could steal taps).
        .tabBarMinimizeBehavior((app.selectedTab == .course ? app.config.welcome.courseWebTabBarMinimize : app.config.welcome.tabBarMinimize) ? .onScrollDown : .automatic)
        // 1.3 (46): lightest tap when the bottom tab changes (Telegram-style selection tick).
        .uxsHaptic(.selection, trigger: app.selectedTab)
        // 1.3 Beta (38): switch off / motion off → resting images at once.
        .onChange(of: iconsPlay) { _, plays in
            if !plays { tabIcons.stopAll() }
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
