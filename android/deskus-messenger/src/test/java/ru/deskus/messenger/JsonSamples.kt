package ru.deskus.messenger

import org.json.JSONObject

/** Ответы сервера для тестов — в формах /api/mobile/v1/config и публичного API виджета. */
object JsonSamples {
    fun config(): JSONObject = JSONObject(
        """
        {
          "widgetId": "6f1c2b9e-0000-4000-8000-000000000001",
          "appearance": {
            "mode": "sections",
            "sections": ["home", "messages", "help", "contacts"],
            "theme": "system",
            "colors": { "primary": null, "background": "#FAFAF5", "text": null, "darkBackground": null, "darkText": null }
          },
          "palettes": {
            "light": { "primary": "#2F5BEA", "background": "#FAFAF5", "text": "#1D2433", "onPrimary": "#FFFFFF", "primary2": "#6182ef",
                       "ink": "#2F5BEA", "canvas": "#f2f2f0", "bubble": "#ececeb", "border": "#e4e5e5", "muted": "#777c84", "subtle": "#a0a3a7" },
            "dark":  { "primary": "#2F5BEA", "background": "#16181D", "text": "#E8EAF0", "onPrimary": "#FFFFFF", "primary2": "#6182ef",
                       "ink": "#2F5BEA", "canvas": "#1d1f24", "bubble": "#22242a", "border": "#2c2f35", "muted": "#9a9da4", "subtle": "#73767c" }
          },
          "realtimeUrl": "http://10.0.2.2:3002",
          "widget": {
            "id": "6f1c2b9e-0000-4000-8000-000000000001",
            "brandName": "",
            "logoText": null,
            "logoUrl": null,
            "branding": true,
            "colors": { "primary": "#2F5BEA", "accent": "#2F5BEA", "background": "#FFFFFF", "text": "#1D2433", "launcher": "#2F5BEA" },
            "home": { "title": "Здравствуйте 👋", "subtitle": "Мы рядом", "kb": true, "contacts": true, "calls": false, "messengers": true,
                      "messengersPlacement": "inside", "team": true, "teamSource": "all", "teamId": null, "teamUserIds": [], "replyTime": "auto" },
            "contacts": { "phone": "+7 900 000-00-00", "email": "help@zerno.test", "address": "", "telegram": "@zerno", "whatsapp": "",
                          "vk": "", "instagram": "", "max": "", "viber": "", "avito": "" },
            "dialog": { "greeting": "Здравствуйте! Я {name}.", "greetingShort": "", "askContacts": "after",
                        "fields": { "name": true, "email": true, "phone": false }, "formTitle": "", "formText": "",
                        "consent": true, "policyText": "Политика", "consentText": "Согласие", "afterSend": "Спасибо, скоро ответим",
                        "rating": true, "ratingScale": "stars", "ratingTitle": "", "ratingText": "", "ratingThanks": "",
                        "csat": true, "ces": true, "cesQuestion": "Легко ли было?", "historyLimit": 3,
                        "onlineMode": "chat", "offlineMode": "message", "offlineText": "Ответим утром" }
          },
          "runtime": {
            "companyName": "Зерно",
            "companyLogo": null,
            "team": [ { "id": "u1", "name": "Анна Смирнова", "short": "Анна", "avatar": null, "online": true } ],
            "medianMinutes": 4.6,
            "intakeOpen": true,
            "gifsConfigured": false,
            "uploadMaxMb": 25,
            "uploadAccept": ".png,.jpg,.pdf",
            "formFields": [ { "id": "f1", "name": "Номер заказа", "type": "text", "options": [], "required": true } ],
            "callRecording": false,
            "scheduleState": { "online": false, "answerAt": "завтра с 9:00", "openAt": "завтра в 09:00", "openClock": "9:00",
                               "todayHours": null, "week": [ { "day": "Понедельник", "hours": "09:00–18:00", "today": true } ], "viewerTime": false },
            "scheduleChangesAt": "2026-12-06T06:00:00.000Z",
            "callMode": null,
            "viewer": null
          },
          "sections": ["home", "messages", "help", "contacts"]
        }
        """.trimIndent(),
    )

    fun thread(): JSONObject = JSONObject(
        """
        {
          "conversation": { "id": "s1", "status": "open", "closedBy": null, "rating": null,
                            "operator": { "name": "Анна Смирнова", "short": "Анна", "avatar": "/api/files/a.png" },
                            "readUpTo": "2026-12-05T10:01:00.000Z" },
          "messages": [
            { "id": "m1", "kind": "text", "from": "visitor", "text": "Здравствуйте", "attachments": [], "at": "2026-12-05T10:00:00.000Z" },
            { "id": "m2", "kind": "text", "from": "operator", "author": { "name": "Нейтрон", "short": "Нейтрон", "avatar": null }, "ai": true,
              "text": "**Добрый день!**", "quote": { "author": "Вы", "text": "Здравствуйте" },
              "attachments": [ { "kind": "image", "name": "фото.png", "size": "214 КБ", "url": "/api/storage/file?x=1" } ], "at": "2026-12-05T10:00:30.000Z" },
            { "id": "m3", "kind": "text", "from": "visitor", "text": "Спасибо", "attachments": [], "at": "2026-12-05T10:02:00.000Z", "reaction": "👍" },
            { "id": "e1", "kind": "event", "event": "closed", "text": "Разговор завершён", "attachments": [], "at": "2026-12-05T10:03:00.000Z" }
          ],
          "serverNow": "2026-12-05T10:05:00.000Z"
        }
        """.trimIndent(),
    )
}
