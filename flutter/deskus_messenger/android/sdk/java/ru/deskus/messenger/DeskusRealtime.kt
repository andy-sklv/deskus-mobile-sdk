package ru.deskus.messenger

import android.os.Handler
import android.os.Looper
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.math.min

/**
 * Пакеты Engine.IO v4 и socket.io v5 — ровно то, что нужно окну чата:
 * «0{…}» open → отправить «40{auth}» → «40{sid}» подключён; «2» ping → «3» pong;
 * «42[name, payload]» — событие; «41» — разрыв; «44{message}» — отказ.
 */
internal object EngineIo {
    sealed class Packet {
        data class Open(val sid: String, val pingInterval: Long, val pingTimeout: Long) : Packet()
        object Close : Packet()
        object Ping : Packet()
        object Pong : Packet()
        data class Connected(val sid: String?) : Packet()
        object Disconnected : Packet()
        data class ConnectError(val message: String) : Packet()
        data class Event(val name: String, val payload: Any?) : Packet()
        /** Пакет, который окну не нужен (ack, noop, бинарные, другой namespace). */
        data class Other(val raw: String) : Packet()
    }

    /** Текст сообщения WebSocket → пакет. */
    fun decode(raw: String): Packet {
        if (raw.isEmpty()) return Packet.Other(raw)
        return when (raw[0]) {
            '0' -> {
                val json = runCatching { JSONObject(raw.substring(1)) }.getOrNull() ?: return Packet.Other(raw)
                Packet.Open(json.optString("sid"), json.optLong("pingInterval", 25_000), json.optLong("pingTimeout", 20_000))
            }
            '1' -> Packet.Close
            '2' -> Packet.Ping
            '3' -> Packet.Pong
            '4' -> decodeSocketIo(raw.substring(1))
            else -> Packet.Other(raw)
        }
    }

    private fun decodeSocketIo(raw: String): Packet {
        if (raw.isEmpty()) return Packet.Other(raw)
        val type = raw[0]
        var rest = raw.substring(1)
        // Свой namespace у окна — корневой «/»: пакеты других namespace пропускаем.
        if (rest.startsWith("/")) {
            val comma = rest.indexOf(',')
            val nsp = if (comma >= 0) rest.substring(0, comma) else rest
            if (nsp != "/") return Packet.Other(raw)
            rest = if (comma >= 0) rest.substring(comma + 1) else ""
        }
        // id подтверждения (ack) — цифры перед данными.
        rest = rest.dropWhile { it.isDigit() }
        return when (type) {
            '0' -> Packet.Connected(runCatching { JSONObject(rest).optString("sid") }.getOrNull()?.takeIf { it.isNotEmpty() })
            '1' -> Packet.Disconnected
            '2' -> {
                val array = runCatching { JSONArray(rest) }.getOrNull() ?: return Packet.Other(raw)
                val name = array.optString(0)
                if (name.isEmpty()) return Packet.Other(raw)
                Packet.Event(name, if (array.length() > 1) array.opt(1) else null)
            }
            '4' -> {
                val message = runCatching { JSONObject(rest).optString("message") }.getOrNull()
                    ?: runCatching { JSONArray(rest).optString(0) }.getOrNull()
                Packet.ConnectError(message?.ifEmpty { null } ?: "connect_error")
            }
            else -> Packet.Other(raw)
        }
    }

    /** Подключение к корневому namespace с auth. */
    fun connect(auth: JSONObject): String = "40$auth"

    const val PONG = "3"

    /** Событие клиента: «42["name", payload]». */
    fun event(name: String, payload: Any?): String {
        val array = JSONArray().put(name)
        if (payload != null) array.put(payload)
        return "42$array"
    }

    /** Адрес WebSocket socket.io по адресу живых событий: http(s) → ws(s), путь /socket.io/. */
    fun socketUrl(base: String): String {
        val trimmed = base.trim().trimEnd('/')
        val ws = when {
            trimmed.startsWith("https://", ignoreCase = true) -> "wss://" + trimmed.substring(8)
            trimmed.startsWith("http://", ignoreCase = true) -> "ws://" + trimmed.substring(7)
            trimmed.startsWith("ws://", ignoreCase = true) || trimmed.startsWith("wss://", ignoreCase = true) -> trimmed
            else -> "wss://$trimmed"
        }
        val path = if (ws.endsWith("/socket.io")) "$ws/" else "$ws/socket.io/"
        return "$path?EIO=4&transport=websocket"
    }

    /** Событие разговора → событие для приложения; чужие и служебные — null. */
    fun chatEvent(name: String, payload: Any?): DeskusChatEvent? {
        val json = payload as? JSONObject
        return when (name) {
            "ready", "message.created", "ticket.closed", "ticket.opened", "ticket.updated", "ticket.delayed", "rating.submitted" ->
                DeskusChatEvent.Changed(name)
            "message.reaction" -> {
                val id = json?.optString("id").orEmpty()
                if (id.isEmpty()) return null
                val reaction = (json?.opt("reaction") as? String)?.takeIf { it.isNotEmpty() && it.length <= 16 }
                DeskusChatEvent.Reaction(id, reaction)
            }
            "operator.typing" -> {
                val active = json?.optBoolean("active") == true
                val author = json?.optJSONObject("author")
                val avatar = (author?.opt("avatar") as? String)?.takeIf { Regex("^(https?://|/(?!/))", RegexOption.IGNORE_CASE).containsMatchIn(it) }
                val ai = author?.optBoolean("ai") == true
                val authorName = author?.optString("name").orEmpty()
                val who = if (ai && authorName.isNotEmpty()) DeskusChatEvent.TypingAuthor(authorName.take(60), true, avatar) else null
                val hold = json?.optDouble("hold_ms")?.takeIf { !it.isNaN() && it > 0 }?.toLong()
                DeskusChatEvent.Typing(active, who, min(hold ?: 3_500L, 120_000L))
            }
            else -> null
        }
    }
}

/**
 * Сокет одного разговора: socket.io поверх WebSocket OkHttp, сам
 * переподключается (0,5 → 5 с) и следит за ping сервера. События — в главном
 * потоке.
 */
internal class RealtimeSocket(
    private val baseUrl: String,
    private val auth: JSONObject,
    private val onEvent: (DeskusChatEvent) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var socket: WebSocket? = null
    @Volatile private var closed = false
    private var attempt = 0
    private var connected = false
    private var pingDeadline: Runnable? = null

    fun connect() {
        if (closed) return
        val request = runCatching { Request.Builder().url(EngineIo.socketUrl(baseUrl)).build() }.getOrNull() ?: return
        socket = http.newWebSocket(request, Listener())
    }

    fun close() {
        closed = true
        main.removeCallbacksAndMessages(null)
        socket?.close(1000, null)
        socket = null
        if (connected) {
            connected = false
            onEvent(DeskusChatEvent.Disconnected)
        }
    }

    private fun onMain(block: () -> Unit) = main.post { if (!closed) block() }

    private fun scheduleReconnect() {
        if (closed) return
        socket = null
        val delay = min(5_000L, 500L shl min(attempt, 4))
        attempt += 1
        main.postDelayed({ if (!closed) connect() }, delay)
    }

    /** Сервер молчит дольше pingInterval + pingTimeout — связь потеряна. */
    private fun armPing(windowMs: Long) {
        pingDeadline?.let { main.removeCallbacks(it) }
        val runnable = Runnable {
            if (closed) return@Runnable
            socket?.cancel()
        }
        pingDeadline = runnable
        main.postDelayed(runnable, windowMs)
    }

    private var pingWindow = 45_000L

    private inner class Listener : WebSocketListener() {
        override fun onMessage(webSocket: WebSocket, text: String) {
            if (webSocket !== socket) return
            when (val packet = EngineIo.decode(text)) {
                is EngineIo.Packet.Open -> {
                    pingWindow = packet.pingInterval + packet.pingTimeout
                    onMain { armPing(pingWindow) }
                    webSocket.send(EngineIo.connect(auth))
                }
                EngineIo.Packet.Ping -> {
                    webSocket.send(EngineIo.PONG)
                    onMain { armPing(pingWindow) }
                }
                is EngineIo.Packet.Connected -> onMain {
                    if (android.util.Log.isLoggable(TAG, android.util.Log.DEBUG)) android.util.Log.d(TAG, "Живые события: на связи")
                    attempt = 0
                    connected = true
                    onEvent(DeskusChatEvent.Connected)
                }
                is EngineIo.Packet.Event -> {
                    // Для отладки: adb shell setprop log.tag.Deskus DEBUG
                    if (android.util.Log.isLoggable(TAG, android.util.Log.DEBUG)) android.util.Log.d(TAG, "Живые события: ${packet.name}")
                    val event = EngineIo.chatEvent(packet.name, packet.payload) ?: return
                    onMain { onEvent(event) }
                }
                is EngineIo.Packet.ConnectError -> {
                    // Разговор не найден (ещё не создан) или отказ: повторим позже, опрос работает.
                    android.util.Log.w(TAG, "Живые события: отказ сервера (${packet.message})")
                    webSocket.close(1000, null)
                }
                EngineIo.Packet.Disconnected, EngineIo.Packet.Close -> webSocket.close(1000, null)
                else -> Unit
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(1000, null)
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) = lost(webSocket)

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            android.util.Log.w(TAG, "Живые события: нет связи (${response?.code ?: t.javaClass.simpleName}: ${t.message})")
            lost(webSocket)
        }

        private fun lost(webSocket: WebSocket) {
            if (webSocket !== socket) return
            onMain {
                pingDeadline?.let { main.removeCallbacks(it) }
                if (connected) {
                    connected = false
                    onEvent(DeskusChatEvent.Disconnected)
                }
                scheduleReconnect()
            }
        }
    }

    companion object {
        private const val TAG = "Deskus"

        /** Один клиент OkHttp на все сокеты SDK. */
        private val http: OkHttpClient by lazy {
            OkHttpClient.Builder()
                .connectTimeout(15, TimeUnit.SECONDS)
                .readTimeout(0, TimeUnit.MILLISECONDS)
                .pingInterval(0, TimeUnit.MILLISECONDS)
                .build()
        }
    }
}
