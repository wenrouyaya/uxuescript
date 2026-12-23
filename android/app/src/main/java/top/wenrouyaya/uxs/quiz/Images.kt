package top.wenrouyaya.uxs.quiz

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import top.wenrouyaya.uxs.core.PageType
import top.wenrouyaya.uxs.core.UrlClassifier
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.Base64
import java.util.Locale

/**
 * Port of ios/uXueScript/Core/ImageDownloader.swift (core/image.rs): Chaoxing images with the API
 * referer, at most 5 redirects and only to Chaoxing / cldisk hosts, png/jpeg/gif/webp up to 5 MiB,
 * type from the magic bytes. No cookies are sent.
 */
object ImageDownloader {
    const val MAX_IMAGE_BYTES = 5 * 1024 * 1024
    private const val REFERER = "https://mooc1-api.chaoxing.com/"

    fun sniff(data: ByteArray): String? {
        fun at(i: Int) = data[i].toInt() and 0xff
        if (data.size >= 8 && listOf(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A).withIndex().all { at(it.index) == it.value }) return "image/png"
        if (data.size >= 3 && at(0) == 0xFF && at(1) == 0xD8 && at(2) == 0xFF) return "image/jpeg"
        if (data.size >= 6) {
            val head = String(data, 0, 6, Charsets.ISO_8859_1)
            if (head == "GIF87a" || head == "GIF89a") return "image/gif"
        }
        if (data.size >= 12 && String(data, 0, 4, Charsets.ISO_8859_1) == "RIFF" && String(data, 8, 4, Charsets.ISO_8859_1) == "WEBP") return "image/webp"
        return null
    }

    fun declared(header: String?): List<String> = (header ?: "").split(",").mapNotNull { item ->
        val type = item.split(";").first().trim().lowercase(Locale.ROOT)
        if (type.isEmpty()) null else if (type == "image/jpg") "image/jpeg" else type
    }

    fun resolveMime(data: ByteArray, contentType: String?): String {
        sniff(data)?.let { return it }
        val d = declared(contentType)
        val shown = if (d.isEmpty()) "未声明" else d.joinToString(", ")
        throw QuizError("不支持的图片格式（声明 $shown，文件头不是 PNG/JPEG/GIF/WebP）")
    }

    suspend fun download(urlString: String): Pair<String, ByteArray> = withContext(Dispatchers.IO) {
        var url = try { URI(urlString).takeIf { it.scheme != null } } catch (_: Exception) { null }
            ?: throw QuizError("图片地址无效")
        if (UrlClassifier.classify(url.toString()) == PageType.UNKNOWN) throw QuizError("图片地址不属于可信超星域名: $url")
        var redirects = 0
        var result: Pair<String, ByteArray>? = null
        while (result == null) {
            val connection = URL(url.toString()).openConnection() as HttpURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 30_000
                connection.readTimeout = 60_000
                connection.setRequestProperty("Referer", REFERER)
                val status = connection.responseCode
                val location = if (status in 300..399) connection.getHeaderField("Location") else null
                val next = location?.let { runCatching { url.resolve(it) }.getOrNull() }
                if (next != null && redirects < 5 && UrlClassifier.classify(next.toString()) != PageType.UNKNOWN) {
                    redirects += 1
                    url = next
                    continue
                }
                if (status !in 200..299) throw QuizError("图片下载失败 ($status): $url")
                val buffer = ByteArrayOutputStream()
                connection.inputStream.use { input ->
                    val chunk = ByteArray(16 * 1024)
                    while (true) {
                        val n = input.read(chunk)
                        if (n < 0) break
                        buffer.write(chunk, 0, n)
                        if (buffer.size() > MAX_IMAGE_BYTES) throw QuizError("图片超过 5 MiB 限制: $url")
                    }
                }
                val data = buffer.toByteArray()
                val mime = try {
                    resolveMime(data, connection.getHeaderField("Content-Type"))
                } catch (e: QuizError) {
                    throw QuizError("${e.message}: $url")
                }
                result = mime to data
            } finally {
                connection.disconnect()
            }
        }
        result
    }
}

/** Port of llm/media.rs: every image of a batch, capped at 14 MiB in total. */
object MediaLoader {
    const val MAX_BATCH_BYTES = 14 * 1024 * 1024

    class Outcome(val images: List<PromptImage>, val failed: Map<Int, String>)

    suspend fun loadEach(
        sources: List<Pair<String, List<QuestionImage>>>,
        fetch: suspend (String) -> Pair<String, ByteArray>,
    ): Outcome {
        val images = mutableListOf<PromptImage>()
        val failed = LinkedHashMap<Int, String>()
        if (sources.all { it.second.isEmpty() }) return Outcome(images, failed)
        var total = 0
        sources.forEachIndexed { index, (owner, list) ->
            val loaded = mutableListOf<PromptImage>()
            for (image in list) {
                val downloaded = try {
                    fetch(image.url)
                } catch (e: Exception) {
                    failed[index] = "$owner 的 [${image.marker}] 无法读取: ${e.message ?: e.javaClass.simpleName}"
                    loaded.clear()
                    break
                }
                total += downloaded.second.size
                if (total > MAX_BATCH_BYTES) throw QuizError("当前批次图片总大小超过 14 MiB")
                loaded.add(PromptImage(owner, image.marker, downloaded.first, Base64.getEncoder().encodeToString(downloaded.second)))
            }
            if (!failed.containsKey(index)) images.addAll(loaded)
        }
        return Outcome(images, failed)
    }
}
