import Foundation

// 1.2 Beta (30): 本地答案缓存 — key, split, store (plain executable; CI: swiftc Folio.swift JSON.swift
// AnswerCache.swift main.swift).

var failures = 0
var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

func q(_ id: String, _ kind: String = "单选题", _ stem: String, _ options: [String] = ["甲", "乙"], images: [QuestionImage] = []) -> Question {
    Question(data: QuestionData(id: id, kind: kind, stem: stem, options: options, blankCount: nil), images: images)
}

// SHA-256 test vectors (FIPS 180-4 examples).
expect(SHA256Hex.hash("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 empty")
expect(SHA256Hex.hash("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
expect(SHA256Hex.hash("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "sha256 two blocks")
expect(SHA256Hex.hash(String(repeating: "a", count: 1000)).count == 64, "sha256 long input")

// Keys.
let base = q("1", "单选题", "1+1=?", ["1", "2"])
let k1 = AnswerCache.key(base, materials: [])
expect(k1 != nil && k1!.count == 64, "plain question has a key")
expect(AnswerCache.key(q("9", "单选题", "  1+1=?\n", [" 1", "2 "]), materials: []) == k1, "id and whitespace do not change the key")
expect(AnswerCache.key(q("1", "多选题", "1+1=?", ["1", "2"]), materials: []) != k1, "kind is part of the key")
expect(AnswerCache.key(q("1", "单选题", "1+1=?", ["2", "1"]), materials: []) != k1, "option order is part of the key")
expect(AnswerCache.key(q("1", "单选题", "1+2=?", ["1", "2"]), materials: []) != k1, "stem is part of the key")
expect(AnswerCache.key(base, materials: [Passage(text: "材料一", images: [])]) != k1, "material text is part of the key")
expect(AnswerCache.key(q("1", "单选题", "图中是什么", images: [QuestionImage(marker: "[图1]", url: "https://p.ananas.chaoxing.com/x.png")]), materials: []) == nil, "pictures → no key")
expect(AnswerCache.key(base, materials: [Passage(text: "材料", images: [QuestionImage(marker: "m", url: "u")])]) == nil, "picture in material → no key")
expect(AnswerCache.key(q("1", "单选题", "   "), materials: []) == nil, "empty stem → no key")

// Split.
let section = FolioSection(title: "一、阅读", passage: Passage(text: "材料一", images: []), entries: [.question(q("3", "单选题", "材料题"))])
let picSection = FolioSection(title: "二、看图", passage: Passage(text: "图", images: [QuestionImage(marker: "m", url: "u")]), entries: [.question(q("4", "单选题", "看图题"))])
let folio = Folio(entries: [.question(base), .question(q("2", "判断题", "地球是圆的", ["对", "错"])), .section(section), .section(picSection)],
                  font: nil, context: FolioContext())
var none = AnswerCache.split(folio, lookup: { _ in nil })
expect(none.hits.isEmpty && none.remainingQuestions == 4 && none.keys.count == 3, "no hits: everything remains, 3 cacheable")
expect(none.keys["4"] == nil, "picture-material question not cacheable")
let materialKey = none.keys["3"]!
let some = AnswerCache.split(folio, lookup: { $0 == k1 || $0 == materialKey ? "B" : nil })
expect(some.hits.map(\.index).sorted() == ["1", "3"] && some.hits.allSatisfy { $0.content == "B" && $0.explanation == AnswerCache.cachedExplanation }, "hits on page ids")
expect(some.remainingQuestions == 2 && some.keys.keys.sorted() == ["2"], "remaining + keys of misses only")
var remainingIDs: [String] = []
func ids(_ entries: [Entry]) { for e in entries { switch e { case .question(let x): remainingIDs.append(x.data.id); case .section(let s): ids(s.entries) } } }
ids(some.remaining.entries)
expect(remainingIDs == ["2", "4"], "remaining keeps order, drops emptied section")
expect(section.entries.count == 1, "original folio untouched")
let all = AnswerCache.split(Folio(entries: [.question(base)], font: nil, context: FolioContext()), lookup: { _ in "A" })
expect(all.remainingQuestions == 0 && all.remaining.entries.isEmpty && all.hits.count == 1, "all hits → nothing to ask")
expect(AnswerCache.split(folio, lookup: { _ in "" }).hits.isEmpty, "empty stored answer is not a hit")

// Store, reload, limit, clear.
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uxs-ac-\(UUID().uuidString)")
let url = dir.appendingPathComponent("answer-cache.json")
let cache = AnswerCache(fileURL: url)
expect(cache.count == 0, "empty at first")
let saved = cache.store([AnswerItem(index: "2", explanation: "解析不保存", content: " A "), AnswerItem(index: "x", explanation: "", content: "C"),
                         AnswerItem(index: "1", explanation: "", content: "")], keys: ["2": "k2", "1": "k1"])
expect(saved == 1 && cache.count == 1, "only keyed, non-empty answers are stored")
let fileText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
expect(fileText.contains("\"a\":\"A\"") && !fileText.contains("解析") && !fileText.contains("地球"), "file holds answers only (no explanation / question text)")
let reloaded = AnswerCache(fileURL: url)
expect(reloaded.count == 1, "reloaded from disk")
let hit = reloaded.split(Folio(entries: [.question(q("2", "判断题", "地球是圆的", ["对", "错"]))], font: nil, context: FolioContext()))
expect(hit.hits.isEmpty, "unrelated key k2 is not a real question key")
var many: [AnswerItem] = []
var manyKeys: [String: String] = [:]
for i in 0..<(AnswerCache.limit + 5) { many.append(AnswerItem(index: "\(i)", explanation: "", content: "A")); manyKeys["\(i)"] = "key\(i)" }
_ = reloaded.store(many, keys: manyKeys, now: Date(timeIntervalSince1970: 1000))
expect(reloaded.count == AnswerCache.limit, "capped at \(AnswerCache.limit)")
reloaded.clear()
expect(reloaded.count == 0 && !FileManager.default.fileExists(atPath: url.path), "clear empties memory and file")
expect(AnswerCache(fileURL: url).count == 0, "cleared stays cleared")
let disabled = AnswerCache(fileURL: nil)
disabled.enabled = false
expect(!disabled.enabled, "flag")
try? FileManager.default.removeItem(at: dir)

if failures == 0 {
    print("AnswerCache tests: \(checks)/\(checks) passed")
} else {
    print("AnswerCache tests: \(failures) of \(checks) FAILED")
    exit(1)
}
