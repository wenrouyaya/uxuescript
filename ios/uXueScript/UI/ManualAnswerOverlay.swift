import Foundation
import SwiftUI

/// 1.4.5 (55): native-only 识别本页题目 UI. A top strip on the 课程 web page and a compact glass
/// pill docked into each native page's own free slot (top bar / bottom above tab bar / toolbar).
/// Every view here only projects `ManualAnswerController`; the web page never receives UI.
enum ManualAnswerDockPlacement: Equatable {
    case topBarTrailing
    case bottomCenter
}

enum ManualAnswerTime {
    static func text(_ date: Date, startedAt: Date?, finishedAt: Date?) -> String {
        guard let startedAt else { return "00:00" }
        let end = finishedAt ?? date
        let seconds = max(0, Int(end.timeIntervalSince(startedAt)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private enum ManualAnswerCopy {
    static func activeTitle(_ phase: ManualAnswerController.Phase) -> String {
        switch phase {
        case .detecting: return "识别中"
        case .thinking: return "思考中"
        case .filling: return "填写中"
        default: return ""
        }
    }

    static func activeHeadline(_ phase: ManualAnswerController.Phase) -> String {
        switch phase {
        case .detecting: return "正在识别本页题目"
        case .thinking: return "AI 正在思考"
        case .filling: return "正在填写答案"
        default: return ""
        }
    }

    @MainActor
    static func activeDetail(_ manual: ManualAnswerController) -> String {
        switch manual.phase {
        case .detecting:
            return "检查当前页面有没有可作答的题目"
        case .thinking:
            var parts = ["已识别 \(manual.total) 道题"]
            if manual.batchTotal > 0 { parts.append("第 \(min(manual.batchDone + 1, manual.batchTotal))/\(manual.batchTotal) 批") }
            parts.append(manual.reasoning.isEmpty ? "等待模型返回" : "点开查看思考过程")
            return parts.joined(separator: " · ")
        case .filling:
            return "已识别 \(manual.total) 道题，正在把答案填到页面"
        default:
            return ""
        }
    }

    static func returnTitle(_ phase: ManualAnswerController.Phase) -> String {
        switch phase {
        case .completed: return "已作答 · 去提交"
        case .partial: return "需人工处理 · 去网页"
        case .failed: return "作答失败 · 去网页"
        default: return "回到课程"
        }
    }
}

// MARK: - 课程页：工具栏下方悬浮条

struct ManualAnswerCourseOverlay: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    init(session: AccountSession) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
    }

    var body: some View {
        if manual.isVisible {
            VStack(spacing: 0) {
                ManualAnswerCoursePanel(session: session, manual: manual)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .frame(maxWidth: 500)
        }
    }
}

private struct ManualAnswerCoursePanel: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if manual.isActive {
                activeRow
            } else {
                finishedRow
            }
            if manual.expanded {
                ManualAnswerDetail(manual: manual)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("manualAnswer.coursePanel")
    }

    private var activeRow: some View {
        TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
            HStack(alignment: .center, spacing: 9) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ManualAnswerCopy.activeHeadline(manual.phase))
                        .font(.subheadline.weight(.semibold))
                    Text(ManualAnswerCopy.activeDetail(manual))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Text(ManualAnswerTime.text(context.date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                expandButton
            }
        }
    }

    @ViewBuilder
    private var finishedRow: some View {
        switch manual.phase {
        case .completed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已作答 \(max(manual.filled, manual.total)) 道题 · 是否提交？")
                            .font(.subheadline.weight(.semibold))
                        Text("确认后才会提交，答案已经填在页面上")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack(spacing: 8) {
                    if !manual.answers.isEmpty {
                        Button(manual.expanded ? "收起解析" : "查看解析") {
                            manual.expanded.toggle()
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                    Spacer(minLength: 0)
                    Button("提交") {
                        manual.submit(session: session)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityIdentifier("manualAnswer.submit")
                }
            }
        case .partial:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manual.skipped.isEmpty
                             ? "已填写 \(manual.filled) 道题，部分作答没有完成"
                             : "已填写 \(manual.filled) 道题，还有 \(manual.skipped.count) 题需人工处理")
                            .font(.subheadline.weight(.semibold))
                        Text("没有自动提交，请核对后自己提交")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("作答没有完成")
                            .font(.subheadline.weight(.semibold))
                        Text(manual.failure.isEmpty ? "请查看详情后重试" : manual.failure)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        default:
            EmptyView()
        }
    }

    private var expandButton: some View {
        Button {
            manual.expanded.toggle()
        } label: {
            Image(systemName: manual.expanded ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(manual.expanded ? "收起思考过程" : "展开思考过程")
    }

    private var closeButton: some View {
        Button {
            manual.dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("关闭")
    }
}

// MARK: - 其他页面的紧凑胶囊

struct ManualAnswerDock: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController
    let placement: ManualAnswerDockPlacement

    init(session: AccountSession, placement: ManualAnswerDockPlacement) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
        self.placement = placement
    }

    var body: some View {
        Group {
            if manual.isVisible && (manual.isActive || manual.awaitingReturn) {
                if placement == .topBarTrailing {
                    VStack(alignment: .trailing, spacing: 8) {
                        pill
                        if manual.expanded { detailCard }
                    }
                    .padding(.top, 11)
                    .padding(.trailing, 14)
                } else {
                    VStack(alignment: .center, spacing: 8) {
                        if manual.expanded { detailCard }
                        pill
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var pill: some View {
        ManualAnswerCompactPill(session: session, manual: manual, compact: placement == .topBarTrailing)
    }

    private var detailCard: some View {
        ManualAnswerDetail(manual: manual)
            .padding(12)
            .frame(maxWidth: 330, alignment: .leading)
            .glassCard(cornerRadius: 20)
    }
}

private struct ManualAnswerCompactPill: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController
    let compact: Bool

    var body: some View {
        Group {
            if manual.awaitingReturn && !manual.isActive {
                Button {
                    manual.retryReturn(session: session)
                } label: {
                    pillLabel(title: ManualAnswerCopy.returnTitle(manual.phase), icon: "arrow.uturn.left.circle.fill", progress: false, date: Date())
                }
                .buttonStyle(.plain)
                .accessibilityHint("回到课程网页")
            } else {
                TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
                    Button {
                        manual.expanded.toggle()
                    } label: {
                        pillLabel(title: ManualAnswerCopy.activeTitle(manual.phase), icon: nil, progress: manual.isActive, date: context.date)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("查看思考过程")
                }
            }
        }
    }

    private func pillLabel(title: String, icon: String?, progress: Bool, date: Date) -> some View {
        HStack(spacing: 6) {
            if progress {
                ProgressView()
                    .controlSize(.mini)
            } else if let icon {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if manual.isActive {
                Text(ManualAnswerTime.text(date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !manual.awaitingReturn && !compact {
                Image(systemName: manual.expanded ? "chevron.down" : "chevron.up")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .glassCapsule(interactive: true)
        .accessibilityIdentifier("manualAnswer.compactPill")
    }
}

/// System navigation-bar trailing badge on pushed pages (设置子页 / 学习总览), where there is no
/// room for the expanded panel; completion waiting to return stays tappable.
struct ManualAnswerToolbarBadge: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    init(session: AccountSession) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
    }

    var body: some View {
        Group {
            if manual.awaitingReturn && !manual.isActive {
                Button {
                    manual.retryReturn(session: session)
                } label: {
                    label(date: Date())
                }
                .buttonStyle(.plain)
            } else if manual.isActive {
                TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
                    label(date: context.date)
                }
            }
        }
    }

    private func label(date: Date) -> some View {
        HStack(spacing: 5) {
            if manual.isActive {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "checkmark.circle.fill").font(.caption)
            }
            Text(manual.isActive ? ManualAnswerCopy.activeTitle(manual.phase) : "去提交")
                .font(.caption.weight(.semibold))
            if manual.isActive {
                Text(ManualAnswerTime.text(date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        // 1.4.6 (56): iOS 26 系统导航栏已给 ToolbarItem 套好玻璃胶囊，这里不再叠 .glassCapsule()。
        .accessibilityIdentifier("manualAnswer.toolbarBadge")
    }
}

// MARK: - 展开详情（思考过程 / 解析 / 人工题号）

struct ManualAnswerDetail: View {
    @ObservedObject var manual: ManualAnswerController

    private var title: String {
        if manual.isActive { return "AI 思考过程" }
        if manual.phase == .completed { return "本页答案与解析" }
        if manual.phase == .partial { return "处理结果" }
        return "失败原因"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if manual.batchTotal > 0 && manual.isActive {
                    Text("\(manual.batchDone)/\(manual.batchTotal) 批")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            if manual.isActive {
                activeDetail
            } else {
                finishedDetail
            }
        }
    }

    @ViewBuilder
    private var activeDetail: some View {
        if manual.reasoning.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(manual.phase == .filling ? "答案已返回，正在填到页面…" : "模型还没有返回思考内容，仍在等待结果…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    Text(manual.reasoning)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    Color.clear.frame(height: 1).id("manualAnswer.reasoningEnd")
                }
                .frame(maxHeight: 220)
                .scrollIndicators(.hidden)
                .onChange(of: manual.reasoning) { _, _ in
                    proxy.scrollTo("manualAnswer.reasoningEnd", anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private var finishedDetail: some View {
        if !manual.skipped.isEmpty || !manual.failure.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !manual.skipped.isEmpty {
                    Text("需人工处理的题号：\(manual.skipped.joined(separator: "、"))")
                        .font(.footnote.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !manual.failure.isEmpty {
                    Text(manual.failure)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if !manual.answers.isEmpty {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(manual.answers.indices), id: \.self) { index in
                        let item = manual.answers[index]
                        VStack(alignment: .leading, spacing: 3) {
                            Text("第 \(item.index) 题 · 答案：\(item.content)")
                                .font(.footnote.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            if !item.explanation.isEmpty {
                                Text(item.explanation)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: 220)
            .scrollIndicators(.hidden)
        } else if manual.phase == .completed && manual.skipped.isEmpty && manual.failure.isEmpty {
            Text("可以点「提交」进入核对，或关闭后自己在页面上检查。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
