import Foundation
import CoreGraphics
import CoreText
import Vision
import CryptoKit

/// 1.7.5 (81): 动态混淆字体本地识别（GPL-3.0 独立实现，不依赖第三方代码）。
/// 只渲染静态哈希表未命中的字形，用系统 CoreText + Vision 离线识别；任何失败返回空映射，由 FontMapper 原样回退。
/// 动态字体识别开关的线程安全快照（配置文件变化时由 AppModel 同步）。
enum DynamicFontSettings {
    static let defaultsKey = "uxs.dynamicFontOCR.enabled"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }
}

enum DynamicFontOCR {
    private static let cacheLock = NSLock()
    private static var cache: [String: Character] = [:]
    private static let cacheLimit = 4096

    static func resolve(font: [UInt8], items: [(original: Character, gid: Int)], limit: Int = 120,
                        timeout: TimeInterval = 12) async -> [Character: Character] {
        guard !items.isEmpty else { return [:] }
        let work = Array(items.prefix(max(1, limit)))
        let fontHash = SHA256.hash(data: Data(font)).map { String(format: "%02x", $0) }.joined()
        var result: [Character: Character] = [:]
        var pending: [(Character, Int)] = []
        cacheLock.lock()
        for item in work {
            if let cached = cache["\(fontHash):\(item.gid)"] {
                if cached != item.original { result[item.original] = cached }
            } else {
                pending.append((item.original, item.gid))
            }
        }
        cacheLock.unlock()
        guard !pending.isEmpty else { return result }

        let task = Task.detached(priority: .utility) { () -> [Character: Character] in
            return recognize(font: font, fontHash: fontHash, items: pending)
        }
        let finished = await withTaskGroup(of: [Character: Character]?.self) { group in
            group.addTask { await task.value }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(0.1, timeout) * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            task.cancel()
            group.cancelAll()
            return first ?? [:]
        }
        for (key, value) in finished { result[key] = value }
        return result
    }

    private static func recognize(font: [UInt8], fontHash: String, items: [(Character, Int)]) -> [Character: Character] {
        let data = Data(font)
        guard let provider = CGDataProvider(data: data as CFData), let cgFont = CGFont(provider) else {
            logWarn("[动态字体] 字体数据无法创建字形上下文，回退原静态解密")
            return [:]
        }
        let ctFont = CTFontCreateWithGraphicsFont(cgFont, 160, nil, nil)
        var mapped: [Character: Character] = [:]
        var done = 0
        for (original, gid) in items {
            if Task.isCancelled { break }
            guard let image = render(font: ctFont, gid: gid), let decoded = recognize(image: image) else { continue }
            mapped[original] = decoded
            done += 1
            cacheLock.lock()
            if cache.count >= cacheLimit { cache.removeAll(keepingCapacity: true) }
            cache["\(fontHash):\(gid)"] = decoded
            cacheLock.unlock()
        }
        if done > 0 {
            logInfo("[动态字体] 本地识别补全 \(done)/\(items.count) 个未命中原字形")
        } else {
            logWarn("[动态字体] 本地识别未得到可靠结果，回退原静态解密")
        }
        return mapped
    }

    private static func render(font: CTFont, gid: Int) -> CGImage? {
        guard gid >= 0, gid <= Int(UInt16.max) else { return nil }
        var glyph = CGGlyph(gid)
        var bounds = CGRect.zero
        _ = CTFontGetBoundingRectsForGlyphs(font, .default, &glyph, &bounds, 1)
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        let padding: CGFloat = 24
        let width = Int(ceil(bounds.width) + padding * 2)
        let height = Int(ceil(bounds.height) + padding * 2)
        guard width > 0, height > 0, width <= 1024, height <= 1024 else { return nil }
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(gray: 0, alpha: 1)
        var position = CGPoint(x: padding - bounds.minX, y: padding - bounds.minY)
        CTFontDrawGlyphs(font, &glyph, &position, 1, ctx)
        return ctx.makeImage()
    }

    private static func recognize(image: CGImage) -> Character? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.05
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        let observations = (request.results ?? []).sorted { $0.boundingBox.midX < $1.boundingBox.midX }
        for observation in observations {
            for candidate in observation.topCandidates(3) {
                let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard text.count == 1, candidate.confidence >= 0.3, let char = text.first else { continue }
                if char.isWhitespace || char.isNewline { continue }
                return char
            }
        }
        return nil
    }
}
