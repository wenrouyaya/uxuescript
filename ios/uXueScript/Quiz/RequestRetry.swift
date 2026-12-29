import Foundation

/// 1.7.5 (81): 普通答案请求的临时错误分类与退避。只处理传输/HTTP 层，不解析题目或搜索业务字段。
enum RequestRetry {
    static let maxRetries = 2
    static let maximumBackoff: TimeInterval = 15

    static func isRetryable(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
             .dnsLookupFailed, .notConnectedToInternet, .internationalRoamingOff,
             .dataNotAllowed, .callIsActive, .secureConnectionFailed, .serverCertificateUntrusted:
            return true
        default:
            return false
        }
    }

    static func isRetryableStatus(_ status: Int) -> Bool {
        status == 408 || status == 500 || status == 502 || status == 503 || status == 504
    }

    static func isRateLimited(_ status: Int) -> Bool { status == 429 }

    /// 429 里的额度耗尽不是限流，不重试。
    static func isQuotaExhausted(_ data: Data) -> Bool {
        let body = String(decoding: data.prefix(8192), as: UTF8.self).lowercased()
        return body.contains("insufficient_quota") || body.contains("quota_exceeded")
    }

    /// 退避：约 1s、3s，加少量随机抖动；429/503 的 Retry-After 上限 15s。
    static func delay(attempt: Int, retryAfter: String? = nil, random: Double? = nil) -> TimeInterval {
        if let retryAfter {
            let trimmed = retryAfter.trimmingCharacters(in: .whitespaces)
            if let seconds = TimeInterval(trimmed), seconds >= 0 {
                return min(seconds, maximumBackoff)
            }
        }
        let base = pow(2.0, Double(max(0, attempt))) + 0.5
        let jitter = (random ?? Double.random(in: 0...1)) * 0.5
        return min(base + jitter, maximumBackoff)
    }

    static func shouldRetry(error: Error, attempt: Int) -> Bool {
        guard attempt < maxRetries else { return false }
        if error is CancellationError { return false }
        if let urlError = error as? URLError { return isRetryable(urlError) }
        return false
    }
}
