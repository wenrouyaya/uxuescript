import Foundation

/// 1.2 Beta (30): 「本地答案缓存」 (default on, AI 设置 › 本地答案缓存). Answers that passed the
/// self-check (`AnswerCheck`, i.e. whatever `Solver.solveFolio` / the DeepSeek path return) are kept on
/// this device under a SHA-256 of 题型 + 题干 + 选项 (in page order) + 空数 + the text of every material
/// the question reads. A question with a picture (its own or in a material) is never cached (the picture
/// is not part of the key). The next identical question is answered from the cache and not sent to the
/// model. Only the answer text is stored (no explanation, no question text); logs carry counts only.
/// Cleared by the user (with a confirm) and by 恢复出厂设置. Native only: no page script changes.
final class AnswerCache: @unchecked Sendable {
    static let shared = AnswerCache(fileURL: AnswerCache.defaultURL)

    /// Upper bound of stored answers (oldest dropped first).
    static let limit = 5000
    static let cachedExplanation = "本机答案缓存"

    private let lock = NSLock()
    private let fileURL: URL?
    private var items: [String: Item]?
    private var flag = true

    struct Item: Codable, Equatable {
        var a: String
        var t: Double
    }

    private struct Stored: Codable {
        var v: Int
        var items: [String: Item]
    }

    init(fileURL: URL?) {
        self.fileURL = fileURL
    }

    static var defaultURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("uXueScript", isDirectory: true).appendingPathComponent("answer-cache.json")
    }

    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return flag }
        set { lock.lock(); flag = newValue; lock.unlock() }
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return loadLocked().count
    }

    // MARK: Keys

    /// Whitespace-normalised text (trimmed, runs of whitespace → one space).
    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Key of one question, nil when it (or a material it reads) has a picture.
    static func key(_ question: Question, materials: [Passage]) -> String? {
        guard question.images.isEmpty, materials.allSatisfy({ $0.images.isEmpty }) else { return nil }
        let data = question.data
        let stem = normalize(data.stem)
        guard !stem.isEmpty else { return nil }
        var parts = ["uxs-answer-v1", normalize(data.kind), stem]
        parts.append(data.options.map(normalize).joined(separator: "\u{2}"))
        parts.append(data.blankCount.map(String.init) ?? "-")
        parts.append(materials.map { normalize($0.text) }.joined(separator: "\u{2}"))
        return SHA256Hex.hash(parts.joined(separator: "\u{1}"))
    }

    // MARK: Split a folio

    struct Split {
        /// What still needs the model (sections without questions left are dropped).
        var remaining: Folio
        /// Answers from the cache, on the page's question ids.
        var hits: [AnswerItem]
        /// question id → key, for every cacheable question that was not a hit (stored after solving).
        var keys: [String: String]
        var remainingQuestions: Int
    }

    func split(_ folio: Folio) -> Split {
        lock.lock()
        let stored = loadLocked()
        lock.unlock()
        return Self.split(folio, lookup: { stored[$0]?.a })
    }

    static func split(_ folio: Folio, lookup: (String) -> String?) -> Split {
        var hits: [AnswerItem] = []
        var keys: [String: String] = [:]
        var remainingCount = 0
        func walk(_ entries: [Entry], materials: [Passage]) -> [Entry] {
            var kept: [Entry] = []
            for entry in entries {
                switch entry {
                case .question(let question):
                    if let key = key(question, materials: materials) {
                        if let answer = lookup(key), !answer.isEmpty {
                            hits.append(AnswerItem(index: question.data.id, explanation: cachedExplanation, content: answer))
                            continue
                        }
                        keys[question.data.id] = key
                    }
                    remainingCount += 1
                    kept.append(entry)
                case .section(let section):
                    let chain = materials + (section.passage.map { [$0] } ?? [])
                    let inner = walk(section.entries, materials: chain)
                    if !inner.isEmpty {
                        kept.append(.section(FolioSection(title: section.title, passage: section.passage, entries: inner)))
                    }
                }
            }
            return kept
        }
        let entries = walk(folio.entries, materials: [])
        return Split(remaining: Folio(entries: entries, font: folio.font, context: folio.context), hits: hits, keys: keys,
                     remainingQuestions: remainingCount)
    }

    // MARK: Store

    /// Keeps the answers of questions that have a key (only answers that passed the self-check reach here).
    @discardableResult
    func store(_ answers: [AnswerItem], keys: [String: String], now: Date = Date()) -> Int {
        let pairs = answers.compactMap { answer -> (String, String)? in
            let content = answer.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let key = keys[answer.index], !content.isEmpty else { return nil }
            return (key, content)
        }
        guard !pairs.isEmpty else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        var stored = loadLocked()
        for (key, content) in pairs { stored[key] = Item(a: content, t: now.timeIntervalSince1970) }
        if stored.count > Self.limit {
            let drop = stored.sorted { $0.value.t < $1.value.t }.prefix(stored.count - Self.limit).map(\.key)
            for key in drop { stored.removeValue(forKey: key) }
        }
        items = stored
        saveLocked(stored)
        return pairs.count
    }

    func clear() {
        lock.lock()
        items = [:]
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        lock.unlock()
    }

    private func loadLocked() -> [String: Item] {
        if let items { return items }
        var loaded: [String: Item] = [:]
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.v == 1 {
            loaded = stored.items
        }
        items = loaded
        return loaded
    }

    private func saveLocked(_ stored: [String: Item]) {
        guard let fileURL else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Stored(v: 1, items: stored)) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}

/// Small SHA-256 (FIPS 180-4) so the key code is the same on the device and in the Linux host test.
enum SHA256Hex {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hash(_ text: String) -> String { hash(Array(text.utf8)) }

    static func hash(_ input: [UInt8]) -> String {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = input
        let bitLength = UInt64(input.count) &* 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { message.append(UInt8((bitLength >> UInt64(shift)) & 0xff)) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        var w = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: message.count, by: 64) {
            for i in 0..<16 {
                let b = chunk + i * 4
                w[i] = UInt32(message[b]) << 24 | UInt32(message[b + 1]) << 16 | UInt32(message[b + 2]) << 8 | UInt32(message[b + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }
}
