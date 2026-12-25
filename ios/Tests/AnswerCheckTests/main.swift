import Foundation

// 1.1 (26): page-local aliases and per-question answer checks (Quiz/AnswerCheck.swift).
// Plain swiftc executable (no XCTest), like the other host tests.

var failures = 0
var checks = 0
func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

func q(_ id: String, _ kind: String, _ options: [String] = [], blanks: Int? = nil) -> Question {
    Question(data: QuestionData(id: id, kind: kind, stem: "题干", options: options, blankCount: blanks), images: [])
}
func a(_ index: String, _ content: String) -> AnswerItem {
    AnswerItem(index: index, explanation: "", content: content)
}

// Aliases: page order, sections kept, ids restored.
do {
    let section = FolioSection(title: "3. 阅读理解", passage: Passage(text: "材料", images: []),
                               entries: [.question(q("3.1", "单选题", ["A x", "B y"])), .question(q("3.2", "单选题", ["A x", "B y"]))])
    let folio = Folio(entries: [.question(q("1", "单选题", ["A x", "B y"])), .question(q("1", "判断题", ["A 对", "B 错"])), .section(section)],
                      font: nil, context: FolioContext())
    let (aliased, original) = QuestionAliases.apply(folio)
    var ids: [String] = []
    func collect(_ entries: [Entry]) {
        for entry in entries {
            switch entry {
            case .question(let question): ids.append(question.data.id)
            case .section(let s): collect(s.entries)
            }
        }
    }
    collect(aliased.entries)
    expect(ids == ["page_1", "page_2", "page_3", "page_4"], "aliases in page order: \(ids)")
    expect(original["page_1"] == "1" && original["page_2"] == "1" && original["page_3"] == "3.1" && original["page_4"] == "3.2", "alias table")
    // The original folio is untouched (sections are classes: deep copy).
    var originalIDs: [String] = []
    func collectOriginal(_ entries: [Entry]) {
        for entry in entries {
            switch entry {
            case .question(let question): originalIDs.append(question.data.id)
            case .section(let s): collectOriginal(s.entries)
            }
        }
    }
    collectOriginal(folio.entries)
    expect(originalIDs == ["1", "1", "3.1", "3.2"], "original folio unchanged: \(originalIDs)")
    if case .section(let copied)? = aliased.entries.last {
        expect(copied.title == "3. 阅读理解" && copied.passage?.text == "材料", "section kept")
    } else {
        expect(false, "section kept")
    }
    let restored = QuestionAliases.restore([a("page_3", "B"), a("7", "A"), a("page_1", "A")], original: original)
    expect(restored.map(\.index) == ["3.1", "1"], "restore maps aliases and drops unknown ids: \(restored.map(\.index))")
    expect(QuestionAliases.describe("page_3", original: original) == "page_3（页面题号 3.1）", "describe")
}

// Labels.
do {
    expect(AnswerCheck.labels(["A 北京", "B 上海", "C. 广州", "D、深圳"]) == ["A", "B", "C", "D"], "labels with separators")
    expect(AnswerCheck.labels(["A", "B"]) == ["A", "B"], "bare labels")
    expect(AnswerCheck.labels(["北京", "上海"]) == ["A", "B"], "positional fallback")
}

// Per-question checks (same rules as injected/chaoxing/questions/validate.js).
do {
    let single = q("1", "单选题", ["A 北京", "B 上海"]).data
    expect(AnswerCheck.problem(single, a("1", "B")) == nil, "single ok")
    expect(AnswerCheck.problem(single, a("1", " b ")) == nil, "single lower-case ok")
    expect(AnswerCheck.problem(single, a("1", "C"))?.contains("不是本题的一个选项") == true, "single invalid letter")
    expect(AnswerCheck.problem(single, a("1", "AB"))?.contains("不是本题的一个选项") == true, "single two letters")
    expect(AnswerCheck.problem(single, a("1", "")) == "答案为空", "empty")
    expect(AnswerCheck.problem(single, nil) == "没有返回答案", "missing")
    let judge = q("2", "判断题", ["A 对", "B 错"]).data
    expect(AnswerCheck.problem(judge, a("2", "A")) == nil, "judge ok")
    expect(AnswerCheck.problem(judge, a("2", "对")) != nil, "judge text rejected")
    let multi = q("3", "多选题", ["A 1", "B 2", "C 3"]).data
    expect(AnswerCheck.problem(multi, a("3", "AC")) == nil, "multi ok")
    expect(AnswerCheck.problem(multi, a("3", "A、C")) == nil, "multi with separator ok")
    expect(AnswerCheck.problem(multi, a("3", "AD"))?.contains("本题没有的选项 D") == true, "multi invalid")
    expect(AnswerCheck.problem(multi, a("3", "AA"))?.contains("重复") == true, "multi duplicate")
    expect(AnswerCheck.problem(multi, a("3", "A 和 C"))?.contains("选项以外") == true, "multi stray text")
    let blanks = q("4", "填空题", blanks: 2).data
    expect(AnswerCheck.problem(blanks, a("4", "2;4")) == nil, "blanks ok")
    expect(AnswerCheck.problem(blanks, a("4", "2"))?.contains("填空需要 2 个答案，收到 1 个") == true, "blank count")
    expect(AnswerCheck.problem(blanks, a("4", "2; ")) == "填空答案里有空项", "empty blank")
    expect(AnswerCheck.problem(q("5", "简答题").data, a("5", "一段回答")) == nil, "essay ok")
    expect(AnswerCheck.problem(q("6", "单选题", []).data, a("6", "B")) == nil, "no options: single letter ok")
}

// Review of one reply: first answer per id counts, unknown ids ignored, order kept.
do {
    let questions = [q("page_1", "单选题", ["A x", "B y"]), q("page_2", "多选题", ["A x", "B y", "C z"]), q("page_3", "填空题", blanks: 1)]
    let review = AnswerCheck.review([a("page_2", "AB"), a("page_1", "C"), a("page_1", "A"), a("9", "A"), a(" page_3 ", "答案")],
                                    questions: questions)
    expect(review.answers.map(\.index) == ["page_2", "page_3"], "accepted: \(review.answers.map(\.index))")
    expect(review.failed.map(\.id) == ["page_1"], "failed: \(review.failed.map(\.id))")
    expect(review.failed.first?.reason.contains("不是本题的一个选项") == true, "reason")
}

// 1.4.6 (56): text answers keep only the answer body; leading meta wrappers are stripped.
do {
    let short = q("8", "简答题")
    let wrapped = AnswerCheck.review([a("8", "此问题可以从以下几个方面回答：植物利用光能合成有机物。")], questions: [short])
    expect(wrapped.answers.first?.content == "植物利用光能合成有机物。", "strip short-answer lead-in: \(wrapped.answers.first?.content ?? "nil")")
    let reply = AnswerCheck.review([a("8", "回答如下：\n酶降低了反应的活化能。")], questions: [short])
    expect(reply.answers.first?.content == "酶降低了反应的活化能。", "strip 回答如下 with newline")
    let nested = AnswerCheck.review([a("8", "这道题可以这样回答：回答如下：正文内容")], questions: [short])
    expect(nested.answers.first?.content == "正文内容", "strip repeated lead-ins")
    let calc = AnswerCheck.review([a("9", "解答如下：S = 3 × 2 = 6")], questions: [q("9", "计算题")])
    expect(calc.answers.first?.content == "S = 3 × 2 = 6", "strip calculation lead-in")
    let normal = AnswerCheck.review([a("8", "植物利用光能合成有机物。")], questions: [short])
    expect(normal.answers.first?.content == "植物利用光能合成有机物。", "plain answer unchanged")
    let noColon = AnswerCheck.review([a("8", "此问题可以从酶的作用角度展开")], questions: [short])
    expect(noColon.answers.first?.content == "此问题可以从酶的作用角度展开", "no colon means body, keep")
    let single = AnswerCheck.review([a("10", "回答如下：A")], questions: [q("10", "单选题", ["A x", "B y"])])
    expect(single.answers.isEmpty && single.failed.map(\.id) == ["10"], "objective answers are not cleaned")
}

print("AnswerCheck tests: \(failures == 0 ? "\(checks)/\(checks) passed" : "\(failures) of \(checks) FAILED")")
exit(failures == 0 ? 0 : 1)
