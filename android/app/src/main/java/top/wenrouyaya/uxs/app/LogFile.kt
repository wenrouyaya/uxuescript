package top.wenrouyaya.uxs.app

import android.content.Context
import top.wenrouyaya.uxs.core.LogEntry
import java.io.File
import java.io.FileWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/** Appends every (already redacted) log line to files/logs/<launch time>.log; keeps the last 5 files. */
class LogFile(context: Context) {
    private val dir = File(context.filesDir, "logs").apply { mkdirs() }
    val file: File = File(dir, SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.ROOT).format(Date()) + ".log")
    private val executor = Executors.newSingleThreadExecutor()

    init {
        dir.listFiles()?.filter { it.name.endsWith(".log") }?.sortedByDescending { it.name }?.drop(4)?.forEach { it.delete() }
    }

    fun write(entry: LogEntry) {
        val line = entry.line() + "\n"
        executor.execute {
            try {
                FileWriter(file, true).use { it.write(line) }
            } catch (_: Exception) {
            }
        }
    }
}
