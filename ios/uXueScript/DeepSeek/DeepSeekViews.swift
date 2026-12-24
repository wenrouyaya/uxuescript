import SwiftUI
import UIKit

/// 1.2 Beta (27): AI 设置 › 「答题方式」 (API / DeepSeek 网页版（实验）, default API). Choosing the web
/// version opens the DeepSeek page (full-screen sheet) so the user can log in once.
struct SolverModeSection: View {
    var order: Int
    /// 1.3 Beta (39) AI 设置 drawer: folded = the title row with the current mode only (the parent animates).
    var open: Bool = true
    /// 1.3 (46): the parent's open counter; passed to the title icon so each open replays it.
    var replay: Int = 0
    var toggle: (() -> Void)?
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var web = DeepSeekWeb.shared
    @State private var showingPage = false

    var body: some View {
        GlassSection(toggle == nil ? "答题方式" : nil, footer: open ? footer : nil, order: order) {
            if let toggle {
                DrawerHeaderRow(title: AIDrawer.solver.title, summary: web.mode.title, open: open,
                                symbol: "checklist", color: .blue, replay: replay, toggle: toggle)
            }
            if open {
            MenuPickerRow("答题方式", selection: Binding(get: { web.mode }, set: { mode in
                web.setMode(mode)
                if mode == .deepseekWeb { showingPage = true }
            })) {
                ForEach(SolverMode.allCases) { mode in Text(mode.title).tag(mode) }
            } label: {
                SettingsIcon("答题方式", symbol: "play.circle.fill", color: .blue)
            }
            .iconRow()
            if web.mode == .deepseekWeb {
                Button {
                    showingPage = true
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        SettingsIcon("DeepSeek 页面", symbol: "bubble.left.and.bubble.right.fill", color: .blue)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text(web.statusLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .cellButton()
                .iconRow()
                if web.paused {
                    Button {
                        web.reload()
                    } label: {
                        SettingsIcon("重新载入 DeepSeek 页面（解除暂停）", symbol: "arrow.clockwise", color: .blue)
                    }
                    .cellButton()
                    .iconRow()
                }
            }
            }
        }
        .environment(\.rowIconNamespace, AIDrawer.solver.iconNamespace)
        .uxsHaptic(.selection, trigger: web.mode)
        .fullScreenCover(isPresented: $showingPage) {
            DeepSeekWebSheet()
                .environmentObject(app)
        }
    }

    /// 1.2 Beta (28): one short line; the details are in 设置 › 使用说明.
    private var footer: String { SettingsFooters.solverMode }
}

/// The DeepSeek page: login status on top, the separate DeepSeek web view, a short note below.
/// Native parts get the shared entrance; the web view itself never animates.
struct DeepSeekWebSheet: View {
    @ObservedObject private var web = DeepSeekWeb.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pending: Action?

    enum Action: String, Identifiable {
        case relogin, signOut
        var id: String { rawValue }

        var title: String {
            switch self {
            case .relogin: return "重新登录 DeepSeek？"
            case .signOut: return "退出 DeepSeek 登录？"
            }
        }

        var message: String {
            switch self {
            case .relogin: return "会清除本机保存的 DeepSeek 登录状态，然后打开登录页面重新登录。"
            case .signOut: return "会清除本机保存的 DeepSeek 登录状态，答题方式切回 API。"
            }
        }

        var button: String {
            switch self {
            case .relogin: return "重新登录"
            case .signOut: return "退出登录"
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Label {
                    Text(web.statusLine)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: web.snapshot?.ready == true ? "checkmark.circle" : "info.circle")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowMetrics.horizontalPadding)
                .padding(.vertical, 10)
                .revealItem(.text, delay: 0)

                DeepSeekWebHost()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text(SettingsFooters.deepseekLogin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, RowMetrics.horizontalPadding)
                    .padding(.vertical, 10)
                    .revealItem(.text, delay: 0.05)
            }
            .navigationTitle("DeepSeek 网页版（实验）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            web.reload()
                        } label: {
                            Label("重新载入", systemImage: "arrow.clockwise")
                        }
                        Button {
                            pending = .relogin
                        } label: {
                            Label("重新登录", systemImage: "person.crop.circle.badge.arrow.forward")
                        }
                        Button(role: .destructive) {
                            pending = .signOut
                        } label: {
                            Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("登录选项")
                }
            }
            .alert(pending?.title ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                   presenting: pending) { action in
                Button("取消", role: .cancel) {}
                Button(action.button, role: .destructive) {
                    Task {
                        await web.signOut(thenOpen: action == .relogin)
                        if action == .signOut { dismiss() }
                    }
                }
            } message: { action in
                Text(action.message)
            }
        }
        .pageEntrance()
        .onAppear {
            web.open()
            web.beginStatusUpdates()
        }
        .onDisappear { web.endStatusUpdates() }
    }
}

/// Hosts the DeepSeek web view while the sheet is open; it goes back to its parked place after.
struct DeepSeekWebHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .systemBackground
        // Moving the web view is done one run-loop turn later, outside this SwiftUI update.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DeepSeekWeb.shared.host(in: container) }
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        MainActor.assumeIsolated { DeepSeekWeb.shared.unhost(from: uiView) }
    }
}

/// The native hint for a batch the web page could not answer, over the workspace (inline, no
/// animation): what happened, 「切回 API」, 「知道了」. Mounted only while there is a hint.
struct DeepSeekFallbackBanner: View {
    @ObservedObject private var web = DeepSeekWeb.shared

    var body: some View {
        if let notice = web.notice, web.mode == .deepseekWeb {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            VStack(alignment: .leading, spacing: 10) {
                Label("DeepSeek 网页版（实验）", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                Text(notice.hint)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("知道了") { web.notice = nil }
                        .buttonStyle(.glass)
                    Spacer()
                    Button("切回 API") { web.setMode(.api) }
                        .buttonStyle(.glassProminent)
                }
            }
            .padding(16)
            .frame(maxWidth: 520, alignment: .leading)
            .glassEffect(.regular, in: shape)
            .padding(.horizontal, RowMetrics.sideMargin)
            .padding(.top, 8)
            .accessibilityElement(children: .contain)
        }
    }
}
