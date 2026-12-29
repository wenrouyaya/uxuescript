import Foundation
import CryptoKit

/// Port of src-tauri/src/core/quiz/{typr,mapper}.rs. Restores text obfuscated by the
/// `font-cxsecret` web font: each glyph outline is rebuilt in the Typr.js path format,
/// hashed (md5 of the compact `{"cmds":[...],"crds":[...]}` JSON, last 8 hex digits)
/// and looked up in the bundled table.json.
enum FontMapper {
    private static let table: [String: UInt32] = {
        guard let url = Resources.url("Data/table.json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            logError("内置字体哈希字典格式无效")
            return [:]
        }
        var result: [String: UInt32] = [:]
        result.reserveCapacity(raw.count)
        for (hash, value) in raw {
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
               number.int64Value >= 0, number.int64Value <= Int64(UInt32.max),
               Double(number.int64Value) == number.doubleValue {
                result[hash] = UInt32(number.int64Value)
            }
        }
        return result
    }()

    // MARK: Byte readers (big endian, bounds checked)

    private static func u8(_ d: [UInt8], _ o: Int) -> Int? {
        guard o >= 0, o < d.count else { return nil }
        return Int(d[o])
    }

    private static func u16(_ d: [UInt8], _ o: Int) -> Int? {
        guard o >= 0, o + 2 <= d.count else { return nil }
        return Int(d[o]) << 8 | Int(d[o + 1])
    }

    private static func i16(_ d: [UInt8], _ o: Int) -> Int? {
        guard let v = u16(d, o) else { return nil }
        return v >= 0x8000 ? v - 0x10000 : v
    }

    private static func u32(_ d: [UInt8], _ o: Int) -> Int? {
        guard o >= 0, o + 4 <= d.count else { return nil }
        return Int(d[o]) << 24 | Int(d[o + 1]) << 16 | Int(d[o + 2]) << 8 | Int(d[o + 3])
    }

    // MARK: SFNT tables

    private struct Tables {
        var records: [String: (offset: Int, length: Int)] = [:]
    }

    private static func readTables(_ font: [UInt8]) -> Tables? {
        guard let count = u16(font, 4) else { return nil }
        var tables = Tables()
        for index in 0..<count {
            let base = 12 + index * 16
            guard base + 16 <= font.count, let offset = u32(font, base + 8), let length = u32(font, base + 12) else {
                return nil
            }
            let tag = String(bytes: font[base..<base + 4], encoding: .isoLatin1) ?? ""
            guard offset + length <= font.count else { continue }
            tables.records[tag] = (offset, length)
        }
        return tables
    }

    private static func numberOfGlyphs(_ font: [UInt8], _ tables: Tables) -> Int? {
        guard let maxp = tables.records["maxp"] else { return nil }
        return u16(font, maxp.offset + 4)
    }

    /// `loca_offsets`: absolute offsets of each glyph inside the font data.
    private static func locaOffsets(_ font: [UInt8], _ tables: Tables, numGlyphs: Int) -> [Int]? {
        guard let head = tables.records["head"], let format = i16(font, head.offset + 50),
              let loca = tables.records["loca"], let glyf = tables.records["glyf"]
        else { return nil }
        let isLong = format == 1
        let entrySize = isLong ? 4 : 2
        var offsets: [Int] = []
        offsets.reserveCapacity(numGlyphs + 1)
        for index in 0...numGlyphs {
            let position = index * entrySize
            guard position + entrySize <= loca.length else { break }
            let value: Int?
            if isLong {
                value = u32(font, loca.offset + position)
            } else {
                value = u16(font, loca.offset + position).map { $0 * 2 }
            }
            guard let value else { return nil }
            offsets.append(glyf.offset + value)
        }
        return offsets
    }

    // MARK: cmap (formats 0, 4, 6, 12), mirroring ttf-parser's codepoints/glyph_index

    private static func cmapGlyphToChar(_ font: [UInt8], _ tables: Tables) -> [Int: Character]? {
        guard let cmap = tables.records["cmap"], let count = u16(font, cmap.offset + 2) else { return nil }
        var map: [Int: Character] = [:]
        func insert(_ gid: Int?, _ code: Int) {
            guard let gid, let scalar = Unicode.Scalar(UInt32(truncatingIfNeeded: code)) else { return }
            if map[gid] == nil { map[gid] = Character(scalar) }
        }
        for index in 0..<count {
            let record = cmap.offset + 4 + index * 8
            guard let subOffset = u32(font, record + 4) else { continue }
            let sub = cmap.offset + subOffset
            guard let format = u16(font, sub) else { continue }
            switch format {
            case 0:
                for code in 0..<256 {
                    insert(u8(font, sub + 6 + code), code)
                }
            case 4:
                guard let segX2 = u16(font, sub + 6) else { continue }
                let segCount = segX2 / 2
                let endCodes = sub + 14
                let startCodes = endCodes + segX2 + 2
                let deltas = startCodes + segX2
                let rangeOffsets = deltas + segX2
                for seg in 0..<segCount {
                    guard let end = u16(font, endCodes + seg * 2), let start = u16(font, startCodes + seg * 2),
                          start <= end else { continue }
                    // ttf-parser skips the 0xFFFF terminator segment when iterating.
                    if start == 0xFFFF && end == 0xFFFF { continue }
                    for code in start...end {
                        insert(format4Glyph(font, code: code, seg: seg, startCodes: startCodes, deltas: deltas,
                                            rangeOffsets: rangeOffsets), code)
                    }
                }
            case 6:
                guard let first = u16(font, sub + 6), let entries = u16(font, sub + 8) else { continue }
                for i in 0..<entries {
                    insert(u16(font, sub + 10 + i * 2), first + i)
                }
            case 12:
                guard let groups = u32(font, sub + 12) else { continue }
                for g in 0..<groups {
                    let base = sub + 16 + g * 12
                    guard let start = u32(font, base), let end = u32(font, base + 4), let startGlyph = u32(font, base + 8),
                          start <= end, end - start < 0x110000 else { continue }
                    for code in start...end {
                        let gid = startGlyph + (code - start)
                        insert(gid <= 0xFFFF ? gid : nil, code)
                    }
                }
            default:
                continue
            }
        }
        return map
    }

    private static func format4Glyph(_ font: [UInt8], code: Int, seg: Int, startCodes: Int, deltas: Int, rangeOffsets: Int) -> Int? {
        guard let start = u16(font, startCodes + seg * 2), let delta = i16(font, deltas + seg * 2),
              let rangeOffset = u16(font, rangeOffsets + seg * 2) else { return nil }
        if rangeOffset == 0 {
            return (code + delta) & 0xFFFF
        }
        if rangeOffset == 0xFFFF { return nil }
        let address = rangeOffsets + seg * 2 + rangeOffset + 2 * (code - start)
        guard let glyph = u16(font, address), glyph != 0 else { return nil }
        return (glyph + delta) & 0xFFFF
    }

    // MARK: Typr.js-compatible glyph path

    private struct TyprPath {
        var cmds: [String] = []
        var crds: [Int] = []
    }

    private static func midpoint(_ a: Int, _ b: Int) -> Int {
        Int((Double(a + b) * 0.5).rounded(.down))
    }

    private static func delta(_ d: [UInt8], _ offset: inout Int, _ flag: Int, _ short: Int, _ same: Int) -> Int? {
        if flag & short != 0 {
            guard let v = u8(d, offset) else { return nil }
            offset += 1
            return flag & same != 0 ? v : -v
        } else if flag & same == 0 {
            guard let v = i16(d, offset) else { return nil }
            offset += 2
            return v
        }
        return 0
    }

    private static func parseGlyph(_ d: [UInt8]) -> TyprPath? {
        guard let contourCount = i16(d, 0), contourCount > 0, d.count >= 10 else { return nil }
        var offset = 10
        var endPoints: [Int] = []
        for _ in 0..<contourCount {
            guard let v = u16(d, offset) else { return nil }
            endPoints.append(v)
            offset += 2
        }
        guard let instructionLength = u16(d, offset) else { return nil }
        offset += 2 + instructionLength
        guard let last = endPoints.last else { return nil }
        let pointCount = last + 1
        var flags: [Int] = []
        flags.reserveCapacity(pointCount)
        while flags.count < pointCount {
            guard let flag = u8(d, offset) else { return nil }
            offset += 1
            flags.append(flag)
            if flag & 0x08 != 0 {
                guard let repeatCount = u8(d, offset) else { return nil }
                offset += 1
                for _ in 0..<repeatCount { flags.append(flag) }
            }
        }
        guard flags.count == pointCount else { return nil }
        var xs: [Int] = []
        xs.reserveCapacity(pointCount)
        var x = 0
        for flag in flags {
            guard let dx = delta(d, &offset, flag, 0x02, 0x10) else { return nil }
            x += dx
            xs.append(x)
        }
        var ys: [Int] = []
        ys.reserveCapacity(pointCount)
        var y = 0
        for flag in flags {
            guard let dy = delta(d, &offset, flag, 0x04, 0x20) else { return nil }
            y += dy
            ys.append(y)
        }

        var path = TyprPath()
        var first = 0
        for lastPoint in endPoints {
            if first > lastPoint || lastPoint >= xs.count { return nil }
            contour(&path, flags, xs, ys, first, lastPoint)
            path.cmds.append("Z")
            first = lastPoint + 1
        }
        return path
    }

    private static func contour(_ path: inout TyprPath, _ flags: [Int], _ xs: [Int], _ ys: [Int], _ first: Int, _ last: Int) {
        for point in first...last {
            let previous = point == first ? last : point - 1
            let next = point == last ? first : point + 1
            let x = xs[point], y = ys[point]
            let previousOn = flags[previous] & 1 != 0
            let on = flags[point] & 1 != 0
            let nextOn = flags[next] & 1 != 0

            if point == first {
                let move: (Int, Int)
                if on && !previousOn {
                    move = (x, y)
                } else if previousOn {
                    move = (xs[previous], ys[previous])
                } else {
                    move = (midpoint(xs[previous], x), midpoint(ys[previous], y))
                }
                path.cmds.append("M")
                path.crds.append(contentsOf: [move.0, move.1])
                if on && !previousOn { continue }
            }

            if on && previousOn {
                path.cmds.append("L")
                path.crds.append(contentsOf: [x, y])
            } else if !on {
                path.cmds.append("Q")
                if nextOn {
                    path.crds.append(contentsOf: [x, y, xs[next], ys[next]])
                } else {
                    path.crds.append(contentsOf: [x, y, midpoint(x, xs[next]), midpoint(y, ys[next])])
                }
            }
        }
    }

    private static func hash(_ path: TyprPath) -> String {
        // serde_json::to_vec of `struct TyprPath { cmds, crds }`: field order, compact.
        var text = "{\"cmds\":["
        text += path.cmds.map { "\"\($0)\"" }.joined(separator: ",")
        text += "],\"crds\":["
        text += path.crds.map(String.init).joined(separator: ",")
        text += "]}"
        let digest = Insecure.MD5.hash(data: Data(text.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.suffix(8))
    }

    static func glyphHash(_ font: [UInt8], _ offsets: [Int], _ gid: Int) -> String? {
        guard gid + 1 < offsets.count else { return nil }
        let start = offsets[gid], end = offsets[gid + 1]
        guard start >= 0, start <= end, end <= font.count else { return nil }
        guard let path = parseGlyph(Array(font[start..<end])) else { return nil }
        return hash(path)
    }

    // MARK: mapper.rs

    static func fontMap(_ font: [UInt8]) -> [Character: Character] {
        guard let tables = readTables(font), let numGlyphs = numberOfGlyphs(font, tables),
              let glyphToChar = cmapGlyphToChar(font, tables),
              let offsets = locaOffsets(font, tables, numGlyphs: numGlyphs)
        else { return [:] }
        var map: [Character: Character] = [:]
        for gid in 0..<numGlyphs {
            guard let original = glyphToChar[gid], let hash = glyphHash(font, offsets, gid),
                  let code = table[hash], let scalar = Unicode.Scalar(code) else { continue }
            map[original] = Character(scalar)
        }
        logDebug("哈希字典匹配到 \(map.count) 个字形")
        return map
    }

    private static func map(_ text: String, _ fontMap: [Character: Character]) -> String {
        // Map per Unicode scalar like Rust `chars()`.
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if let mapped = fontMap[Character(scalar)], let first = mapped.unicodeScalars.first {
                result.append(first)
            } else {
                result.append(scalar)
            }
        }
        return String(result)
    }

    private static func decrypt(_ entries: [Entry], _ fontMap: [Character: Character]) -> [Entry] {
        entries.map { entry in
            switch entry {
            case .section(let section):
                section.title = map(section.title, fontMap)
                if var passage = section.passage {
                    passage.text = map(passage.text, fontMap)
                    section.passage = passage
                }
                section.entries = decrypt(section.entries, fontMap)
                return .section(section)
            case .question(var question):
                question.data.kind = map(question.data.kind, fontMap)
                question.data.stem = map(question.data.stem, fontMap)
                question.data.options = question.data.options.map { map($0, fontMap) }
                return .question(question)
            }
        }
    }

    static func decrypt(_ folio: Folio) -> Folio {
        var payload = folio
        if let font = payload.font {
            payload.font = nil
            let mapping = fontMap(font)
            payload.entries = decrypt(payload.entries, mapping)
        }
        return payload
    }

    // MARK: 1.7.5 (81) dynamic fallback (local CoreText + Vision; static table always wins)

    private static func glyphIDs(_ font: [UInt8]) -> [Character: Int] {
        guard let tables = readTables(font), let numGlyphs = numberOfGlyphs(font, tables),
              let glyphToChar = cmapGlyphToChar(font, tables) else { return [:] }
        var result: [Character: Int] = [:]
        for gid in 0..<numGlyphs {
            if let ch = glyphToChar[gid], result[ch] == nil { result[ch] = gid }
        }
        return result
    }

    private static func usedCharacters(_ entries: [Entry]) -> Set<Character> {
        var chars = Set<Character>()
        func add(_ text: String) { for ch in text where !ch.isWhitespace && !ch.isNewline { chars.insert(ch) } }
        func walk(_ entries: [Entry]) {
            for entry in entries {
                switch entry {
                case .question(let q):
                    add(q.data.kind); add(q.data.stem); q.data.options.forEach(add)
                case .section(let sec):
                    add(sec.title)
                    if let p = sec.passage { add(p.text) }
                    walk(sec.entries)
                }
            }
        }
        walk(entries)
        return chars
    }

    /// 静态哈希表优先；仅当开关开启、页面带字体且静态表未覆盖实际使用的字形时，才启动本地 OCR。
    /// 任何异常/超时/无可靠结果都返回与旧版完全一致的静态解密结果；不会抛出、不阻塞其他功能。
    static func decryptDynamic(_ folio: Folio, enabled: Bool,
                               status: ((AIToolStatus) async -> Void)? = nil) async -> Folio {
        guard enabled, let font = folio.font else { return decrypt(folio) }
        var payload = folio
        payload.font = nil
        let baseMap = fontMap(font)
        let staticEntries = decrypt(payload.entries, baseMap)
        let used = usedCharacters(payload.entries)
        let unknown = used.filter { baseMap[$0] == nil }
        guard !unknown.isEmpty else { return Folio(entries: staticEntries, font: nil, context: payload.context) }
        let ids = glyphIDs(font)
        let items: [(original: Character, gid: Int)] = unknown.compactMap { ch in ids[ch].map { (ch, $0) } }
        guard !items.isEmpty else { return Folio(entries: staticEntries, font: nil, context: payload.context) }
        let started = Date()
        await status?(.fontDecoding)
        let dynamic = await DynamicFontOCR.resolve(font: font, items: items)
        guard !dynamic.isEmpty else {
            await status?(.fontFallback)
            return Folio(entries: staticEntries, font: nil, context: payload.context)
        }
        await status?(.fontDone(dynamic.count))
        var merged = baseMap
        for (key, value) in dynamic where merged[key] == nil { merged[key] = value }
        let entries = decrypt(payload.entries, merged)
        logInfo("[动态字体] 静态映射 \(baseMap.count) 字，动态补全 \(dynamic.count) 字，耗时 \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return Folio(entries: entries, font: nil, context: payload.context)
    }
}