import Foundation

/// FIFO async semaphore (tokio::sync::Semaphore equivalent).
actor AsyncSemaphore {
    private var permits: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ permits: Int) { self.permits = permits }

    func acquire() async {
        if permits > 0 {
            permits -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            permits += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// Shared rate-limit cooldown of one solve; batches resume 250 ms apart.
actor Cooldown {
    private var next: Date?

    func wait() async {
        while true {
            guard let deadline = next else { return }
            let now = Date()
            if deadline <= now {
                next = now.addingTimeInterval(0.25)
                return
            }
            // Actor reentrancy lets other batches extend the cooldown while this one sleeps.
            let nanos = UInt64(max(0, deadline.timeIntervalSince(now)) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
        }
    }

    func postpone(_ delay: TimeInterval) {
        let deadline = Date().addingTimeInterval(delay)
        if let current = next {
            next = max(current, deadline)
        } else {
            next = deadline
        }
    }
}

final class SerialFlag {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    /// Returns the previous value.
    func set() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let previous = value
        value = true
        return previous
    }
}

/// Port of llm/pool.rs: per-solve request slots, a serial slot used after the first HTTP 429,
/// and the shared cooldown. Only HTTP 429 is retried here (3 retries; integer Retry-After seconds,
/// otherwise 1, 2, 4 s). Network errors propagate; other statuses go back to the protocol handler.
final class RequestPool {
    private let slots: AsyncSemaphore
    private let serialSlot = AsyncSemaphore(1)
    private let serial = SerialFlag()
    private let cooldown = Cooldown()
    private let session: URLSession

    init(concurrency: Int, session: URLSession) {
        slots = AsyncSemaphore(max(1, concurrency))
        self.session = session
    }

    private func shrink() {
        if !serial.set() {
            logWarn("触发 API 限流，本次求解请求并发收缩为 1")
        }
    }

    private func wait(_ seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// 普通请求：保留 429 并发收缩/全局冷却；新增传输临时错误与 5xx/408 退避重试，最多 2 次。
    /// 429 额度耗尽、401/403、400/422 等业务错误立即返回，由 Solver 按来源处理。
    func send(_ build: () -> URLRequest) async throws -> (Data, HTTPURLResponse) {
        var retry = 0
        while true {
            if Task.isCancelled { throw CancellationError() }
            await slots.acquire()
            let usesSerial = serial.isSet
            if usesSerial { await serialSlot.acquire() }
            let result: (Data, URLResponse)
            do {
                await cooldown.wait()
                result = try await session.data(for: build())
            } catch {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                if Task.isCancelled { throw error }
                if RequestRetry.shouldRetry(error: error, attempt: retry) {
                    let delay = RequestRetry.delay(attempt: retry)
                    retry += 1
                    logWarn("请求遇到临时网络错误，将在 \(String(format: "%.1f", delay))s 后重试 \(retry)/\(RequestRetry.maxRetries)：\(error.localizedDescription)")
                    await wait(delay)
                    continue
                }
                throw error
            }
            guard let response = result.1 as? HTTPURLResponse else {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                throw QuizError("模型服务返回了无效响应")
            }
            if RequestRetry.isRateLimited(response.statusCode), !RequestRetry.isQuotaExhausted(result.0) {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                let delay = RequestRetry.delay(attempt: retry, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
                await cooldown.postpone(delay)
                shrink()
                if retry >= RequestRetry.maxRetries { return (result.0, response) }
                retry += 1
                logWarn("触发 API 限流 (429)，将在 \(String(format: "%.1f", delay))s 后重试 \(retry)/\(RequestRetry.maxRetries)...")
                continue
            }
            if RequestRetry.isRetryableStatus(response.statusCode), retry < RequestRetry.maxRetries {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                let delay = RequestRetry.delay(attempt: retry, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
                retry += 1
                logWarn("服务端临时错误 (HTTP \(response.statusCode))，将在 \(String(format: "%.1f", delay))s 后重试 \(retry)/\(RequestRetry.maxRetries)...")
                await wait(delay)
                continue
            }
            if usesSerial { await serialSlot.release() }
            await slots.release()
            return (result.0, response)
        }
    }

    /// 流式请求：只有在尚未向界面输出任何内容时才允许重试，避免重复思考流。
    func sendStreaming(_ build: () -> URLRequest,
                       onLine: @escaping (String) async throws -> Void) async throws -> (Data, HTTPURLResponse) {
        var retry = 0
        while true {
            if Task.isCancelled { throw CancellationError() }
            await slots.acquire()
            let usesSerial = serial.isSet
            if usesSerial { await serialSlot.acquire() }
            var delivered = false
            do {
                await cooldown.wait()
                let (bytes, response) = try await session.bytes(for: build())
                guard let http = response as? HTTPURLResponse else {
                    throw QuizError("模型服务返回了无效响应")
                }
                if RequestRetry.isRateLimited(http.statusCode) {
                    if usesSerial { await serialSlot.release() }
                    await slots.release()
                    // 流式 429 需要读取 body 判断额度；先不重试额度不足以外的情况，保持旧行为收缩。
                    let header = http.value(forHTTPHeaderField: "Retry-After")
                    let delay = RequestRetry.delay(attempt: retry, retryAfter: header)
                    await cooldown.postpone(delay)
                    shrink()
                    if retry >= RequestRetry.maxRetries { return (Data(), http) }
                    logWarn("触发 API 限流 (429)，将在 \(String(format: "%.1f", delay))s 后重试 \(retry + 1)/\(RequestRetry.maxRetries)...")
                    retry += 1
                    continue
                }
                if RequestRetry.isRetryableStatus(http.statusCode), retry < RequestRetry.maxRetries {
                    if usesSerial { await serialSlot.release() }
                    await slots.release()
                    let delay = RequestRetry.delay(attempt: retry, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
                    retry += 1
                    logWarn("流式请求遇到服务端临时错误 (HTTP \(http.statusCode))，将在 \(String(format: "%.1f", delay))s 后重试 \(retry)/\(RequestRetry.maxRetries)...")
                    await wait(delay)
                    continue
                }
                var raw = Data()
                if (200..<300).contains(http.statusCode) {
                    for try await line in bytes.lines {
                        raw.append(Data((line + "\n").utf8))
                        delivered = true
                        try await onLine(line)
                    }
                } else {
                    for try await byte in bytes { raw.append(byte) }
                }
                if usesSerial { await serialSlot.release() }
                await slots.release()
                return (raw, http)
            } catch {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                if !delivered, Task.isCancelled == false, RequestRetry.shouldRetry(error: error, attempt: retry) {
                    let delay = RequestRetry.delay(attempt: retry)
                    retry += 1
                    logWarn("流式请求遇到临时网络错误，将在 \(String(format: "%.1f", delay))s 后重试 \(retry)/\(RequestRetry.maxRetries)...")
                    await wait(delay)
                    continue
                }
                throw error
            }
        }
    }
}
