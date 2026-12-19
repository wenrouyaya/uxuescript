import SwiftUI

@main
struct UXSApp: App {
    @StateObject private var app = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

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
            case .active:
                app.appDidBecomeActive()
                app.refreshRunningState()
                // A run that became 运行中 while backgrounded gets its Live Activity now.
                RunActivityController.shared.applicationDidBecomeActive()
            default:
                break
            }
        }
    }
}

struct RootView: View {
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
