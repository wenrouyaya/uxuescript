import Foundation

/// Port of src-tauri/src/core/image.rs: downloads Chaoxing images with the API referer,
/// follows at most 5 redirects and only to Chaoxing/cldisk hosts, accepts png/jpeg/gif/webp
/// up to 5 MiB, and normalizes `image/jpg`.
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
            let rawMime = (http.value(forHTTPHeaderField: "Content-Type") ?? "")
                .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let mime = normalize(mime: rawMime)
            guard ["image/png", "image/jpeg", "image/gif", "image/webp"].contains(mime) else {
                throw QuizError("不支持的图片格式 \(mime): \(url.absoluteString)")
            }
            if data.count > maxImageBytes {
                throw QuizError("图片超过 5 MiB 限制: \(url.absoluteString)")
            }
            return (mime, data)
        }
    }
}

/// Port of llm/media.rs: loads every image of a batch, capped at 14 MiB in total.
enum MediaLoader {
    static let maxBatchBytes = 14 * 1024 * 1024

    static func load(_ sources: [(owner: String, images: [QuestionImage])]) async throws -> [PromptImage] {
        if sources.allSatisfy({ $0.images.isEmpty }) { return [] }
        var total = 0
        var result: [PromptImage] = []
        for source in sources {
            for image in source.images {
                let downloaded: (mime: String, data: Data)
                do {
                    downloaded = try await ImageDownloader.download(image.url)
                } catch {
                    throw QuizError("\(source.owner) 的 [\(image.marker)] 无法读取: \(error.localizedDescription)")
                }
                total += downloaded.data.count
                if total > maxBatchBytes {
                    throw QuizError("当前批次图片总大小超过 14 MiB")
                }
                result.append(PromptImage(owner: source.owner, marker: image.marker, mime: downloaded.mime,
                                          base64: downloaded.data.base64EncodedString()))
            }
        }
        return result
    }
}
