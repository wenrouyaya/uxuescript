import Foundation

/// Port of src-tauri/src/core/image.rs: downloads Chaoxing images with the API referer,
/// follows at most 5 redirects and only to Chaoxing/cldisk hosts, accepts png/jpeg/gif/webp
/// up to 5 MiB, and normalizes `image/jpg`.
/// 1.2 Beta (29): the image type comes from the file's magic bytes, not from Content-Type —
/// Chaoxing's LaTeX images (/ananas/latex/p/…) answer with two Content-Type headers
/// (application/octet-stream + image/jpeg) for what is actually a PNG (upstream issue #71).
enum ImageDownloader {
    static let maxImageBytes = 5 * 1024 * 1024
    private static let referer = "https://mooc1-api.chaoxing.com/"

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func normalize(mime: String) -> String {
        mime == "image/jpg" ? "image/jpeg" : mime
    }

    static let supportedMimes = ["image/png", "image/jpeg", "image/gif", "image/webp"]

    /// 1.2 Beta (29): the real type from the first bytes — PNG 89 50 4E 47 0D 0A 1A 0A, JPEG FF D8 FF,
    /// GIF "GIF87a"/"GIF89a", WebP "RIFF" ???? "WEBP". nil for anything else.
    static func sniff(_ data: Data) -> String? {
        let b = [UInt8](data.prefix(12))
        if b.count >= 8, b[0..<8].elementsEqual([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "image/png" }
        if b.count >= 3, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return "image/jpeg" }
        if b.count >= 6, b[0..<6].elementsEqual(Array("GIF87a".utf8)) || b[0..<6].elementsEqual(Array("GIF89a".utf8)) {
            return "image/gif"
        }
        if b.count >= 12, b[0..<4].elementsEqual(Array("RIFF".utf8)), b[8..<12].elementsEqual(Array("WEBP".utf8)) {
            return "image/webp"
        }
        return nil
    }

    /// The declared type(s), lower-cased, parameters dropped; a merged duplicate header
    /// ("application/octet-stream, image/jpeg;charset=UTF-8") gives every listed type.
    static func declared(_ header: String?) -> [String] {
        (header ?? "").split(separator: ",").compactMap { item in
            let type = item.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            return type.isEmpty ? nil : normalize(mime: type)
        }
    }

    /// The type sent to the model: the sniffed one when the bytes are a supported image (whatever
    /// the header says); else nil (rejected). The header is only used in the error text.
    static func resolveMime(data: Data, contentType: String?) -> Result<String, QuizError> {
        if let sniffed = sniff(data) { return .success(sniffed) }
        let declared = declared(contentType)
        let shown = declared.isEmpty ? "未声明" : declared.joined(separator: ", ")
        return .failure(QuizError("不支持的图片格式（声明 \(shown)，文件头不是 PNG/JPEG/GIF/WebP）"))
    }

    static func download(_ urlString: String) async throws -> (mime: String, data: Data) {
        guard var url = URL(string: urlString), url.scheme != nil else {
            throw QuizError("图片地址无效")
        }
        if URLClassifier.classify(url) == .unknown {
            throw QuizError("图片地址不属于可信超星域名: \(url.absoluteString)")
        }
        var redirects = 0
        while true {
            var request = URLRequest(url: url)
            request.setValue(referer, forHTTPHeaderField: "Referer")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw QuizError("图片下载失败: \(url.absoluteString)")
            }
            if (300..<400).contains(http.statusCode), let location = http.value(forHTTPHeaderField: "Location"),
               let next = URL(string: location, relativeTo: url)?.absoluteURL,
               redirects < 5, URLClassifier.classify(next) != .unknown {
                redirects += 1
                url = next
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                throw QuizError("图片下载失败 (\(http.statusCode)): \(url.absoluteString)")
            }
            if data.count > maxImageBytes {
                throw QuizError("图片超过 5 MiB 限制: \(url.absoluteString)")
            }
            switch resolveMime(data: data, contentType: http.value(forHTTPHeaderField: "Content-Type")) {
            case .success(let mime):
                return (mime, data)
            case .failure(let error):
                throw QuizError("\(error.message): \(url.absoluteString)")
            }
        }
    }
}

/// Port of llm/media.rs: loads every image of a batch, capped at 14 MiB in total.
/// 1.2 Beta (29): `loadEach` keeps going after a failed image and reports which owners failed, so
/// one unreadable picture skips only the question it belongs to (`PromptBuilder.prepare`).
enum MediaLoader {
    static let maxBatchBytes = 14 * 1024 * 1024

    struct Outcome {
        /// Images of the owners that loaded completely, in source order.
        var images: [PromptImage] = []
        /// Owner index (into the sources) → why one of its images could not be read.
        var failed: [Int: String] = [:]
    }

    /// Download function, replaceable in host tests.
    typealias Fetch = (String) async throws -> (mime: String, data: Data)

    static func loadEach(_ sources: [(owner: String, images: [QuestionImage])],
                         fetch: Fetch = { try await ImageDownloader.download($0) }) async throws -> Outcome {
        var outcome = Outcome()
        if sources.allSatisfy({ $0.images.isEmpty }) { return outcome }
        var total = 0
        for (index, source) in sources.enumerated() {
            var loaded: [PromptImage] = []
            for image in source.images {
                let downloaded: (mime: String, data: Data)
                do {
                    downloaded = try await fetch(image.url)
                } catch {
                    let detail = (error as? QuizError)?.message ?? error.localizedDescription
                    outcome.failed[index] = "\(source.owner) 的 [\(image.marker)] 无法读取: \(detail)"
                    loaded = []
                    break
                }
                total += downloaded.data.count
                if total > maxBatchBytes {
                    throw QuizError("当前批次图片总大小超过 14 MiB")
                }
                loaded.append(PromptImage(owner: source.owner, marker: image.marker, mime: downloaded.mime,
                                          base64: downloaded.data.base64EncodedString()))
            }
            if outcome.failed[index] == nil { outcome.images += loaded }
        }
        return outcome
    }

    /// The old all-or-nothing load (first failure throws).
    static func load(_ sources: [(owner: String, images: [QuestionImage])]) async throws -> [PromptImage] {
        let outcome = try await loadEach(sources)
        if let first = outcome.failed.keys.min(), let reason = outcome.failed[first] {
            throw QuizError(reason)
        }
        return outcome.images
    }
}
