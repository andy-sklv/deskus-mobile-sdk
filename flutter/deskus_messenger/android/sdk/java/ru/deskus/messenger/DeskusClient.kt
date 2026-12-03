package ru.deskus.messenger

import android.content.Context
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale

/**
 * Ошибки SDK. У [TokenRejected] — что не так с токеном пользователя (подпись,
 * срок, нет `sub`), для разработчика приложения.
 */
sealed class DeskusException(message: String) : Exception(message) {
    class NotConfigured : DeskusException("Deskus: сначала вызовите Deskus.configure(context, appKey)")
    class AppUnavailable : DeskusException("Deskus: приложение выключено в настройках или у него не выбран виджет")
    class IdentityRequired : DeskusException("Deskus: писать могут только вошедшие — вызовите Deskus.login(userToken)")
    class TokenRejected(val reason: String) : DeskusException("Deskus: токен пользователя не подошёл ($reason)")
    class SessionExpired : DeskusException("Deskus: сессия истекла — войдите снова")
    class RateLimited : DeskusException("Deskus: слишком много запросов, повторите позже")
    class Server(val status: Int, message: String) : DeskusException("Deskus: ошибка сервера $status: $message")
    class Network(message: String) : DeskusException("Deskus: нет связи с сервером ($message)")
}

/**
 * Сеть SDK: вход, сессия, токен пушей, непрочитанное. Все запросы — к одному
 * серверу Дескуса, без сторонних библиотек.
 */
internal class DeskusClient(
    private val context: Context,
    val appKey: String,
    val host: String,
    private val storage: DeskusStorage,
) {
    private val loginLock = Mutex()

    /** Токен вошедшего пользователя — чтобы войти снова, если сессия истекла. */
    @Volatile private var userToken: String? = null

    suspend fun login(token: String?) = loginLock.withLock { openSession(token) }

    private suspend fun openSession(token: String?) {
        val body = JSONObject()
            .put("installId", storage.installId)
            .put("platform", "android")
            .put("device", deviceInfo())
        if (token != null) body.put("userToken", token)
        val json = send("POST", "/api/mobile/v1/session", body, authorized = false)
        val value = json.optString("session").takeIf { it.isNotEmpty() }
            ?: throw DeskusException.Server(200, "нет сессии в ответе")
        storage.session = value
        storage.sessionAppKey = appKey
        storage.sessionUser = if (token == null) null else "signed-in"
        userToken = token
        if (json.has("unread")) Deskus.publishUnread(json.optInt("unread"))
        // Токен пушей мог прийти раньше входа — отправим его теперь (без повторного входа: мы внутри входа).
        storage.pushToken?.let { runCatching { sendPushToken(it, retry = false) } }
    }

    /**
     * Сессия есть и выдана этому ключу приложения. Нет — анонимный вход; но
     * вошедшего пользователя молча в анонима не превращаем: нужен его токен.
     */
    suspend fun ensureSession(): String {
        val current = storage.session
        if (current != null && storage.sessionAppKey == appKey) return current
        if (storage.sessionAppKey == appKey && storage.sessionUser != null) {
            val token = userToken ?: throw DeskusException.SessionExpired()
            login(token)
        } else {
            login(null)
        }
        return storage.session ?: throw DeskusException.SessionExpired()
    }

    suspend fun logout() {
        if (storage.session != null) runCatching { send("POST", "/api/mobile/v1/logout", JSONObject(), authorized = true, retry = false) }
        storage.clearSession()
        userToken = null
    }

    val isSignedIn: Boolean get() = storage.sessionUser != null && storage.sessionAppKey == appKey

    /**
     * Адрес и заголовок, с которыми WebView открывает окно чата: сервер ставит куку
     * и ведёт на виджет. `ticket` — номер обращения из пуша: сразу этот разговор.
     */
    suspend fun messengerRequest(ticket: String? = null): Pair<String, Map<String, String>> {
        val session = ensureSession()
        val query = if (ticket.isNullOrBlank()) "" else "?ticket=" + java.net.URLEncoder.encode(ticket, "UTF-8")
        return "$host/api/mobile/v1/messenger$query" to mapOf(
            "Authorization" to "Bearer $session",
            "X-Deskus-SDK" to "DeskusMessenger/${BuildConfig.SDK_VERSION} Android",
        )
    }

    suspend fun registerPush(token: String) {
        storage.pushToken = token
        if (storage.session == null) return
        sendPushToken(token, retry = true)
    }

    private suspend fun sendPushToken(token: String, retry: Boolean) {
        send("POST", "/api/mobile/v1/push-token", JSONObject().put("token", token), authorized = true, retry = retry)
    }

    suspend fun unreadCount(): Int {
        ensureSession()
        return send("GET", "/api/mobile/v1/unread", null, authorized = true).optInt("unread", 0)
    }

    // ---------- HTTP ----------

    private suspend fun send(method: String, path: String, body: JSONObject?, authorized: Boolean, retry: Boolean = true): JSONObject {
        val (status, json) = withContext(Dispatchers.IO) { request(method, path, body, authorized) }
        if (status in 200..299) return json
        val code = json.optString("code")
        val message = json.optString("error").ifEmpty { "HTTP $status" }
        when (code) {
            "session_expired" -> {
                // Сессию забываем, «кто входил» помним: анонимная восстановится сама,
                // вошедшему нужен свежий токен от приложения (ensureSession).
                storage.session = null
                if (retry && authorized) {
                    ensureSession()
                    return send(method, path, body, authorized, retry = false)
                }
                throw DeskusException.SessionExpired()
            }
            "app_unavailable" -> throw DeskusException.AppUnavailable()
            "identity_required" -> throw DeskusException.IdentityRequired()
            "token_rejected" -> throw DeskusException.TokenRejected(json.optString("reason"))
            "rate_limited" -> throw DeskusException.RateLimited()
            else -> throw DeskusException.Server(status, message)
        }
    }

    private fun request(method: String, path: String, body: JSONObject?, authorized: Boolean): Pair<Int, JSONObject> {
        val connection = try {
            URL(host + path).openConnection() as HttpURLConnection
        } catch (error: IOException) {
            throw DeskusException.Network(error.message ?: "адрес не открылся")
        }
        try {
            connection.requestMethod = method
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("X-Deskus-App-Key", appKey)
            connection.setRequestProperty("X-Deskus-SDK", "DeskusMessenger/${BuildConfig.SDK_VERSION} Android")
            if (authorized) storage.session?.let { connection.setRequestProperty("Authorization", "Bearer $it") }
            if (body != null) {
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            }
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            val json = runCatching { JSONObject(text) }.getOrElse { JSONObject() }
            return status to json
        } catch (error: IOException) {
            throw DeskusException.Network(error.message ?: error.javaClass.simpleName)
        } finally {
            connection.disconnect()
        }
    }

    private fun deviceInfo(): JSONObject {
        val appVersion = runCatching {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0).versionName
        }.getOrNull().orEmpty()
        return JSONObject()
            .put("model", "${Build.MANUFACTURER} ${Build.MODEL}".trim().take(80))
            .put("os", "Android ${Build.VERSION.RELEASE}")
            .put("appVersion", appVersion)
            .put("sdkVersion", BuildConfig.SDK_VERSION)
            .put("locale", Locale.getDefault().toLanguageTag())
    }
}
