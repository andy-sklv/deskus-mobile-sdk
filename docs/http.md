# HTTP API окна чата — «свой чат»

Нативное окно SDK — экраны поверх обычного HTTP API Дескуса. Если готовые экраны не
подходят, нарисуйте свои и ходите в те же адреса: слоем данных `Deskus.chat` /
`DeskusChat` или напрямую, по этому описанию.

Всё ниже — запросы к хосту кабинета (`https://app.deskus.ru` или ваш), ответы — JSON.

## Заголовки и сессия

| Заголовок | Когда | Значение |
|---|---|---|
| `X-Deskus-App-Key` | вход | ключ приложения `dma_…` из «Настройки → Каналы → Мобильные приложения» |
| `X-Deskus-SDK` | всегда | клиент и версия, например `DeskusMessenger/1.1.0 iOS` — для журнала |
| `Authorization` | всё после входа | `Bearer mob1.…` — сессия из ответа входа |
| `Content-Type` | тело | `application/json`, у загрузки файла — `multipart/form-data` |

Сессия живёт 30 дней и привязана к установке. Храните её в Keychain или зашифрованном
хранилище. Выход, смена пользователя или нового ключа подписи токенов в кабинете делают
прежние сессии недействительными.

`Authorization: Bearer mob1.…` — только для нативных клиентов. Из браузера (WebView, веб)
с этим заголовком в API виджета не ходите: веб-окно получает ту же сессию кукой.

## Ошибки

API приложения (`/api/mobile/v1/…`): `{ "error": "текст для человека", "code": "…" }`.
API виджета (`/api/widgets/…`): `{ "error": "код", "message": "текст", … }`, а отказ по
сессии — ещё и с полем `code`, как у API приложения.

| Код | HTTP | Что делать |
|---|---|---|
| `session_expired` | 401 | войти заново (`POST /api/mobile/v1/session`) и повторить запрос |
| `token_rejected` | 401 | токен пользователя от вашего сервера не подошёл, `reason` — почему |
| `identity_required` | 401 | писать могут только вошедшие пользователи |
| `app_unavailable` | 404 | приложение выключено, у него нет виджета или лицензия закончилась — спрятать чат |
| `widget_mismatch` | 403 | виджет приложения сменили в кабинете — перечитать `config` |
| `blocked` | 403 | пользователю чат недоступен |
| `rate_limited` / 429 | 429 | подождать `Retry-After` секунд |
| `server_error` | 500 | сбой на сервере — повторить позже, входить заново не нужно |

## Вход, выход, пуши

`POST /api/mobile/v1/session` — с `X-Deskus-App-Key`, без `Authorization`.

```json
{
  "installId": "ios-1f2e3d4c-5b6a-4789-8abc-def012345678",
  "platform": "ios",
  "userToken": "eyJ… (необязательно: токен пользователя от вашего сервера)",
  "device": { "model": "iPhone 16", "os": "iOS 27.1", "appVersion": "3.4.0", "sdkVersion": "1.1.0", "locale": "ru_RU" }
}
```

Ответ: `{ "session": "mob1.…", "expiresAt": "2027-01-04T10:00:00.000Z", "user": { "name": "…", "email": "…" } | null, "unread": 2 }`.

| Адрес | Тело | Ответ |
|---|---|---|
| `POST /api/mobile/v1/logout` | — | `{ "ok": true }` — установка снова анонимная |
| `POST /api/mobile/v1/push-token` | `{ "token": "…", "apnsEnv": "sandbox" \| "production" }`; пустой `token` — пуши не нужны | `{ "ok": true }` |
| `GET /api/mobile/v1/unread` | — | `{ "unread": 2 }` |

## Настройки окна

`GET /api/mobile/v1/config?tz=Europe/Moscow`

`tz` — пояс устройства (IANA): часы работы и «ответим завтра с 9:00» — по нему. Без `tz`
или с неверным — по поясу графика компании.

```json
{
  "widgetId": "0b7c1e1a-3f7e-4a43-9a0e-5d1c9b6e7f10",
  "appearance": {
    "mode": "sections",
    "sections": ["home", "messages", "help", "contacts"],
    "theme": "system",
    "colors": { "primary": null, "background": null, "text": null, "darkBackground": null, "darkText": null }
  },
  "palettes": {
    "light": { "primary": "#0F766E", "background": "#FFFFFF", "text": "#1D2433", "onPrimary": "#FFFFFF", "primary2": "#499791", "ink": "#0F766E", "canvas": "#f7f7f8", "bubble": "#f1f2f3", "border": "#e8e9eb", "muted": "#777c85", "subtle": "#a0a3a9" },
    "dark": { "primary": "#0F766E", "background": "#16181D", "text": "#E8EAF0", "onPrimary": "#FFFFFF", "primary2": "#499791", "ink": "#0F766E", "canvas": "#1d1f24", "bubble": "#23252a", "border": "#2b2d32", "muted": "#94969c", "subtle": "#6e7076" }
  },
  "realtimeUrl": "https://app.deskus.ru",
  "widget": {
    "id": "0b7c1e1a-3f7e-4a43-9a0e-5d1c9b6e7f10",
    "brandName": "Зерно",
    "colors": { "primary": "#0F766E", "accent": "#0F766E", "background": "#FFFFFF", "text": "#1D2433", "launcher": "#0F766E" },
    "home": { "title": "Здравствуйте 👋", "subtitle": "Чем можем помочь?", "kb": true, "contacts": true, "calls": true, "team": true, "replyTime": "auto", "…": "…" },
    "contacts": { "phone": "+7 495 120-40-50", "email": "", "address": "", "telegram": "zerno_coffee", "whatsapp": "", "vk": "", "instagram": "", "max": "", "viber": "", "avito": "" },
    "dialog": { "greeting": "Здравствуйте! Чем помочь?", "askContacts": "after", "fields": { "name": true, "email": true, "phone": false }, "consent": false, "rating": true, "ratingScale": "emoji", "historyLimit": 3, "onlineMode": "chat", "offlineMode": "message", "…": "…" },
    "calls": { "nobody": "chat", "busy": "queue", "…": "…" },
    "…": "…"
  },
  "runtime": {
    "companyName": "Зерно",
    "companyLogo": null,
    "team": [{ "id": "…", "name": "Анна Кравец", "short": "Анна", "avatar": null, "online": true }],
    "medianMinutes": 7,
    "intakeOpen": true,
    "gifsConfigured": true,
    "uploadMaxMb": 10,
    "uploadAccept": ".jpg,.png,.pdf",
    "formFields": [],
    "callRecording": false,
    "scheduleState": {
      "online": true, "answerAt": null, "openAt": null, "openClock": null,
      "todayHours": "13:00–22:00",
      "week": [{ "day": "Понедельник", "hours": "13:00 – 22:00", "today": true }, "…"],
      "viewerTime": true
    },
    "scheduleChangesAt": "2026-12-07T15:00:00.000Z",
    "callMode": "call",
    "viewer": { "name": "Дарья Ветрова", "email": "daria@zerno.example", "phone": null }
  },
  "sections": ["home", "messages", "help", "contacts"]
}
```

- `appearance` — вид окна из кабинета, всегда полный. Заданное в коде приложения
  (`DeskusAppearance`) главнее.
- `palettes` — готовые цвета обеих тем: свои цвета приложения поверх цветов виджета.
  Свои сообщения — пузырь `primary`, текст `onPrimary`; ответы поддержки — пузырь
  `bubble`, текст `text`. Цвета в шестнадцатеричном виде, регистр букв любой.
- `widget` — настройки виджета приложения: приветствие, форма контактов, согласие,
  оценка, режимы «в сети / не в сети», звонки, контакты.
- `runtime.scheduleState` — открыто ли сейчас и часы на неделю. `scheduleChangesAt` —
  когда «открыто / закрыто» сменится само: тогда перечитайте `config`.
- `runtime.callMode` — что делает кнопка «Позвонить»: `call`, `queue` (все заняты, можно
  подождать), `callback` («Перезвоните мне»), `null` — кнопки нет.
- `runtime.viewer` — вошедший пользователь: форму контактов и галочку согласия ему не
  показывайте, контакты знает ваш сервер. `null` — анонимная установка.
- `sections` — вкладки окна по порядку: из `appearance.sections` убраны те, которых у
  виджета нет («Помощь» без базы знаний, «Контакты» без единого контакта). `mode: "chat"` —
  пустой список, окно без вкладок.

## Разговоры

Публичное API виджета, `{widgetId}` — из `config`. Ключ посетителя (`visitor_id`) не
нужен: его строит сервер по сессии — у анонимной установки свой, у вошедшего
пользователя общий на все его устройства. Видны только свои разговоры.

### Список

`GET /api/widgets/{widgetId}/conversations`

```json
{
  "conversations": [{
    "id": "3c9a1f0e-1b2c-4d3e-8f40-5a6b7c8d9e0f",
    "status": "open",
    "operator": { "name": "Анна Кравец", "short": "Анна", "avatar": null },
    "title": "Доставка зерна",
    "preview": { "from": "operator", "author": "Анна", "text": "Отправили сегодня" },
    "updatedAt": "2026-12-05T10:00:00.000Z",
    "unread": 1,
    "rating": null
  }],
  "limit": 3
}
```

### Лента разговора

`GET /api/widgets/{widgetId}/messages?v=2&session_id={id}[&since=ISO]`

```json
{
  "conversation": {
    "id": "3c9a1f0e-…", "status": "open", "closedBy": null,
    "rating": null, "operator": { "name": "Анна Кравец", "short": "Анна", "avatar": null },
    "readUpTo": "2026-12-05T10:00:05.000Z"
  },
  "messages": [{
    "id": "…", "kind": "text", "from": "operator",
    "author": { "name": "Анна Кравец", "short": "Анна", "avatar": null }, "ai": false,
    "text": "Отправили сегодня", "quote": null,
    "attachments": [{ "kind": "image", "name": "чек.png", "size": "214 КБ", "url": "/api/storage/file?…" }],
    "at": "2026-12-05T10:00:00.000Z", "edited": false, "reaction": null
  }],
  "serverNow": "2026-12-05T10:00:06.000Z"
}
```

- `v=2` обязателен.
- Дозагрузка — `since` = прошлый `serverNow` минус 3 секунды. Сливайте по `id`: новое —
  по времени, исправленное — на место, `deleted: true` — убрать.
- `kind: "event"` — строка события («Разговор завершён»), `event`: `assigned`, `closed`,
  `visitor_closed`, `reopened`.
- «Прочитано» у своих сообщений — `at` не позже `readUpTo`.
- `ai: true` — ответ ИИ-помощника, рядом с именем метка «ИИ».
- Адреса файлов относительные — к хосту кабинета, ссылки подписаны и живут недолго:
  перечитайте ленту, если файл не открылся.

### Отправка

`POST /api/widgets/{widgetId}/messages`

```json
{
  "session_id": "3c9a1f0e-… (нет — новый разговор)",
  "message": "Здравствуйте! Где мой заказ?",
  "attachments": [{ "url": "/api/storage/file?…", "name": "чек.png", "size": 219136, "type": "image/png" }],
  "reply_to": { "message_id": "…", "text": "Отправили сегодня" },
  "name": "Дарья", "email": "daria@zerno.example", "phone": "+7 916 000-00-00",
  "fields": { "<id поля>": "значение" },
  "consent": { "policy": { "accepted": true, "accepted_at": "ISO" }, "personal_data": { "accepted": true, "accepted_at": "ISO" }, "accepted": true, "accepted_at": "ISO" },
  "client_context": { "language": "ru-RU", "timezone": "Europe/Moscow", "os": "iOS 27.1" }
}
```

Ответ: `{ "ok": true, "session_id": "…", "created": true, "message": { "id": "…", "at": "ISO" } }`.
`created: true` — начат новый разговор: покажите `widget.dialog.afterSend` (или
`offlineText`, если не в сети) и, если `askContacts: "after"` и контактов нет, — форму.

- Контакты и `fields` — только у анонимной установки и только когда их спрашивает виджет
  (`widget.dialog.askContacts`, `fields`, `runtime.formFields`).
- `consent` — когда `widget.dialog.consent: true` и пользователь не вошёл; тексты — в
  `widget.dialog.policyText` и `consentText`. Нет согласия — `400 consent_required`.
- `409 conversation_closed` — разговор завершён: отправьте то же сообщение без
  `session_id`, начнётся новый.
- `400 invalid_contacts` — `fields` с текстами ошибок по полям.

### Остальное в разговоре

| Адрес | Тело | Ответ |
|---|---|---|
| `POST …/read` | `{ "session_id" }` — разговор на экране | `{ "ok": true, "read": 1 }` |
| `POST …/typing` | `{ "session_id", "active": true \| false }` — пишет ли пользователь; повтор того же — не чаще раза в 2,5 секунды | `{ "success": true }` |
| `POST …/close` | `{ "session_id" }` — «Завершить разговор» | `{ "ok": true }` |
| `POST …/rating` | `{ "session_id", "score": 1–5, "effort_score": 1–7, "comment" }` — после закрытия | `{ "success": true }`; 409 — уже оценён или не закрыт |
| `POST …/contacts` | `{ "session_id", "name", "email", "phone", "fields", "consent" }` | `{ "ok": true, "stored": true }` |
| `POST …/upload` | `multipart/form-data`, поле `file` | `{ "file": { "name", "size", "sizeLabel", "type", "kind", "url", "previewUrl" } }` |

`…` — `/api/widgets/{widgetId}`. `contacts` — для начатого разговора; до первого
сообщения контакты уходят в его теле. Что спрашивать в оценке, — `widget.dialog.csat`, `ces`,
`cesQuestion`, `ratingScale`. Загруженный файл уходит в сообщение полем `attachments`
с `url` из ответа загрузки; `previewUrl` — для показа до отправки. Размер и типы — в
`runtime.uploadMaxMb` и `uploadAccept`.

### Разговор по пушу

`GET /api/mobile/v1/conversation?ticket=T-1042` → `{ "sessionId": "3c9a1f0e-…" }` или
`{ "sessionId": null }` — номер не из разговоров этого пользователя. Номер обращения
приходит в пуше: `deskus.ticket` (APNs) или `deskus_ticket` (FCM).

## Помощь (база знаний)

| Адрес | Ответ |
|---|---|
| `GET …/knowledge-base` | `{ "published", "base": { "name" }, "sections": [{ "id", "title", "description", "icon", "count" }], "articles": [{ "id", "title", "summary", "sectionId", "updatedAt", "minutes" }], "popular": ["<id статьи>"], "aiAnswers" }` |
| `GET …/knowledge-base?q=доставка` | то же, статьи — найденные по заголовку и описанию |
| `GET …/knowledge-base?article={id}` | `{ "article": { "id", "title", "summary", "sectionId", "sectionTitle", "updatedAt", "minutes", "blocks": [{ "type", "data" }] } }` |
| `POST …/knowledge-base/view` | `{ "article_id" }` — статью открыли |
| `POST …/knowledge-base/feedback` | `{ "article_id", "value": "up" \| "down" }` — «Статья помогла?», одна оценка на пользователя |
| `POST …/knowledge-base/answer` | `{ "q": "вопрос" }` → `{ "status": "answered", "text", "sources": [{ "articleId", "title", "heading", "href"? }] }` или `{ "status": "no_answer" }` |

`published: false` — базы нет, вкладку «Помощь» не показывать. `aiAnswers: true` — над
результатами поиска можно показать ответ ИИ (`answer`). Блоки статьи: `rich_text`
(`data.html` — уже очищенный HTML), `image` и `gif` (`url`, `caption`), `video_embed`
(`url`, `embedUrl`), `button` (`label`, `href`); незнакомый тип пропускайте.

## Команда и звонок

- `GET …/team` → `{ "people": [{ "id", "name", "short", "avatar", "online" }], "medianMinutes" }` —
  кто на смене; обновляйте раз в несколько минут, пока окно открыто.
- `GET …/call-availability` → `{ "status", "action": "call" | "queue" | "callback" | "chat" | "hide", "recording" }` —
  состояние линии сейчас; пока окно открыто, раз в 30 секунд.
- Звонок — веб-окном: откройте в WebView `GET /api/mobile/v1/messenger?view=call` с тем же
  `Authorization`. Сервер поставит куку сессии и откроет окно виджета сразу на экране
  звонка: согласие на запись, «Позвонить», «Перезвоните мне». Звонки у виджета выключены —
  окно откроется на главной. Без `view` — обычное веб-окно, `?ticket=T-1042` — сразу
  разговор этого обращения.

## Живые события

socket.io (Engine.IO v4) на `realtimeUrl`, путь `/socket.io/`, транспорт WebSocket — по
одному сокету на открытый разговор:

```
wss://app.deskus.ru/socket.io/?EIO=4&transport=websocket
← 0{"sid":"…","pingInterval":25000,"pingTimeout":20000,…}      открыто
→ 40{"widgetId":"0b7c1e1a-…","sessionId":"3c9a1f0e-…"}          подключиться с авторизацией
← 40{"sid":"…"}                                                  подключено
← 42["ready",{"ok":true,"mode":"widget"}]
← 2   → 3                                                        пинг — понг
← 42["message.created",{…}]                                      событие
← 44{"message":"Unauthorized"}                                   разговора нет — сокет не нужен
← 41                                                             разрыв
```

| Событие | Что делать |
|---|---|
| `ready`, `message.created`, `ticket.closed`, `ticket.opened`, `ticket.updated`, `ticket.delayed`, `rating.submitted` | перечитать ленту (`since`) и список разговоров |
| `message.reaction` `{ "id", "reaction" }` | поставить или снять (`null`) значок у своего сообщения |
| `operator.typing` `{ "active", "author": { "name", "ai", "avatar" } \| null, "hold_ms" }` | «печатает»; гаснет через `hold_ms` (до 2 минут) или через 3,5 с тишины |

Сокет только для начатого разговора (с `session_id`). Без сокета — опрос: разговор на
экране — каждые 5 секунд, иначе — раз в 20–60 секунд. Переподключение — с паузой от
0,5 до 5 секунд.
