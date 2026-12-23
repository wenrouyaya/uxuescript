package top.wenrouyaya.uxs.app

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKeys
import top.wenrouyaya.uxs.core.logError
import top.wenrouyaya.uxs.quiz.QuizError

/** The DeepSeek API key, stored only in EncryptedSharedPreferences (Android Keystore master key). */
class KeyStore(context: Context) {
    private val prefs: SharedPreferences? = try {
        val alias = MasterKeys.getOrCreate(MasterKeys.AES256_GCM_SPEC)
        EncryptedSharedPreferences.create(
            "uxs-secrets",
            alias,
            context.applicationContext,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    } catch (e: Exception) {
        logError("加密存储不可用，API Key 无法保存：${e.javaClass.simpleName}")
        null
    }

    val available: Boolean get() = prefs != null

    fun get(provider: String): String? = prefs?.getString("apiKey.$provider", null)?.takeIf { it.isNotBlank() }

    fun set(provider: String, value: String?) {
        val store = prefs ?: throw QuizError("加密存储不可用，未保存 API Key")
        val ok = store.edit().apply {
            if (value == null) remove("apiKey.$provider") else putString("apiKey.$provider", value)
        }.commit()
        if (!ok) throw QuizError("保存 API Key 失败")
    }

    fun removeAll() {
        prefs?.edit()?.clear()?.commit()
    }

    companion object {
        /** AppModel.validateKey on iOS: ASCII, at least 12 characters; blank = delete. */
        fun validate(raw: String): String? {
            val value = raw.trim()
            if (value.isEmpty()) return null
            if (!value.all { it.code in 0x21..0x7e }) throw QuizError("API Key 必须为 ASCII 字符")
            if (value.length < 12) throw QuizError("API Key 长度不能少于 12 个字符")
            return value
        }
    }
}
