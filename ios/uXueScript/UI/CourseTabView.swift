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
                // 1.4.5 (55): 识别本页题目状态条，悬在网页顶部（工具栏下方），不注入网页。
                .overlay(alignment: .top) {
                    if let session = app.activeSession {
                        ManualAnswerCourseOverlay(session: session)
                    }
                }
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
            // 1.2 (31, user): 「学习总览」 moved to the native 进度 tab (StudyOverviewEntry).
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
            // 1.3 Beta (39): 「识别本页题目并作答」 (only while 「其他任务点里的题也作答（实验）」 is on).
            ManualAnswerButton(session: session)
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
/// Build 25: drawn in Liquid Glass (stock iOS 26 `glassEffect` / glass button styles, no animation) — every
/// confirm the course / 作业 / 考试 scripts raise through the bridge comes here. Nothing on the web
/// page is touched; the answer path is unchanged (`PromptRequest.finish` runs once).
struct PromptLayer: View {
    @ObservedObject var session: AccountSession
    @EnvironmentObject private var app: AppModel

    /// The open prompt, split into the glass card and the 「提交前复核」 review sheet (1.1).
    private var open: PromptRequest? { session.prompt.flatMap { $0.isOpen ? $0 : nil } }
    private var card: PromptRequest? { open.flatMap { SubmitReview.isReview($0.title) ? nil : $0 } }
    private var review: PromptRequest? { open.flatMap { SubmitReview.isReview($0.title) ? $0 : nil } }

    var body: some View {
        ZStack {
            // Hit-testing off: an empty layer never covers the course page.
            Color.clear.allowsHitTesting(false)
            if let card {
                Color.black.opacity(0.2)
                    .ignoresSafeArea()
                    .transition(PromptTransition.backdrop)
                ConfirmCard(prompt: card, skipCountdown: app.config.general.skipCountdown) { value in
                    answer(card, value)
                }
                .id(card.id)
                .transition(PromptTransition.card)
            }
        }
        // 1.1 (26, user 14:23): Apple-alert entrance / exit of the card only (PromptTransition).
        .animation(PromptTransition.animation, value: card?.id)
        .sheet(item: Binding(get: { review }, set: { _ in })) { prompt in
            SubmitReviewView(prompt: prompt) { value in answer(prompt, value) }
                .environmentObject(app)
        }
    }

    /// Exactly once: the request's own `finish` clears its completion before calling it.
    private func answer(_ prompt: PromptRequest, _ value: Bool) {
        guard prompt.isOpen else { return }
        if session.prompt === prompt { session.prompt = nil }
        prompt.finish(value)
    }
}

private struct ConfirmCard: View {
    let prompt: PromptRequest
    let onAnswer: (Bool) -> Void
    @State private var remaining: Int
    @State private var answered = false
    /// 1.1: the buttons take taps only once the entrance has settled (no answer mid-transition).
    @State private var settled = false
    /// 1.2 (31): height of the layer the card is centred in (the card is capped at 75 % of it).
    @State private var containerHeight: CGFloat = 0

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
            // The dimming backdrop is drawn by PromptLayer (it fades on its own, 1.1).
            // 1.2 (31, user IMG_0351): the card hugs its content — title, message, buttons right
            // under the text. b30's message ScrollView took up to 380 pt whatever the text (a scroll
            // view is greedy), leaving a big empty gap above the buttons. Now the plain text is used
            // when it fits, and a ScrollView only when the message overflows the 75 % cap.
            VStack(alignment: .leading, spacing: 14) {
                Text(prompt.title ?? "uXueScript")
                    .font(.headline)
                    .accessibilityIdentifier("confirmCard.title")
                ViewThatFits(in: .vertical) {
                    messageText
                    ScrollView {
                        messageText
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .accessibilityIdentifier("confirmCard.message")
                HStack(spacing: 12) {
                    Button(role: .cancel) {
                        finish(false)
                    } label: {
                        Text(RunNotices.cancelLabel(prompt.cancelLabel))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button {
                        finish(true)
                    } label: {
                        Text(remaining > 0 ? "\(confirmTitle) (\(remaining))" : confirmTitle)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(remaining > 0)
                }
                .buttonBorderShape(.capsule)
                // 1.2 (31): ~50 pt buttons (was large + 4 pt extra padding, ~58 pt).
                .controlSize(.large)
            }
            .padding(20)
            .glassEffect(.regular, in: shape)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("confirmCard")
            .padding(24)
            .frame(maxWidth: 560)
            // The card itself hugs its content and is centred in a box of at most 75 % of the layer's
            // height (a fixed-height frame centres a smaller child); only a message taller than that
            // box switches to the ScrollView above.
            .frame(height: ConfirmCardLayout.box(container: Double(containerHeight)).map { CGFloat($0) })
            .allowsHitTesting(settled && !answered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { containerHeight = $0 }
        .task {
            try? await Task.sleep(nanoseconds: UInt64(PromptTransition.duration * 1_000_000_000))
            settled = true
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
        }
    }

    private var messageText: some View {
        Text(prompt.message)
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private func finish(_ value: Bool) {
        guard !answered else { return }
        answered = true
        onAnswer(value)
    }
}
