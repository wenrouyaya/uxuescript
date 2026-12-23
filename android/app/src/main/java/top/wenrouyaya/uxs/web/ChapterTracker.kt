package top.wenrouyaya.uxs.web

import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.intValue
import top.wenrouyaya.uxs.core.stringValue

/** Port of ios/uXueScript/App/ChapterTracker.swift. */
data class ChapterProgress(
    val title: String = "",
    val index: Int = 0,
    val position: Int? = null,
    val completed: Int = 0,
    val total: Int = 0,
    val catalogAdvanced: Boolean = false,
)

enum class ChapterSource(val label: String) { EVENT("页面章节事件"), CATALOG("课程目录"), QUIZ("章节测验上下文") }

data class ChapterCatalog(val title: String?, val position: Int?, val completed: Int, val total: Int) {
    companion object {
        /** Parses the probe's result (evaluateJavascript returns the JSON string as a JSON literal). */
        fun parse(text: String?): ChapterCatalog? {
            if (text == null || text == "null") return null
            val obj = try { Js.parse(text) } catch (_: Exception) { return null }
            val total = obj["total"].intValue ?: 0
            if (total <= 0) return null
            val completed = obj["completed"].intValue ?: 0
            val title = obj["title"].stringValue?.let { ChapterTracker.normalize(it) }?.ifEmpty { null }
            val position = obj["position"].intValue?.takeIf { it >= 0 }
            return ChapterCatalog(title, position, completed.coerceIn(0, total), total)
        }
    }
}

class ChapterTracker {
    companion object {
        const val EVENT_PRECEDENCE_MS = 15_000L

        fun normalize(text: String): String = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

        fun sameTitle(a: String, b: String): Boolean {
            val x = normalize(a)
            val y = normalize(b)
            if (x.isEmpty() || y.isEmpty()) return x == y
            return x == y || x.endsWith(" $y") || y.endsWith(" $x")
        }

        fun finalChapter(chapter: ChapterProgress): ChapterProgress =
            if (chapter.total > 0 && chapter.completed < chapter.total && !chapter.catalogAdvanced) chapter.copy(completed = chapter.completed + 1) else chapter

        private fun visibleChange(a: ChapterProgress, b: ChapterProgress) =
            a.title != b.title || a.completed != b.completed || a.total != b.total || a.position != b.position

        const val CATALOG_PROBE = """
(function () {
  try {
    var norm = function (s) { return String(s || "").replace(/\s+/g, " ").trim(); };
    var nodes = Array.prototype.slice.call(document.querySelectorAll("div.posCatalog_select"));
    var total = 0, completed = 0, position = -1, title = null;
    for (var i = 0; i < nodes.length; i++) {
      var node = nodes[i];
      var name = node.querySelector("span.posCatalog_name");
      if (!name) continue;
      var locked = name.onclick == null;
      if (!locked && !node.querySelector(".orangeNew")) completed++;
      if (position < 0 && node.classList.contains("posCatalog_active")) {
        position = total;
        title = norm(name.textContent) || norm(node.textContent) || null;
      }
      total++;
    }
    if (!total) return null;
    return JSON.stringify({ total: total, completed: completed, position: position, title: title });
  } catch (e) {
    return null;
  }
})();
"""
    }

    var chapter = ChapterProgress(); private set
    var source: ChapterSource? = null; private set
    private var lastEventAt: Long? = null
    private var lastCatalogTitle: String? = null

    fun reset() {
        chapter = ChapterProgress()
        source = null
        lastEventAt = null
        lastCatalogTitle = null
    }

    fun applyEvent(rawTitle: String, index: Int, completed: Int, total: Int, now: Long = System.currentTimeMillis()): Boolean {
        val before = chapter
        val title = normalize(rawTitle)
        var c = chapter
        if (title.isNotEmpty()) {
            if (!sameTitle(title, c.title)) c = c.copy(position = null)
            c = c.copy(title = title)
        }
        c = mergeCounts(c.copy(index = maxOf(0, index)), completed, total).copy(catalogAdvanced = false)
        chapter = c
        lastEventAt = now
        source = ChapterSource.EVENT
        return visibleChange(before, chapter)
    }

    fun applyCatalog(catalog: ChapterCatalog, now: Long = System.currentTimeMillis()): Boolean {
        val before = chapter
        var c = mergeCounts(chapter, catalog.completed, catalog.total)
        if (c.completed > before.completed && lastEventAt != null) c = c.copy(catalogAdvanced = true)
        var titleChanged = false
        val title = catalog.title
        if (title != null) {
            val moved = lastCatalogTitle?.let { !sameTitle(it, title) } ?: true
            if (sameTitle(title, c.title)) {
                c = c.copy(position = catalog.position)
            } else if (c.title.isEmpty() || (moved && eventIsOld(now))) {
                c = c.copy(title = title, position = catalog.position)
                titleChanged = true
            }
            lastCatalogTitle = title
        }
        chapter = c
        val changed = visibleChange(before, c)
        if (changed && (titleChanged || before.completed != c.completed || before.total != c.total)) source = ChapterSource.CATALOG
        return changed
    }

    fun applyQuizContext(rawTitle: String?, now: Long = System.currentTimeMillis()): Boolean {
        if (rawTitle == null) return false
        val title = normalize(rawTitle)
        if (title.isEmpty() || sameTitle(title, chapter.title)) return false
        val before = chapter
        chapter = chapter.copy(title = title, position = null)
        lastEventAt = now
        source = ChapterSource.QUIZ
        return visibleChange(before, chapter)
    }

    fun finalChapter(): ChapterProgress = finalChapter(chapter)

    val logText: String
        get() {
            val count = if (chapter.total > 0) "${chapter.completed}/${chapter.total}" else "-/-"
            val position = chapter.position?.let { "第 ${it + 1} 节 · " } ?: ""
            return "$count · $position${chapter.title.ifEmpty { "（无标题）" }}"
        }

    private fun eventIsOld(now: Long): Boolean = lastEventAt?.let { now - it >= EVENT_PRECEDENCE_MS } ?: true

    private fun mergeCounts(c: ChapterProgress, completed: Int, total: Int): ChapterProgress {
        if (total <= 0) return c
        val done = completed.coerceIn(0, total)
        return if (total == c.total) c.copy(completed = maxOf(c.completed, done)) else c.copy(total = total, completed = done)
    }
}
