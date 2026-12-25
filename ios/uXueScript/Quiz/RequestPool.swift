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

    func send(_ build: () -> URLRequest) async throws -> (Data, HTTPURLResponse) {
        let maxRetries = 3
        var retry = 0
        while true {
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
                throw error
            }
            guard let response = result.1 as? HTTPURLResponse else {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                throw QuizError("模型服务返回了无效响应")
            }
            if response.statusCode != 429 {
                if usesSerial { await serialSlot.release() }
                await slots.release()
                return (result.0, response)
            }
            let header = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces)
            let delay: TimeInterval
            if let header, let seconds = UInt64(header) {
                delay = TimeInterval(seconds)
            } else {
                delay = TimeInterval(1 << retry)
            }
            await cooldown.postpone(delay)
            shrink()
            if usesSerial { await serialSlot.release() }
            await slots.release()
            if retry == maxRetries {
                return (result.0, response)
            }
            logWarn("触发 API 限流 (429)，将在 \(delay)s 后进行第 \(retry + 1)/\(maxRetries) 次重试...")
            retry += 1
        }
    }

    /// 1.4.5 (55): streaming variant of `send`, used only by the manual 识别本页题目 run when the
    /// provider returns model reasoning. Same concurrency slots, serial 429 shrink / Retry-After
    /// and cooldown as `send`; each SSE line is handed to `onLine` as it arrives, while the raw
    /// body is also kept so error messages and non-stream JSON responses still work.
    func sendStreaming(_ build: () -> URLRequest,
                       onLine: @escaping (String) async throws -> Void) async throws -> (Data, HTTPURLResponse) {
        let maxRetries = 3
        var retry = 0
        while true {
            await slots.acquire()
            let usesSerial = serial.isSet
            if usesSerial { await serialSlot.acquire() }
            do {
                await cooldown.wait()
                let (bytes, response) = try await session.bytes(for: build())
                guard let http = response as? HTTPURLResponse else {
                    throw QuizError("模型服务返回了无效响应")
                }
                if http.statusCode == 429 {
                    if usesSerial { await serialSlot.release() }
                    await slots.release()
                    let header = http.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces)
                    let delay: TimeInterval
                    if let header, let seconds = UInt64(header) {
                        delay = TimeInterval(seconds)
                    } else {
                        delay = TimeInterval(1 << retry)
                    }
                    await cooldown.postpone(delay)
                    shrink()
                    if retry == maxRetries {
                        return (Data(), http)
                    }
                    logWarn("触发 API 限流 (429)，将在 \(delay)s 后进行第 \(retry + 1)/\(maxRetries) 次重试...")
                    retry += 1
                    continue
                }
                var raw = Data()
                if (200..<300).contains(http.statusCode) {
                    for try await line in bytes.lines {
                        raw.append(Data((line + "\n").utf8))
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
                throw error
            }
        }
    }
}
