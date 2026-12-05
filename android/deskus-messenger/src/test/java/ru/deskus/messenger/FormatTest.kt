package ru.deskus.messenger

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import ru.deskus.messenger.ui.isQuestion
import ru.deskus.messenger.ui.matchArticles

/** Время, тексты и поиск — как у виджета. */
class FormatTest {
    @Test
    fun parsesIsoTime() {
        assertEquals(1_764_928_800_000L, DeskusTime.parse("2025-12-05T10:00:00.000Z"))
        assertEquals(1_764_928_800_000L, DeskusTime.parse("2025-12-05T10:00:00Z"))
        assertEquals(1_764_928_800_000L, DeskusTime.parse("2025-12-05T13:00:00+03:00"))
        assertEquals(1_764_928_800_123L, DeskusTime.parse("2025-12-05T10:00:00.123456Z"))
        assertNull(DeskusTime.parse("вчера"))
        assertNull(DeskusTime.parse(null))
        assertEquals("2025-12-05T10:00:00.123Z", DeskusTime.iso(1_764_928_800_123L))
    }

    @Test
    fun pluralsAndSizes() {
        assertEquals("статья", DeskusFormat.plural(1, "статья", "статьи", "статей"))
        assertEquals("статьи", DeskusFormat.plural(3, "статья", "статьи", "статей"))
        assertEquals("статей", DeskusFormat.plural(11, "статья", "статьи", "статей"))
        assertEquals("статья", DeskusFormat.plural(21, "статья", "статьи", "статей"))
        assertEquals("214 КБ", DeskusFormat.fileSize(219_136))
        assertEquals("1,4 МБ", DeskusFormat.fileSize(1_468_006))
        assertNull(DeskusFormat.fileSize(null))
    }

    @Test
    fun replyTexts() {
        assertEquals("за минуту", DeskusFormat.replyDuration(1.0))
        assertEquals("за 5 минут", DeskusFormat.replyDuration(4.6))
        assertEquals("в течение часа", DeskusFormat.replyDuration(70.0))
        assertEquals("обычно отвечают за 5 минут", DeskusFormat.teamLabel("auto", 4.6))
        assertNull(DeskusFormat.teamLabel("hidden", 4.6))
        assertEquals("Сейчас мы не на связи — ответим завтра с 9:00", DeskusFormat.replyPromise("auto", 4.6, true, "завтра с 9:00"))
        assertEquals("Обычно отвечаем в течение часа", DeskusFormat.replyPromise("hour", null, false, null))
        assertEquals("В сети · отвечает за ~5 мин", DeskusFormat.operatorStatus("auto", 4.6))
        val anna = DeskusPerson(null, "Анна Смирнова", "Анна", null, true)
        val igor = DeskusPerson(null, "Игорь", "Игорь", null, true)
        val olga = DeskusPerson(null, "Ольга", "Ольга", null, true)
        assertEquals("Анна, Игорь и ещё 1 · обычно отвечают", DeskusFormat.teamLine(listOf(anna, igor, olga), "обычно отвечают"))
        assertEquals("Анна и Игорь", DeskusFormat.teamLine(listOf(anna, igor), null))
        assertEquals("АС", DeskusFormat.initials("Анна Смирнова"))
    }

    @Test
    fun chatModesAndMessengerLinks() {
        val dialog = DeskusJson.widget(JsonSamples.config().getJSONObject("widget")).dialog
        assertEquals("chat", DeskusFormat.chatMode(dialog, offline = false))
        assertEquals("message", DeskusFormat.chatMode(dialog, offline = true))
        assertEquals("https://t.me/zerno", DeskusFormat.messengerHref("telegram", "@zerno"))
        assertEquals("https://wa.me/79000000000", DeskusFormat.messengerHref("whatsapp", "+7 900 000-00-00"))
        assertEquals("viber://chat?number=%2B79000000000", DeskusFormat.messengerHref("viber", "+7 900 000 00 00"))
        assertEquals("https://vk.com/zerno", DeskusFormat.messengerHref("vk", "vk.com/zerno"))
        assertEquals("https://example.com/x", DeskusFormat.messengerHref("max", "https://example.com/x"))
        assertNull(DeskusFormat.messengerHref("telegram", "  "))
    }

    @Test
    fun consentLabelLinks() {
        val parts = DeskusFormat.pdLabel(DeskusFormat.CONSENT_LABEL)
        assertEquals(listOf("Я даю " to null, "согласие на обработку персональных данных" to "consent"), parts)
    }

    @Test
    fun searchesArticlesLikeWidget() {
        val articles = listOf(
            DeskusKbArticle("a1", "Как вернуть деньги за заказ", "Возврат за 3 дня", null, null, 2),
            DeskusKbArticle("a2", "Сроки доставки", "Курьер приедет", null, null, 1),
        )
        assertEquals(listOf("a1"), matchArticles(articles, "как вернуть деньги").map { it.id })
        assertEquals(listOf("a2"), matchArticles(articles, "доставка").map { it.id })
        assertEquals(emptyList<DeskusKbArticle>(), matchArticles(articles, "как"))
        assertEquals(true, isQuestion("где мой заказ"))
        assertEquals(true, isQuestion("заказ?"))
        assertEquals(false, isQuestion("заказ"))
    }
}
