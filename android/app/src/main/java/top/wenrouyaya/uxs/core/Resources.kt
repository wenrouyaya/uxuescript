package top.wenrouyaya.uxs.core

/** Bundled copies (android/tools/prepare.sh → assets/bundled). The app sets [reader]; tests may too. */
object Resources {
    @Volatile var reader: (String) -> String? = { null }
    private val cache = HashMap<String, String>()

    fun text(relative: String): String? {
        synchronized(cache) { cache[relative]?.let { return it } }
        val value = reader(relative) ?: return null
        synchronized(cache) { cache[relative] = value }
        return value
    }

    fun script(name: String): String? = text("Scripts/$name.js")
}

object AppInfo {
    const val VERSION_NAME = "1.0 (3)"
    /** Version of the shared scripts / config / provider presets (and the AI User-Agent). */
    const val CORE_VERSION = "2.6.0"
    const val HOMEPAGE = "https://github.com/unraous/uxuescript"
    const val FORK_HOMEPAGE = "https://github.com/wenrouyaya/uxuescript"
    /** Desktop layout, like the desktop app and the iOS port (which sends a desktop Safari UA). */
    const val DESKTOP_USER_AGENT =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
}
