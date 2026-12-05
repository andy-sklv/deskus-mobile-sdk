package ru.deskus.messenger

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Разбор ответов сервера: настройки окна, нить, список разговоров, справка. */
class ParsingTest {
    @Test
    fun parsesConfig() {
        val c = DeskusJson.config(JsonSamples.config())
        assertEquals("6f1c2b9e-0000-4000-8000-000000000001", c.widgetId)
        assertEquals(DeskusMode.SECTIONS, c.appearance.mode)
        assertEquals(DeskusTheme.SYSTEM, c.appearance.theme)
        assertEquals("#FAFAF5", c.appearance.colors?.background)
        assertNull(c.appearance.colors?.primary)
        assertEquals(listOf(DeskusSection.HOME, DeskusSection.MESSAGES, DeskusSection.HELP, DeskusSection.CONTACTS), c.sections)
        assertEquals("http://10.0.2.2:3002", c.realtimeUrl)
        // Палитры с сервера — как есть (регистр цвета неважен).
        assertEquals("#6182EF", c.palettes.light.primary2)
        assertEquals("#16181D", c.palettes.dark.background)

        val w = c.widget
        assertEquals("", w.brandName)
        assertTrue(w.home.kb)
        assertEquals("auto", w.home.replyTime)
        assertEquals("@zerno", w.contacts.telegram)
        assertTrue(w.contacts.any)
        assertEquals("after", w.dialog.askContacts)
        assertTrue(w.dialog.askName)
        assertFalse(w.dialog.askPhone)
        assertTrue(w.dialog.consent)
        assertEquals("stars", w.dialog.ratingScale)
        assertTrue(w.dialog.ces)
        assertEquals(3, w.dialog.historyLimit)
        assertEquals("#2F5BEA", w.primaryColor)

        val r = c.runtime
        assertEquals("Зерно", r.companyName)
        assertEquals(4.6, r.medianMinutes!!, 0.001)
        assertEquals(25, r.uploadMaxMb)
        assertEquals(1, r.team.size)
        assertEquals("Анна", r.team[0].short)
        assertEquals(true, r.team[0].online)
        assertEquals("f1", r.formFields.single().id)
        assertTrue(r.formFields.single().required)
        assertFalse(r.schedule!!.online)
        assertEquals("завтра с 9:00", r.schedule!!.answerAt)
        assertEquals(1, r.schedule!!.week.size)
        assertNull(r.callMode)
        assertNull(r.viewer)
    }

    @Test
    fun configWithoutPalettesComputesThem() {
        val json = JsonSamples.config()
        json.remove("palettes")
        val c = DeskusJson.config(json)
        assertEquals("#FAFAF5", c.palettes.light.background)
        assertEquals("#16181D", c.palettes.dark.background)
    }

    @Test
    fun configWithoutRuntimeHasSafeDefaults() {
        val json = JsonSamples.config()
        json.remove("runtime")
        val r = DeskusJson.config(json).runtime
        assertNull(r.schedule)
        assertEquals(20, r.uploadMaxMb)
        assertTrue(r.intakeOpen)
        assertTrue(r.formFields.isEmpty())
    }

    @Test
    fun parsesThreadWithReadReactionAiAndEvents() {
        val thread = DeskusJson.thread(JsonSamples.thread())
        val conv = thread.conversation!!
        assertTrue(conv.open)
        assertEquals("Анна", conv.operator?.short)
        assertEquals(4, thread.messages.size)

        val (m1, m2, m3, e1) = thread.messages
        assertTrue(m1.mine)
        assertTrue("до readUpTo — прочитано", m1.read)
        assertFalse(m2.mine)
        assertTrue(m2.ai)
        assertEquals("Вы", m2.quote?.author)
        assertEquals(DeskusAttachment.Kind.IMAGE, m2.attachments.single().kind)
        assertEquals("214 КБ", m2.attachments.single().size)
        assertFalse("после readUpTo — не прочитано", m3.read)
        assertEquals("👍", m3.reaction)
        assertEquals(DeskusMessage.Kind.EVENT, e1.kind)
        assertEquals("closed", e1.event)
        assertEquals("2026-12-05T10:05:00.000Z", thread.serverNow)
    }

    @Test
    fun emptyThreadHasNoConversation() {
        val thread = DeskusJson.thread(JSONObject("""{"conversation":null,"messages":[],"serverNow":"2026-12-05T10:00:00.000Z"}"""))
        assertNull(thread.conversation)
        assertTrue(thread.messages.isEmpty())
    }

    @Test
    fun parsesConversationsAndPreview() {
        val json = JSONObject(
            """{"conversations":[
              {"id":"s1","status":"open","operator":null,"title":"Вопрос","preview":{"from":"visitor","author":null,"text":"Где заказ?"},"updatedAt":"2026-12-05T10:00:00.000Z","unread":0,"rating":null},
              {"id":"s2","status":"closed","operator":{"name":"Анна"},"title":"Доставка","preview":{"from":"operator","author":"Анна","text":"Готово"},"updatedAt":"2026-12-04T10:00:00.000Z","unread":2,"rating":5},
              {"id":"","status":"open"}
            ],"limit":5}""",
        )
        val rows = DeskusJson.conversations(json)
        assertEquals(2, rows.size)
        assertEquals("Вы: Где заказ?", rows[0].previewLine)
        assertEquals("Анна: Готово", rows[1].previewLine)
        assertFalse(rows[1].open)
        assertEquals(2, rows[1].unread)
        assertEquals(5, rows[1].rating)
        assertEquals("Анна", rows[1].operator?.short)
    }

    @Test
    fun parsesSentAndUpload() {
        val sent = DeskusJson.sent(JSONObject("""{"session_id":"s9","created":true,"message":{"id":"m9","at":"2026-12-05T10:00:00.000Z"}}"""))
        assertEquals("s9", sent.sessionId)
        assertTrue(sent.created)
        assertEquals("m9", sent.messageId)

        val file = DeskusJson.uploaded(
            JSONObject("""{"file":{"name":"чек.pdf","size":2048,"sizeLabel":"2 КБ","type":"application/pdf","kind":"file","url":"/api/storage/file?bucket=chat&objectKey=a","previewUrl":"/api/storage/file?bucket=chat&objectKey=a&sig=1"}}"""),
        )
        assertEquals(DeskusAttachment.Kind.FILE, file.kind)
        assertEquals("/api/storage/file?bucket=chat&objectKey=a", file.ref)
        assertEquals("/api/storage/file?bucket=chat&objectKey=a&sig=1", file.url)
        assertEquals(2048L, file.bytes)
        assertEquals("2 КБ", file.size)
    }

    @Test
    fun parsesKnowledgeBaseArticleAndAnswer() {
        val kb = DeskusJson.knowledgeBase(
            JSONObject(
                """{"published":true,"sections":[{"id":"sec","title":"Доставка","description":"","icon":"truck","count":2}],
                "articles":[{"id":"a1","title":"Сроки","summary":"Когда приедет","sectionId":"sec","updatedAt":null,"minutes":2}],
                "popular":["a1"],"aiAnswers":true}""",
            ),
        )
        assertTrue(kb.published)
        assertTrue(kb.aiAnswers)
        assertEquals("sec", kb.articles.single().sectionId)
        assertEquals(listOf("a1"), kb.popular)

        val article = DeskusJson.article(
            JSONObject("""{"article":{"id":"a1","title":"Сроки","summary":"","sectionId":"sec","sectionTitle":"Доставка","updatedAt":"2026-12-01T00:00:00.000Z","minutes":2,
                "blocks":[{"type":"rich_text","data":{"html":"<p>Два дня</p>"}},{"type":"image","data":{"url":"https://x.test/a.png","caption":"Карта","width":400}}]}}"""),
        )!!
        assertEquals("Доставка", article.sectionTitle)
        assertEquals("<p>Два дня</p>", article.blocks[0].data["html"])
        assertEquals("400", article.blocks[1].data["width"])

        assertNull(DeskusJson.helpAnswer(JSONObject("""{"status":"no_answer"}""")))
        val answer = DeskusJson.helpAnswer(JSONObject("""{"status":"answered","text":"Два дня","sources":[{"articleId":"a1","title":"Сроки","heading":null}]}"""))!!
        assertEquals("Два дня", answer.text)
        assertNull(answer.sources.single().href)
    }

    @Test
    fun mergesIncrementalThread() {
        val base = DeskusJson.thread(JsonSamples.thread()).messages
        val pending = DeskusMessage(id = "local-1", kind = DeskusMessage.Kind.TEXT, from = DeskusMessage.From.VISITOR, text = "Ещё", status = DeskusMessage.Status.SENDING)
        val incoming = listOf(
            base[2].copy(deleted = true),
            base[0].copy(text = "Здравствуйте!", edited = true),
            DeskusMessage(id = "m4", kind = DeskusMessage.Kind.TEXT, from = DeskusMessage.From.OPERATOR, text = "Ответ", at = "2026-12-05T10:04:00.000Z"),
        )
        val merged = DeskusChat.mergeMessages(base + pending, incoming)
        assertEquals(listOf("m1", "m2", "e1", "m4", "local-1"), merged.map { it.id })
        assertEquals("Здравствуйте!", merged[0].text)
    }

    @Test
    fun appliesReadUpToAndReaction() {
        val messages = DeskusJson.thread(JsonSamples.thread()).messages
        val read = DeskusChat.applyReadUpTo(messages, "2026-12-05T10:02:00.000Z")
        assertTrue(read.first { it.id == "m3" }.read)
        assertTrue("без изменений — тот же список", DeskusChat.applyReadUpTo(read, "2026-12-05T10:02:00.000Z") === read)
        val reacted = DeskusChat.applyReaction(messages, "m1", "❤️")
        assertEquals("❤️", reacted.first { it.id == "m1" }.reaction)
        assertNull(DeskusChat.applyReaction(reacted, "m1", null).first { it.id == "m1" }.reaction)
    }
}
