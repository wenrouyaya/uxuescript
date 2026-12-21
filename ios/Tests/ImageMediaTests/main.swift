import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// 1.2 Beta (29): image type from magic bytes (Core/ImageDownloader.swift) and one unreadable
// picture skipping only its own question (MediaLoader.loadEach + PromptBuilder.prepare).
// Plain swiftc executable (no XCTest), like the other host tests. Resources is stubbed here.

enum Resources {
    static func text(_ path: String) -> String? { "RULE \(path)" }
}

var failures = 0
var checks = 0
func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D])
let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10])
let gif = Data("GIF89a....".utf8)
let gif87 = Data("GIF87a....".utf8)
let webp = Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBPVP8 ".utf8)
let html = Data("<html>".utf8)

// Sniffing.
expect(ImageDownloader.sniff(png) == "image/png", "png")
expect(ImageDownloader.sniff(jpeg) == "image/jpeg", "jpeg")
expect(ImageDownloader.sniff(gif) == "image/gif", "gif89a")
expect(ImageDownloader.sniff(gif87) == "image/gif", "gif87a")
expect(ImageDownloader.sniff(webp) == "image/webp", "webp")
expect(ImageDownloader.sniff(html) == nil, "html rejected")
expect(ImageDownloader.sniff(Data()) == nil, "empty rejected")
expect(ImageDownloader.sniff(Data([0x89, 0x50, 0x4E])) == nil, "short png prefix rejected")
expect(ImageDownloader.sniff(Data("RIFF\u{0}\u{0}\u{0}\u{0}WAVE".utf8)) == nil, "RIFF WAVE rejected")
expect(ImageDownloader.sniff(Data("<svg xmlns".utf8)) == nil, "svg rejected")

// Declared types (single, parameters, merged duplicate header, jpg alias).
expect(ImageDownloader.declared("image/png") == ["image/png"], "declared single")
expect(ImageDownloader.declared("image/jpeg;charset=UTF-8") == ["image/jpeg"], "declared params")
expect(ImageDownloader.declared("application/octet-stream, image/jpeg;charset=UTF-8") == ["application/octet-stream", "image/jpeg"], "merged duplicate header")
expect(ImageDownloader.declared("IMAGE/JPG") == ["image/jpeg"], "jpg alias + case")
expect(ImageDownloader.declared(nil).isEmpty, "no header")

// Issue #71: PNG served as octet-stream + image/jpeg → png.
func mime(_ data: Data, _ header: String?) -> String? {
    if case .success(let value) = ImageDownloader.resolveMime(data: data, contentType: header) { return value }
    return nil
}
expect(mime(png, "application/octet-stream, image/jpeg;charset=UTF-8") == "image/png", "#71 merged header → real png")
expect(mime(png, "application/octet-stream") == "image/png", "octet-stream png")
expect(mime(png, "image/jpeg") == "image/png", "png declared jpeg → png")
expect(mime(jpeg, "image/png") == "image/jpeg", "jpeg declared png → jpeg")
expect(mime(jpeg, nil) == "image/jpeg", "no header jpeg")
expect(mime(webp, "image/webp") == "image/webp", "webp ok")
expect(mime(html, "image/png") == nil, "html declared png rejected")
expect(mime(html, "text/html") == nil, "html rejected")
if case .failure(let error) = ImageDownloader.resolveMime(data: html, contentType: "text/html; charset=utf-8") {
    expect(error.message.contains("text/html"), "error names the declared type: \(error.message)")
} else { expect(false, "html must fail") }
// Size and host limits unchanged.
expect(ImageDownloader.maxImageBytes == 5 * 1024 * 1024, "5 MiB per image")
expect(MediaLoader.maxBatchBytes == 14 * 1024 * 1024, "14 MiB per batch")

// MediaLoader.loadEach / PromptBuilder.prepare with a fake download.
func img(_ marker: String, _ url: String) -> QuestionImage { QuestionImage(marker: marker, url: url) }
func question(_ id: String, _ images: [QuestionImage] = []) -> ScopedQuestion {
    ScopedQuestion(question: Question(data: QuestionData(id: id, kind: "单选题", stem: "题干 \(id)", options: ["A 1", "B 2"], blankCount: nil),
                                      images: images), passages: [])
}
let fetch: MediaLoader.Fetch = { url in
    if url.contains("bad") { throw QuizError("图片下载失败 (404): \(url)") }
    if url.contains("big") { return ("image/png", Data(count: 8 * 1024 * 1024)) }
    return ("image/png", png)
}
func run<T>(_ body: @escaping () async throws -> T) -> Result<T, Error> {
    let box = ResultBox<T>()
    let done = DispatchSemaphore(value: 0)
    Task {
        do { box.value = .success(try await body()) } catch { box.value = .failure(error) }
        done.signal()
    }
    done.wait()
    return box.value!
}
final class ResultBox<T>: @unchecked Sendable { var value: Result<T, Error>? }

func imageOwners(_ prompt: Prompt?) -> [String] {
    (prompt?.parts ?? []).compactMap { if case .image(let i) = $0 { return "\(i.owner)/\(i.marker)" } else { return nil } }
}
func texts(_ prompt: Prompt?) -> String {
    (prompt?.parts ?? []).compactMap { if case .text(let t) = $0 { return t } else { return nil } }.joined(separator: "\n")
}

// One bad picture on question 2 of 3: only question 2 is skipped.
do {
    let batch = Batch(context: FolioContext(), materials: [],
                      questions: [question("page_1", [img("图片1", "https://x/ok1")]),
                                  question("page_2", [img("图片1", "https://x/ok2"), img("图片2", "https://x/bad")]),
                                  question("page_3", [img("图片1", "https://x/ok3")])])
    switch run({ try await PromptBuilder.prepare(batch, fetch: fetch) }) {
    case .success(let p):
        expect(p.skipped.map { $0.id } == ["page_2"], "only page_2 skipped: \(p.skipped)")
        expect(p.skipped.first?.reason.contains("[图片2] 无法读取") == true, "reason names the picture: \(p.skipped)")
        expect(p.batch.questions.map { $0.question.data.id } == ["page_1", "page_3"], "kept questions")
        expect(imageOwners(p.prompt) == ["题号 page_1/图片1", "题号 page_3/图片1"], "images of kept questions only: \(imageOwners(p.prompt))")
        expect(!texts(p.prompt).contains("page_2"), "page_2 not in the prompt")
        expect(texts(p.prompt).contains("page_1") && texts(p.prompt).contains("page_3"), "others in the prompt")
    case .failure(let e): expect(false, "prepare threw \(e)")
    }
}
// No pictures: nothing downloaded, nothing skipped.
do {
    let batch = Batch(context: FolioContext(), materials: [], questions: [question("page_1"), question("page_2")])
    let never: MediaLoader.Fetch = { _ in throw QuizError("must not download") }
    switch run({ try await PromptBuilder.prepare(batch, fetch: never) }) {
    case .success(let p):
        expect(p.skipped.isEmpty && p.prompt != nil && p.batch.questions.count == 2, "text-only batch unchanged")
    case .failure(let e): expect(false, "prepare threw \(e)")
    }
}
// Every question's picture fails: no prompt, every question skipped, no throw.
do {
    let batch = Batch(context: FolioContext(), materials: [],
                      questions: [question("page_1", [img("图片1", "https://x/bad1")]), question("page_2", [img("图片1", "https://x/bad2")])])
    switch run({ try await PromptBuilder.prepare(batch, fetch: fetch) }) {
    case .success(let p):
        expect(p.prompt == nil && p.skipped.count == 2 && p.batch.questions.isEmpty, "all skipped, nothing to send")
    case .failure(let e): expect(false, "prepare threw \(e)")
    }
}
// A shared material's picture fails: every question of the batch reads it → all skipped.
do {
    let material = Material(id: "p.1", title: "材料", text: "见图", images: [img("图片1", "https://x/bad")])
    let batch = Batch(context: FolioContext(), materials: [material],
                      questions: [question("page_1"), question("page_2", [img("图片1", "https://x/ok")])])
    switch run({ try await PromptBuilder.prepare(batch, fetch: fetch) }) {
    case .success(let p):
        expect(p.prompt == nil && p.skipped.map { $0.id } == ["page_1", "page_2"], "material failure skips its questions")
        expect(p.skipped.first?.reason.contains("材料 p.1") == true, "reason names the material")
    case .failure(let e): expect(false, "prepare threw \(e)")
    }
}
// Material ok + one question bad: material image stays first, question images follow in order.
do {
    let material = Material(id: "p.1", title: "材料", text: "见图", images: [img("图片1", "https://x/m")])
    let batch = Batch(context: FolioContext(), materials: [material],
                      questions: [question("page_1", [img("图片1", "https://x/bad")]), question("page_2", [img("图片1", "https://x/ok")])])
    switch run({ try await PromptBuilder.prepare(batch, fetch: fetch) }) {
    case .success(let p):
        expect(imageOwners(p.prompt) == ["材料 p.1/图片1", "题号 page_2/图片1"], "assemble order: \(imageOwners(p.prompt))")
        expect(p.skipped.map { $0.id } == ["page_1"], "page_1 skipped")
    case .failure(let e): expect(false, "prepare threw \(e)")
    }
}
// 14 MiB total still fails the batch (unchanged limit).
do {
    let batch = Batch(context: FolioContext(), materials: [],
                      questions: [question("page_1", [img("图片1", "https://x/big1")]), question("page_2", [img("图片1", "https://x/big2")])])
    if case .failure(let e) = run({ try await PromptBuilder.prepare(batch, fetch: fetch) }) {
        expect("\(e)".contains("14 MiB"), "batch cap: \(e)")
    } else { expect(false, "16 MiB batch must fail") }
}
// Unsupported kind is still checked before any download.
do {
    var q = question("page_1", [img("图片1", "https://x/ok")])
    q.question.data.kind = "未知题"
    let batch = Batch(context: FolioContext(), materials: [], questions: [q])
    let never: MediaLoader.Fetch = { _ in throw QuizError("must not download") }
    if case .failure(let e) = run({ try await PromptBuilder.prepare(batch, fetch: never) }) {
        expect("\(e)".contains("尚未支持"), "kind check first: \(e)")
    } else { expect(false, "unsupported kind must fail") }
}
// The old all-or-nothing loader still throws on the first failure.
do {
    let sources: [(owner: String, images: [QuestionImage])] = [("题号 1", [img("图片1", "https://x/bad")])]
    switch run({ try await MediaLoader.loadEach(sources, fetch: fetch) }) {
    case .success(let o): expect(o.failed[0]?.contains("题号 1 的 [图片1] 无法读取") == true && o.images.isEmpty, "loadEach reports owner 0")
    case .failure(let e): expect(false, "loadEach threw \(e)")
    }
}

print("ImageMedia tests: \(checks - failures)/\(checks) passed")
if failures > 0 { exit(1) }
