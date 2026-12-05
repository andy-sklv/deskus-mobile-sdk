package ru.deskus.messenger

import android.content.Context
import java.util.UUID

/**
 * Что SDK помнит между запусками: id установки, сессию, токен пушей.
 *
 * Обычные SharedPreferences в личной папке приложения — другие приложения их
 * не читают. Из резервной копии Android их стоит исключить (backup_rules
 * приложения: deskus_messenger.xml), чтобы сессия не переехала на другой телефон.
 */
internal class DeskusStorage(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** Постоянный id установки: по нему сервер узнаёт анонимного пользователя и держит токен пушей. */
    val installId: String
        get() {
            prefs.getString("install_id", null)?.let { return it }
            val fresh = "android-" + UUID.randomUUID().toString()
            prefs.edit().putString("install_id", fresh).apply()
            return fresh
        }

    var session: String?
        get() = prefs.getString("session", null)
        set(value) = put("session", value)

    /** Ключ приложения, для которого выдана сессия: сменили ключ — сессия не годится. */
    var sessionAppKey: String?
        get() = prefs.getString("session_app", null)
        set(value) = put("session_app", value)

    /** Признак вошедшего пользователя; null — анонимный. */
    var sessionUser: String?
        get() = prefs.getString("session_user", null)
        set(value) = put("session_user", value)

    var pushToken: String?
        get() = prefs.getString("push_token", null)
        set(value) = put("push_token", value)

    fun clearSession() {
        prefs.edit().remove("session").remove("session_app").remove("session_user").apply()
    }

    /** Контакты и согласие анонимного посетителя из нативного окна — вышел, значит, не его телефон. */
    fun clearWindowMemory() {
        prefs.edit().remove("window_lead").remove("window_consent").apply()
    }

    private fun put(key: String, value: String?) {
        prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply()
    }

    companion object {
        const val FILE = "deskus_messenger"
    }
}
