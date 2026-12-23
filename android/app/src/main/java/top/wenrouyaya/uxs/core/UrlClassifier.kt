package top.wenrouyaya.uxs.core

import java.net.URI
import java.util.Locale

/** Port of ios/uXueScript/Core/URLClassifier.swift (src-tauri/src/core/url.rs). */
enum class PageType(val raw: String) {
    COURSE("Course"), WORK("Work"), EXAM("Exam"), COURSE_OVERVIEW("CourseOverview"),
    LOGIN("Login"), MAIN_SPACE("MainSpace"), OTHER("Other"), UNKNOWN("Unknown")
}

object UrlClassifier {
    private val examPaths = setOf(
        "/exam-ans/exam/test/reVersionTestStartNew",
        "/mooc-ans/exam/test/reVersionTestStartNew",
        "/exam-ans/mooc2/exam/preview",
        "/mooc-ans/mooc2/exam/preview",
    )

    fun classify(url: String?): PageType {
        if (url.isNullOrEmpty()) return PageType.UNKNOWN
        val uri = try { URI(url) } catch (_: Exception) { return PageType.UNKNOWN }
        val host = (uri.host ?: "").lowercase(Locale.ROOT)
        if (host == "cldisk.com" || host.endsWith(".cldisk.com")) return PageType.OTHER
        if (host != "chaoxing.com" && !host.endsWith(".chaoxing.com")) return PageType.UNKNOWN
        val sub = host.split(".").first()
        // Raw (still percent-encoded) path, like the Rust url crate.
        val path = (uri.rawPath ?: "").ifEmpty { "/" }
        if (path in examPaths) return PageType.EXAM
        if (path == "/mooc-ans/mooc2/work/dowork") return PageType.WORK
        if (sub == "i") return PageType.MAIN_SPACE
        if (sub == "mooc1" && path.startsWith("/mycourse/")) return PageType.COURSE
        if (sub == "mooc2-ans") return PageType.COURSE_OVERVIEW
        if (sub == "passport2" && path.startsWith("/login")) return PageType.LOGIN
        return PageType.OTHER
    }

    fun queryItem(url: String?, name: String): String? {
        if (url == null) return null
        val query = try { URI(url).rawQuery } catch (_: Exception) { null } ?: return null
        for (part in query.split("&")) {
            val index = part.indexOf('=')
            val key = if (index >= 0) part.substring(0, index) else part
            if (key == name) return if (index >= 0) java.net.URLDecoder.decode(part.substring(index + 1), "UTF-8") else ""
        }
        return null
    }

    fun host(url: String?): String = try { URI(url ?: "").host ?: (url ?: "") } catch (_: Exception) { url ?: "" }
}
