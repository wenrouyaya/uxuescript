package top.wenrouyaya.uxs.quiz

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.logWarn
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean

class HttpRequest(val url: String, val body: ByteArray, val headers: Map<String, String>)

class HttpResult(val status: Int, val body: ByteArray, val headers: Map<String, String>) {
    val text: String get() = String(body, Charsets.UTF_8)
    fun header(name: String): String? = headers.entries.firstOrNull { it.key.equals(name, ignoreCase = true) }?.value
}

/** POST transport, replaceable in tests. */
fun interface HttpTransport {
    suspend fun send(request: HttpRequest): HttpResult
}

/** Streaming POST used by the AI thinking process; each line is forwarded in order. */
fun interface StreamingTransport {
    suspend fun stream(request: HttpRequest, onLine: (String) -> Unit): HttpResult
}

private fun openPost(request: HttpRequest): HttpURLConnection {
    val connection = URL(request.url).openConnection() as HttpURLConnection
    connection.requestMethod = "POST"
    connection.doOutput = true
    connection.connectTimeout = 60_000
    connection.readTimeout = 600_000
    connection.useCaches = false
    connection.setRequestProperty("User-Agent", "uXueScript/${AppInfo.CORE_VERSION}")
    connection.setRequestProperty("Accept", "application/json")
    connection.setRequestProperty("Content-Type", "application/json")
    for ((k, v) in request.headers) connection.setRequestProperty(k, v)
    connection.outputStream.use { it.write(request.body) }
    return connection
}

private fun responseHeaders(connection: HttpURLConnection): Map<String, String> {
    val headers = HashMap<String, String>()
    connection.headerFields.forEach { (k, v) -> if (k != null && v != null) headers[k] = v.joinToString(", ") }
    return headers
}

/** HttpURLConnection POST; long timeouts (non-streaming answers can take minutes). */
object UrlConnectionTransport : HttpTransport, StreamingTransport {
    override suspend fun send(request: HttpRequest): HttpResult = withContext(Dispatchers.IO) {
        val connection = openPost(request)
        try {
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val out = ByteArrayOutputStream()
            stream?.use { it.copyTo(out) }
            HttpResult(status, out.toByteArray(), responseHeaders(connection))
        } finally {
            connection.disconnect()
        }
    }

    /** 1.0 Alpha 4: reads the SSE body line by line; non-2xx still returns the full error body. */
    override suspend fun stream(request: HttpRequest, onLine: (String) -> Unit): HttpResult = withContext(Dispatchers.IO) {
        val connection = openPost(request)
        try {
            val status = connection.responseCode
            if (status !in 200..299) {
                val out = ByteArrayOutputStream()
                connection.errorStream?.use { it.copyTo(out) }
                return@withContext HttpResult(status, out.toByteArray(), responseHeaders(connection))
            }
            connection.inputStream.bufferedReader(Charsets.UTF_8).use { reader ->
                while (true) {
                    val line = reader.readLine() ?: break
                    onLine(line)
                }
            }
            HttpResult(status, ByteArray(0), responseHeaders(connection))
        } finally {
            connection.disconnect()
        }
    }
}

/** Shared rate-limit cooldown of one solve; batches resume 250 ms apart. */
class Cooldown {
    private val mutex = Mutex()
    private var next: Long? = null

    suspend fun waitTurn() {
        while (true) {
            val sleep = mutex.withLock {
                val deadline = next ?: return
                val now = System.currentTimeMillis()
                if (deadline <= now) {
                    next = now + 250
                    return
                }
                deadline - now
            }
            delay(sleep)
        }
    }

    suspend fun postpone(delayMs: Long) = mutex.withLock {
        val deadline = System.currentTimeMillis() + delayMs
        next = maxOf(next ?: deadline, deadline)
    }
}

/**
 * Port of ios/uXueScript/Quiz/RequestPool.swift (llm/pool.rs): request slots, a serial slot used
 * after the first HTTP 429, and the shared cooldown. Only 429 is retried (3 retries; integer
 * Retry-After seconds, otherwise 1, 2, 4 s).
 */
class RequestPool(concurrency: Int, private val transport: HttpTransport) {
    private val slots = Semaphore(maxOf(1, concurrency))
    private val serialSlot = Semaphore(1)
    private val serial = AtomicBoolean(false)
    private val cooldown = Cooldown()

    suspend fun send(build: () -> HttpRequest): HttpResult = execute { transport.send(build()) }

    /** 1.0 Alpha 4: streaming variant of [send], with the same 429 backoff and serial fallback. */
    suspend fun sendStreaming(build: () -> HttpRequest, onLine: (String) -> Unit): HttpResult {
        val streamer = transport as? StreamingTransport
            ?: throw IOException("当前传输不支持流式响应")
        return execute { streamer.stream(build(), onLine) }
    }

    private suspend fun execute(block: suspend () -> HttpResult): HttpResult {
        val maxRetries = 3
        var retry = 0
        while (true) {
            slots.acquire()
            val usesSerial = serial.get()
            if (usesSerial) serialSlot.acquire()
            val result: HttpResult
            try {
                cooldown.waitTurn()
                result = block()
            } catch (e: Throwable) {
                if (usesSerial) serialSlot.release()
                slots.release()
                throw e
            }
            if (result.status != 429) {
                if (usesSerial) serialSlot.release()
                slots.release()
                return result
            }
            val header = result.header("Retry-After")?.trim()?.toLongOrNull()
            val delayMs = (header ?: (1L shl retry)) * 1000
            cooldown.postpone(delayMs)
            if (!serial.getAndSet(true)) logWarn("触发 API 限流，本次求解请求并发收缩为 1")
            if (usesSerial) serialSlot.release()
            slots.release()
            if (retry == maxRetries) return result
            logWarn("触发 API 限流 (429)，将在 ${delayMs / 1000}s 后进行第 ${retry + 1}/$maxRetries 次重试...")
            retry += 1
        }
    }
}
