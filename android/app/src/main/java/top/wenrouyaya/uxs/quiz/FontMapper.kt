package top.wenrouyaya.uxs.quiz

import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.logDebug
import top.wenrouyaya.uxs.core.logError
import top.wenrouyaya.uxs.core.longValue
import top.wenrouyaya.uxs.core.objectValue
import java.security.MessageDigest

/**
 * Port of ios/uXueScript/Quiz/FontMapper.swift (core/quiz/{typr,mapper}.rs): restores text
 * obfuscated by the `font-cxsecret` web font. Each glyph outline is rebuilt in the Typr.js path
 * format, hashed (md5 of the compact {"cmds":[...],"crds":[...]} JSON, last 8 hex digits) and looked
 * up in the bundled table.json. Characters are Unicode code points (Rust `chars()`).
 */
object FontMapper {
    @Volatile private var tableCache: Map<String, Int>? = null

    private fun table(): Map<String, Int> {
        tableCache?.let { return it }
        val result = HashMap<String, Int>()
        try {
            val raw = Resources.text("Data/table.json")?.let { Js.parse(it) }.objectValue
            raw?.forEach { (hash, value) ->
                val n = value.longValue
                if (n != null && n in 0..0x10FFFF) result[hash] = n.toInt()
            }
        } catch (_: Exception) {
        }
        if (result.isEmpty()) logError("内置字体哈希字典格式无效")
        tableCache = result
        return result
    }

    /** For tests. */
    fun setTable(map: Map<String, Int>) { tableCache = map }

    private fun u8(d: ByteArray, o: Int): Int? = if (o >= 0 && o < d.size) d[o].toInt() and 0xff else null
    private fun u16(d: ByteArray, o: Int): Int? = if (o >= 0 && o + 2 <= d.size) ((d[o].toInt() and 0xff) shl 8) or (d[o + 1].toInt() and 0xff) else null
    private fun i16(d: ByteArray, o: Int): Int? = u16(d, o)?.let { if (it >= 0x8000) it - 0x10000 else it }
    private fun u32(d: ByteArray, o: Int): Long? {
        if (o < 0 || o + 4 > d.size) return null
        return ((d[o].toLong() and 0xff) shl 24) or ((d[o + 1].toLong() and 0xff) shl 16) or
            ((d[o + 2].toLong() and 0xff) shl 8) or (d[o + 3].toLong() and 0xff)
    }
    private fun u32i(d: ByteArray, o: Int): Int? = u32(d, o)?.let { if (it > Int.MAX_VALUE) null else it.toInt() }

    private fun readTables(font: ByteArray): Map<String, Pair<Int, Int>>? {
        val count = u16(font, 4) ?: return null
        val records = HashMap<String, Pair<Int, Int>>()
        for (index in 0 until count) {
            val base = 12 + index * 16
            if (base + 16 > font.size) return null
            val offset = u32i(font, base + 8) ?: return null
            val length = u32i(font, base + 12) ?: return null
            val tag = String(font, base, 4, Charsets.ISO_8859_1)
            if (offset.toLong() + length > font.size) continue
            records[tag] = offset to length
        }
        return records
    }

    private fun locaOffsets(font: ByteArray, tables: Map<String, Pair<Int, Int>>, numGlyphs: Int): List<Int>? {
        val head = tables["head"] ?: return null
        val format = i16(font, head.first + 50) ?: return null
        val loca = tables["loca"] ?: return null
        val glyf = tables["glyf"] ?: return null
        val isLong = format == 1
        val size = if (isLong) 4 else 2
        val offsets = ArrayList<Int>(numGlyphs + 1)
        for (index in 0..numGlyphs) {
            val position = index * size
            if (position + size > loca.second) break
            val value = (if (isLong) u32i(font, loca.first + position) else u16(font, loca.first + position)?.let { it * 2 }) ?: return null
            offsets.add(glyf.first + value)
        }
        return offsets
    }

    private fun cmapGlyphToChar(font: ByteArray, tables: Map<String, Pair<Int, Int>>): Map<Int, Int>? {
        val cmap = tables["cmap"] ?: return null
        val count = u16(font, cmap.first + 2) ?: return null
        val map = HashMap<Int, Int>()
        fun insert(gid: Int?, code: Int) {
            if (gid == null) return
            if (code < 0 || code > 0x10FFFF || code in 0xD800..0xDFFF) return
            if (!map.containsKey(gid)) map[gid] = code
        }
        for (index in 0 until count) {
            val record = cmap.first + 4 + index * 8
            val subOffset = u32i(font, record + 4) ?: continue
            val sub = cmap.first + subOffset
            when (u16(font, sub) ?: continue) {
                0 -> for (code in 0 until 256) insert(u8(font, sub + 6 + code), code)
                4 -> {
                    val segX2 = u16(font, sub + 6) ?: continue
                    val segCount = segX2 / 2
                    val endCodes = sub + 14
                    val startCodes = endCodes + segX2 + 2
                    val deltas = startCodes + segX2
                    val rangeOffsets = deltas + segX2
                    for (seg in 0 until segCount) {
                        val end = u16(font, endCodes + seg * 2) ?: continue
                        val start = u16(font, startCodes + seg * 2) ?: continue
                        if (start > end) continue
                        if (start == 0xFFFF && end == 0xFFFF) continue
                        for (code in start..end) insert(format4Glyph(font, code, seg, startCodes, deltas, rangeOffsets), code)
                    }
                }
                6 -> {
                    val first = u16(font, sub + 6) ?: continue
                    val entries = u16(font, sub + 8) ?: continue
                    for (i in 0 until entries) insert(u16(font, sub + 10 + i * 2), first + i)
                }
                12 -> {
                    val groups = u32i(font, sub + 12) ?: continue
                    for (g in 0 until groups) {
                        val base = sub + 16 + g * 12
                        val start = u32i(font, base) ?: continue
                        val end = u32i(font, base + 4) ?: continue
                        val startGlyph = u32i(font, base + 8) ?: continue
                        if (start > end || end - start >= 0x110000) continue
                        for (code in start..end) {
                            val gid = startGlyph + (code - start)
                            insert(if (gid <= 0xFFFF) gid else null, code)
                        }
                    }
                }
                else -> continue
            }
        }
        return map
    }

    private fun format4Glyph(font: ByteArray, code: Int, seg: Int, startCodes: Int, deltas: Int, rangeOffsets: Int): Int? {
        val start = u16(font, startCodes + seg * 2) ?: return null
        val delta = i16(font, deltas + seg * 2) ?: return null
        val rangeOffset = u16(font, rangeOffsets + seg * 2) ?: return null
        if (rangeOffset == 0) return (code + delta) and 0xFFFF
        if (rangeOffset == 0xFFFF) return null
        val address = rangeOffsets + seg * 2 + rangeOffset + 2 * (code - start)
        val glyph = u16(font, address) ?: return null
        if (glyph == 0) return null
        return (glyph + delta) and 0xFFFF
    }

    private class TyprPath {
        val cmds = ArrayList<String>()
        val crds = ArrayList<Int>()
    }

    private fun midpoint(a: Int, b: Int): Int = Math.floor((a + b).toDouble() * 0.5).toInt()

    private fun parseGlyph(d: ByteArray): TyprPath? {
        val contourCount = i16(d, 0) ?: return null
        if (contourCount <= 0 || d.size < 10) return null
        var offset = 10
        val endPoints = ArrayList<Int>()
        repeat(contourCount) {
            endPoints.add(u16(d, offset) ?: return null)
            offset += 2
        }
        val instructionLength = u16(d, offset) ?: return null
        offset += 2 + instructionLength
        val pointCount = endPoints.last() + 1
        val flags = ArrayList<Int>(pointCount)
        while (flags.size < pointCount) {
            val flag = u8(d, offset) ?: return null
            offset += 1
            flags.add(flag)
            if (flag and 0x08 != 0) {
                val repeatCount = u8(d, offset) ?: return null
                offset += 1
                repeat(repeatCount) { flags.add(flag) }
            }
        }
        if (flags.size != pointCount) return null
        fun delta(flag: Int, short: Int, same: Int): Int? {
            return if (flag and short != 0) {
                val v = u8(d, offset) ?: return null
                offset += 1
                if (flag and same != 0) v else -v
            } else if (flag and same == 0) {
                val v = i16(d, offset) ?: return null
                offset += 2
                v
            } else 0
        }
        val xs = ArrayList<Int>(pointCount)
        var x = 0
        for (flag in flags) {
            x += delta(flag, 0x02, 0x10) ?: return null
            xs.add(x)
        }
        val ys = ArrayList<Int>(pointCount)
        var y = 0
        for (flag in flags) {
            y += delta(flag, 0x04, 0x20) ?: return null
            ys.add(y)
        }
        val path = TyprPath()
        var first = 0
        for (lastPoint in endPoints) {
            if (first > lastPoint || lastPoint >= xs.size) return null
            contour(path, flags, xs, ys, first, lastPoint)
            path.cmds.add("Z")
            first = lastPoint + 1
        }
        return path
    }

    private fun contour(path: TyprPath, flags: List<Int>, xs: List<Int>, ys: List<Int>, first: Int, last: Int) {
        for (point in first..last) {
            val previous = if (point == first) last else point - 1
            val next = if (point == last) first else point + 1
            val x = xs[point]
            val y = ys[point]
            val previousOn = flags[previous] and 1 != 0
            val on = flags[point] and 1 != 0
            val nextOn = flags[next] and 1 != 0
            if (point == first) {
                val move = if (on && !previousOn) x to y
                else if (previousOn) xs[previous] to ys[previous]
                else midpoint(xs[previous], x) to midpoint(ys[previous], y)
                path.cmds.add("M")
                path.crds.add(move.first)
                path.crds.add(move.second)
                if (on && !previousOn) continue
            }
            if (on && previousOn) {
                path.cmds.add("L")
                path.crds.add(x)
                path.crds.add(y)
            } else if (!on) {
                path.cmds.add("Q")
                if (nextOn) path.crds.addAll(listOf(x, y, xs[next], ys[next]))
                else path.crds.addAll(listOf(x, y, midpoint(x, xs[next]), midpoint(y, ys[next])))
            }
        }
    }

    private fun hash(path: TyprPath): String {
        val text = "{\"cmds\":[" + path.cmds.joinToString(",") { "\"$it\"" } + "],\"crds\":[" + path.crds.joinToString(",") + "]}"
        val digest = MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }.takeLast(8)
    }

    private fun glyphHash(font: ByteArray, offsets: List<Int>, gid: Int): String? {
        if (gid + 1 >= offsets.size) return null
        val start = offsets[gid]
        val end = offsets[gid + 1]
        if (start < 0 || start > end || end > font.size) return null
        return parseGlyph(font.copyOfRange(start, end))?.let(::hash)
    }

    fun fontMap(font: ByteArray): Map<Int, Int> {
        val tables = readTables(font) ?: return emptyMap()
        val maxp = tables["maxp"] ?: return emptyMap()
        val numGlyphs = u16(font, maxp.first + 4) ?: return emptyMap()
        val glyphToChar = cmapGlyphToChar(font, tables) ?: return emptyMap()
        val offsets = locaOffsets(font, tables, numGlyphs) ?: return emptyMap()
        val table = table()
        val map = HashMap<Int, Int>()
        for (gid in 0 until numGlyphs) {
            val original = glyphToChar[gid] ?: continue
            val h = glyphHash(font, offsets, gid) ?: continue
            val code = table[h] ?: continue
            if (code in 0xD800..0xDFFF) continue
            map[original] = code
        }
        logDebug("哈希字典匹配到 ${map.size} 个字形")
        return map
    }

    fun map(text: String, fontMap: Map<Int, Int>): String {
        if (fontMap.isEmpty()) return text
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            out.appendCodePoint(fontMap[cp] ?: cp)
            i += Character.charCount(cp)
        }
        return out.toString()
    }

    private fun decrypt(entries: List<Entry>, fontMap: Map<Int, Int>): List<Entry> = entries.map { entry ->
        when (entry) {
            is Entry.Section -> Entry.Section(
                map(entry.title, fontMap),
                entry.passage?.let { it.copy(text = map(it.text, fontMap)) },
                decrypt(entry.entries, fontMap),
            )
            is Entry.Item -> {
                val d = entry.question.data
                Entry.Item(entry.question.copy(data = d.copy(kind = map(d.kind, fontMap), stem = map(d.stem, fontMap), options = d.options.map { map(it, fontMap) })))
            }
        }
    }

    fun decrypt(folio: Folio): Folio {
        val font = folio.font ?: return folio
        return Folio(decrypt(folio.entries, fontMap(font)), null, folio.context)
    }
}
