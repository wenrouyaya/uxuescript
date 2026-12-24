import SwiftUI

/// 1.1 (26) 「提交前复核」 (default off, 设置 › 课程): before the page scripts submit a chapter quiz
/// or a homework by themselves, the user sees what the app filled in and decides. A stock sheet
/// (full page: glass sections + the shared blur-in entrance); it cannot be swiped away — the user
/// picks 「确认提交」 or 「暂不提交」, and the prompt is answered exactly once.
/// 1.3 Beta (39) 「是否询问我提交」: same sheet (matched by the unchanged prompt title), shown as 「是否提交」
/// with 是，提交 / 否，我自己提交; chapter quizzes no longer ask (review.js).
struct SubmitReviewView: View {
    let prompt: PromptRequest
    let onAnswer: (Bool) -> Void
    @State private var answered = false
    @State private var contentHeight: CGFloat = 0

    /// First lines of the message: what happens; the rest: one line per filled question.
    private var lines: [String] { prompt.message.components(separatedBy: "\n") }
    private var intro: [String] { Array(lines.prefix { !$0.isEmpty }) }
    private var answers: [String] {
        Array(lines.drop { !$0.isEmpty }).filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            GlassPageStack {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(intro, id: \.self) { line in
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowMetrics.horizontalPadding + RowMetrics.sideMargin)
                .revealItem(.text, delay: 0)
                if !answers.isEmpty {
                    GlassSection("本软件填好的答案", footer: "选「否」就不会提交，网页上填好的答案会留着，可以逐题核对完自己交。", order: 1) {
                        ForEach(Array(answers.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            // 1.2 (31): content-sized sheet (intro + answers + buttons), scrolls only when taller.
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, value in
                if value != contentHeight { contentHeight = value }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
            .background { AmbientBackground(animated: false) }
            .paletteTint()
            .pageEntrance()
            .navigationTitle("是否提交")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(true)
        // Bar ≈ 56 pt + the button bar ≈ 90 pt.
        .presentationDetents([.height(CGFloat(SheetFit.height(content: Double(contentHeight), chrome: 146, fallback: 520)))])
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Button(role: .cancel) {
                finish(false)
            } label: {
                Text(prompt.cancelLabel == "No" ? "暂不提交" : prompt.cancelLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glass)
            Button {
                finish(true)
            } label: {
                Text(prompt.confirmLabel == "Yes" ? "确认提交" : prompt.confirmLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(answered)
        .padding(.horizontal, RowMetrics.sideMargin)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func finish(_ value: Bool) {
        guard !answered else { return }
        answered = true
        // 1.3 (46): confirming a submission is a firm action; cancelling is softer.
        UXSHaptic.play(value ? .heavy : .soft)
        onAnswer(value)
    }
}
