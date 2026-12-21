import Foundation

// 1.2 Beta (27) — experimental 「DeepSeek 网页版」 answering. Pure logic only (Foundation, no UIKit /
// WebKit), unit-tested by ios/Tests/DeepSeekWebTests on the host and in CI.
//
// Ported from Nuwanda218/uxuescript `feat/nuwanda-web-solver` (PR unraous/uxuescript#61, GPL-3.0):
//   src-tauri/src/config/solver.rs                       → SolverMode
//   src-tauri/src/core/quiz/web/deepseek.rs              → DeepSeekRouting (text-only, whole batches)
//   src-tauri/src/core/quiz/llm/prompt.rs `text`         → DeepSeekPromptText
//   src-tauri/src/app/webview/deepseek/request/contract.rs → DeepSeekBridge / DeepSeekPoll / DeepSeekFailure
// iOS differences (user plan, 2026-12-21): only 章节测验 and 作业 use the web page (考试 never),
// image questions go to the API when one is configured (else skipped and logged), failures stop the
// web part of that solve and offer 「切回 API」 — no automatic retries.

/// 答题方式. Stored on the device only (UserDefaults), default API.
enum SolverMode: String, CaseIterable, Identifiable {
    case api
    case deepseekWeb

    var id: String { rawValue }

    var title: String {
        switch self {
        case .api: return "API（默认）"
        case .deepseekWeb: return "DeepSeek 网页版（实验）"
        }
    }

    static let defaultsKey = "uxs.solverMode"

    /// Unknown / missing values are API (the default).
    static func decode(_ raw: String?) -> SolverMode {
        raw.flatMap(SolverMode.init(rawValue:)) ?? .api
    }
}

/// Which pages may use the web page. Everything that is not a 章节测验 (course page) or a 作业 goes
/// to the API — 考试 always (hard rule), unknown pages too.
enum DeepSeekRouting {
    static func usesWeb(mode: SolverMode, page: PageType?) -> Bool {
        guard mode == .deepseekWeb, let page else { return false }
        switch page {
        case .course, .work: return true
        default: return false
        }
    }

    /// Why a solve that could have used the web page did not (for the log); nil = it does.
    static func apiReason(mode: SolverMode, page: PageType?) -> String? {
        guard mode == .deepseekWeb else { return nil }
        switch page {
        case .exam?: return "考试始终使用 API，不使用 DeepSeek 网页版"
        case .course?, .work?: return nil
        default: return "当前页面不是章节测验或作业，使用 API"
        }
    }

    /// Splits a folio into the questions the web page can take (text only) and those it cannot (a
    /// picture in the question or in any of its materials). Sections are copied (they are classes);
    /// empty ones are left out. Question ids are untouched.
    static func split(_ folio: Folio) -> (text: Folio?, images: Folio?, imageIDs: [String]) {
        var imageIDs: [String] = []
        func walk(_ entries: [Entry], inheritedImages: Bool, wantImages: Bool) -> [Entry] {
            var out: [Entry] = []
            for entry in entries {
                switch entry {
                case .question(let question):
                    let hasImages = inheritedImages || !question.images.isEmpty
                    if hasImages == wantImages {
                        out.append(.question(question))
                        if wantImages { imageIDs.append(question.data.id) }
                    }
                case .section(let section):
                    let images = inheritedImages || !(section.passage?.images.isEmpty ?? true)
                    let children = walk(section.entries, inheritedImages: images, wantImages: wantImages)
                    if !children.isEmpty {
                        out.append(.section(FolioSection(title: section.title, passage: section.passage, entries: children)))
                    }
                }
            }
            return out
        }
        let text = walk(folio.entries, inheritedImages: false, wantImages: false)
        let images = walk(folio.entries, inheritedImages: false, wantImages: true)
        return (text.isEmpty ? nil : Folio(entries: text, font: folio.font, context: folio.context),
                images.isEmpty ? nil : Folio(entries: images, font: folio.font, context: folio.context),
                imageIDs)
    }

    /// An API the image questions can fall back to: a provider with a chosen model and a key
    /// (Ollama runs without one).
    static func apiConfigured(providerID: String?, modelChosen: Bool, hasKey: Bool) -> Bool {
        guard let providerID, modelChosen else { return false }
        return hasKey || providerID == "ollama"
    }
}

/// prompt.rs `text`: the system rules, then every text part, separated by a blank line; CR / CRLF
/// become LF (a textarea normalises line breaks, and the adapter compares the sent text).
enum DeepSeekPromptText {
    static func flatten(system: String, texts: [String]) -> String {
        var text = system
        for part in texts {
            text += "\n\n"
            text += part
        }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

/// The web reply is rendered markdown (usually a ```json fence). Returns the JSON text to parse.
enum DeepSeekReply {
    static func jsonText(_ content: String) -> String {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            // Drop the opening fence line and a closing fence.
            if let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            } else {
                text = ""
            }
            if let close = text.range(of: "```", options: .backwards) {
                text = String(text[..<close.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.hasPrefix("[") || text.hasPrefix("{") { return text }
        // Prose around the JSON: from the first bracket to the last matching one.
        let opens: [Character] = ["[", "{"]
        guard let start = text.firstIndex(where: { opens.contains($0) }) else { return text }
        let closing: Character = text[start] == "[" ? "]" : "}"
        guard let end = text.lastIndex(of: closing), end > start else { return text }
        return String(text[start...end])
    }
}

/// The document controller's methods, called like the desktop's `bridge_script` (contract.rs): only
/// in the top chat.deepseek.com document, every exception turned into a plain JSON answer. The
/// result is a JSON string (WKWebView bridges it as a String).
enum DeepSeekBridge {
    static func wrap(_ operation: String) -> String {
        """
        (() => {
          try {
            if (window.top !== window || window.location.origin !== 'https://chat.deepseek.com') return JSON.stringify({kind: 'target_skipped'});
            const controller = globalThis.__UXS_DEEPSEEK_B1__;
            if (!controller) return JSON.stringify({kind: 'bootstrap_missing'});
            return JSON.stringify(\(operation));
          } catch (error) { return JSON.stringify({kind: 'bridge_failed'}); }
        })()
        """
    }

    static var snapshot: String { wrap("{kind: 'snapshot', snapshot: controller.snapshot()}") }

    /// `start` / `read` take the identity (+ text / options) object; `ack` / `cancel` answer
    /// `{kind: 'confirmed', confirmed: Bool}` like the desktop.
    static func call(_ method: String, _ payload: JSON) -> String {
        let json = payload.serialized
        switch method {
        case "ack", "cancel":
            return wrap("{kind: 'confirmed', confirmed: controller.\(method)(\(json))}")
        default:
            return wrap("controller.\(method)(\(json))")
        }
    }

    static func bind(_ token: String) -> String {
        wrap("{kind: 'bound', bound: controller.bindDocument(\(JSON.string(token).serialized))}")
    }

    static var startAuthentication: String {
        wrap("{kind: 'auth_started', id: controller.startAuthenticationCheck()}")
    }

    static func readAuthentication(_ id: Int) -> String {
        wrap("{kind: 'auth', id: \(id), authentication: controller.readAuthenticationCheck(\(id))}")
    }
}

/// A JSON boolean (JSONSerialization may hand booleans over as 0 / 1 numbers).
func deepSeekFlag(_ json: JSON?) -> Bool? {
    switch json {
    case .bool(let value)?: return value
    case .int(let value)? where value == 0 || value == 1: return value == 1
    default: return nil
    }
}

/// One request's identity (contract.rs `Identity`).
struct DeepSeekIdentity: Equatable {
    var documentToken: String
    var bindingGeneration: Int
    var requestId: String

    var json: JSON {
        .object(["documentToken": .string(documentToken),
                 "bindingGeneration": .int(Int64(bindingGeneration)),
                 "requestId": .string(requestId)])
    }

    func envelope(text: String, timeoutMs: Int) -> JSON {
        guard case .object(var dict) = json else { return json }
        dict["text"] = .string(text)
        dict["options"] = .object(["timeoutMs": .int(Int64(timeoutMs))])
        return .object(dict)
    }

    init(documentToken: String, bindingGeneration: Int, requestId: String) {
        self.documentToken = documentToken
        self.bindingGeneration = bindingGeneration
        self.requestId = requestId
    }

    init?(_ json: JSON) {
        guard let token = json["documentToken"]?.stringValue,
              let generation = json["bindingGeneration"]?.intValue,
              let request = json["requestId"]?.stringValue else { return nil }
        self.init(documentToken: token, bindingGeneration: generation, requestId: request)
    }
}

/// The parts of the bootstrap snapshot the host needs (schema 1).
struct DeepSeekSnapshot: Equatable {
    var generation: Int
    var authenticationRevision: Int
    var apiAvailable: Bool
    var phase: String
    var pathBindable: Bool
    var sessionState: String
    var errorCode: String?
    var pageNotReadyTimedOut: Bool

    var ready: Bool { sessionState == "valid" }

    /// `{kind: 'snapshot', snapshot}` → snapshot; anything else (bootstrap missing, other page,
    /// unknown schema, inconsistent valid state) → nil. Like `parse_readout`.
    static func parse(_ raw: String?) -> DeepSeekSnapshot? {
        guard let raw, let json = try? JSON.parse(raw), json["kind"]?.stringValue == "snapshot",
              let s = json["snapshot"], s["schemaVersion"]?.intValue == 1,
              let generation = s["generation"]?.intValue,
              let phase = s["phase"]?.stringValue,
              let state = s["sessionState"]?.stringValue else { return nil }
        let snapshot = DeepSeekSnapshot(
            generation: generation,
            authenticationRevision: s["authenticationRevision"]?.intValue ?? 0,
            apiAvailable: deepSeekFlag(s["apiAvailable"]) ?? false,
            phase: phase,
            pathBindable: deepSeekFlag(s["pathBindable"]) ?? false,
            sessionState: state,
            errorCode: s["errorCode"]?.stringValue,
            pageNotReadyTimedOut: deepSeekFlag(s["pageNotReadyTimedOut"]) ?? false)
        if snapshot.ready && !(snapshot.apiAvailable && phase == "ready" && snapshot.pathBindable
                               && s["initialization"]?.stringValue == "fulfilled"
                               && deepSeekFlag(s["sessionPresent"]) == true) {
            return nil
        }
        return snapshot
    }
}

/// `start` answer (contract.rs `Ack`).
enum DeepSeekStartAck: Equatable {
    case accepted(DeepSeekIdentity)
    case rejected(String)
    case invalid

    static func parse(_ raw: String?) -> DeepSeekStartAck {
        guard let raw, let json = try? JSON.parse(raw), let kind = json["kind"]?.stringValue else { return .invalid }
        switch kind {
        case "accepted": return DeepSeekIdentity(json).map { .accepted($0) } ?? .invalid
        case "rejected": return .rejected(json["code"]?.stringValue ?? "UNKNOWN")
        default: return .invalid
        }
    }
}

/// `read` answer (contract.rs `Poll` + `Generation`), already checked against the identity.
enum DeepSeekPoll: Equatable {
    case pending
    case completed(String)
    /// failed / uncertain / rejected terminal result: its error code, whether it was never sent.
    case terminalFailure(code: String, status: String, notSent: Bool)
    case interrupted(String)
    case rejected(String)
    case invalid

    static func parse(_ raw: String?, expected: DeepSeekIdentity) -> DeepSeekPoll {
        guard let raw, let json = try? JSON.parse(raw), let kind = json["kind"]?.stringValue else { return .invalid }
        if kind == "rejected" { return .rejected(json["code"]?.stringValue ?? "UNKNOWN") }
        guard let identity = DeepSeekIdentity(json), identity == expected else { return .invalid }
        switch kind {
        case "pending":
            return .pending
        case "interrupted":
            return .interrupted(json["code"]?.stringValue ?? "REQUEST_INTERRUPTED")
        case "terminal":
            guard let result = json["result"], result["requestId"]?.stringValue == expected.requestId,
                  let status = result["status"]?.stringValue else { return .invalid }
            if status == "completed" {
                guard let content = result["content"]?.stringValue else { return .invalid }
                return .completed(content)
            }
            guard ["failed", "uncertain", "rejected"].contains(status) else { return .invalid }
            let code = result.pointer("/error/code")?.stringValue ?? "UPSTREAM_ERROR"
            let notSent = result.pointer("/error/delivery")?.stringValue == "not_sent"
            return .terminalFailure(code: code, status: status, notSent: notSent)
        default:
            return .invalid
        }
    }

    /// `ack` / `cancel` answer.
    static func confirmed(_ raw: String?) -> Bool {
        guard let raw, let json = try? JSON.parse(raw) else { return false }
        return json["kind"]?.stringValue == "confirmed" && deepSeekFlag(json["confirmed"]) == true
    }
}

/// Login check answer (authentication.js `Authentication`).
enum DeepSeekAuth: String, Equatable {
    case checking, authenticated, unauthenticated, unknown

    static func parse(_ raw: String?, id: Int) -> DeepSeekAuth? {
        guard let raw, let json = try? JSON.parse(raw), json["kind"]?.stringValue == "auth",
              json["id"]?.intValue == id,
              let status = json.pointer("/authentication/status")?.stringValue else { return nil }
        return DeepSeekAuth(rawValue: status)
    }

    static func startedID(_ raw: String?) -> Int? {
        guard let raw, let json = try? JSON.parse(raw), json["kind"]?.stringValue == "auth_started" else { return nil }
        return json["id"]?.intValue
    }
}

/// Why one web request did not give an answer. Every case ends the web part of that solve (no
/// automatic retry) and offers 「切回 API」.
enum DeepSeekFailure: Equatable, Error {
    case notLoggedIn
    case noConversation
    case pageNotReady(String)
    case busy
    case timeout
    case pageChanged
    case quarantined
    case adapter(String)
    case badAnswer

    /// The batch may have reached DeepSeek without us seeing the result: no further request on this
    /// document until the user checks the page (desktop: quarantine).
    var quarantines: Bool {
        switch self {
        case .timeout, .pageChanged: return true
        default: return false
        }
    }

    /// Native hint (user wording: 用户 / 本软件, never 你).
    var hint: String {
        switch self {
        case .notLoggedIn:
            return "DeepSeek 网页版还没有登录。请在 AI 设置 › 答题方式 里打开 DeepSeek 页面登录一次，或者切回 API 答题。"
        case .noConversation:
            return "DeepSeek 网页版还没有打开对话。请在 DeepSeek 页面里随便发一句话开一个对话，或者切回 API 答题。"
        case .pageNotReady(let detail):
            return "DeepSeek 页面还没准备好（\(detail)）。可以在 DeepSeek 页面里重新载入后再试，或者切回 API 答题。"
        case .busy:
            return "DeepSeek 网页版正在回答另一批题，等了太久仍未轮到，这批题已跳过。可以稍后再试，或者切回 API 答题。"
        case .timeout:
            return "DeepSeek 网页版 90 秒内没有回答完，这批题已跳过。为免重复提问，本软件暂停使用网页版，请打开 DeepSeek 页面看一眼再重新载入，或者切回 API 答题。"
        case .pageChanged:
            return "DeepSeek 页面在答题途中变了（切换了对话或页面刷新），这批题已跳过。请回到 DeepSeek 页面确认后重新载入，或者切回 API 答题。"
        case .quarantined:
            return "上一批题在 DeepSeek 网页版的结果不确定，为免重复提问已暂停使用网页版。请打开 DeepSeek 页面确认后点「重新载入」，或者切回 API 答题。"
        case .adapter(let code):
            return "DeepSeek 网页版没能完成这批题（\(DeepSeekFailure.describe(code))），已跳过。DeepSeek 改版或触发验证时可能出现这种情况，可以切回 API 答题。"
        case .badAnswer:
            return "DeepSeek 网页版的回答不是本软件能读懂的答案格式，这批题已跳过。可以切回 API 答题。"
        }
    }

    /// One short line for the log.
    var logText: String {
        switch self {
        case .notLoggedIn: return "未登录"
        case .noConversation: return "没有打开对话"
        case .pageNotReady(let detail): return "页面未就绪（\(detail)）"
        case .busy: return "正忙"
        case .timeout: return "超时"
        case .pageChanged: return "页面已变化"
        case .quarantined: return "上次结果不确定，已暂停"
        case .adapter(let code): return "适配器失败 \(code)"
        case .badAnswer: return "回答格式无法解析"
        }
    }

    /// A stable adapter / bootstrap code in plain words.
    static func describe(_ code: String) -> String {
        switch code {
        case "NOT_AUTHENTICATED": return "未登录或没有打开对话"
        case "COMPOSER_NOT_EMPTY": return "输入框里还有文字"
        case "PAGE_NOT_READY": return "页面未加载完成"
        case "BUSY": return "页面正在生成回答"
        case "SESSION_MISMATCH", "PAGE_NAVIGATED", "BINDING_CHANGED": return "对话已切换"
        case "SEND_FAILED", "SEND_UNCERTAIN": return "发送失败"
        case "RESPONSE_TIMEOUT": return "回答超时"
        case "RESPONSE_INTERRUPTED": return "回答被中断"
        case "CAPABILITY_UNAVAILABLE": return "页面控件找不到了"
        case "API_MISSING": return "适配脚本没有加载"
        default: return code
        }
    }

    /// Bootstrap snapshot (not ready) → the reason.
    static func notReady(_ snapshot: DeepSeekSnapshot?, auth: DeepSeekAuth?) -> DeepSeekFailure {
        if auth == .unauthenticated { return .notLoggedIn }
        guard let snapshot else { return .pageNotReady("适配脚本没有响应") }
        if !snapshot.apiAvailable { return .pageNotReady(describe("API_MISSING")) }
        if !snapshot.pathBindable { return auth == .authenticated ? .noConversation : .notLoggedIn }
        if let code = snapshot.errorCode { return .pageNotReady(describe(code)) }
        return .pageNotReady("正在载入对话")
    }

    /// A `start` rejection or a terminal `read` failure → the case.
    static func from(code: String) -> DeepSeekFailure {
        switch code {
        case "NOT_AUTHENTICATED": return .notLoggedIn
        case "BUSY": return .busy
        case "QUARANTINED": return .quarantined
        case "RESPONSE_TIMEOUT", "HOST_TIMEOUT": return .timeout
        case "BINDING_CHANGED", "DOCUMENT_DESTROYED", "PAGE_NAVIGATED", "SESSION_MISMATCH", "DOCUMENT_MISMATCH",
             "BINDING_NOT_READY":
            return .pageChanged
        default: return .adapter(code)
        }
    }
}

/// What the AI 设置 row / DeepSeek page header says about the login and conversation.
enum DeepSeekStatusText {
    static func line(auth: DeepSeekAuth?, snapshot: DeepSeekSnapshot?, loaded: Bool, paused: Bool) -> String {
        if !loaded { return "正在打开 DeepSeek…" }
        if paused { return "已暂停：上一批题的结果不确定，确认页面后点「重新载入」" }
        switch auth {
        case .unauthenticated?:
            return "还没有登录：请在下方页面用手机号或密码登录"
        case .authenticated?:
            guard let snapshot else { return "已登录，正在准备对话…" }
            if snapshot.ready { return "已登录，对话已就绪，可以答题" }
            if !snapshot.pathBindable { return "已登录：请在下方随便发一句话开一个对话" }
            if let code = snapshot.errorCode { return "已登录，但页面暂时不能答题：\(DeepSeekFailure.describe(code))" }
            return "已登录，正在准备对话…"
        case .unknown?:
            return "暂时无法确认登录状态，可以点「重新载入」再试"
        case .checking?, nil:
            return "正在检查登录状态…"
        }
    }

    /// `/a/chat/s/<uuid>` — the conversation the answers go to (remembered on the device).
    static func isChatPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 4, parts[0] == "a", parts[1] == "chat", parts[2] == "s" else { return false }
        let id = String(parts[3])
        return id.range(of: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$",
                        options: .regularExpression) != nil
    }
}

/// Settings / changelog wording (用户 / 本软件 / 我们, never 你).
enum DeepSeekWebText {
    static let sectionFooter = """
    实验性，默认关闭。选「DeepSeek 网页版（实验）」后，本软件会在单独的页面里打开 DeepSeek 网页（chat.deepseek.com），用户登录一次即可，登录状态只保存在本机，和学习通的网页完全分开。登录后请在页面里随便发一句话开一个对话，之后章节测验和作业的文字题都会发到这个对话里，回答取回后同样先自查再填写。

    限制：只发纯文字题，带图片或公式图片的题改用 API（AI 设置里配好了服务商和 API Key 时），否则跳过并写进日志；比 API 慢，每批题最多等 90 秒；同一时间只开一个对话；DeepSeek 改版后可能失效，也可能遇到验证码或风控。没登录、超时或页面变化时，这批题会跳过并提示，可以一键切回 API，本软件不会自动反复重试。考试始终使用 API，不使用网页版。
    """

    static let examFooter = "考试始终使用 API 答题，DeepSeek 网页版不会用于考试。"

    static let loginFooter = "建议用手机号验证码或密码登录（微信扫码需要另一台设备）。答题都在同一个对话里进行，对话太长时可以在页面里新开一个对话再发一句话。「退出登录」会清除本机保存的 DeepSeek 登录状态，并切回 API。"
}
