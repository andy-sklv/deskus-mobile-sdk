package ru.deskus.messenger.ui

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusAttachment
import ru.deskus.messenger.DeskusChat
import ru.deskus.messenger.DeskusChatEvent
import ru.deskus.messenger.DeskusConfig
import ru.deskus.messenger.DeskusConsent
import ru.deskus.messenger.DeskusContacts
import ru.deskus.messenger.DeskusConversationRow
import ru.deskus.messenger.DeskusException
import ru.deskus.messenger.DeskusFormat
import ru.deskus.messenger.DeskusHelpAnswer
import ru.deskus.messenger.DeskusKbArticle
import ru.deskus.messenger.DeskusKbSection
import ru.deskus.messenger.DeskusArticle
import ru.deskus.messenger.DeskusMessage
import ru.deskus.messenger.DeskusPerson
import ru.deskus.messenger.DeskusQuote
import ru.deskus.messenger.DeskusSchedule
import ru.deskus.messenger.DeskusSection
import ru.deskus.messenger.DeskusTime
import ru.deskus.messenger.RealtimeSocket
import java.util.UUID

/** Экран окна. Корень вкладки — Home, Messages, Help(null), Contacts; Chat и Article — поверх. */
internal sealed interface Screen {
    object Home : Screen
    object Messages : Screen
    object Chat : Screen
    data class Help(val collection: String?) : Screen
    data class Article(val id: String) : Screen
    object Contacts : Screen
}

internal enum class Prechat { NONE, FORM, DONE, CONSENT }

internal data class RatingDraft(
    val score: Int? = null,
    val effort: Int? = null,
    val comment: String = "",
    val sent: Boolean = false,
    val sending: Boolean = false,
)

/** Состояние разговора на экране — как ChatState виджета. */
internal data class ChatState(
    /** Текущий разговор: id, с которым уйдёт сообщение (новый — ещё не на сервере). */
    val sessionId: String,
    /** Разговор есть на сервере. */
    val convId: String? = null,
    val messages: List<DeskusMessage> = emptyList(),
    val operator: DeskusPerson? = null,
    val prechat: Prechat = Prechat.NONE,
    val typing: Boolean = false,
    val typingAuthor: DeskusChatEvent.TypingAuthor? = null,
    val closed: Boolean = false,
    val closedBy: String? = null,
    val rating: RatingDraft = RatingDraft(),
    val formSent: Boolean = false,
    val loading: Boolean = false,
)

internal data class KbState(
    val status: Status = Status.IDLE,
    val sections: List<DeskusKbSection> = emptyList(),
    val articles: List<DeskusKbArticle> = emptyList(),
    val popular: List<String> = emptyList(),
    val aiAnswers: Boolean = false,
    val article: DeskusArticle? = null,
    val articleLoading: Boolean = false,
    val votes: Map<String, Boolean> = emptyMap(),
) {
    enum class Status { IDLE, LOADING, READY, UNAVAILABLE }
}

/** Контакты анонимного посетителя — живут до выхода из приложения ([Deskus.logout] их забывает). */
internal data class Lead(val name: String, val email: String, val phone: String, val fields: Map<String, Any> = emptyMap()) {
    val known: Boolean get() = name.isNotBlank() || email.isNotBlank() || phone.isNotBlank()
}

/**
 * Что окно помнит об анонимном посетителе — как виджет в браузере: контакты
 * и согласие по 152-ФЗ (с отпечатком текстов) — в личных настройках
 * приложения, до выхода ([Deskus.logout]); автоответы — до конца запуска.
 */
internal object WindowMemory {
    private const val LEAD = "window_lead"
    private const val CONSENT = "window_consent"
    private var prefs: android.content.SharedPreferences? = null

    var lead: Lead? = null
        set(value) {
            field = value
            prefs?.edit()?.apply {
                if (value == null) remove(LEAD)
                else putString(LEAD, JSONObject().put("name", value.name).put("email", value.email).put("phone", value.phone).toString())
            }?.apply()
        }

    /** Согласие: widgetId|отпечаток текстов → время галочек. */
    private val consents = HashMap<String, DeskusConsent>()

    /** Автоответ после первого сообщения: id разговора → (время ISO, offline | sent). */
    val auto = HashMap<String, Pair<String, String>>()

    /** Подключить хранилище (один раз за запуск) и прочитать сохранённое. */
    fun attach(context: Context) {
        if (prefs != null) return
        val p = context.applicationContext.getSharedPreferences(ru.deskus.messenger.DeskusStorage.FILE, Context.MODE_PRIVATE)
        prefs = p
        runCatching {
            p.getString(LEAD, null)?.let { JSONObject(it) }?.let {
                val stored = Lead(it.optString("name"), it.optString("email"), it.optString("phone"))
                if (lead == null && stored.known) lead = stored
            }
        }
        runCatching {
            p.getString(CONSENT, null)?.let { JSONObject(it) }?.let { json ->
                for (key in json.keys()) {
                    val item = json.optJSONObject(key) ?: continue
                    consents.getOrPut(key) { DeskusConsent(item.optLong("policyAt"), item.optLong("personalDataAt")) }
                }
            }
        }
    }

    fun consent(key: String): DeskusConsent? = consents[key]

    fun setConsent(key: String, value: DeskusConsent?) {
        if (value == null) consents.remove(key) else consents[key] = value
        val json = JSONObject()
        for ((k, v) in consents) json.put(k, JSONObject().put("policyAt", v.policyAt).put("personalDataAt", v.personalDataAt))
        prefs?.edit()?.putString(CONSENT, json.toString())?.apply()
    }

    fun clear() {
        lead = null
        consents.clear()
        auto.clear()
        prefs?.edit()?.remove(LEAD)?.remove(CONSENT)?.apply()
    }
}

/**
 * Состояние нативного окна: разговоры, лента с «Прочитано» и событиями,
 * отправка с вложениями и цитатой, повтор, форма контактов и согласие,
 * закрытие и оценка, справка. Повторяет живой виджет
 * (components/widget/live/useLiveMessenger.ts) поверх [DeskusChat].
 */
internal class MessengerModel(private val app: Context, private val scope: CoroutineScope) {
    private val api: DeskusChat = Deskus.chat

    init {
        WindowMemory.attach(app)
    }

    var config by mutableStateOf<DeskusConfig?>(null)
        private set
    var loadError by mutableStateOf<String?>(null)
        private set
    var team by mutableStateOf<List<DeskusPerson>>(emptyList())
        private set
    var median by mutableStateOf<Double?>(null)
        private set
    var rows by mutableStateOf<List<DeskusConversationRow>>(emptyList())
        private set
    var rowsLoading by mutableStateOf(true)
        private set
    var chat by mutableStateOf(ChatState(sessionId = newId()))
        private set
    var kb by mutableStateOf(KbState())
        private set
    var stack by mutableStateOf<List<Screen>>(emptyList())
        private set
    var snack by mutableStateOf<Pair<Long, String>?>(null)
        private set
    var lead by mutableStateOf(WindowMemory.lead)
        private set
    var socketUp by mutableStateOf(false)
        private set
    /** Сейчас (раз в минуту) — для «5 мин назад» в списке. */
    var now by mutableStateOf(System.currentTimeMillis())
        private set
    /** Строка поиска «Помощи» — живёт, пока окно открыто (статья → назад — тот же поиск). */
    var helpQuery by mutableStateOf("")

    /** Окно на экране (не свёрнуто): отметка «прочитано» и частый опрос — только тогда. */
    var visible = false

    /** Открыть сразу этот разговор (пуш), когда настройки загрузятся. */
    private var pendingTicket: String? = null
    private var lastServerNow: String? = null
    private var readUpTo: String? = null
    private var socket: RealtimeSocket? = null
    private var socketFor: String? = null
    private var typingJob: Job? = null
    private var pollJob: Job? = null
    private var readJob: Job? = null
    private var lastReadMarked: String? = null
    private val pending = HashMap<String, Outgoing>()
    private var typingSent = 0L to false
    private val helpAnswers = HashMap<String, DeskusHelpAnswer?>()

    private class Outgoing(
        val localId: String,
        val text: String,
        val attachments: List<DeskusAttachment>,
        val quote: DeskusQuote?,
        val quoteId: String?,
        val asForm: Boolean,
    )

    val current: Screen? get() = stack.lastOrNull()

    private val signedIn: Boolean get() = Deskus.isSignedIn || config?.runtime?.viewer != null

    /* ─────────── выведенное из настроек ─────────── */

    val brandName: String
        get() {
            val c = config ?: return "Поддержка"
            return c.widget.brandName.trim().ifEmpty { c.runtime.companyName.trim() }.ifEmpty { "Поддержка" }
        }

    val logoUrl: String? get() = config?.runtime?.companyLogo ?: config?.widget?.logoUrl

    val schedule: DeskusSchedule
        get() = config?.runtime?.schedule ?: DeskusSchedule.ALWAYS.copy(online = config?.runtime?.intakeOpen ?: true)

    val offline: Boolean get() = !schedule.online

    /** chat, message, form, messengers; «скрыть в нерабочее время» в приложении — как «оставить сообщение». */
    val chatMode: String
        get() {
            val c = config ?: return "chat"
            val mode = DeskusFormat.chatMode(c.widget.dialog, offline)
            return if (mode == "hidden") "message" else mode
        }

    val canWrite: Boolean get() = chatMode != "messengers"

    val promise: String
        get() {
            val c = config ?: return ""
            return DeskusFormat.replyPromise(c.widget.home.replyTime, median, offline, schedule.answerAt)
        }

    val operatorStatus: String get() = DeskusFormat.operatorStatus(config?.widget?.home?.replyTime ?: "auto", median)

    val teamLabel: String? get() = config?.let { DeskusFormat.teamLabel(it.widget.home.replyTime, median) }

    val teamShown: List<DeskusPerson> get() = if (config?.widget?.home?.team == true) team else emptyList()

    /** Звонок: call, queue, callback или null — кнопки нет. */
    val callMode: String? get() = config?.let { if (it.widget.home.calls) it.runtime.callMode else null }

    private val consentNeeded: Boolean
        get() {
            val c = config ?: return false
            return c.widget.dialog.consent && !signedIn && consentFor(c) == null
        }

    private fun fingerprint(c: DeskusConfig): String {
        val value = c.widget.dialog.policyText + "\u0000" + c.widget.dialog.consentText
        var hash = 5381
        for (ch in value) hash = (hash shl 5) + hash + ch.code
        return c.widgetId + "|" + Integer.toUnsignedString(hash, 36)
    }

    private fun consentFor(c: DeskusConfig): DeskusConsent? = WindowMemory.consent(fingerprint(c))

    /** Форма над лентой, как видит её экран: согласие нужно, а контакты не спрашиваем — CONSENT. */
    val prechatShown: Prechat
        get() {
            val c = config ?: return chat.prechat
            val ask = c.widget.dialog.askContacts
            return if (chat.prechat == Prechat.NONE && consentNeeded && chat.convId == null && ask != "before") Prechat.CONSENT else chat.prechat
        }

    val unreadTotal: Int get() = rows.sumOf { if (it.id == chat.convId && current == Screen.Chat) 0 else it.unread }

    /* ─────────── запуск ─────────── */

    fun start(ticket: String?) {
        pendingTicket = ticket?.takeIf { it.isNotBlank() }
        load()
        scope.launch {
            while (true) {
                delay(60_000)
                now = System.currentTimeMillis()
                // Открылись или закрылись по графику — перечитать настройки.
                val change = DeskusTime.parse(config?.runtime?.scheduleChangesAt)
                if (change != null && change <= now) runCatching { config = api.config(refresh = true) }
            }
        }
        scope.launch {
            while (true) {
                delay(5 * 60_000L)
                if (config?.widget?.home?.team == true) loadTeam()
            }
        }
        restartPolling()
    }

    fun load() {
        loadError = null
        scope.launch {
            try {
                val c = api.config(refresh = true)
                config = c
                team = c.runtime.team
                median = c.runtime.medianMinutes
                val conversations = runCatching { api.conversations() }.getOrNull()
                rowsLoading = false
                if (conversations != null) rows = conversations
                openInitial(c, conversations.orEmpty())
                if (c.widget.home.kb && !isChatOnly(c)) loadKb()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                // Причина — в журнал для разработчика приложения; на экране — понятный текст.
                android.util.Log.w("Deskus", "Окно чата не открылось", error)
                loadError = errorText(error)
            }
        }
    }

    /** Первый экран: из пуша — его разговор; «Только чат» — разговор или список; иначе — первая вкладка. */
    private suspend fun openInitial(c: DeskusConfig, conversations: List<DeskusConversationRow>) {
        val ticket = pendingTicket
        pendingTicket = null
        val fromPush = ticket?.let { runCatching { api.conversationForTicket(it) }.getOrNull() }
        if (stack.isNotEmpty() && fromPush == null) return
        val chatOnly = isChatOnly(c)
        val root: Screen = if (chatOnly) Screen.Messages else rootOf(tabs(c).firstOrNull() ?: DeskusSection.MESSAGES)
        when {
            fromPush != null -> {
                stack = if (chatOnly) listOf(Screen.Messages) else listOf(root)
                openConversation(fromPush)
            }
            chatOnly && conversations.size <= 1 -> {
                stack = emptyList()
                val only = conversations.firstOrNull()
                if (only != null) openConversation(only.id, replace = true) else openConversation(null, replace = true)
            }
            else -> stack = listOf(root)
        }
    }

    /** Окно уже открыто — пришёл пуш о другом разговоре. */
    fun openTicket(ticket: String) {
        scope.launch {
            val id = runCatching { api.conversationForTicket(ticket) }.getOrNull() ?: return@launch
            openConversation(id)
        }
    }

    /* ─────────── вкладки и переходы ─────────── */

    fun isChatOnly(c: DeskusConfig? = config): Boolean {
        c ?: return false
        val mode = Deskus.appearance?.mode ?: c.appearance.mode
        return mode == ru.deskus.messenger.DeskusMode.CHAT
    }

    /** Вкладки «Чата с разделами»: из кода (если заданы) или из кабинета — только те, что есть у виджета. */
    fun tabs(c: DeskusConfig? = config): List<DeskusSection> {
        c ?: return emptyList()
        if (isChatOnly(c)) return emptyList()
        val fromCode = Deskus.appearance?.sections
        val chosen = when {
            fromCode != null -> fromCode
            c.sections.isNotEmpty() -> c.sections
            else -> c.appearance.sections ?: DeskusSection.entries
        }
        return chosen.filter { available(c, it) }.ifEmpty { listOf(DeskusSection.MESSAGES) }
    }

    private fun available(c: DeskusConfig, section: DeskusSection) = when (section) {
        DeskusSection.HELP -> c.widget.home.kb
        DeskusSection.CONTACTS -> c.widget.home.contacts && c.widget.contacts.any
        else -> true
    }

    fun rootOf(section: DeskusSection): Screen = when (section) {
        DeskusSection.HOME -> Screen.Home
        DeskusSection.MESSAGES -> Screen.Messages
        DeskusSection.HELP -> Screen.Help(null)
        DeskusSection.CONTACTS -> Screen.Contacts
    }

    fun sectionOf(screen: Screen?): DeskusSection? = when (screen) {
        Screen.Home -> DeskusSection.HOME
        Screen.Messages -> DeskusSection.MESSAGES
        is Screen.Help -> DeskusSection.HELP
        Screen.Contacts -> DeskusSection.CONTACTS
        else -> null
    }

    fun tab(section: DeskusSection) {
        if (section == DeskusSection.HELP && kb.status == KbState.Status.IDLE) loadKb()
        if (section == DeskusSection.MESSAGES) refreshRows()
        stack = listOf(rootOf(section))
    }

    /** Раздел из карточки: вкладкой, если она есть, иначе — поверх. */
    fun openSection(section: DeskusSection) {
        if (section in tabs()) tab(section) else push(rootOf(section))
        if (section == DeskusSection.HELP && kb.status == KbState.Status.IDLE) loadKb()
    }

    fun push(screen: Screen) {
        if (stack.lastOrNull() == screen) return
        stack = (stack + screen).takeLast(12)
    }

    fun replaceTop(screen: Screen) {
        stack = stack.dropLast(1) + screen
    }

    /** «Только чат»: из разговора — к списку всех разговоров. */
    fun showAll() {
        refreshRows()
        stack = listOf(Screen.Messages)
    }

    /**
     * Вид сменили на лету (setAppearance): «Только чат» ↔ «С разделами» —
     * разговор остаётся открытым, корень — по новому режиму.
     */
    fun onModeChanged() {
        val c = config ?: return
        if (stack.isEmpty()) return
        val top = current
        val root: Screen = if (isChatOnly(c)) Screen.Messages else rootOf(tabs(c).first())
        stack = when {
            top != Screen.Chat -> listOf(root)
            // «Только чат»: из списка открыт разговор — список остаётся под ним.
            isChatOnly(c) -> if (stack.size > 1) listOf(Screen.Messages, Screen.Chat) else listOf(Screen.Chat)
            else -> listOf(root, Screen.Chat)
        }
    }

    /** Назад: false — некуда, окно закрывается. */
    fun back(): Boolean {
        if (stack.size <= 1) return false
        stack = stack.dropLast(1)
        if (current == Screen.Messages) refreshRows()
        return true
    }

    fun toast(text: String) {
        snack = System.currentTimeMillis() to text
    }

    fun clearSnack() {
        snack = null
    }

    /* ─────────── разговоры ─────────── */

    fun refreshRows() {
        if (config == null) return
        scope.launch {
            val list = runCatching { api.conversations() }.getOrNull()
            rowsLoading = false
            if (list != null) rows = list
            publishUnread()
        }
    }

    private fun publishUnread() {
        if (!visible) return
        Deskus.publishUnread(unreadTotal)
    }

    private fun prechatFor(hasConversation: Boolean): Prechat {
        val c = config ?: return Prechat.NONE
        if (signedIn) return Prechat.NONE
        val dialog = c.widget.dialog
        val known = lead?.known == true
        val needConsent = dialog.consent && consentFor(c) == null
        if (!hasConversation && dialog.askContacts == "before" && (!known || needConsent)) return Prechat.FORM
        if (!hasConversation && dialog.askContacts != "before" && needConsent) return Prechat.CONSENT
        return Prechat.NONE
    }

    private fun emptyChat(id: String = newId()) = ChatState(sessionId = id)

    private fun startNewSession(): String {
        val id = newId()
        lastServerNow = null
        readUpTo = null
        chat = emptyChat(id).copy(prechat = prechatFor(false))
        bindSocket(null)
        return id
    }

    /** Открыть разговор (null — новый). replace — вместо текущего экрана (первый экран «Только чата»). */
    fun openConversation(id: String?, replace: Boolean = false) {
        if (id == null) {
            val c = chat
            if (c.convId != null || c.closed || c.messages.any { it.kind == DeskusMessage.Kind.TEXT }) {
                startNewSession()
            } else {
                chat = c.copy(prechat = if (c.prechat == Prechat.NONE) prechatFor(false) else c.prechat)
            }
        } else if (id != chat.sessionId || chat.convId == null) {
            lastServerNow = null
            readUpTo = null
            lastReadMarked = null
            chat = ChatState(sessionId = id, convId = id, loading = true)
            rows = rows.map { if (it.id == id) it.copy(unread = 0) else it }
            bindSocket(id)
            scope.launch { loadThread(false) }
        }
        if (replace || stack.isEmpty()) stack = stack.dropLast(if (stack.isEmpty()) 0 else 1) + Screen.Chat
        else if (current != Screen.Chat) push(Screen.Chat)
        restartPolling()
    }

    private suspend fun loadThread(incremental: Boolean) {
        val session = chat.convId ?: return
        val since = if (incremental) lastServerNow?.let { DeskusTime.parse(it) }?.let { DeskusTime.iso(it - 3_000) } else null
        val thread = try {
            api.thread(session, since)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            if (chat.sessionId == session) chat = chat.copy(loading = false)
            return
        }
        if (chat.sessionId != session) return
        applyThread(thread.conversation, thread.messages, thread.serverNow, incremental)
    }

    private fun applyThread(conv: ru.deskus.messenger.DeskusConversation?, incoming: List<DeskusMessage>, serverNow: String, incremental: Boolean) {
        lastServerNow = serverNow
        if (conv == null) {
            val c = chat
            chat = if (c.convId != null && c.messages.isEmpty()) {
                // Разговора на сервере нет (чужой или удалён) — начинаем новый.
                bindSocket(null)
                emptyChat().copy(prechat = prechatFor(false))
            } else {
                c.copy(loading = false)
            }
            return
        }
        readUpTo = conv.readUpTo
        val base = if (chat.convId == conv.id || chat.sessionId == conv.id) chat else emptyChat(conv.id)
        var messages = DeskusChat.mergeMessages(if (incremental) base.messages.filter { it.kind != DeskusMessage.Kind.AUTO } else base.messages.filter { it.status != null }, incoming)
        messages = DeskusChat.applyReadUpTo(messages, conv.readUpTo)
        // Автоответ после первого сообщения живёт на телефоне: вернуть его на место.
        WindowMemory.auto[conv.id]?.let { (at, variant) ->
            val first = messages.indexOfFirst { it.mine }
            if (first >= 0) {
                val auto = DeskusMessage(id = "auto-${conv.id}", kind = DeskusMessage.Kind.AUTO, at = at, autoVariant = variant)
                messages = messages.subList(0, first + 1) + auto + messages.subList(first + 1, messages.size)
            }
        }
        val operatorIncoming = incoming.any { it.kind == DeskusMessage.Kind.TEXT && it.from == DeskusMessage.From.OPERATOR && !it.deleted }
        val rating = when {
            conv.rating != null -> RatingDraft(conv.rating.score, conv.rating.effort, conv.rating.comment.orEmpty(), sent = true)
            // Тикет закрыли снова, а прежняя оценка была — спрашиваем заново.
            base.rating.sent -> RatingDraft()
            else -> base.rating
        }
        chat = base.copy(
            convId = conv.id,
            messages = messages,
            operator = conv.operator ?: base.operator,
            closed = !conv.open,
            closedBy = conv.closedBy,
            rating = rating,
            loading = false,
            typing = if (operatorIncoming) false else base.typing,
            typingAuthor = if (operatorIncoming) null else base.typingAuthor,
        )
        scheduleRead()
    }

    private fun bindSocket(id: String?) {
        if (socketFor == id) return
        socket?.close()
        socket = null
        socketFor = id
        socketUp = false
        val c = config ?: return
        if (id == null) return
        val created = RealtimeSocket(c.realtimeUrl ?: Deskus.client?.host.orEmpty(), JSONObject().put("widgetId", c.widgetId).put("sessionId", id)) { event ->
            if (socketFor != id) return@RealtimeSocket
            onEvent(event)
        }
        socket = created
        created.connect()
    }

    private fun onEvent(event: DeskusChatEvent) {
        when (event) {
            DeskusChatEvent.Connected -> {
                socketUp = true
                restartPolling()
            }
            DeskusChatEvent.Disconnected -> {
                socketUp = false
                restartPolling()
            }
            is DeskusChatEvent.Changed -> {
                scope.launch { loadThread(event.type != "ready" || lastServerNow != null) }
                refreshRows()
            }
            is DeskusChatEvent.Reaction -> chat = chat.copy(messages = DeskusChat.applyReaction(chat.messages, event.messageId, event.reaction))
            is DeskusChatEvent.Typing -> {
                typingJob?.cancel()
                if (chat.closed) return
                chat = chat.copy(typing = event.active, typingAuthor = if (event.active) event.author else null)
                if (event.active) {
                    typingJob = scope.launch {
                        delay(event.holdMs)
                        chat = chat.copy(typing = false, typingAuthor = null)
                    }
                }
            }
        }
    }

    /** Опрос: часто, когда переписка на экране и сокета нет; редко — иначе. */
    fun restartPolling() {
        pollJob?.cancel()
        pollJob = scope.launch {
            while (true) {
                val viewing = visible && current == Screen.Chat
                delay(if (viewing && !socketUp) 5_000L else if (visible) 20_000L else 60_000L)
                if (!visible && !viewing) continue
                if (chat.convId != null) loadThread(true)
                refreshRows()
            }
        }
    }

    /** Пользователь видит ответы — «Прочитано» у сотрудников и ноль непрочитанных. */
    fun scheduleRead() {
        val id = chat.convId ?: return
        val lastOperator = chat.messages.lastOrNull { it.from == DeskusMessage.From.OPERATOR }?.id ?: return
        if (!visible || current != Screen.Chat || lastReadMarked == "$id|$lastOperator") return
        readJob?.cancel()
        readJob = scope.launch {
            delay(700)
            if (!visible || current != Screen.Chat || chat.convId != id) return@launch
            lastReadMarked = "$id|$lastOperator"
            runCatching { api.markRead(id) }
            rows = rows.map { if (it.id == id) it.copy(unread = 0) else it }
            refreshRows()
        }
    }

    fun onVisible(value: Boolean) {
        visible = value
        if (value && config != null) {
            scheduleRead()
            if (chat.convId != null) scope.launch { loadThread(true) }
            refreshRows()
        }
        restartPolling()
    }

    /* ─────────── отправка ─────────── */

    private fun consentFresh(): DeskusConsent? {
        val c = config ?: return null
        if (!c.widget.dialog.consent || signedIn) return null
        return consentFor(c)
    }

    private fun contactsForSend(): DeskusContacts? {
        if (signedIn) return null
        val l = lead ?: return null
        return DeskusContacts(l.name, l.email, l.phone, pendingFields ?: emptyMap())
    }

    /** Ответы на свои поля формы: уходят один раз — с контактами или первым сообщением. */
    private var pendingFields: Map<String, Any>? = null

    fun send(text: String, attachments: List<DeskusAttachment>, quote: DeskusQuote?, quoteId: String?) {
        val trimmed = text.trim()
        if (trimmed.isEmpty() && attachments.isEmpty()) return
        if (chat.closed) startNewSession()
        val localId = "local-" + UUID.randomUUID().toString().take(12)
        val at = DeskusTime.iso(System.currentTimeMillis())
        chat = chat.copy(
            messages = chat.messages + DeskusMessage(
                id = localId, kind = DeskusMessage.Kind.TEXT, from = DeskusMessage.From.VISITOR, text = trimmed,
                attachments = attachments, quote = quote, at = at, status = DeskusMessage.Status.SENDING,
            ),
        )
        val payload = Outgoing(localId, trimmed, attachments, quote, quoteId, asForm = false)
        pending[localId] = payload
        deliver(payload)
    }

    fun retry(localId: String) {
        val payload = pending[localId] ?: return
        chat = chat.copy(messages = chat.messages.map { if (it.id == localId) it.copy(status = DeskusMessage.Status.SENDING) else it })
        deliver(payload)
    }

    private fun markFailed(localId: String) {
        chat = chat.copy(messages = chat.messages.map { if (it.id == localId) it.copy(status = DeskusMessage.Status.FAILED) else it })
    }

    private fun deliver(payload: Outgoing, attempt: Int = 0) {
        scope.launch {
            val session = chat.sessionId
            try {
                val sent = api.send(
                    text = payload.text,
                    attachments = payload.attachments,
                    sessionId = session,
                    replyTo = payload.quote,
                    replyToId = payload.quoteId,
                    contacts = contactsForSend(),
                    consent = consentFresh(),
                )
                pending.remove(payload.localId)
                pendingFields = null
                val firstTime = chat.convId == null
                chat = chat.copy(
                    convId = sent.sessionId,
                    sessionId = if (chat.sessionId == session) sent.sessionId else chat.sessionId,
                    messages = chat.messages.map {
                        if (it.id == payload.localId) it.copy(id = sent.messageId.ifEmpty { it.id }, at = sent.at.ifEmpty { it.at }, status = null) else it
                    },
                    formSent = chat.formSent || payload.asForm,
                )
                if (firstTime) bindSocket(sent.sessionId)
                if (sent.created) afterCreated(sent.sessionId, sent.messageId, sent.at, payload.asForm)
                refreshRows()
            } catch (error: CancellationException) {
                throw error
            } catch (error: DeskusException.Server) {
                when {
                    error.code == "conversation_closed" && attempt == 0 -> {
                        // Решение продукта: после закрытия — новый разговор. Переносим сообщение в него.
                        val message = chat.messages.firstOrNull { it.id == payload.localId }
                        startNewSession()
                        if (message != null) chat = chat.copy(messages = listOf(message.copy(status = DeskusMessage.Status.SENDING)))
                        deliver(payload, attempt = 1)
                    }
                    error.code == "consent_required" -> {
                        config?.let { WindowMemory.setConsent(fingerprint(it), null) }
                        val ask = config?.widget?.dialog?.askContacts
                        chat = chat.copy(prechat = if (ask == "before") Prechat.FORM else Prechat.CONSENT)
                        markFailed(payload.localId)
                        toast("Отметьте согласие — и отправьте ещё раз")
                    }
                    else -> {
                        markFailed(payload.localId)
                        error.text?.let { toast(it) }
                    }
                }
            } catch (error: Exception) {
                markFailed(payload.localId)
                if (error is DeskusException.RateLimited) toast("Слишком много сообщений подряд — подождите немного")
            }
        }
    }

    private fun afterCreated(sessionId: String, messageId: String, at: String, asForm: Boolean) {
        val c = config ?: return
        val variant = if (chatMode == "message") "offline" else "sent"
        val stamp = at.ifEmpty { DeskusTime.iso(System.currentTimeMillis()) }
        WindowMemory.auto[sessionId] = stamp to variant
        val text = if (variant == "offline") c.widget.dialog.offlineText else c.widget.dialog.afterSend
        if (text.isNotBlank() && !asForm) {
            val idx = chat.messages.indexOfFirst { it.id == messageId }
            if (idx >= 0 && chat.messages.none { it.kind == DeskusMessage.Kind.AUTO }) {
                val auto = DeskusMessage(id = "auto-$sessionId", kind = DeskusMessage.Kind.AUTO, at = stamp, autoVariant = variant)
                chat = chat.copy(messages = chat.messages.subList(0, idx + 1) + auto + chat.messages.subList(idx + 1, chat.messages.size))
            }
        }
        // Контакты после первого сообщения: спросить, если ещё не знаем.
        if (c.widget.dialog.askContacts == "after" && lead?.known != true && !signedIn) {
            scope.launch {
                delay(900)
                if (chat.convId == sessionId && chat.prechat == Prechat.NONE) chat = chat.copy(prechat = Prechat.FORM)
            }
        }
    }

    /** Галочки согласия отмечены: время каждой — когда её отметили. */
    fun acceptConsent(policyAt: Long, personalAt: Long) {
        val c = config ?: return
        WindowMemory.setConsent(fingerprint(c), DeskusConsent(policyAt, personalAt))
    }

    fun submitPrechat(next: Lead, consent: Pair<Long, Long>?) {
        consent?.let { acceptConsent(it.first, it.second) }
        val merged = Lead(
            name = next.name.ifBlank { lead?.name.orEmpty() },
            email = next.email.ifBlank { lead?.email.orEmpty() },
            phone = next.phone.ifBlank { lead?.phone.orEmpty() },
            fields = next.fields.ifEmpty { lead?.fields.orEmpty() },
        )
        if (next.fields.isNotEmpty()) pendingFields = next.fields
        if (merged.known || merged.fields.isNotEmpty()) {
            lead = merged
            WindowMemory.lead = merged
        }
        chat = chat.copy(prechat = if (chat.prechat == Prechat.CONSENT || prechatShown == Prechat.CONSENT) Prechat.NONE else Prechat.DONE)
        val current = chat.convId ?: return
        if (!merged.known && next.fields.isEmpty()) return
        scope.launch {
            try {
                api.saveContacts(current, DeskusContacts(merged.name, merged.email, merged.phone, next.fields), consentFresh())
                pendingFields = null
            } catch (error: DeskusException.Server) {
                error.text?.let { toast(it) }
            } catch (_: Exception) {
                toast("Контакты не сохранились — проверьте интернет")
            }
        }
    }

    fun submitForm(next: Lead, message: String, consent: Pair<Long, Long>?) {
        consent?.let { acceptConsent(it.first, it.second) }
        if (next.fields.isNotEmpty()) pendingFields = next.fields
        lead = next
        WindowMemory.lead = next
        if (chat.closed) startNewSession()
        val localId = "local-" + UUID.randomUUID().toString().take(12)
        val at = DeskusTime.iso(System.currentTimeMillis())
        chat = chat.copy(
            messages = chat.messages + DeskusMessage(
                id = localId, kind = DeskusMessage.Kind.TEXT, from = DeskusMessage.From.VISITOR, text = message, at = at,
                status = DeskusMessage.Status.SENDING,
            ),
        )
        val payload = Outgoing(localId, message, emptyList(), null, null, asForm = true)
        pending[localId] = payload
        deliver(payload)
    }

    fun endConversation() {
        val id = chat.convId ?: return
        scope.launch {
            try {
                api.close(id)
                chat = chat.copy(closed = true, closedBy = "visitor", typing = false)
                loadThread(true)
                refreshRows()
            } catch (error: Exception) {
                toast((error as? DeskusException.Server)?.text ?: "Не получилось завершить разговор — попробуйте ещё раз")
            }
        }
    }

    fun setRating(score: Int? = chat.rating.score, effort: Int? = chat.rating.effort, comment: String = chat.rating.comment) {
        chat = chat.copy(rating = chat.rating.copy(score = score, effort = effort, comment = comment))
    }

    fun submitRating() {
        val c = chat
        val id = c.convId ?: return
        if ((c.rating.score == null && c.rating.effort == null) || c.rating.sending) return
        chat = c.copy(rating = c.rating.copy(sending = true))
        scope.launch {
            val ok = try {
                api.rate(id, c.rating.score, c.rating.effort, c.rating.comment)
                true
            } catch (error: DeskusException.Server) {
                error.status == 409
            } catch (_: Exception) {
                false
            }
            chat = chat.copy(rating = chat.rating.copy(sending = false, sent = ok || chat.rating.sent))
            if (!ok) toast("Оценка не ушла — попробуйте ещё раз")
            refreshRows()
        }
    }

    /** Черновик изменился — «печатает» у оператора (не чаще раза в 2,5 с). */
    fun onDraftChange(text: String) {
        val id = chat.convId ?: return
        val active = text.isNotBlank()
        val nowMs = System.currentTimeMillis()
        val (at, was) = typingSent
        if (was == active && (!active || nowMs - at < 2_500)) return
        typingSent = nowMs to active
        scope.launch { runCatching { api.typing(id, active) } }
    }

    /** Загрузить файл до отправки; ошибка — подсказкой. */
    suspend fun upload(uri: Uri): DeskusAttachment? = try {
        api.upload(app, uri, config?.runtime?.uploadMaxMb)
    } catch (error: CancellationException) {
        throw error
    } catch (error: DeskusException.Server) {
        toast(error.text ?: "Файл не загрузился — попробуйте ещё раз")
        null
    } catch (_: Exception) {
        toast("Файл не загрузился — проверьте интернет")
        null
    }

    /* ─────────── справка ─────────── */

    fun loadKb() {
        if (kb.status == KbState.Status.LOADING) return
        kb = kb.copy(status = if (kb.status == KbState.Status.IDLE) KbState.Status.LOADING else kb.status)
        scope.launch {
            val result = runCatching { api.knowledgeBase() }.getOrNull()
            kb = if (result == null || !result.published) {
                kb.copy(status = KbState.Status.UNAVAILABLE)
            } else {
                kb.copy(status = KbState.Status.READY, sections = result.sections, articles = result.articles, popular = result.popular, aiAnswers = result.aiAnswers)
            }
        }
    }

    fun openArticle(id: String) {
        kb = kb.copy(article = kb.article?.takeIf { it.id == id }, articleLoading = kb.article?.id != id)
        push(Screen.Article(id))
        scope.launch {
            val article = runCatching { api.article(id) }.getOrNull()
            kb = kb.copy(article = article, articleLoading = false)
        }
        scope.launch { runCatching { api.articleViewed(id) } }
    }

    fun vote(id: String, helpful: Boolean) {
        kb = kb.copy(votes = kb.votes + (id to helpful))
        scope.launch { runCatching { api.articleFeedback(id, helpful) } }
    }

    /** Ответ Нейтрона по статьям; один и тот же вопрос — без повторного запроса. */
    suspend fun askHelp(question: String): DeskusHelpAnswer? {
        val key = question.trim().lowercase().replace(Regex("\\s+"), " ")
        if (helpAnswers.containsKey(key)) return helpAnswers[key]
        val answer = runCatching { api.askHelp(question) }.getOrNull()
        helpAnswers[key] = answer
        return answer
    }

    private suspend fun loadTeam() {
        runCatching { api.team() }.getOrNull()?.let {
            team = it.people
            median = it.medianMinutes
        }
    }

    fun dispose() {
        socket?.close()
        socket = null
        socketFor = null
    }

    companion object {
        fun newId(): String = UUID.randomUUID().toString()

        fun errorText(error: Exception): String = when (error) {
            is DeskusException.Network -> "Нет связи с поддержкой. Проверьте интернет."
            is DeskusException.AppUnavailable -> "Чат поддержки сейчас недоступен."
            is DeskusException.IdentityRequired -> "Чтобы написать в поддержку, войдите в приложение."
            is DeskusException.SessionExpired -> "Сессия чата истекла — откройте чат ещё раз."
            is DeskusException.RateLimited -> "Слишком много запросов — попробуйте чуть позже."
            is DeskusException -> "Не удалось открыть чат поддержки."
            else -> "Не удалось открыть чат поддержки."
        }
    }
}
