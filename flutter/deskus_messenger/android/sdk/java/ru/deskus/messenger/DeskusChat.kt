package ru.deskus.messenger

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.net.URLEncoder
import java.util.Locale
import java.util.TimeZone
import java.util.UUID

/** Контакты посетителя для разговора: имя, почта, телефон и свои поля формы ({ id поля: текст | флажок }). */
data class DeskusContacts @JvmOverloads constructor(
    val name: String = "",
    val email: String = "",
    val phone: String = "",
    val fields: Map<String, Any> = emptyMap(),
)

/**
 * Согласие по 152-ФЗ — две галочки, у каждой своё время (мс). Нужно только
 * анонимному пользователю, если виджет спрашивает согласие: вошедший
 * ([Deskus.login]) — клиент компании по её договору.
 */
data class DeskusConsent(val policyAt: Long, val personalDataAt: Long) {
    internal fun toJson(): JSONObject {
        val policy = DeskusTime.iso(policyAt)
        val personal = DeskusTime.iso(personalDataAt)
        return JSONObject()
            .put("policy", JSONObject().put("accepted", true).put("accepted_at", policy))
            .put("personal_data", JSONObject().put("accepted", true).put("accepted_at", personal))
            .put("accepted", true)
            .put("accepted_at", if (policy > personal) policy else personal)
    }
}

/** Команда в шапке: до пяти человек и медиана первого ответа (минуты). */
data class DeskusTeam(val people: List<DeskusPerson>, val medianMinutes: Double?)

/** Слушатель событий разговора — для Java и тех, кто не пишет на Flow. */
fun interface DeskusChatListener {
    fun onEvent(event: DeskusChatEvent)
}

/**
 * Слой данных чата — для своего окна вместо [Deskus.present]. Те же запросы,
 * что у нативного окна SDK и у виджета на сайте:
 *
 * ```kotlin
 * val chat = Deskus.chat
 * val rows = chat.conversations()
 * val sent = chat.send("Здравствуйте!")                 // новый разговор
 * val thread = chat.thread(sent.sessionId)
 * chat.events(sent.sessionId).collect { event -> … }    // сообщения, «печатает», реакции, закрыт
 * ```
 *
 * Все методы — suspend, ошибки — [DeskusException] (у [DeskusException.Server]
 * есть машинный code: conversation_closed, consent_required…). Вход — как у
 * окна: без [Deskus.login] пользователь анонимный.
 */
class DeskusChat internal constructor() {
    private val client: DeskusClient get() = Deskus.client ?: throw DeskusException.NotConfigured()

    @Volatile private var cached: Pair<String, DeskusConfig>? = null

    /** Непрочитанные ответы поддержки — то же, что [Deskus.unread]. */
    val unread: StateFlow<Int> get() = Deskus.unread

    /** Id нового разговора: отправьте с ним первое сообщение — повтор после сбоя не заведёт второй. */
    fun newSessionId(): String = UUID.randomUUID().toString()

    /**
     * Настройки окна из кабинета: вид, палитры, виджет, разделы, график по
     * поясу телефона. Запоминается до [refresh] = true или смены пользователя.
     */
    @JvmOverloads
    suspend fun config(refresh: Boolean = false): DeskusConfig {
        val current = client
        val key = current.appKey + "|" + current.host + "|" + current.isSignedIn
        cached?.let { (k, value) -> if (!refresh && k == key) return value }
        val tz = TimeZone.getDefault().id
        val json = current.api("GET", "/api/mobile/v1/config?tz=" + enc(tz))
        val config = DeskusJson.config(json)
        if (config.widgetId.isEmpty()) throw DeskusException.AppUnavailable()
        cached = key to config
        return config
    }

    internal fun forget() {
        cached = null
    }

    private suspend fun widgetPath(path: String): String = "/api/widgets/" + enc(config().widgetId) + path

    /** Разговоры пользователя, новые сверху (сколько — из настроек виджета). */
    suspend fun conversations(): List<DeskusConversationRow> =
        DeskusJson.conversations(client.api("GET", widgetPath("/conversations"), timeoutMs = 10_000))

    /** Номер обращения из пуша (`T-1042`) → id разговора; не свой или нет — null. */
    suspend fun conversationForTicket(ticket: String): String? {
        val json = client.api("GET", "/api/mobile/v1/conversation?ticket=" + enc(ticket))
        return json.optString("sessionId").takeIf { it.isNotEmpty() && it != "null" }
    }

    /**
     * Нить разговора. since — ISO-время: только новое, исправленное и удалённое
     * после него (у удалённых deleted = true). Слить — [mergeMessages].
     */
    @JvmOverloads
    suspend fun thread(sessionId: String, since: String? = null): DeskusThread {
        var path = widgetPath("/messages") + "?v=2&session_id=" + enc(sessionId)
        if (!since.isNullOrEmpty()) path += "&since=" + enc(since)
        return DeskusJson.thread(client.api("GET", path, timeoutMs = 12_000))
    }

    /**
     * Отправить сообщение. sessionId = null — новый разговор (его id — в ответе).
     * Закрытый разговор — Server с code = conversation_closed: пишите в новый.
     * contacts и consent — анонимному, если виджет их спрашивает.
     */
    @JvmOverloads
    suspend fun send(
        text: String,
        attachments: List<DeskusAttachment> = emptyList(),
        sessionId: String? = null,
        replyTo: DeskusQuote? = null,
        replyToId: String? = null,
        contacts: DeskusContacts? = null,
        consent: DeskusConsent? = null,
    ): DeskusSent {
        val body = JSONObject()
            .put("session_id", sessionId ?: newSessionId())
            .put("message", text.trim())
            .put("attachments", JSONArray().apply {
                for (a in attachments) {
                    put(JSONObject().put("url", a.ref ?: a.url).put("name", a.name).put("size", a.bytes ?: JSONObject.NULL).put("type", a.type ?: JSONObject.NULL))
                }
            })
            .put("client_context", clientContext())
        if (replyTo != null) {
            val reply = JSONObject().put("text", replyTo.text)
            if (!replyToId.isNullOrEmpty() && !replyToId.startsWith("local-")) reply.put("message_id", replyToId)
            body.put("reply_to", reply)
        }
        contacts?.let { applyContacts(body, it) }
        consent?.let { body.put("consent", it.toJson()) }
        val sent = DeskusJson.sent(client.api("POST", widgetPath("/messages"), body))
        if (sent.sessionId.isEmpty()) throw DeskusException.Server(200, "нет разговора в ответе")
        return sent
    }

    /** Загрузить файл до отправки: вложение уходит потом в [send]. */
    suspend fun upload(name: String, mime: String, bytes: ByteArray): DeskusAttachment {
        val json = client.api("POST", widgetPath("/upload"), file = UploadFile(name, mime.ifEmpty { "application/octet-stream" }, bytes), timeoutMs = 60_000)
        return DeskusJson.uploaded(json)
    }

    /** Загрузить файл по content://-адресу (Photo Picker, «Файлы»). maxMb — предел виджета. */
    @JvmOverloads
    suspend fun upload(context: Context, uri: Uri, maxMb: Int? = null): DeskusAttachment {
        val limit = (maxMb ?: config().runtime.uploadMaxMb).toLong() * 1024 * 1024
        val (name, mime, bytes) = withContext(Dispatchers.IO) { readUri(context, uri, limit) }
        return upload(name, mime, bytes)
    }

    /** Пользователь видит ответы: «Прочитано» у сотрудников и ноль непрочитанных. */
    suspend fun markRead(sessionId: String) {
        client.api("POST", widgetPath("/read"), JSONObject().put("session_id", sessionId))
        Deskus.refreshUnreadAsync()
    }

    /** Пользователь печатает (active = false — перестал). Слать не чаще раза в 2–3 с. */
    @JvmOverloads
    suspend fun typing(sessionId: String, active: Boolean = true) {
        client.api("POST", widgetPath("/typing"), JSONObject().put("session_id", sessionId).put("active", active))
    }

    /** Завершить разговор. Новое сообщение после этого — уже в новый разговор. */
    suspend fun close(sessionId: String) {
        client.api("POST", widgetPath("/close"), JSONObject().put("session_id", sessionId))
    }

    /** Оценка закрытого разговора: score 1–5 и/или effort (лёгкость решения) 1–7, комментарий. */
    @JvmOverloads
    suspend fun rate(sessionId: String, score: Int?, effort: Int? = null, comment: String? = null) {
        val body = JSONObject()
            .put("session_id", sessionId)
            .put("score", score ?: JSONObject.NULL)
            .put("effort_score", effort ?: JSONObject.NULL)
            .put("comment", comment.orEmpty())
        client.api("POST", widgetPath("/rating"), body)
    }

    /** Контакты (и согласие) к уже начатому разговору — форма «Как к вам обратиться?». */
    @JvmOverloads
    suspend fun saveContacts(sessionId: String, contacts: DeskusContacts, consent: DeskusConsent? = null) {
        val body = JSONObject().put("session_id", sessionId)
        applyContacts(body, contacts)
        consent?.let { body.put("consent", it.toJson()) }
        client.api("POST", widgetPath("/contacts"), body)
    }

    /** База знаний виджета: разделы, статьи, популярные. query — поиск на сервере. */
    @JvmOverloads
    suspend fun knowledgeBase(query: String? = null): DeskusKnowledgeBase {
        var path = widgetPath("/knowledge-base")
        if (!query.isNullOrBlank()) path += "?q=" + enc(query.trim())
        return DeskusJson.knowledgeBase(client.api("GET", path, timeoutMs = 12_000))
    }

    /** Статья целиком; снята с публикации — null. */
    suspend fun article(id: String): DeskusArticle? = try {
        DeskusJson.article(client.api("GET", widgetPath("/knowledge-base") + "?article=" + enc(id)))
    } catch (error: DeskusException.Server) {
        if (error.status == 404) null else throw error
    }

    /** Статью открыли — для статистики базы знаний. */
    suspend fun articleViewed(id: String) {
        client.api("POST", widgetPath("/knowledge-base/view"), JSONObject().put("article_id", id))
    }

    /** «Статья помогла?» — да или нет. */
    suspend fun articleFeedback(id: String, helpful: Boolean) {
        client.api("POST", widgetPath("/knowledge-base/feedback"), JSONObject().put("article_id", id).put("value", if (helpful) "up" else "down"))
    }

    /** Ответ Нейтрона по статьям справки (если подключён — [DeskusKnowledgeBase.aiAnswers]); нет ответа — null. */
    suspend fun askHelp(question: String): DeskusHelpAnswer? =
        DeskusJson.helpAnswer(client.api("POST", widgetPath("/knowledge-base/answer"), JSONObject().put("q", question), timeoutMs = 30_000))

    /** Команда в шапке и время ответа. */
    suspend fun team(): DeskusTeam {
        val (people, median) = DeskusJson.team(client.api("GET", widgetPath("/team"), timeoutMs = 8_000))
        return DeskusTeam(people, median)
    }

    /** Можно ли позвонить сейчас: свободен оператор, очередь, обратный звонок или кнопку прятать. */
    suspend fun callAvailability(): DeskusCallAvailability =
        DeskusJson.callAvailability(client.api("GET", widgetPath("/call-availability"), timeoutMs = 8_000))

    /**
     * События разговора: новые сообщения и изменения ([DeskusChatEvent.Changed] —
     * перечитайте нить), «печатает», реакции поддержки, связь сокета.
     * Пока сокета нет, опрашивайте [thread] сами: раз в 5 с, пока разговор на экране.
     */
    fun events(sessionId: String): Flow<DeskusChatEvent> = callbackFlow {
        val config = config()
        val base = config.realtimeUrl ?: client.host
        val socket = RealtimeSocket(base, JSONObject().put("widgetId", config.widgetId).put("sessionId", sessionId)) { trySend(it) }
        socket.connect()
        awaitClose { socket.close() }
    }

    /** То же, что [events], слушателем (в главном потоке). Закрыть — close() у ответа. */
    fun subscribe(sessionId: String, listener: DeskusChatListener): Closeable {
        val holder = arrayOfNulls<RealtimeSocket>(1)
        var closed = false
        val job = Deskus.scope.launchSafely {
            val config = config()
            if (closed) return@launchSafely
            val socket = RealtimeSocket(config.realtimeUrl ?: client.host, JSONObject().put("widgetId", config.widgetId).put("sessionId", sessionId)) { listener.onEvent(it) }
            holder[0] = socket
            socket.connect()
        }
        return Closeable {
            closed = true
            job.cancel()
            holder[0]?.close()
        }
    }

    private fun applyContacts(body: JSONObject, contacts: DeskusContacts) {
        if (contacts.name.isNotBlank()) body.put("name", contacts.name.trim())
        if (contacts.email.isNotBlank()) body.put("email", contacts.email.trim())
        if (contacts.phone.isNotBlank()) body.put("phone", contacts.phone.trim())
        if (contacts.fields.isNotEmpty()) {
            val fields = JSONObject()
            for ((id, value) in contacts.fields) fields.put(id, value)
            body.put("fields", fields)
        }
    }

    private fun clientContext() = JSONObject()
        .put("language", Locale.getDefault().toLanguageTag())
        .put("timezone", TimeZone.getDefault().id)
        .put("os", "Android")
        .put("userAgent", "DeskusMessenger/${BuildConfig.SDK_VERSION} Android ${android.os.Build.VERSION.RELEASE}")

    private fun readUri(context: Context, uri: Uri, limit: Long): Triple<String, String, ByteArray> {
        val resolver = context.contentResolver
        var name = "file"
        var size = -1L
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME).takeIf { it >= 0 }?.let { cursor.getString(it) }?.let { name = it }
                cursor.getColumnIndex(OpenableColumns.SIZE).takeIf { it >= 0 && !cursor.isNull(it) }?.let { size = cursor.getLong(it) }
            }
        }
        val tooBig = DeskusException.Server(400, "Файл больше ${limit / (1024 * 1024)} МБ", "file_too_large", "Файл больше ${limit / (1024 * 1024)} МБ — сожмите его или пришлите ссылкой")
        if (size > limit) throw tooBig
        val mime = resolver.getType(uri) ?: "application/octet-stream"
        val out = ByteArrayOutputStream()
        resolver.openInputStream(uri)?.use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                out.write(buffer, 0, read)
                if (out.size() > limit) throw tooBig
            }
        } ?: throw DeskusException.Server(400, "Файл не открылся", "file_unreadable", "Файл не открылся — выберите другой")
        return Triple(name, mime, out.toByteArray())
    }

    companion object {
        private fun enc(value: String) = URLEncoder.encode(value, "UTF-8")

        /**
         * Слить дозагрузку нити в ленту, как виджет: новые — по времени,
         * исправленные — на место, удалённые — прочь; свои неотправленные
         * (status) остаются в конце.
         */
        @JvmStatic
        fun mergeMessages(current: List<DeskusMessage>, incoming: List<DeskusMessage>): List<DeskusMessage> {
            val byId = LinkedHashMap<String, DeskusMessage>()
            for (m in current) if (m.status == null) byId[m.id] = m
            val pending = current.filter { it.status != null }
            for (m in incoming) {
                if (m.deleted) byId.remove(m.id) else byId[m.id] = m
            }
            val confirmed = byId.values.sortedWith(compareBy { DeskusTime.parse(it.at) ?: Long.MAX_VALUE })
            return confirmed + pending.filter { it.id !in byId }
        }

        /** «Прочитано» сдвинулось без новых сообщений — пересчитать у своих. */
        @JvmStatic
        fun applyReadUpTo(messages: List<DeskusMessage>, readUpTo: String?): List<DeskusMessage> {
            val readAt = DeskusTime.parse(readUpTo) ?: return messages
            var changed = false
            val next = messages.map { m ->
                if (m.from != DeskusMessage.From.VISITOR || m.read || m.at.isEmpty()) return@map m
                if (readAt >= (DeskusTime.parse(m.at) ?: Long.MAX_VALUE) - 500) {
                    changed = true
                    m.copy(read = true)
                } else {
                    m
                }
            }
            return if (changed) next else messages
        }

        /** Поддержка поставила или сняла реакцию — значок у пузыря. */
        @JvmStatic
        fun applyReaction(messages: List<DeskusMessage>, id: String, reaction: String?): List<DeskusMessage> {
            if (messages.none { it.id == id && it.reaction != reaction }) return messages
            return messages.map { if (it.id == id) it.copy(reaction = reaction) else it }
        }
    }
}

/** Фоновая задача SDK: ошибка сети не роняет приложение. */
internal fun CoroutineScope.launchSafely(block: suspend CoroutineScope.() -> Unit): Job = launch {
    try {
        block()
    } catch (error: CancellationException) {
        throw error
    } catch (_: Exception) {
        // сеть или сервер — попробуем в следующий раз
    }
}
