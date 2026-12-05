package ru.deskus.messenger

import org.json.JSONArray
import org.json.JSONObject

/*
 * Данные чата поддержки — для своего окна поверх Deskus.chat. Формы те же, что
 * у публичного API виджета Дескуса: нативное окно SDK работает на них же.
 */

/** Сотрудник поддержки (или помощник Нейтрона): имя, короткое имя, фото, «в сети». */
data class DeskusPerson(
    val id: String?,
    val name: String,
    val short: String,
    val avatar: String?,
    val online: Boolean?,
)

/** Вложение. [url] — ссылка для показа (может быть относительной от адреса кабинета); [ref] — адрес файла для отправки. */
data class DeskusAttachment(
    val kind: Kind,
    val name: String,
    val size: String?,
    val url: String?,
    val ref: String? = null,
    val bytes: Long? = null,
    val type: String? = null,
) {
    enum class Kind { IMAGE, FILE, GIF }
}

data class DeskusQuote(val author: String, val text: String)

/**
 * Сообщение ленты. [kind] TEXT — сообщение посетителя или поддержки, EVENT —
 * событие («Разговор завершён»), AUTO — автоответ виджета (живёт на телефоне).
 * [status] — только у своих неотправленных: SENDING или FAILED.
 */
data class DeskusMessage(
    val id: String,
    val kind: Kind,
    val from: From? = null,
    val author: DeskusPerson? = null,
    /** Ответ Нейтрона: подпись — имя помощника, рядом метка «ИИ». */
    val ai: Boolean = false,
    val text: String = "",
    val quote: DeskusQuote? = null,
    val attachments: List<DeskusAttachment> = emptyList(),
    /** ISO-время. */
    val at: String = "",
    val edited: Boolean = false,
    val deleted: Boolean = false,
    /** Реакция поддержки на сообщение посетителя (👍). */
    val reaction: String? = null,
    /** Для EVENT: assigned, closed, visitor_closed, reopened. */
    val event: String? = null,
    /** Своё сообщение прочитано поддержкой. */
    val read: Boolean = false,
    val status: Status? = null,
    /** Для AUTO: offline — нерабочее время, sent — после первого сообщения. */
    val autoVariant: String? = null,
) {
    enum class Kind { TEXT, EVENT, AUTO }
    enum class From { VISITOR, OPERATOR }
    enum class Status { SENDING, FAILED }

    val mine: Boolean get() = from == From.VISITOR
}

data class DeskusRating(val score: Int?, val effort: Int?, val comment: String?)

/** Состояние разговора: открыт ли, кто закрыл, оценка, оператор и до какого момента прочитано. */
data class DeskusConversation(
    val id: String,
    val open: Boolean,
    val closedBy: String?,
    val rating: DeskusRating?,
    val operator: DeskusPerson?,
    val readUpTo: String?,
)

/** Нить разговора. conversation = null — разговора ещё нет (или он чужой). */
data class DeskusThread(
    val conversation: DeskusConversation?,
    val messages: List<DeskusMessage>,
    val serverNow: String,
)

/** Строка списка разговоров. */
data class DeskusConversationRow(
    val id: String,
    val open: Boolean,
    val operator: DeskusPerson?,
    val title: String,
    val preview: Preview?,
    val updatedAt: String,
    val unread: Int,
    val rating: Int?,
) {
    data class Preview(val fromVisitor: Boolean, val author: String?, val text: String)

    /** «Вы: …» или «Анна: …», как в виджете. */
    val previewLine: String
        get() = when {
            preview == null -> title
            preview.fromVisitor -> "Вы: ${preview.text}"
            else -> "${preview.author ?: "Оператор"}: ${preview.text}"
        }
}

/** Отправленное сообщение: в каком разговоре, новый ли он и id сообщения. */
data class DeskusSent(val sessionId: String, val created: Boolean, val messageId: String, val at: String)

data class DeskusKbSection(val id: String, val title: String, val description: String, val icon: String, val count: Int)

data class DeskusKbArticle(
    val id: String,
    val title: String,
    val summary: String,
    val sectionId: String?,
    val updatedAt: String?,
    val minutes: Int,
)

/** База знаний виджета: разделы, статьи, популярные (id). published = false — её нет. */
data class DeskusKnowledgeBase(
    val published: Boolean,
    val sections: List<DeskusKbSection>,
    val articles: List<DeskusKbArticle>,
    val popular: List<String>,
    /** Над поиском можно спросить Нейтрона ([DeskusChat.askHelp]). */
    val aiAnswers: Boolean,
)

/** Блок статьи: rich_text (data.html), image / gif (data.url, caption), video_embed (data.url), button (data.href, label). */
data class DeskusArticleBlock(val type: String, val data: Map<String, String>)

data class DeskusArticle(
    val id: String,
    val title: String,
    val summary: String,
    val sectionId: String?,
    val sectionTitle: String?,
    val updatedAt: String?,
    val minutes: Int,
    val blocks: List<DeskusArticleBlock>,
)

/** Ответ Нейтрона по статьям справки. href у источника — статья на внешнем сайте. */
data class DeskusHelpAnswer(val text: String, val sources: List<Source>) {
    data class Source(val articleId: String, val title: String, val heading: String?, val href: String?)
}

/** Свободна ли линия звонков: action — call, queue, callback, chat или hide. */
data class DeskusCallAvailability(val status: String, val action: String, val recording: Boolean)

/** Своё поле формы контактов: text, number, list, date, checkbox. */
data class DeskusFormField(val id: String, val name: String, val type: String, val options: List<String>, val required: Boolean)

/** Рабочее время сейчас — посчитано сервером по поясу телефона. */
data class DeskusSchedule(
    val online: Boolean,
    /** «завтра с 9:00» — когда ответят. */
    val answerAt: String?,
    /** «завтра в 09:00» — когда откроются. */
    val openAt: String?,
    val openClock: String?,
    /** «09:00–18:00»; null — сегодня выходной. */
    val todayHours: String?,
    val week: List<Day>,
    /** Часы переведены на время пользователя. */
    val viewerTime: Boolean,
) {
    data class Day(val day: String, val hours: String?, val today: Boolean)

    companion object {
        /** Графика нет — «в сети». */
        val ALWAYS = DeskusSchedule(true, null, null, null, null, emptyList(), false)
    }
}

/** Настройки виджета приложения — тексты, режимы, контакты, базовые цвета. */
data class DeskusWidgetSettings(
    val id: String,
    /** Название в шапке; пусто — название компании. */
    val brandName: String,
    val logoText: String?,
    val logoUrl: String?,
    val branding: Boolean,
    val home: Home,
    val contacts: Contacts,
    val dialog: Dialog,
    val primaryColor: String,
    val backgroundColor: String,
    val textColor: String,
) {
    data class Home(
        val title: String,
        val subtitle: String,
        val kb: Boolean,
        val contacts: Boolean,
        val calls: Boolean,
        val messengers: Boolean,
        val messengersPlacement: String,
        val team: Boolean,
        /** auto, minutes, hour, day, hidden */
        val replyTime: String,
    )

    data class Contacts(
        val phone: String,
        val email: String,
        val address: String,
        val telegram: String,
        val whatsapp: String,
        val vk: String,
        val instagram: String,
        val max: String,
        val viber: String,
        val avito: String,
    ) {
        operator fun get(key: String): String = when (key) {
            "phone" -> phone
            "email" -> email
            "address" -> address
            "telegram" -> telegram
            "whatsapp" -> whatsapp
            "vk" -> vk
            "instagram" -> instagram
            "max" -> max
            "viber" -> viber
            "avito" -> avito
            else -> ""
        }

        val any: Boolean
            get() = listOf(phone, email, address, telegram, whatsapp, vk, instagram, max, viber, avito).any { it.isNotBlank() }
    }

    data class Dialog(
        val greeting: String,
        /** before, after, never */
        val askContacts: String,
        val askName: Boolean,
        val askEmail: Boolean,
        val askPhone: Boolean,
        val formTitle: String,
        val formText: String,
        val consent: Boolean,
        val policyText: String,
        val consentText: String,
        val policyLabel: String?,
        val consentLabel: String?,
        val afterSend: String,
        val rating: Boolean,
        /** emoji или stars */
        val ratingScale: String,
        val ratingTitle: String,
        val ratingText: String,
        val ratingThanks: String,
        val csat: Boolean,
        val ces: Boolean,
        val cesQuestion: String?,
        val historyLimit: Int,
        /** chat, form, messengers */
        val onlineMode: String,
        /** message, form, messengers, hidden */
        val offlineMode: String,
        val offlineText: String,
    )
}

/** Что нужно окну, кроме настроек: компания, команда, график, вложения, свои поля формы. */
data class DeskusRuntime(
    val companyName: String,
    val companyLogo: String?,
    val team: List<DeskusPerson>,
    val medianMinutes: Double?,
    val intakeOpen: Boolean,
    val uploadMaxMb: Int,
    val uploadAccept: String,
    val formFields: List<DeskusFormField>,
    val callRecording: Boolean,
    /** Рабочее время по поясу телефона; null — сервер не прислал (считаем «в сети»). */
    val schedule: DeskusSchedule?,
    /** Когда «открыто / закрыто» сменится само — тогда перечитать config. */
    val scheduleChangesAt: String?,
    /** Кнопка звонка сейчас: call, queue, callback; null — кнопки нет. */
    val callMode: String?,
    /** Вошедший пользователь приложения: контакты известны — форма и согласие не нужны. */
    val viewer: DeskusContacts?,
)

/**
 * Настройки окна чата из кабинета (`GET /api/mobile/v1/config`): вид, палитры
 * обеих тем, адрес живых событий, виджет и разделы, доступные у виджета.
 */
data class DeskusConfig(
    val widgetId: String,
    /** Вид из кабинета (без того, что задано в коде). */
    val appearance: DeskusAppearance,
    val palettes: DeskusPalettes,
    val realtimeUrl: String?,
    val widget: DeskusWidgetSettings,
    val runtime: DeskusRuntime,
    /** Разделы «Чата с разделами», доступные у виджета; для «Только чата» — пусто. */
    val sections: List<DeskusSection>,
)

/** События открытого разговора — из сокета (или опроса, пока сокета нет). */
sealed class DeskusChatEvent {
    /** Сокет на связи — частый опрос не нужен. */
    object Connected : DeskusChatEvent()
    object Disconnected : DeskusChatEvent()

    /** Новое сообщение, разговор закрыт / открыт / изменён, оценка — перечитайте нить. */
    data class Changed(val type: String) : DeskusChatEvent()

    /** Поддержка поставила (или сняла: null) реакцию на сообщение посетителя. */
    data class Reaction(val messageId: String, val reaction: String?) : DeskusChatEvent()

    /** «Печатает»: author — помощник Нейтрона (ai) или null — оператор. holdMs — сколько держать без новых событий. */
    data class Typing(val active: Boolean, val author: TypingAuthor?, val holdMs: Long) : DeskusChatEvent()

    data class TypingAuthor(val name: String, val ai: Boolean, val avatar: String?)
}

/** Разбор ответов сервера. Чужое и пустое — значения по умолчанию, без падений. */
internal object DeskusJson {
    private fun JSONObject.str(key: String, fallback: String = ""): String =
        if (has(key) && !isNull(key)) (opt(key) as? String) ?: opt(key)?.toString() ?: fallback else fallback

    private fun JSONObject.strOrNull(key: String): String? = str(key).takeIf { it.isNotEmpty() }

    private fun JSONObject.bool(key: String, fallback: Boolean = false): Boolean =
        if (has(key) && !isNull(key)) optBoolean(key, fallback) else fallback

    private fun JSONObject.doubleOrNull(key: String): Double? =
        if (has(key) && !isNull(key)) (opt(key) as? Number)?.toDouble() ?: str(key).toDoubleOrNull() else null

    private fun JSONObject.intOrNull(key: String): Int? =
        if (has(key) && !isNull(key)) (opt(key) as? Number)?.toInt() ?: str(key).toIntOrNull() else null

    private inline fun <T> JSONArray?.mapObjects(block: (JSONObject) -> T?): List<T> {
        if (this == null) return emptyList()
        val out = ArrayList<T>(length())
        for (i in 0 until length()) {
            val item = optJSONObject(i) ?: continue
            block(item)?.let { out.add(it) }
        }
        return out
    }

    private fun JSONArray?.strings(): List<String> {
        if (this == null) return emptyList()
        return (0 until length()).mapNotNull { (opt(it) as? String)?.takeIf(String::isNotEmpty) }
    }

    fun person(json: JSONObject?): DeskusPerson? {
        if (json == null) return null
        val name = json.str("name").trim().ifEmpty { "Оператор" }
        val short = json.str("short").ifEmpty { name.split(Regex("\\s+")).firstOrNull().orEmpty().ifEmpty { name } }
        return DeskusPerson(
            id = json.strOrNull("id"),
            name = name,
            short = short,
            avatar = json.strOrNull("avatar"),
            online = if (json.has("online") && !json.isNull("online")) json.optBoolean("online") else null,
        )
    }

    fun attachment(json: JSONObject): DeskusAttachment = DeskusAttachment(
        kind = when (json.str("kind")) {
            "image" -> DeskusAttachment.Kind.IMAGE
            "gif" -> DeskusAttachment.Kind.GIF
            else -> DeskusAttachment.Kind.FILE
        },
        name = json.str("name").ifEmpty { "Файл" },
        size = json.strOrNull("size"),
        url = json.strOrNull("url"),
    )

    private fun parseMillis(iso: String?): Long = DeskusTime.parse(iso) ?: 0L

    /** Сообщение из нити (VisitorMessage); «Прочитано» у своих — по readUpTo. */
    fun message(json: JSONObject, readUpTo: String?): DeskusMessage {
        val at = json.str("at")
        val kind = if (json.str("kind") == "event") DeskusMessage.Kind.EVENT else DeskusMessage.Kind.TEXT
        if (kind == DeskusMessage.Kind.EVENT) {
            return DeskusMessage(
                id = json.str("id"),
                kind = kind,
                text = json.str("text"),
                at = at,
                deleted = json.bool("deleted"),
                event = json.strOrNull("event"),
            )
        }
        val from = if (json.str("from") == "visitor") DeskusMessage.From.VISITOR else DeskusMessage.From.OPERATOR
        val quote = json.optJSONObject("quote")?.let { DeskusQuote(it.str("author"), it.str("text")) }
        val readAt = parseMillis(readUpTo)
        val reaction = json.strOrNull("reaction")?.takeIf { it.length <= 16 }
        return DeskusMessage(
            id = json.str("id"),
            kind = kind,
            from = from,
            author = person(json.optJSONObject("author")),
            ai = json.bool("ai"),
            text = json.str("text"),
            quote = quote,
            attachments = json.optJSONArray("attachments").mapObjects { attachment(it) },
            at = at,
            edited = json.bool("edited"),
            deleted = json.bool("deleted"),
            reaction = reaction,
            read = from == DeskusMessage.From.VISITOR && readUpTo != null && readAt >= parseMillis(at) - 500,
        )
    }

    fun conversation(json: JSONObject?): DeskusConversation? {
        if (json == null) return null
        val rating = json.optJSONObject("rating")?.let {
            DeskusRating(it.intOrNull("score"), it.intOrNull("effort"), it.strOrNull("comment"))
        }
        return DeskusConversation(
            id = json.str("id"),
            open = json.str("status") != "closed",
            closedBy = json.strOrNull("closedBy"),
            rating = rating,
            operator = person(json.optJSONObject("operator")),
            readUpTo = json.strOrNull("readUpTo"),
        )
    }

    fun thread(json: JSONObject): DeskusThread {
        val conversation = conversation(json.optJSONObject("conversation"))
        val readUpTo = conversation?.readUpTo
        return DeskusThread(
            conversation = conversation,
            messages = json.optJSONArray("messages").mapObjects { message(it, readUpTo) },
            serverNow = json.str("serverNow"),
        )
    }

    fun conversationRow(json: JSONObject): DeskusConversationRow {
        val preview = json.optJSONObject("preview")?.let {
            DeskusConversationRow.Preview(it.str("from") == "visitor", it.strOrNull("author"), it.str("text"))
        }
        return DeskusConversationRow(
            id = json.str("id"),
            open = json.str("status") != "closed",
            operator = person(json.optJSONObject("operator")),
            title = json.str("title"),
            preview = preview,
            updatedAt = json.str("updatedAt"),
            unread = json.optInt("unread", 0),
            rating = json.intOrNull("rating"),
        )
    }

    fun conversations(json: JSONObject): List<DeskusConversationRow> =
        json.optJSONArray("conversations").mapObjects { conversationRow(it) }.filter { it.id.isNotEmpty() }

    fun sent(json: JSONObject): DeskusSent {
        val message = json.optJSONObject("message") ?: JSONObject()
        return DeskusSent(
            sessionId = json.str("session_id"),
            created = json.bool("created"),
            messageId = message.str("id"),
            at = message.str("at"),
        )
    }

    fun uploaded(json: JSONObject): DeskusAttachment {
        val file = json.optJSONObject("file") ?: JSONObject()
        val bytes = if (file.has("size")) file.optLong("size") else null
        return DeskusAttachment(
            kind = when (file.str("kind")) {
                "image" -> DeskusAttachment.Kind.IMAGE
                "gif" -> DeskusAttachment.Kind.GIF
                else -> DeskusAttachment.Kind.FILE
            },
            name = file.str("name").ifEmpty { "Файл" },
            size = file.strOrNull("sizeLabel") ?: DeskusFormat.fileSize(bytes),
            url = file.strOrNull("previewUrl") ?: file.strOrNull("url"),
            ref = file.strOrNull("url"),
            bytes = bytes,
            type = file.strOrNull("type"),
        )
    }

    fun knowledgeBase(json: JSONObject): DeskusKnowledgeBase = DeskusKnowledgeBase(
        published = json.bool("published"),
        sections = json.optJSONArray("sections").mapObjects {
            DeskusKbSection(it.str("id"), it.str("title"), it.str("description"), it.str("icon"), it.optInt("count", 0))
        },
        articles = json.optJSONArray("articles").mapObjects { kbArticle(it) },
        popular = json.optJSONArray("popular").strings(),
        aiAnswers = json.bool("aiAnswers"),
    )

    private fun kbArticle(json: JSONObject) = DeskusKbArticle(
        id = json.str("id"),
        title = json.str("title"),
        summary = json.str("summary"),
        sectionId = json.strOrNull("sectionId"),
        updatedAt = json.strOrNull("updatedAt"),
        minutes = json.optInt("minutes", 1),
    )

    fun article(json: JSONObject): DeskusArticle? {
        val a = json.optJSONObject("article") ?: return null
        return DeskusArticle(
            id = a.str("id"),
            title = a.str("title"),
            summary = a.str("summary"),
            sectionId = a.strOrNull("sectionId"),
            sectionTitle = a.strOrNull("sectionTitle"),
            updatedAt = a.strOrNull("updatedAt"),
            minutes = a.optInt("minutes", 1),
            blocks = a.optJSONArray("blocks").mapObjects { block ->
                val data = block.optJSONObject("data") ?: JSONObject()
                val map = LinkedHashMap<String, String>()
                for (key in data.keys()) {
                    val value = data.opt(key)
                    if (value is String || value is Number || value is Boolean) map[key] = value.toString()
                }
                DeskusArticleBlock(block.str("type"), map)
            },
        )
    }

    fun helpAnswer(json: JSONObject): DeskusHelpAnswer? {
        if (json.str("status") != "answered") return null
        val text = json.strOrNull("text") ?: return null
        return DeskusHelpAnswer(
            text = text,
            sources = json.optJSONArray("sources").mapObjects {
                DeskusHelpAnswer.Source(it.str("articleId"), it.str("title"), it.strOrNull("heading"), it.strOrNull("href"))
            },
        )
    }

    fun callAvailability(json: JSONObject) = DeskusCallAvailability(
        status = json.str("status", "offline"),
        action = json.str("action", "hide"),
        recording = json.bool("recording"),
    )

    fun team(json: JSONObject): Pair<List<DeskusPerson>, Double?> =
        json.optJSONArray("people").mapObjects { person(it) } to json.doubleOrNull("medianMinutes")

    /* ─────────── настройки окна ─────────── */

    fun appearance(json: JSONObject?): DeskusAppearance {
        if (json == null) return DeskusAppearance()
        val sections = json.optJSONArray("sections")?.strings()?.mapNotNull { DeskusSection.of(it) }
        val colors = json.optJSONObject("colors")?.let {
            DeskusColors(it.strOrNull("primary"), it.strOrNull("background"), it.strOrNull("text"), it.strOrNull("darkBackground"), it.strOrNull("darkText"))
        }
        return DeskusAppearance(
            mode = DeskusMode.of(json.strOrNull("mode")),
            sections = sections,
            theme = DeskusTheme.of(json.strOrNull("theme")),
            colors = colors,
        ).normalized()
    }

    fun palette(json: JSONObject?): DeskusPalette? {
        if (json == null) return null
        val base = Palettes.build(json.strOrNull("primary"), json.strOrNull("background"), json.strOrNull("text"))
        fun pick(key: String, fallback: String) = Palettes.normalizeHex(json.strOrNull(key)) ?: fallback
        return DeskusPalette(
            primary = base.primary,
            background = base.background,
            text = base.text,
            onPrimary = pick("onPrimary", base.onPrimary),
            primary2 = pick("primary2", base.primary2),
            ink = pick("ink", base.ink),
            canvas = pick("canvas", base.canvas),
            bubble = pick("bubble", base.bubble),
            border = pick("border", base.border),
            muted = pick("muted", base.muted),
            subtle = pick("subtle", base.subtle),
        )
    }

    fun widget(json: JSONObject?): DeskusWidgetSettings {
        val w = json ?: JSONObject()
        val home = w.optJSONObject("home") ?: JSONObject()
        val contacts = w.optJSONObject("contacts") ?: JSONObject()
        val dialog = w.optJSONObject("dialog") ?: JSONObject()
        val fields = dialog.optJSONObject("fields") ?: JSONObject()
        val colors = w.optJSONObject("colors") ?: JSONObject()
        return DeskusWidgetSettings(
            id = w.str("id"),
            brandName = w.str("brandName"),
            logoText = w.strOrNull("logoText"),
            logoUrl = w.strOrNull("logoUrl"),
            branding = w.bool("branding", true),
            home = DeskusWidgetSettings.Home(
                title = home.str("title"),
                subtitle = home.str("subtitle"),
                kb = home.bool("kb"),
                contacts = home.bool("contacts"),
                calls = home.bool("calls"),
                messengers = home.bool("messengers"),
                messengersPlacement = home.str("messengersPlacement", "inside"),
                team = home.bool("team"),
                replyTime = home.str("replyTime", "auto"),
            ),
            contacts = DeskusWidgetSettings.Contacts(
                phone = contacts.str("phone"),
                email = contacts.str("email"),
                address = contacts.str("address"),
                telegram = contacts.str("telegram"),
                whatsapp = contacts.str("whatsapp"),
                vk = contacts.str("vk"),
                instagram = contacts.str("instagram"),
                max = contacts.str("max"),
                viber = contacts.str("viber"),
                avito = contacts.str("avito"),
            ),
            dialog = DeskusWidgetSettings.Dialog(
                greeting = dialog.str("greeting"),
                askContacts = dialog.str("askContacts", "before"),
                askName = fields.bool("name", true),
                askEmail = fields.bool("email", true),
                askPhone = fields.bool("phone"),
                formTitle = dialog.str("formTitle"),
                formText = dialog.str("formText"),
                consent = dialog.bool("consent"),
                policyText = dialog.str("policyText"),
                consentText = dialog.str("consentText"),
                policyLabel = dialog.strOrNull("policyLabel"),
                consentLabel = dialog.strOrNull("consentLabel"),
                afterSend = dialog.str("afterSend"),
                rating = dialog.bool("rating", true),
                ratingScale = dialog.str("ratingScale", "emoji"),
                ratingTitle = dialog.str("ratingTitle"),
                ratingText = dialog.str("ratingText"),
                ratingThanks = dialog.str("ratingThanks"),
                // Без настроек «Показателей» — только оценка, как у виджета.
                csat = if (dialog.has("csat")) dialog.bool("csat") else true,
                ces = dialog.bool("ces"),
                cesQuestion = dialog.strOrNull("cesQuestion"),
                historyLimit = (dialog.intOrNull("historyLimit") ?: 5).coerceIn(1, 20),
                onlineMode = dialog.str("onlineMode", "chat"),
                offlineMode = dialog.str("offlineMode", "message"),
                offlineText = dialog.str("offlineText"),
            ),
            primaryColor = Palettes.normalizeHex(colors.strOrNull("primary")) ?: Palettes.DEFAULT_PRIMARY,
            backgroundColor = Palettes.normalizeHex(colors.strOrNull("background")) ?: Palettes.DEFAULT_BACKGROUND,
            textColor = Palettes.normalizeHex(colors.strOrNull("text")) ?: Palettes.DEFAULT_TEXT,
        )
    }

    fun schedule(json: JSONObject?): DeskusSchedule? {
        if (json == null) return null
        return DeskusSchedule(
            online = json.bool("online", true),
            answerAt = json.strOrNull("answerAt"),
            openAt = json.strOrNull("openAt"),
            openClock = json.strOrNull("openClock"),
            todayHours = json.strOrNull("todayHours"),
            week = json.optJSONArray("week").mapObjects { DeskusSchedule.Day(it.str("day"), it.strOrNull("hours"), it.bool("today")) },
            viewerTime = json.bool("viewerTime"),
        )
    }

    fun runtime(json: JSONObject?): DeskusRuntime {
        val r = json ?: JSONObject()
        return DeskusRuntime(
            companyName = r.str("companyName"),
            companyLogo = r.strOrNull("companyLogo"),
            team = r.optJSONArray("team").mapObjects { person(it) },
            medianMinutes = r.doubleOrNull("medianMinutes"),
            intakeOpen = r.bool("intakeOpen", true),
            uploadMaxMb = (r.intOrNull("uploadMaxMb") ?: 20).coerceAtLeast(1),
            uploadAccept = r.str("uploadAccept"),
            formFields = r.optJSONArray("formFields").mapObjects {
                DeskusFormField(it.str("id"), it.str("name"), it.str("type", "text"), it.optJSONArray("options").strings(), it.bool("required"))
            }.filter { it.id.isNotEmpty() },
            callRecording = r.bool("callRecording"),
            schedule = schedule(r.optJSONObject("scheduleState") ?: r.optJSONObject("schedule")?.takeIf { it.has("online") }),
            scheduleChangesAt = r.strOrNull("scheduleChangesAt"),
            callMode = r.strOrNull("callMode")?.takeIf { it == "call" || it == "queue" || it == "callback" },
            viewer = r.optJSONObject("viewer")?.let { DeskusContacts(it.str("name"), it.str("email"), it.str("phone")) },
        )
    }

    fun config(json: JSONObject): DeskusConfig {
        val widget = widget(json.optJSONObject("widget"))
        val appearance = appearance(json.optJSONObject("appearance"))
        val palettesJson = json.optJSONObject("palettes")
        val light = palette(palettesJson?.optJSONObject("light"))
        val dark = palette(palettesJson?.optJSONObject("dark"))
        val palettes = if (light != null && dark != null) {
            DeskusPalettes(light, dark)
        } else {
            Palettes.resolve(appearance.colors, widget.primaryColor, widget.backgroundColor, widget.textColor)
        }
        return DeskusConfig(
            widgetId = json.str("widgetId").ifEmpty { widget.id },
            appearance = appearance,
            palettes = palettes,
            realtimeUrl = json.strOrNull("realtimeUrl"),
            widget = widget,
            runtime = runtime(json.optJSONObject("runtime")),
            sections = json.optJSONArray("sections").strings().mapNotNull { DeskusSection.of(it) },
        )
    }
}
