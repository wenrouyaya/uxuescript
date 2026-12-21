import SwiftUI
import WebKit

/// Replaces TheChaoxingWebviewController + the course area: account switcher, back/forward,
/// home, reload, zoom, and the web stage.
struct CourseTabView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let session = app.activeSession {
                CourseToolbar(session: session)
            }
            WebStageView()
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

private struct CourseToolbar: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: AccountSession
    @State private var showingNewAccount = false
    @State private var newAccountName = ""
    @State private var error: String?
    /// Build 15: 刷新 while this account is 运行中 asks first (build 8 behaviour). Build 18: the same
    /// for 回主页 and ‹ ›, with the cover's wording (`CourseCoverRules`).
    @State private var pending: CourseWebAction?

    private let zoomLevels: [CGFloat] = [0.5, 0.67, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5]

    var body: some View {
        HStack(spacing: 12) {
            // Build 15: back to the 欢迎区 (same button and action as on the other tabs).
            WelcomeButton()
            // Build 18: back to the 课程 cover (only the cover fades in; the page is not touched).
            CourseCoverButton()
            Menu {
                ForEach(app.accounts) { account in
                    Button {
                        app.select(account.id)
                    } label: {
                        if app.isActive(account.id) {
                            Label(account.name, systemImage: "checkmark")
                        } else {
                            Text(account.name)
                        }
                    }
                }
                Divider()
                Button {
                    newAccountName = app.nextAccountName()
                    showingNewAccount = true
                } label: {
                    Label("新建账号", systemImage: "plus")
                }
                .disabled(app.accounts.count >= AppModel.accountLimit)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "person.crop.circle")
                    Text(app.accounts.first { app.isActive($0.id) }?.name ?? "账号")
                        .lineLimit(1)
                }
                .font(.subheadline.weight(.medium))
            }

            Spacer(minLength: 4)

            Button { attempt(.back) } label: { Image(systemName: "chevron.backward") }
                .disabled(!session.history.canBack)
            Button { attempt(.forward) } label: { Image(systemName: "chevron.forward") }
                .disabled(!session.history.canForward)
            Button { attempt(.home) } label: { Image(systemName: "house") }
                .accessibilityLabel("回主页")
            // Build 15: ✕ only while loading, and it stops loading; 刷新 is its own button.
            if session.isLoading {
                Button { session.webView.stopLoading() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("停止加载")
            }
            Button { attempt(.reload) } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("刷新")
            Menu {
                ForEach(zoomLevels, id: \.self) { level in
                    Button("\(Int(level * 100))%") { session.webView.pageZoom = level }
                }
            } label: {
                Image(systemName: "textformat.size")
            }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) {
            if session.isLoading {
                ProgressView().progressViewStyle(.linear).frame(height: 2)
            }
        }
        .alert("新建账号", isPresented: $showingNewAccount) {
            TextField("名称", text: $newAccountName)
            Button("取消", role: .cancel) {}
            Button("新建") {
                do {
                    try app.openAccount(name: newAccountName)
                } catch {
                    self.error = Solver.describe(error)
                }
            }
        }
        .alert(CourseCoverRules.confirmTitle,
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { action in
            Button(CourseCoverRules.cancelTitle, role: .cancel) {}
            Button(CourseCoverRules.confirmButton(action), role: .destructive) { perform(action) }
        } message: { action in
            Text(CourseCoverRules.confirmMessage(action))
        }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }
}

private extension CourseToolbar {
    /// While this account is 运行中, a page-changing button asks first (取消 does nothing).
    func attempt(_ action: CourseWebAction) {
        if CourseCoverRules.needsConfirm(action, running: session.liveSnapshot.running) {
            pending = action
        } else {
            perform(action)
        }
    }

    func perform(_ action: CourseWebAction) {
        switch action {
        case .back: session.goBack()
        case .forward: session.goForward()
        case .home: session.goHome(app.homeURL)
        case .reload: session.reload()
        case .enter, .speed: break
        }
    }
}

/// Replaces the chaoxing-mask confirmation: title, message, 取消 / 开始（确定） and the reading
/// countdown that keeps the confirm button disabled for `readSeconds` (0 with 「跳过读秒」).
/// Build 25: drawn in Liquid Glass (stock iOS 26 `glassEffect` / glass button styles) — every
/// confirm the course / 作业 / 考试 scripts raise through the bridge comes here. Nothing on the web
/// page is touched; the answer path is unchanged (`PromptRequest.finish` runs once).
struct PromptLayer: View {
    @ObservedObject var session: AccountSession
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let prompt = session.prompt, prompt.isOpen {
            ConfirmCard(prompt: prompt, skipCountdown: app.config.general.skipCountdown) { value in
                session.prompt = nil
                prompt.finish(value)
            }
            .id(prompt.id)
        }
    }
}

private struct ConfirmCard: View {
    let prompt: PromptRequest
    let onAnswer: (Bool) -> Void
    @State private var remaining: Int
    @State private var answered = false
    /// Build 25: pop-in (scale + fade of the card, text sharpening from a small blur); Reduce Motion
    /// = fade only. Written only in onAppear.
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(prompt: PromptRequest, skipCountdown: Bool, onAnswer: @escaping (Bool) -> Void) {
        self.prompt = prompt
        self.onAnswer = onAnswer
        _remaining = State(initialValue: RunNotices.readSeconds(prompt.readSeconds, skipCountdown: skipCountdown))
    }

    private var confirmTitle: String {
        RunNotices.confirmLabel(prompt.confirmLabel, title: prompt.title, message: prompt.message)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
                .opacity(shown ? 1 : 0)
            VStack(alignment: .leading, spacing: 14) {
                Text(prompt.title ?? "uXueScript")
                    .font(.headline)
                ScrollView {
                    Text(prompt.message)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 380)
                .scrollBounceBehavior(.basedOnSize)
                HStack(spacing: 12) {
                    Button(role: .cancel) {
                        finish(false)
                    } label: {
                        Text(RunNotices.cancelLabel(prompt.cancelLabel))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    Button {
                        finish(true)
                    } label: {
                        Text(remaining > 0 ? "\(confirmTitle) (\(remaining))" : confirmTitle)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(remaining > 0)
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .animation(.snappy, value: remaining)
            }
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .padding(22)
            .glassEffect(.regular, in: shape)
            .padding(24)
            .frame(maxWidth: 560)
            .scaleEffect(shown || reduceMotion ? 1 : 0.92)
            .opacity(shown ? 1 : 0)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.82)) {
                shown = true
            }
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
        }
    }

    private func finish(_ value: Bool) {
        guard !answered else { return }
        answered = true
        onAnswer(value)
    }
}
