package ru.deskus.messenger

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.max
import kotlin.math.roundToInt

/** Время сервера (ISO 8601) и его показ — по часам телефона. */
internal object DeskusTime {
    private val ISO = Regex(
        "^(\\d{4})-(\\d{2})-(\\d{2})[T ](\\d{2}):(\\d{2})(?::(\\d{2})(?:[.,](\\d{1,9}))?)?(Z|[+-]\\d{2}:?\\d{2})?$"
    )

    /** ISO-строка → миллисекунды UTC; не время — null. */
    fun parse(value: String?): Long? {
        val m = ISO.matchEntire(value?.trim().orEmpty()) ?: return null
        val g = m.groupValues
        val calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC"), Locale.ROOT)
        calendar.clear()
        calendar.set(g[1].toInt(), g[2].toInt() - 1, g[3].toInt(), g[4].toInt(), g[5].toInt(), g[6].ifEmpty { "0" }.toInt())
        val millis = g[7].ifEmpty { "0" }.padEnd(3, '0').take(3).toInt()
        var time = calendar.timeInMillis + millis
        val zone = g[8]
        if (zone.isNotEmpty() && zone != "Z") {
            val sign = if (zone[0] == '-') -1 else 1
            val digits = zone.substring(1).replace(":", "")
            val offset = (digits.substring(0, 2).toInt() * 60 + digits.substring(2, 4).toInt()) * 60_000L
            time -= sign * offset
        }
        return time
    }

    /** Миллисекунды → ISO UTC с миллисекундами, как toISOString в браузере. */
    fun iso(millis: Long): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return format.format(Date(millis))
    }

    private val ru = Locale.forLanguageTag("ru")

    /** «13:56» */
    fun clock(value: String?): String {
        val t = parse(value) ?: return ""
        return SimpleDateFormat("HH:mm", ru).format(Date(t))
    }

    private fun sameDay(a: Calendar, b: Calendar) =
        a.get(Calendar.YEAR) == b.get(Calendar.YEAR) && a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)

    /** Ключ дня по часам телефона — для разделителей ленты. */
    fun dayKey(value: String?): String {
        val t = parse(value) ?: return ""
        val c = Calendar.getInstance().apply { timeInMillis = t }
        return "${c.get(Calendar.YEAR)}-${c.get(Calendar.DAY_OF_YEAR)}"
    }

    /** «Сегодня», «Вчера», «12 сентября» */
    fun dayLabel(value: String?, now: Long = System.currentTimeMillis()): String {
        val t = parse(value) ?: return "Сегодня"
        val date = Calendar.getInstance().apply { timeInMillis = t }
        val today = Calendar.getInstance().apply { timeInMillis = now }
        val yesterday = Calendar.getInstance().apply { timeInMillis = now; add(Calendar.DAY_OF_YEAR, -1) }
        if (sameDay(date, today)) return "Сегодня"
        if (sameDay(date, yesterday)) return "Вчера"
        return SimpleDateFormat("d MMMM", ru).format(Date(t))
    }

    /** Для списка разговоров: «только что», «5 мин», «14:36», «вчера», «12 сент.» */
    fun shortStamp(value: String?, now: Long = System.currentTimeMillis()): String {
        val t = parse(value) ?: return ""
        val diffMin = (now - t) / 60_000
        if (diffMin < 1) return "только что"
        if (diffMin < 60) return "$diffMin мин"
        val date = Calendar.getInstance().apply { timeInMillis = t }
        val today = Calendar.getInstance().apply { timeInMillis = now }
        if (sameDay(date, today)) return SimpleDateFormat("HH:mm", ru).format(Date(t))
        val yesterday = Calendar.getInstance().apply { timeInMillis = now; add(Calendar.DAY_OF_YEAR, -1) }
        if (sameDay(date, yesterday)) return "вчера"
        return SimpleDateFormat("d MMM", ru).format(Date(t))
    }

    /** «Обновлено 3 декабря» */
    fun updatedLabel(value: String?): String? {
        val t = parse(value) ?: return null
        return "Обновлено " + SimpleDateFormat("d MMMM", ru).format(Date(t))
    }
}

/** Тексты как у виджета: время ответа, команда, размеры файлов, склонения. */
internal object DeskusFormat {
    fun plural(n: Int, one: String, few: String, many: String): String {
        val mod10 = n % 10
        val mod100 = n % 100
        if (mod10 == 1 && mod100 != 11) return one
        if (mod10 in 2..4 && (mod100 < 10 || mod100 >= 20)) return few
        return many
    }

    /** «214 КБ», «1,4 МБ» */
    fun fileSize(bytes: Long?): String? {
        if (bytes == null || bytes < 0) return null
        if (bytes < 1024) return "${max(1L, bytes)} Б"
        if (bytes < 1024 * 1024) return "${(bytes / 1024.0).roundToInt()} КБ"
        return String.format(Locale.ROOT, "%.1f", bytes / (1024.0 * 1024.0)).replace('.', ',') + " МБ"
    }

    private fun minutesWord(n: Int): String {
        val m10 = n % 10
        val m100 = n % 100
        if (m10 == 1 && m100 != 11) return "минуту"
        if (m10 in 2..4 && (m100 < 12 || m100 > 14)) return "минуты"
        return "минут"
    }

    /** «за 5 минут», «в течение часа» — по медиане ответа. */
    fun replyDuration(minutes: Double?): String? {
        if (minutes == null || minutes.isNaN() || minutes < 0) return null
        if (minutes < 1.5) return "за минуту"
        if (minutes < 55) {
            val rounded = listOf(2, 3, 5, 10, 15, 20, 30, 45).firstOrNull { minutes <= it } ?: 45
            return "за $rounded ${minutesWord(rounded)}"
        }
        if (minutes < 120) return "в течение часа"
        if (minutes < 60 * 8) return "в течение нескольких часов"
        return "в течение дня"
    }


    /** Подпись у команды: «обычно отвечают за 5 минут»; null — не показывать. */
    fun teamLabel(replyTime: String, median: Double?): String? = when (replyTime) {
        "hidden" -> null
        "minutes" -> "отвечают за несколько минут"
        "hour" -> "отвечают в течение часа"
        "day" -> "отвечают в течение дня"
        else -> replyDuration(median)?.let { "обычно отвечают $it" }
    }

    /** Обещание на карточке «Напишите нам» и во вступлении чата. */
    fun replyPromise(replyTime: String, median: Double?, offline: Boolean, nextOpen: String?): String {
        if (offline) return if (nextOpen != null) "Сейчас мы не на связи — ответим $nextOpen" else "Сейчас не в сети — ответим в рабочее время"
        return when (replyTime) {
            "hour" -> "Обычно отвечаем в течение часа"
            "day" -> "Обычно отвечаем в течение дня"
            "hidden" -> "Ответим в этом окне"
            "auto" -> replyDuration(median)?.let { "Обычно отвечаем $it" } ?: "Обычно отвечаем в течение нескольких минут"
            else -> "Обычно отвечаем в течение нескольких минут"
        }
    }

    /** Статус в шапке переписки: «В сети · отвечает за ~5 мин». */
    fun operatorStatus(replyTime: String, median: Double?): String = when {
        replyTime == "hidden" -> "В сети"
        replyTime == "hour" -> "В сети · отвечает в течение часа"
        replyTime == "day" -> "В сети · отвечает в течение дня"
        replyTime == "auto" && median != null && median < 55 -> "В сети · отвечает за ~${max(1, median.roundToInt())} мин"
        else -> "В сети · отвечает за несколько минут"
    }

    /** «Анна, Игорь и ещё 3 · обычно отвечают за 5 минут». */
    fun teamLine(people: List<DeskusPerson>, label: String?): String {
        val names = people.map { it.short }.filter { it.isNotBlank() }
        if (names.isEmpty()) return label?.replaceFirstChar { it.uppercase() }.orEmpty()
        val rest = names.size - 2
        val who = if (rest > 0) "${names[0]}, ${names[1]} и ещё $rest" else names.joinToString(" и ")
        return if (label != null) "$who · $label" else who
    }

    /** Инициалы для аватара без фото. */
    fun initials(name: String): String {
        val parts = name.split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (parts.isEmpty()) return "?"
        if (parts.size == 1) return parts[0].take(2).uppercase()
        return (parts[0].take(1) + parts[1].take(1)).uppercase()
    }

    /** Режим разговора сейчас: chat, message (заявка в нерабочее время), form, messengers, hidden. */
    fun chatMode(dialog: DeskusWidgetSettings.Dialog, offline: Boolean): String {
        if (offline) return dialog.offlineMode
        return when (dialog.onlineMode) {
            "messengers" -> "messengers"
            "form" -> "form"
            else -> "chat"
        }
    }

    /** Ссылка на мессенджер по значению из настроек: @username, номер или адрес. */
    fun messengerHref(kind: String, value: String): String? {
        val v = value.trim()
        if (v.isEmpty()) return null
        if (Regex("^https?://", RegexOption.IGNORE_CASE).containsMatchIn(v)) return v
        if (Regex("^viber://", RegexOption.IGNORE_CASE).containsMatchIn(v)) return v
        val digits = v.replace(Regex("[^\\d]"), "")
        return when (kind) {
            "viber" -> "viber://chat?number=%2B$digits"
            "max" -> "https://max.ru/" + v.removePrefix("@").replace(Regex("^(https?://)?max\\.ru/", RegexOption.IGNORE_CASE), "")
            "avito" -> "https://www.avito.ru/" + v.trimStart('/').replace(Regex("^(https?://)?(www\\.)?avito\\.ru/", RegexOption.IGNORE_CASE), "")
            "telegram" -> "https://t.me/" + v.removePrefix("@").replace(Regex("^t\\.me/", RegexOption.IGNORE_CASE), "")
            "whatsapp" -> "https://wa.me/$digits"
            "vk" -> "https://vk.com/" + v.removePrefix("@").replace(Regex("^vk\\.com/", RegexOption.IGNORE_CASE), "")
            "instagram" -> "https://instagram.com/" + v.removePrefix("@").replace(Regex("^instagram\\.com/", RegexOption.IGNORE_CASE), "")
            else -> null
        }
    }

    /** Подпись галочки согласия «Я даю [согласие](consent)» → куски текста и ссылки на документы. */
    fun pdLabel(label: String): List<Pair<String, String?>> {
        val out = ArrayList<Pair<String, String?>>()
        val pattern = Regex("\\[([^\\]]+)]\\((policy|consent)\\)")
        var last = 0
        for (m in pattern.findAll(label)) {
            if (m.range.first > last) out.add(label.substring(last, m.range.first) to null)
            out.add(m.groupValues[1] to m.groupValues[2])
            last = m.range.last + 1
        }
        if (last < label.length) out.add(label.substring(last) to null)
        return out
    }

    const val POLICY_LABEL = "Я ознакомлен (-на) с [Политикой обработки персональных данных](policy)"
    const val CONSENT_LABEL = "Я даю [согласие на обработку персональных данных](consent)"

    val EMAIL = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$")
}
