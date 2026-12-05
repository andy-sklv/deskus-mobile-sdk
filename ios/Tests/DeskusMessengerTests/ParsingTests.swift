import XCTest
@testable import DeskusMessenger

/// Разбор ответов API виджета и /api/mobile/v1/config.
final class ParsingTests: XCTestCase {
    private let host = URL(string: "https://app.deskus.ru")!

    private func json(_ text: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    func testThread() {
        let thread = DeskusThread(json: json("""
        {
          "conversation": {"id": "s-1", "status": "closed", "closedBy": "staff", "rating": {"score": 5, "effort": 6, "comment": null},
                           "operator": {"id": "u1", "name": "Анна Смирнова", "short": "Анна", "avatar": "/api/files/a.png", "online": true},
                           "readUpTo": "2026-12-05T10:00:01.000Z"},
          "messages": [
            {"id": "m1", "kind": "text", "from": "visitor", "text": "Где заказ?", "attachments": [], "at": "2026-12-05T10:00:00.000Z", "reaction": "👍"},
            {"id": "m2", "kind": "text", "from": "operator", "author": {"name": "Нейтрон"}, "ai": true, "text": "**Уже** едет",
             "quote": {"author": "Вы", "text": "Где заказ?"},
             "attachments": [{"kind": "image", "name": "чек.png", "size": "214 КБ", "url": "/api/widgets/w/attachment?b=x&k=y"},
                             {"kind": "file", "name": "a.pdf", "size": null, "url": "javascript:alert(1)"}],
             "at": "2026-12-05T10:01:00Z"},
            {"id": "e1", "kind": "event", "event": "closed", "text": "Разговор закрыт", "attachments": [], "at": "2026-12-05T10:02:00Z"},
            {"id": "m3", "kind": "text", "from": "visitor", "text": "", "attachments": [], "at": "2026-12-05T10:03:00Z", "deleted": true, "reaction": "слишком-длинная-реакция"}
          ],
          "serverNow": "2026-12-05T10:05:00.123Z"
        }
        """), base: host)
        XCTAssertEqual(thread.conversation?.id, "s-1")
        XCTAssertEqual(thread.conversation?.isClosed, true)
        XCTAssertEqual(thread.conversation?.closedBy, "staff")
        XCTAssertEqual(thread.conversation?.rating, DeskusRating(score: 5, effort: 6, comment: nil))
        XCTAssertEqual(thread.conversation?.operator?.short, "Анна")
        XCTAssertEqual(thread.conversation?.operator?.avatar?.absoluteString, "https://app.deskus.ru/api/files/a.png")
        XCTAssertNotNil(thread.conversation?.readUpTo)
        XCTAssertEqual(thread.messages.count, 4)
        let first = thread.messages[0]
        XCTAssertEqual(first.from, .visitor)
        XCTAssertEqual(first.reaction, "👍")
        let ai = thread.messages[1]
        XCTAssertTrue(ai.isAI)
        XCTAssertEqual(ai.author?.name, "Нейтрон")
        XCTAssertEqual(ai.author?.short, "Нейтрон")
        XCTAssertEqual(ai.quote, DeskusQuote(author: "Вы", text: "Где заказ?"))
        XCTAssertEqual(ai.attachments.first?.kind, .image)
        XCTAssertEqual(ai.attachments.first?.url?.absoluteString, "https://app.deskus.ru/api/widgets/w/attachment?b=x&k=y")
        XCTAssertNil(ai.attachments.last?.url, "чужие схемы ссылок не пропускаем")
        XCTAssertEqual(thread.messages[2].kind, .event)
        XCTAssertEqual(thread.messages[2].event, .closed)
        XCTAssertTrue(thread.messages[3].deleted)
        XCTAssertNil(thread.messages[3].reaction)
        XCTAssertNotNil(thread.serverNow)
    }

    func testNumbersZeroAndOneAreNotFlags() {
        let parsed = json(#"{"count": 1, "zero": 0, "flag": true, "id": 1}"#)
        XCTAssertEqual(J.int(parsed["count"]), 1)
        XCTAssertEqual(J.int(parsed["zero"]), 0)
        XCTAssertNil(J.int(parsed["flag"]))
        XCTAssertEqual(J.str(parsed["id"]), "1")
        XCTAssertNil(J.str(parsed["flag"]))
        XCTAssertTrue(J.bool(parsed["flag"]))
        let kb = DeskusKnowledgeBase(json: json(#"{"sections": [{"id": "s", "title": "Т", "count": 1}], "articles": [{"id": "a", "minutes": 1}]}"#))
        XCTAssertEqual(kb.sections.first?.count, 1)
        let row = DeskusConversation(json: json(#"{"id": "c", "status": "closed", "unread": 1, "rating": 1}"#), base: host)
        XCTAssertEqual(row?.unread, 1)
        XCTAssertEqual(row?.rating, 1)
    }

    func testEmptyThread() {
        let thread = DeskusThread(json: json(#"{"conversation": null, "messages": [], "serverNow": "2026-12-05T10:05:00Z"}"#), base: host)
        XCTAssertNil(thread.conversation)
        XCTAssertTrue(thread.messages.isEmpty)
    }

    func testConversationRows() {
        let rows = J.array(json("""
        {"conversations": [
          {"id": "a", "status": "open", "operator": null, "title": "Заказ", "preview": {"from": "visitor", "author": null, "text": "Привет"}, "updatedAt": "2026-12-05T10:00:00Z", "unread": 2, "rating": null},
          {"id": "b", "status": "closed", "operator": {"name": "Игорь"}, "title": "Возврат", "preview": {"from": "operator", "author": "Игорь", "text": "Готово"}, "updatedAt": "2026-12-04T10:00:00Z", "unread": 0, "rating": 5},
          {"id": "c", "status": "open", "title": "Без превью", "preview": null, "unread": -3}
        ]}
        """)["conversations"]).compactMap { DeskusConversation(json: $0, base: host) }
        XCTAssertEqual(rows.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(rows[0].previewLine, "Вы: Привет")
        XCTAssertEqual(rows[0].unread, 2)
        XCTAssertEqual(rows[1].previewLine, "Игорь: Готово")
        XCTAssertTrue(rows[1].isClosed)
        XCTAssertEqual(rows[1].rating, 5)
        XCTAssertEqual(rows[2].previewLine, "Без превью")
        XCTAssertEqual(rows[2].unread, 0)
    }

    func testConfig() throws {
        let config = try DeskusConfig(json: json("""
        {
          "widgetId": "0b6c0a55-1111-4222-8333-444455556666",
          "appearance": {"mode": "sections", "sections": ["home", "messages", "help", "contacts"], "theme": "system", "colors": {"primary": null}},
          "palettes": {"light": {"primary": "#7A4A2E", "background": "#FFFFFF", "text": "#1D2433"}, "dark": {"primary": "#7A4A2E", "background": "#16181D", "text": "#E8EAF0"}},
          "realtimeUrl": "http://localhost:3002",
          "sections": ["home", "messages", "help"],
          "widget": {
            "brandName": "", "logoUrl": null, "branding": true,
            "home": {"title": "Здравствуйте!", "subtitle": "Мы рядом", "kb": true, "contacts": true, "calls": true, "messengers": true, "messengersPlacement": "inside", "team": true, "replyTime": "auto"},
            "contacts": {"phone": "+7 900 000-00-00", "email": "help@zerno.example", "address": "", "telegram": "@zerno", "whatsapp": "", "vk": "", "instagram": "", "max": "", "viber": "", "avito": ""},
            "dialog": {"greeting": "Привет! Я {name}", "askContacts": "after", "fields": {"name": true, "email": false, "phone": true},
                       "consent": true, "policyText": "Политика", "consentText": "Согласие", "policyLabel": "", "afterSend": "Скоро ответим",
                       "rating": true, "ratingScale": "stars", "csat": false, "ces": true, "cesQuestion": "Легко?", "historyLimit": 9,
                       "onlineMode": "chat", "offlineMode": "form", "offlineText": "Мы спим"},
            "calls": {"nobody": "hide"}
          },
          "runtime": {"companyName": "Зерно", "companyLogo": "/logo.png", "team": [{"id": "u1", "name": "Анна Смирнова", "short": "Анна", "avatar": null, "online": true}],
                      "medianMinutes": 4.2, "intakeOpen": true, "uploadMaxMb": 10,
                      "formFields": [{"id": "f1", "name": "Номер заказа", "type": "number", "options": [], "required": true}, {"id": "f2", "name": "?", "type": "weird"}],
                      "callRecording": false, "callMode": "queue",
                      "scheduleState": {"online": false, "answerAt": "завтра с 9:00", "openAt": "завтра в 09:00", "todayHours": null,
                                        "week": [{"day": "Понедельник", "hours": "09:00–18:00", "today": true}], "viewerTime": false}}
        }
        """), host: host)
        XCTAssertEqual(config.widgetId, "0b6c0a55-1111-4222-8333-444455556666")
        XCTAssertEqual(config.realtimeURL?.absoluteString, "http://localhost:3002")
        XCTAssertEqual(config.serverSections, [.home, .messages, .help])
        XCTAssertEqual(config.serverPalettes.light.primary, "#7A4A2E")
        XCTAssertEqual(config.serverPalettes.light.primary2, "#9A7560")
        XCTAssertEqual(config.brandName, "Зерно")
        XCTAssertEqual(config.logoURL?.absoluteString, "https://app.deskus.ru/logo.png")
        let w = config.widget
        XCTAssertEqual(w.homeTitle, "Здравствуйте!")
        XCTAssertTrue(w.knowledgeBase)
        XCTAssertEqual(w.messengersPlacement, "inside")
        XCTAssertEqual(w.askContacts, .after)
        XCTAssertFalse(w.askEmail)
        XCTAssertTrue(w.askPhone)
        XCTAssertTrue(w.consent)
        XCTAssertEqual(w.policyLabel, "Я ознакомлен (-на) с [Политикой обработки персональных данных](policy)", "пустая подпись — подпись по умолчанию")
        XCTAssertFalse(w.askCsat)
        XCTAssertTrue(w.askCes)
        XCTAssertEqual(w.historyLimit, 5)
        XCTAssertEqual(w.callNobody, "hide")
        XCTAssertEqual(w.chatMode(offline: false), .chat)
        XCTAssertEqual(w.chatMode(offline: true), .form)
        let signedIn = w.forSignedInUser()
        XCTAssertEqual(signedIn.effectiveAskContacts, .never)
        XCTAssertFalse(signedIn.effectiveConsent)
        XCTAssertEqual(w.effectiveAskContacts, .after)
        let r = config.runtime
        XCTAssertEqual(r.team.first?.short, "Анна")
        XCTAssertEqual(r.medianMinutes, 4.2)
        XCTAssertEqual(r.uploadMaxMb, 10)
        XCTAssertEqual(r.formFields.map(\.id), ["f1"])
        XCTAssertEqual(r.formFields.first?.type, .number)
        XCTAssertEqual(r.callMode, "queue")
        XCTAssertTrue(r.callModeKnown)
        XCTAssertFalse(r.schedule.online)
        XCTAssertEqual(r.schedule.answerAt, "завтра с 9:00")
        XCTAssertEqual(r.schedule.week.first?.hours, "09:00–18:00")
        XCTAssertTrue(config.available(.help))
        XCTAssertTrue(config.available(.contacts))
    }

    func testConfigWithoutRuntimeFallsBack() throws {
        let config = try DeskusConfig(json: json(#"{"widgetId": "w1", "widget": {"home": {"kb": false}, "contacts": {}}}"#), host: host)
        XCTAssertEqual(config.brandName, "Поддержка")
        XCTAssertTrue(config.runtime.schedule.online, "без графика — «в сети»")
        XCTAssertEqual(config.runtime.uploadMaxMb, 20)
        XCTAssertFalse(config.runtime.callModeKnown)
        XCTAssertEqual(config.serverPalettes, .default)
        XCTAssertEqual(config.realtimeURL, host)
        XCTAssertFalse(config.available(.help))
        XCTAssertFalse(config.available(.contacts))
        XCTAssertTrue(config.available(.home))
        XCTAssertThrowsError(try DeskusConfig(json: [:], host: host))
    }

    func testKnowledgeBaseAndArticle() {
        let kb = DeskusKnowledgeBase(json: json("""
        {"published": true, "sections": [{"id": "s1", "title": "Доставка", "description": "Сроки", "icon": "package", "count": 2}],
         "articles": [{"id": "a1", "title": "Сроки доставки", "summary": "Когда привезут", "sectionId": "s1", "updatedAt": null, "minutes": 3}],
         "popular": ["a1"], "aiAnswers": true}
        """))
        XCTAssertTrue(kb.published)
        XCTAssertEqual(kb.sections.first?.count, 2)
        XCTAssertEqual(kb.articles.first?.minutes, 3)
        XCTAssertEqual(kb.popular, ["a1"])
        XCTAssertTrue(kb.aiAnswers)

        let article = DeskusArticle(json: json("""
        {"id": "a1", "title": "Сроки", "summary": "", "sectionId": "s1", "sectionTitle": "Доставка", "updatedAt": "2026-12-01T00:00:00Z", "minutes": 2,
         "blocks": [{"type": "rich_text", "data": {"html": "<p>Привозим за <b>2 дня</b></p>"}},
                    {"type": "image", "data": {"url": "/kb/map.png", "caption": "Карта \\"зон\\""}},
                    {"type": "button", "data": {"label": "Трекинг", "href": "https://zerno.example/track"}},
                    {"type": "video_embed", "data": {"embedUrl": "https://video.example/e/1"}},
                    {"type": "unknown", "data": {}}]}
        """), base: host)
        XCTAssertEqual(article?.blocks.count, 4)
        XCTAssertEqual(article?.blocks.first, .richText(html: "<p>Привозим за <b>2 дня</b></p>"))
        let html = article?.bodyHTML ?? ""
        XCTAssertTrue(html.contains("<p>Привозим за <b>2 дня</b></p>"))
        XCTAssertTrue(html.contains("src=\"https://app.deskus.ru/kb/map.png\""))
        XCTAssertTrue(html.contains("Карта &quot;зон&quot;"), "подпись экранируется")
        XCTAssertTrue(html.contains("class=\"button\" href=\"https://zerno.example/track\""))
        XCTAssertTrue(html.contains("<iframe src=\"https://video.example/e/1\""))
    }

    func testUploadAttachment() {
        let attachment = DeskusAttachment(uploadJSON: json("""
        {"file": {"name": "фото.jpg", "size": 204800, "sizeLabel": "200 КБ", "type": "image/jpeg", "kind": "image",
                  "url": "storage://chat/companies/c/widgets/w/x.jpg", "previewUrl": "/api/widgets/w/attachment?s=1"}}
        """), base: host)
        XCTAssertEqual(attachment?.kind, .image)
        XCTAssertEqual(attachment?.ref, "storage://chat/companies/c/widgets/w/x.jpg")
        XCTAssertEqual(attachment?.size, "200 КБ")
        XCTAssertEqual(attachment?.url?.absoluteString, "https://app.deskus.ru/api/widgets/w/attachment?s=1")
        let outgoing = attachment?.outgoing ?? [:]
        XCTAssertEqual(outgoing["url"] as? String, "storage://chat/companies/c/widgets/w/x.jpg")
        XCTAssertEqual(outgoing["size"] as? Int, 204800)
        XCTAssertEqual(outgoing["type"] as? String, "image/jpeg")
        XCTAssertNil(DeskusAttachment(uploadJSON: [:], base: host))
    }

    func testConsentBody() {
        let early = Date(timeIntervalSince1970: 1_800_000_000)
        let late = early.addingTimeInterval(5)
        let body = DeskusConsent(policyAcceptedAt: early, personalDataAcceptedAt: late).body
        XCTAssertEqual(body["accepted"] as? Bool, true)
        XCTAssertEqual((body["policy"] as? [String: Any])?["accepted"] as? Bool, true)
        XCTAssertEqual(body["accepted_at"] as? String, J.iso(late), "«отмечены обе» — когда отметили вторую")
    }

    func testFormats() {
        XCTAssertEqual(DeskusFormat.replyDuration(1), "за минуту")
        XCTAssertEqual(DeskusFormat.replyDuration(4.2), "за 5 минут")
        XCTAssertEqual(DeskusFormat.replyDuration(2), "за 2 минуты")
        XCTAssertEqual(DeskusFormat.replyDuration(90), "в течение часа")
        XCTAssertNil(DeskusFormat.replyDuration(nil))
        XCTAssertEqual(DeskusFormat.promise(replyTime: "auto", median: 4.2, offline: false, answerAt: nil), "Обычно отвечаем за 5 минут")
        XCTAssertEqual(DeskusFormat.promise(replyTime: "auto", median: nil, offline: true, answerAt: "завтра с 9:00"), "Сейчас мы не на связи — ответим завтра с 9:00")
        XCTAssertEqual(DeskusFormat.operatorStatus(replyTime: "auto", median: 4.2), "В сети · отвечает за ~4 мин")
        XCTAssertEqual(DeskusFormat.teamLine([DeskusPerson(name: "Анна"), DeskusPerson(name: "Игорь"), DeskusPerson(name: "Олег")], label: "обычно отвечают за 5 минут"), "Анна, Игорь и ещё 1 · обычно отвечают за 5 минут")
        XCTAssertEqual(DeskusFormat.teamLine([], label: "отвечают в течение часа"), "Отвечают в течение часа")
        XCTAssertEqual(DeskusFormat.plural(21, "статья", "статьи", "статей"), "статья")
        XCTAssertEqual(DeskusFormat.plural(12, "статья", "статьи", "статей"), "статей")
        XCTAssertEqual(DeskusFormat.plural(3, "статья", "статьи", "статей"), "статьи")
        XCTAssertEqual(DeskusFormat.fileSize(204800), "200 КБ")
    }

    func testMessengerLinks() {
        XCTAssertEqual(MessengerSession.messengerURL("telegram", "@zerno")?.absoluteString, "https://t.me/zerno")
        XCTAssertEqual(MessengerSession.messengerURL("whatsapp", "+7 (900) 000-00-00")?.absoluteString, "https://wa.me/79000000000")
        XCTAssertEqual(MessengerSession.messengerURL("viber", "+7 900 000 00 00")?.absoluteString, "viber://chat?number=%2B79000000000")
        XCTAssertEqual(MessengerSession.messengerURL("vk", "vk.com/zerno")?.absoluteString, "https://vk.com/zerno")
        XCTAssertEqual(MessengerSession.messengerURL("max", "https://max.ru/zerno")?.absoluteString, "https://max.ru/zerno")
        XCTAssertNil(MessengerSession.messengerURL("telegram", "  "))
    }

    func testHelpSearchLikeWidget() {
        let articles = [
            DeskusArticleSummary(id: "1", title: "Как вернуть деньги", summary: "Возврат за заказ", sectionId: nil, updatedAt: nil, minutes: 1),
            DeskusArticleSummary(id: "2", title: "Сроки доставки", summary: "Когда привезут зёрна", sectionId: nil, updatedAt: nil, minutes: 1),
        ]
        XCTAssertEqual(HelpSearch.match(articles, "как вернуть деньги").map(\.id), ["1"])
        XCTAssertEqual(HelpSearch.match(articles, "доставка зерна").map(\.id), ["2"], "ё и окончания не мешают")
        XCTAssertTrue(HelpSearch.match(articles, "как").isEmpty)
        XCTAssertTrue(HelpSearch.isQuestion("где мой заказ"))
        XCTAssertTrue(HelpSearch.isQuestion("доставка?"))
        XCTAssertFalse(HelpSearch.isQuestion("доставка"))
    }

    func testConsentFingerprintChangesWithTexts() {
        XCTAssertEqual(VisitorMemory.fingerprint("a", "b"), VisitorMemory.fingerprint("a", "b"))
        XCTAssertNotEqual(VisitorMemory.fingerprint("a", "b"), VisitorMemory.fingerprint("a", "c"))
        XCTAssertNotEqual(VisitorMemory.fingerprint("ab", ""), VisitorMemory.fingerprint("a", "b"))
    }
}
