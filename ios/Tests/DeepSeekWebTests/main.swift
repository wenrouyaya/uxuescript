import Foundation

// 1.2 Beta (27): DeepSeek 网页版 routing / fallback / handshake logic (DeepSeek/DeepSeekLogic.swift).
// Plain swiftc executable (no XCTest), like the other host tests.
//   deepseek-web-tests              → unit checks
//   deepseek-web-tests dump <dir>   → writes the bridge scripts for the JS handshake harness
//   deepseek-web-tests parse <dir>  → parses what the real bootstrap answered to those scripts

var failures = 0
var checks = 0
func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

func q(_ id: String, _ kind: String = "单选题", images: [QuestionImage] = []) -> Question {
    Question(data: QuestionData(id: id, kind: kind, stem: "题干 \(id)", options: ["A 甲", "B 乙"], blankCount: nil), images: images)
}
let picture = QuestionImage(marker: "图1", url: "https://p.ananas.chaoxing.com/x.png")

func ids(_ folio: Folio?) -> [String] {
    var out: [String] = []
    func walk(_ entries: [Entry]) {
        for entry in entries {
            switch entry {
            case .question(let question): out.append(question.data.id)
            case .section(let section): walk(section.entries)
            }
        }
    }
    walk(folio?.entries ?? [])
    return out
}

let identity = DeepSeekIdentity(documentToken: "n:document:3", bindingGeneration: 2, requestId: "n:request:1")
let arguments = CommandLine.arguments

if arguments.count == 3 && arguments[1] == "dump" {
    let dir = URL(fileURLWithPath: arguments[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let text = "你是答题助手。\r\n\r\n{\"questions\":[{\"id\":\"page_1\",\"kind\":\"单选题\",\"stem\":\"“引号”与 \\\\ 反斜杠\u{2028}换行\"}]}"
    let scripts: [String: String] = [
        "bind": DeepSeekBridge.bind("n:document:3"),
        "snapshot": DeepSeekBridge.snapshot,
        "start": DeepSeekBridge.call("start", identity.envelope(text: DeepSeekPromptText.flatten(system: text, texts: []), timeoutMs: 5000)),
        "read": DeepSeekBridge.call("read", identity.json),
        "ack": DeepSeekBridge.call("ack", identity.json),
        "cancel": DeepSeekBridge.call("cancel", identity.json),
        "authStart": DeepSeekBridge.startAuthentication,
        "authRead": DeepSeekBridge.readAuthentication(1),
        "text": DeepSeekPromptText.flatten(system: text, texts: []),
    ]
    for (name, script) in scripts {
        try! script.write(to: dir.appendingPathComponent("\(name).js"), atomically: true, encoding: .utf8)
    }
    print("dumped \(scripts.count) scripts")
    exit(0)
}

if arguments.count == 3 && arguments[1] == "parse" {
    let dir = URL(fileURLWithPath: arguments[2])
    func raw(_ name: String) -> String? { try? String(contentsOf: dir.appendingPathComponent("\(name).out"), encoding: .utf8) }
    expect(raw("bind")?.contains("\"bound\":true") == true, "document bound: \(raw("bind") ?? "nil")")
    let snapshot = DeepSeekSnapshot.parse(raw("snapshot"))
    expect(snapshot?.ready == true && snapshot?.generation == 2, "real snapshot ready, generation 2: \(raw("snapshot") ?? "nil")")
    expect(DeepSeekStartAck.parse(raw("start")) == .accepted(identity), "start accepted with our identity: \(raw("start") ?? "nil")")
    expect(DeepSeekPoll.parse(raw("read-pending"), expected: identity) == .pending, "pending while generating: \(raw("read-pending") ?? "nil")")
    if case .completed(let content)? = Optional(DeepSeekPoll.parse(raw("read-terminal"), expected: identity)) {
        let answers = try? PromptBuilderLite.parse(DeepSeekReply.jsonText(content))
        expect(answers == ["page_1": "A"], "completed reply parses to the answer: \(content)")
    } else {
        expect(false, "terminal completed: \(raw("read-terminal") ?? "nil")")
    }
    expect(raw("sent")?.hasPrefix("你是答题助手。\n\n{") == true && raw("sent")?.contains("\r") == false, "the composer got the LF text: \(raw("sent") ?? "nil")")
    expect(DeepSeekPoll.confirmed(raw("ack")), "ack confirmed: \(raw("ack") ?? "nil")")
    expect(DeepSeekAuth.startedID(raw("authStart")) == 1, "auth check started: \(raw("authStart") ?? "nil")")
    expect(DeepSeekAuth.parse(raw("authRead"), id: 1) == .authenticated, "auth authenticated: \(raw("authRead") ?? "nil")")
    expect(DeepSeekPoll.parse(raw("read-after-ack"), expected: identity) == .rejected("SLOT_MISSING"), "slot freed after ack")
    // Timeout document: the adapter's own timeout comes back as a terminal failure that was delivered.
    expect(DeepSeekPoll.parse(raw("timeout-terminal"), expected: identity) == .terminalFailure(code: "RESPONSE_TIMEOUT", status: "uncertain", notSent: false),
           "timeout → uncertain RESPONSE_TIMEOUT: \(raw("timeout-terminal") ?? "nil")")
    expect(DeepSeekStartAck.parse(raw("timeout-start-again")) == .rejected("QUARANTINED"), "after an uncertain result the page refuses more: \(raw("timeout-start-again") ?? "nil")")
    expect(DeepSeekFailure.from(code: "RESPONSE_TIMEOUT") == .timeout && DeepSeekFailure.from(code: "QUARANTINED") == .quarantined, "codes → failures")
    // Not logged in / no conversation documents.
    let home = DeepSeekSnapshot.parse(raw("home-snapshot"))
    expect(home?.pathBindable == false && home?.ready == false, "home page is not bindable: \(raw("home-snapshot") ?? "nil")")
    expect(DeepSeekFailure.notReady(home, auth: .authenticated) == .noConversation, "logged in, no conversation")
    expect(DeepSeekFailure.notReady(home, auth: .unauthenticated) == .notLoggedIn, "not logged in")
    expect(DeepSeekStartAck.parse(raw("home-start")) == .rejected("BINDING_NOT_READY"), "home page refuses start: \(raw("home-start") ?? "nil")")
    print(failures == 0 ? "DeepSeek handshake (real bootstrap): \(checks)/\(checks) passed" : "DeepSeek handshake: \(failures) of \(checks) FAILED")
    exit(failures == 0 ? 0 : 1)
}

/// Answer list parsing without Prompt.swift (its resources need the app bundle): index → content.
enum PromptBuilderLite {
    static func parse(_ text: String) throws -> [String: String] {
        let json = try JSON.parse(text)
        let list = json.arrayValue ?? json["answers"]?.arrayValue ?? []
        var out: [String: String] = [:]
        for item in list {
            if let index = item["index"]?.stringValue, let content = item["content"]?.stringValue { out[index] = content }
        }
        return out
    }
}

// MARK: Mode

do {
    expect(SolverMode.decode(nil) == .api && SolverMode.decode("garbage") == .api, "default / unknown → API")
    expect(SolverMode.decode("deepseekWeb") == .deepseekWeb && SolverMode.decode("api") == .api, "stored values")
    expect(SolverMode.api.title == "API（默认）" && SolverMode.deepseekWeb.title == "DeepSeek 网页版（实验）", "picker titles")
    expect(SolverMode.allCases.first == .api, "API listed first")
}

// MARK: Routing — 章节测验 / 作业 only, 考试 never

do {
    expect(DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: .course), "web mode + 章节测验 → web")
    expect(DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: .work), "web mode + 作业 → web")
    expect(!DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: .exam), "web mode + 考试 → API (hard rule)")
    for page in [PageType.courseOverview, .login, .mainSpace, .other, .unknown] {
        expect(!DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: page), "web mode + \(page) → API")
    }
    expect(!DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: nil), "unknown account / page → API")
    for page in [PageType.course, .work, .exam] {
        expect(!DeepSeekRouting.usesWeb(mode: .api, page: page), "API mode never uses the web page (\(page))")
        expect(DeepSeekRouting.apiReason(mode: .api, page: page) == nil, "no log line in API mode")
    }
    expect(DeepSeekRouting.apiReason(mode: .deepseekWeb, page: .exam)?.contains("考试始终使用 API") == true, "exam reason logged")
    expect(DeepSeekRouting.apiReason(mode: .deepseekWeb, page: .course) == nil, "course: no reason")
    // Real exam / work / course URLs through the classifier.
    let exam = URL(string: "https://mooc1.chaoxing.com/exam-ans/exam/test/reVersionTestStartNew?courseId=1")
    let preview = URL(string: "https://mooc1.chaoxing.com/mooc-ans/mooc2/exam/preview?x=1")
    let work = URL(string: "https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?workId=1")
    let course = URL(string: "https://mooc1.chaoxing.com/mycourse/studentstudy?chapterId=1")
    expect(!DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: URLClassifier.classify(exam)), "exam start page → API")
    expect(!DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: URLClassifier.classify(preview)), "exam preview → API")
    expect(DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: URLClassifier.classify(work)), "dowork → web")
    expect(DeepSeekRouting.usesWeb(mode: .deepseekWeb, page: URLClassifier.classify(course)), "studentstudy → web")
}

// MARK: Text-only split

do {
    let withPassageImage = FolioSection(title: "材料题", passage: Passage(text: "看图", images: [picture]),
                                        entries: [.question(q("3.1")), .question(q("3.2"))])
    let plainSection = FolioSection(title: "阅读", passage: Passage(text: "文字材料", images: []),
                                    entries: [.question(q("4.1")), .question(q("4.2", images: [picture]))])
    let folio = Folio(entries: [.question(q("1")), .question(q("2", images: [picture])), .section(withPassageImage), .section(plainSection)],
                      font: nil, context: FolioContext(course: "课程", chapter: "第一章", title: nil))
    let split = DeepSeekRouting.split(folio)
    expect(ids(split.text) == ["1", "4.1"], "text questions: \(ids(split.text))")
    expect(ids(split.images) == ["2", "3.1", "3.2", "4.2"], "image questions (own or material picture): \(ids(split.images))")
    expect(split.imageIDs == ["2", "3.1", "3.2", "4.2"], "image ids listed for the log")
    expect(split.text?.context.chapter == "第一章", "context kept")
    if case .section(let kept)? = split.text?.entries.last {
        expect(kept !== plainSection && kept.passage?.text == "文字材料" && kept.entries.count == 1, "section copied with its passage")
    } else {
        expect(false, "text keeps the plain section")
    }
    expect(split.text?.entries.count == 2, "section with only picture questions dropped from the text part")
    expect(ids(folio) == ["1", "2", "3.1", "3.2", "4.1", "4.2"] && plainSection.entries.count == 2, "original folio untouched")
    let onlyText = DeepSeekRouting.split(Folio(entries: [.question(q("1"))], font: nil, context: FolioContext()))
    expect(onlyText.images == nil && onlyText.imageIDs.isEmpty && ids(onlyText.text) == ["1"], "all text")
    let onlyImages = DeepSeekRouting.split(Folio(entries: [.question(q("1", images: [picture]))], font: nil, context: FolioContext()))
    expect(onlyImages.text == nil && ids(onlyImages.images) == ["1"], "all images")
    // Aliases first (as the solver does), then split: page_N ids on both sides.
    let (aliased, original) = QuestionAliases.apply(folio)
    let aliasedSplit = DeepSeekRouting.split(aliased)
    expect(ids(aliasedSplit.text) == ["page_1", "page_5"] && original["page_5"] == "4.1", "split after aliases")
}

// MARK: API fallback for picture questions

do {
    expect(DeepSeekRouting.apiConfigured(providerID: "deepseek", modelChosen: true, hasKey: true), "provider + model + key")
    expect(!DeepSeekRouting.apiConfigured(providerID: "deepseek", modelChosen: true, hasKey: false), "no key → not configured")
    expect(!DeepSeekRouting.apiConfigured(providerID: "deepseek", modelChosen: false, hasKey: true), "no model → not configured")
    expect(!DeepSeekRouting.apiConfigured(providerID: nil, modelChosen: true, hasKey: true), "no provider → not configured")
    expect(DeepSeekRouting.apiConfigured(providerID: "ollama", modelChosen: true, hasKey: false), "Ollama needs no key")
}

// MARK: Prompt text and reply

do {
    expect(DeepSeekPromptText.flatten(system: "规则\r\n第二行", texts: ["{\"a\":1}", "{\"questions\":[]}"]) == "规则\n第二行\n\n{\"a\":1}\n\n{\"questions\":[]}", "prompt.rs text: system + parts, LF")
    expect(DeepSeekPromptText.flatten(system: "a\rb", texts: []) == "a\nb", "lone CR → LF")
    let answer = "[{\"index\":\"page_1\",\"explanation\":\"x\",\"content\":\"A\"}]"
    expect(DeepSeekReply.jsonText("```json\n\(answer)\n```") == answer, "json fence stripped")
    expect(DeepSeekReply.jsonText("```\n\(answer)\n```") == answer, "bare fence stripped")
    expect(DeepSeekReply.jsonText("  \(answer)  ") == answer, "plain JSON")
    expect(DeepSeekReply.jsonText("答案如下：\n\(answer)\n以上。") == answer, "prose around the array")
    expect(DeepSeekReply.jsonText("结果：{\"answers\":[]} 完") == "{\"answers\":[]}", "prose around an object")
    expect(DeepSeekReply.jsonText("没有 JSON") == "没有 JSON", "nothing to extract → unchanged (parse fails → 回答格式无法解析)")
    expect((try? PromptBuilderLite.parse(DeepSeekReply.jsonText("```json\n\(answer)\n```"))) == ["page_1": "A"], "fenced reply parses")
}

// MARK: Bridge scripts and answers (contract.rs)

do {
    let start = DeepSeekBridge.call("start", identity.envelope(text: "题目", timeoutMs: 90_000))
    expect(start.contains("controller.start({") && start.contains("\"timeoutMs\":90000") && start.contains("\"requestId\":\"n:request:1\""), "start envelope")
    expect(start.contains("window.location.origin !== 'https://chat.deepseek.com'") && start.contains("JSON.stringify"), "top chat document only, JSON answer")
    expect(DeepSeekBridge.call("ack", identity.json).contains("{kind: 'confirmed', confirmed: controller.ack({"), "ack wraps confirmed")
    expect(DeepSeekBridge.call("cancel", identity.json).contains("confirmed: controller.cancel({"), "cancel wraps confirmed")
    expect(DeepSeekBridge.call("read", identity.json).contains("controller.read({"), "read")
    expect(DeepSeekBridge.bind("a'b\"c").contains("controller.bindDocument(\"a'b\\\"c\")"), "token escaped as a JSON string")

    func snap(_ extra: String = "") -> String {
        "{\"kind\":\"snapshot\",\"snapshot\":{\"schemaVersion\":1,\"generation\":2,\"authenticationRevision\":0,\"apiAvailable\":true,\"adapterVersion\":\"0.1.0\",\"phase\":\"ready\",\"initialization\":\"fulfilled\",\"attempts\":1,\"pathBindable\":true,\"sessionPresent\":true,\"sessionState\":\"valid\",\"errorCode\":null,\"pageNotReadyTimedOut\":false\(extra)}}"
    }
    expect(DeepSeekSnapshot.parse(snap())?.ready == true, "valid snapshot")
    expect(DeepSeekSnapshot.parse(snap().replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":2")) == nil, "unknown schema rejected")
    expect(DeepSeekSnapshot.parse(snap().replacingOccurrences(of: "\"phase\":\"ready\"", with: "\"phase\":\"failed\"")) == nil, "inconsistent valid snapshot rejected")
    expect(DeepSeekSnapshot.parse("{\"kind\":\"bootstrap_missing\"}") == nil && DeepSeekSnapshot.parse(nil) == nil && DeepSeekSnapshot.parse("garbage") == nil, "missing / timeout / garbage → nil")

    expect(DeepSeekStartAck.parse("{\"kind\":\"accepted\",\"documentToken\":\"n:document:3\",\"bindingGeneration\":2,\"requestId\":\"n:request:1\"}") == .accepted(identity), "accepted")
    expect(DeepSeekStartAck.parse("{\"kind\":\"rejected\",\"code\":\"BUSY\"}") == .rejected("BUSY"), "rejected")
    expect(DeepSeekStartAck.parse(nil) == .invalid && DeepSeekStartAck.parse("{\"kind\":\"bridge_failed\"}") == .invalid, "no answer → invalid (start unconfirmed)")

    let ids = "\"documentToken\":\"n:document:3\",\"bindingGeneration\":2,\"requestId\":\"n:request:1\""
    expect(DeepSeekPoll.parse("{\"kind\":\"pending\",\(ids)}", expected: identity) == .pending, "pending")
    expect(DeepSeekPoll.parse("{\"kind\":\"terminal\",\(ids),\"result\":{\"requestId\":\"n:request:1\",\"status\":\"completed\",\"content\":\"[]\",\"durationMs\":5}}", expected: identity) == .completed("[]"), "completed")
    expect(DeepSeekPoll.parse("{\"kind\":\"terminal\",\(ids),\"result\":{\"requestId\":\"other\",\"status\":\"completed\",\"content\":\"[]\",\"durationMs\":5}}", expected: identity) == .invalid, "foreign request id rejected")
    expect(DeepSeekPoll.parse("{\"kind\":\"pending\",\"documentToken\":\"x\",\"bindingGeneration\":2,\"requestId\":\"n:request:1\"}", expected: identity) == .invalid, "other document rejected")
    expect(DeepSeekPoll.parse("{\"kind\":\"terminal\",\(ids),\"result\":{\"requestId\":\"n:request:1\",\"status\":\"failed\",\"durationMs\":5,\"error\":{\"code\":\"NOT_AUTHENTICATED\",\"delivery\":\"not_sent\"}}}", expected: identity)
           == .terminalFailure(code: "NOT_AUTHENTICATED", status: "failed", notSent: true), "failed, not sent")
    expect(DeepSeekPoll.parse("{\"kind\":\"interrupted\",\(ids),\"code\":\"BINDING_CHANGED\"}", expected: identity) == .interrupted("BINDING_CHANGED"), "interrupted")
    expect(DeepSeekPoll.parse("{\"kind\":\"rejected\",\"code\":\"SLOT_MISSING\"}", expected: identity) == .rejected("SLOT_MISSING"), "slot missing")
    expect(DeepSeekPoll.confirmed("{\"kind\":\"confirmed\",\"confirmed\":true}") && !DeepSeekPoll.confirmed("{\"kind\":\"confirmed\",\"confirmed\":false}") && !DeepSeekPoll.confirmed(nil), "ack answers")
    expect(DeepSeekAuth.parse("{\"kind\":\"auth\",\"id\":3,\"authentication\":{\"status\":\"unauthenticated\",\"diagnostic\":null}}", id: 3) == .unauthenticated, "auth read")
    expect(DeepSeekAuth.parse("{\"kind\":\"auth\",\"id\":2,\"authentication\":{\"status\":\"authenticated\"}}", id: 3) == nil, "superseded auth check ignored")
}

// MARK: Fallback — every failure offers 「切回 API」, no retry, 用户 wording

do {
    let all: [DeepSeekFailure] = [.notLoggedIn, .noConversation, .pageNotReady("页面未加载完成"), .busy, .timeout, .pageChanged, .quarantined, .adapter("SEND_FAILED"), .badAnswer]
    for failure in all {
        expect(failure.hint.contains("切回 API"), "\(failure) offers 切回 API")
        expect(!failure.hint.contains("你") && !failure.logText.isEmpty, "\(failure) wording")
        expect(!failure.hint.contains("重试中") && !failure.hint.contains("自动重试"), "\(failure) never promises a retry")
    }
    expect(DeepSeekFailure.timeout.quarantines && DeepSeekFailure.pageChanged.quarantines && !DeepSeekFailure.notLoggedIn.quarantines, "uncertain outcomes pause the web page")
    expect(DeepSeekFailure.from(code: "NOT_AUTHENTICATED") == .notLoggedIn && DeepSeekFailure.from(code: "BINDING_CHANGED") == .pageChanged
           && DeepSeekFailure.from(code: "HOST_TIMEOUT") == .timeout && DeepSeekFailure.from(code: "BUSY") == .busy
           && DeepSeekFailure.from(code: "CAPABILITY_UNAVAILABLE") == .adapter("CAPABILITY_UNAVAILABLE"), "code mapping")
    expect(DeepSeekFailure.notReady(nil, auth: nil) == .pageNotReady("适配脚本没有响应"), "no bootstrap answer")
    let composer = DeepSeekSnapshot(generation: 1, authenticationRevision: 0, apiAvailable: true, phase: "failed", pathBindable: true,
                                    sessionState: "none", errorCode: "COMPOSER_NOT_EMPTY", pageNotReadyTimedOut: false)
    expect(DeepSeekFailure.notReady(composer, auth: .authenticated) == .pageNotReady("输入框里还有文字"), "composer not empty explained")
    let noAPI = DeepSeekSnapshot(generation: 0, authenticationRevision: 0, apiAvailable: false, phase: "failed", pathBindable: true,
                                 sessionState: "none", errorCode: "API_MISSING", pageNotReadyTimedOut: false)
    expect(DeepSeekFailure.notReady(noAPI, auth: nil) == .pageNotReady("适配脚本没有加载"), "adapter script missing")
}

// MARK: Status line and remembered conversation

do {
    expect(DeepSeekStatusText.line(auth: nil, snapshot: nil, loaded: false, paused: false).contains("正在打开"), "loading")
    expect(DeepSeekStatusText.line(auth: .unauthenticated, snapshot: nil, loaded: true, paused: false).contains("还没有登录"), "logged out")
    let home = DeepSeekSnapshot(generation: 0, authenticationRevision: 0, apiAvailable: true, phase: "waiting_path", pathBindable: false,
                                sessionState: "unbound", errorCode: nil, pageNotReadyTimedOut: false)
    expect(DeepSeekStatusText.line(auth: .authenticated, snapshot: home, loaded: true, paused: false).contains("发一句话开一个对话"), "needs a conversation")
    let ready = DeepSeekSnapshot(generation: 1, authenticationRevision: 0, apiAvailable: true, phase: "ready", pathBindable: true,
                                 sessionState: "valid", errorCode: nil, pageNotReadyTimedOut: false)
    expect(DeepSeekStatusText.line(auth: .authenticated, snapshot: ready, loaded: true, paused: false).contains("可以答题"), "ready")
    expect(DeepSeekStatusText.line(auth: .authenticated, snapshot: ready, loaded: true, paused: true).contains("已暂停"), "paused wins")
    expect(DeepSeekStatusText.isChatPath("/a/chat/s/11111111-1111-4111-8111-111111111111"), "chat path")
    expect(!DeepSeekStatusText.isChatPath("/") && !DeepSeekStatusText.isChatPath("/a/chat/s/abc") && !DeepSeekStatusText.isChatPath("/sign_in"), "other paths")
    for text in [DeepSeekWebText.sectionFooter, DeepSeekWebText.examFooter, DeepSeekWebText.loginFooter] {
        expect(!text.contains("你"), "用户 wording: \(text.prefix(20))")
    }
    let footer = DeepSeekWebText.sectionFooter
    for phrase in ["实验性", "默认关闭", "登录", "只保存在本机", "纯文字", "90 秒", "验证码", "风控", "切回 API", "考试始终使用 API", "比 API 慢", "不会自动反复重试"] {
        expect(footer.contains(phrase), "settings footer explains \(phrase)")
    }
}

if failures == 0 {
    print("DeepSeek web tests: \(checks)/\(checks) passed")
} else {
    print("DeepSeek web tests: \(failures) of \(checks) FAILED")
    exit(1)
}
