import Foundation

// Данные чата поддержки для своего окна (`Deskus.chat`) и для нативных экранов SDK.
// Формы — как у публичного API виджета Дескуса (/api/widgets/{id}/…).

typealias JSON = [String: Any]

enum J {
    /// Флажок JSON, а не число: `NSNumber(1) is Bool` в Swift — тоже true.
    static func isBool(_ value: Any?) -> Bool {
        guard let n = value as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    static func str(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber, !isBool(n) { return n.stringValue }
        return nil
    }

    static func string(_ value: Any?, _ fallback: String = "") -> String { str(value) ?? fallback }

    static func bool(_ value: Any?, _ fallback: Bool = false) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return fallback
    }

    static func int(_ value: Any?) -> Int? {
        if isBool(value) { return nil }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if isBool(value) { return nil }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func dict(_ value: Any?) -> JSON? { value as? JSON }

    static func array(_ value: Any?) -> [JSON] { (value as? [Any])?.compactMap { $0 as? JSON } ?? [] }

    static func strings(_ value: Any?) -> [String] { (value as? [Any])?.compactMap { $0 as? String } ?? [] }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ value: Any?) -> Date? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        return isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }

    static func iso(_ date: Date) -> String { isoFractional.string(from: date) }

    /// Адрес из ответа: абсолютный как есть, «/путь» — от хоста кабинета.
    static func url(_ value: Any?, base: URL?) -> URL? {
        guard let s = str(value)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("//") { return nil }
        if s.hasPrefix("/"), let base { return URL(string: s, relativeTo: base)?.absoluteURL }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }
}

// MARK: - Люди и вложения

/// Сотрудник поддержки (или помощник Нейтрона).
public struct DeskusPerson: Equatable, Sendable {
    public let id: String?
    /// «Анна Смирнова»
    public let name: String
    /// «Анна» — для строк вида «Анна · 13:56».
    public let short: String
    public let avatar: URL?
    /// На смене и свободен; nil — неизвестно.
    public let online: Bool?

    public init(id: String? = nil, name: String, short: String? = nil, avatar: URL? = nil, online: Bool? = nil) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id
        self.name = clean.isEmpty ? "Оператор" : clean
        let first = self.name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? self.name
        self.short = (short?.isEmpty == false ? short : nil) ?? first
        self.avatar = avatar
        self.online = online
    }

    init?(json: JSON?, base: URL?) {
        guard let json else { return nil }
        self.init(id: J.str(json["id"]), name: J.string(json["name"]), short: J.str(json["short"]), avatar: J.url(json["avatar"], base: base), online: json["online"] is NSNull ? nil : (json["online"] as? Bool))
    }

    /// Две буквы для круга без фото.
    var initials: String {
        let parts = name.split(whereSeparator: \.isWhitespace)
        if parts.isEmpty { return "?" }
        if parts.count == 1 { return String(parts[0].prefix(2)).uppercased() }
        return (String(parts[0].prefix(1)) + String(parts[1].prefix(1))).uppercased()
    }
}

/// Вложение сообщения.
public struct DeskusAttachment: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case image
        case file
        case gif
    }

    public let kind: Kind
    public let name: String
    /// «214 КБ» — если известен.
    public let size: String?
    /// Адрес для показа и скачивания (подписанная ссылка).
    public let url: URL?
    /// Постоянный адрес файла в хранилище — уходит на сервер при отправке (есть у загруженных через `upload`).
    public let ref: String?
    public let bytes: Int?
    public let mimeType: String?

    public init(kind: Kind, name: String, size: String? = nil, url: URL? = nil, ref: String? = nil, bytes: Int? = nil, mimeType: String? = nil) {
        self.kind = kind
        self.name = name
        self.size = size
        self.url = url
        self.ref = ref
        self.bytes = bytes
        self.mimeType = mimeType
    }

    init(json: JSON, base: URL?) {
        kind = Kind(rawValue: J.string(json["kind"])) ?? .file
        name = J.string(json["name"], "Файл")
        size = J.str(json["size"])
        url = J.url(json["url"], base: base)
        ref = nil
        bytes = nil
        mimeType = nil
    }

    /// Ответ POST /upload: `{ file: { name, size, sizeLabel, type, kind, url, previewUrl } }`.
    init?(uploadJSON json: JSON, base: URL?) {
        guard let file = J.dict(json["file"]), let ref = J.str(file["url"]) else { return nil }
        kind = Kind(rawValue: J.string(file["kind"])) ?? .file
        name = J.string(file["name"], "Файл")
        bytes = J.int(file["size"])
        size = J.str(file["sizeLabel"]) ?? bytes.map(DeskusFormat.fileSize)
        url = J.url(file["previewUrl"], base: base)
        self.ref = ref
        mimeType = J.str(file["type"])
    }

    /// Как вложение уходит в POST /messages.
    var outgoing: JSON {
        var out: JSON = ["url": ref ?? url?.absoluteString ?? "", "name": name]
        out["size"] = bytes ?? NSNull()
        out["type"] = mimeType ?? NSNull()
        return out
    }
}

/// Цитата: на какое сообщение отвечали.
public struct DeskusQuote: Equatable, Sendable {
    public let author: String
    public let text: String

    public init(author: String, text: String) {
        self.author = author
        self.text = text
    }
}

// MARK: - Сообщения и разговоры

/// Сообщение в разговоре или событие («назначен», «закрыт»).
public struct DeskusMessage: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        case text
        case event
    }

    public enum Sender: String, Sendable {
        /// Пользователь приложения.
        case visitor
        /// Поддержка.
        case `operator`
    }

    public enum EventKind: String, Sendable {
        case assigned
        case closed
        case visitorClosed = "visitor_closed"
        case reopened
    }

    public let id: String
    public let kind: Kind
    /// Для `text`: кто написал.
    public let from: Sender?
    public let author: DeskusPerson?
    /// Ответ помощника Нейтрона: метка «ИИ».
    public let isAI: Bool
    public let text: String
    public let quote: DeskusQuote?
    public let attachments: [DeskusAttachment]
    public let at: Date
    public let edited: Bool
    /// Сообщение удалено (приходит только в догрузке `since`).
    public let deleted: Bool
    /// Реакция поддержки на сообщение пользователя (👍) — значком у пузыря.
    public var reaction: String?
    public let event: EventKind?

    public init(id: String, kind: Kind, from: Sender?, author: DeskusPerson? = nil, isAI: Bool = false, text: String, quote: DeskusQuote? = nil, attachments: [DeskusAttachment] = [], at: Date, edited: Bool = false, deleted: Bool = false, reaction: String? = nil, event: EventKind? = nil) {
        self.id = id
        self.kind = kind
        self.from = from
        self.author = author
        self.isAI = isAI
        self.text = text
        self.quote = quote
        self.attachments = attachments
        self.at = at
        self.edited = edited
        self.deleted = deleted
        self.reaction = reaction
        self.event = event
    }

    init?(json: JSON, base: URL?) {
        guard let id = J.str(json["id"]) else { return nil }
        self.id = id
        kind = J.string(json["kind"]) == "event" ? .event : .text
        from = Sender(rawValue: J.string(json["from"]))
        author = DeskusPerson(json: J.dict(json["author"]), base: base)
        isAI = J.bool(json["ai"])
        text = J.string(json["text"])
        if let q = J.dict(json["quote"]) {
            quote = DeskusQuote(author: J.string(q["author"]), text: J.string(q["text"]))
        } else {
            quote = nil
        }
        attachments = J.array(json["attachments"]).map { DeskusAttachment(json: $0, base: base) }
        at = J.date(json["at"]) ?? Date()
        edited = J.bool(json["edited"])
        deleted = J.bool(json["deleted"])
        let raw = J.str(json["reaction"])
        reaction = raw.flatMap { $0.isEmpty || $0.count > 16 ? nil : $0 }
        event = EventKind(rawValue: J.string(json["event"]))
    }
}

/// Оценка закрытого разговора.
public struct DeskusRating: Equatable, Sendable {
    /// 1–5
    public let score: Int?
    /// Лёгкость решения 1–7.
    public let effort: Int?
    public let comment: String?
}

/// Состояние разговора: открыт или закрыт, кто ведёт, докуда прочитано.
public struct DeskusConversationState: Equatable, Sendable {
    public let id: String
    public let isClosed: Bool
    /// Кто закрыл: `visitor` — сам пользователь, `staff` — поддержка.
    public let closedBy: String?
    public let rating: DeskusRating?
    public let `operator`: DeskusPerson?
    /// До какого момента сотрудники прочитали переписку — «Прочитано».
    public let readUpTo: Date?

    init?(json: JSON?, base: URL?) {
        guard let json, let id = J.str(json["id"]) else { return nil }
        self.id = id
        isClosed = J.string(json["status"]) == "closed"
        closedBy = J.str(json["closedBy"])
        if let r = J.dict(json["rating"]) {
            rating = DeskusRating(score: J.int(r["score"]), effort: J.int(r["effort"]), comment: J.str(r["comment"]))
        } else {
            rating = nil
        }
        self.operator = DeskusPerson(json: J.dict(json["operator"]), base: base)
        readUpTo = J.date(json["readUpTo"])
    }
}

/// Нить разговора: состояние и сообщения (целиком или догрузка после `since`).
public struct DeskusThread: Equatable, Sendable {
    /// nil — разговора ещё нет (ни одного сообщения).
    public let conversation: DeskusConversationState?
    public let messages: [DeskusMessage]
    /// Время сервера — от него считать следующий `since`.
    public let serverNow: Date?

    init(json: JSON, base: URL?) {
        conversation = DeskusConversationState(json: J.dict(json["conversation"]), base: base)
        messages = J.array(json["messages"]).compactMap { DeskusMessage(json: $0, base: base) }
        serverNow = J.date(json["serverNow"])
    }
}

/// Строка списка разговоров.
public struct DeskusConversation: Equatable, Identifiable, Sendable {
    public struct Preview: Equatable, Sendable {
        public let from: DeskusMessage.Sender
        public let author: String?
        public let text: String
    }

    public let id: String
    public let isClosed: Bool
    public let `operator`: DeskusPerson?
    public let title: String
    public let preview: Preview?
    public let updatedAt: Date?
    public let unread: Int
    public let rating: Int?

    init?(json: JSON, base: URL?) {
        guard let id = J.str(json["id"]) else { return nil }
        self.id = id
        isClosed = J.string(json["status"]) == "closed"
        self.operator = DeskusPerson(json: J.dict(json["operator"]), base: base)
        title = J.string(json["title"])
        if let p = J.dict(json["preview"]) {
            preview = Preview(from: DeskusMessage.Sender(rawValue: J.string(p["from"])) ?? .operator, author: J.str(p["author"]), text: J.string(p["text"]))
        } else {
            preview = nil
        }
        updatedAt = J.date(json["updatedAt"])
        unread = max(0, J.int(json["unread"]) ?? 0)
        rating = J.int(json["rating"])
    }

    /// «Вы: текст» или «Анна: текст», как в виджете.
    public var previewLine: String {
        guard let preview else { return title }
        if preview.from == .visitor { return "Вы: \(preview.text)" }
        return "\(preview.author ?? "Оператор"): \(preview.text)"
    }
}

/// Сообщение ушло: разговор (новый, если `created`) и id сообщения на сервере.
public struct DeskusSendResult: Equatable, Sendable {
    public let sessionId: String
    public let messageId: String
    public let at: Date
    /// Это первое сообщение — разговор только что создан.
    public let created: Bool
}

// MARK: - Помощь (база знаний)

public struct DeskusKnowledgeSection: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let description: String
    /// Ключ значка раздела (rocket, card, …).
    public let icon: String
    public let count: Int
}

public struct DeskusArticleSummary: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let sectionId: String?
    public let updatedAt: Date?
    /// Минут чтения.
    public let minutes: Int
}

/// База знаний виджета: разделы, статьи и популярные.
public struct DeskusKnowledgeBase: Equatable, Sendable {
    /// false — у компании нет опубликованной базы знаний.
    public let published: Bool
    public let sections: [DeskusKnowledgeSection]
    public let articles: [DeskusArticleSummary]
    /// Id популярных статей.
    public let popular: [String]
    /// Над поиском можно показать ответ Нейтрона (`askHelp`).
    public let aiAnswers: Bool

    init(json: JSON) {
        published = J.bool(json["published"], true)
        sections = J.array(json["sections"]).compactMap { s in
            guard let id = J.str(s["id"]) else { return nil }
            return DeskusKnowledgeSection(id: id, title: J.string(s["title"]), description: J.string(s["description"]), icon: J.string(s["icon"]), count: J.int(s["count"]) ?? 0)
        }
        articles = J.array(json["articles"]).compactMap(DeskusArticleSummary.init(json:))
        popular = J.strings(json["popular"])
        aiAnswers = J.bool(json["aiAnswers"])
    }
}

extension DeskusArticleSummary {
    init?(json: JSON) {
        guard let id = J.str(json["id"]) else { return nil }
        self.init(id: id, title: J.string(json["title"]), summary: J.string(json["summary"]), sectionId: J.str(json["sectionId"]), updatedAt: J.date(json["updatedAt"]), minutes: max(1, J.int(json["minutes"]) ?? 1))
    }
}

/// Статья целиком.
public struct DeskusArticle: Equatable, Identifiable, Sendable {
    /// Кусок статьи. Тело — HTML (`richText`), его можно показать в WKWebView.
    public enum Block: Equatable, Sendable {
        case richText(html: String)
        case image(url: URL, caption: String)
        case video(url: URL, title: String)
        case button(label: String, url: URL)
    }

    public let id: String
    public let title: String
    public let summary: String
    public let sectionId: String?
    public let sectionTitle: String?
    public let updatedAt: Date?
    public let minutes: Int
    public let blocks: [Block]

    init?(json: JSON?, base: URL?) {
        guard let json, let id = J.str(json["id"]) else { return nil }
        self.id = id
        title = J.string(json["title"])
        summary = J.string(json["summary"])
        sectionId = J.str(json["sectionId"])
        sectionTitle = J.str(json["sectionTitle"])
        updatedAt = J.date(json["updatedAt"])
        minutes = max(1, J.int(json["minutes"]) ?? 1)
        blocks = J.array(json["blocks"]).compactMap { block in
            let data = J.dict(block["data"]) ?? [:]
            switch J.string(block["type"]) {
            case "rich_text":
                let html = J.string(data["html"])
                return html.isEmpty ? nil : .richText(html: html)
            case "image", "gif":
                guard let url = J.url(data["url"], base: base) else { return nil }
                return .image(url: url, caption: J.string(data["caption"]))
            case "video_embed":
                guard let url = J.url(data["url"], base: base) ?? J.url(data["embedUrl"], base: base) else { return nil }
                return .video(url: url, title: J.string(data["title"], "Видео"))
            case "button":
                guard let url = J.url(data["href"], base: base) else { return nil }
                return .button(label: J.string(data["label"], "Открыть"), url: url)
            default:
                return nil
            }
        }
    }

    /// Тело статьи одним куском HTML (без заголовка): блоки по порядку.
    public var bodyHTML: String {
        blocks.map { block -> String in
            switch block {
            case .richText(let html):
                return "<div class=\"rich\">\(html)</div>"
            case .image(let url, let caption):
                return "<figure><img src=\"\(DeskusFormat.escapeHTML(url.absoluteString))\" alt=\"\(DeskusFormat.escapeHTML(caption))\" loading=\"lazy\">\(caption.isEmpty ? "" : "<figcaption>\(DeskusFormat.escapeHTML(caption))</figcaption>")</figure>"
            case .video(let url, let title):
                return "<div class=\"video\"><iframe src=\"\(DeskusFormat.escapeHTML(url.absoluteString))\" title=\"\(DeskusFormat.escapeHTML(title))\" allowfullscreen></iframe></div>"
            case .button(let label, let url):
                return "<p><a class=\"button\" href=\"\(DeskusFormat.escapeHTML(url.absoluteString))\">\(DeskusFormat.escapeHTML(label))</a></p>"
            }
        }.joined(separator: "\n")
    }
}

/// Ответ Нейтрона на вопрос в «Помощи»: текст и статьи, на которых он основан.
public struct DeskusHelpAnswer: Equatable, Sendable {
    public struct Source: Equatable, Sendable {
        public let articleId: String
        public let title: String
        public let heading: String?
        /// Статья открытой документации — открывается на её сайте.
        public let url: URL?
    }

    public let text: String
    public let sources: [Source]
}

// MARK: - Настройки виджета и окна

/// Как сейчас идёт разговор: живой чат, сообщение в нерабочее время, заявка, только мессенджеры или окно скрыто.
public enum DeskusChatMode: String, Sendable {
    case chat
    case message
    case form
    case messengers
    case hidden
}

/// Своё поле формы контактов («Поля и теги» → «Форма виджета»).
public struct DeskusFormField: Equatable, Identifiable, Sendable {
    public enum FieldType: String, Sendable {
        case text, number, list, date, checkbox
    }

    public let id: String
    public let name: String
    public let type: FieldType
    public let options: [String]
    public let required: Bool
}

/// Рабочее время: сейчас в сети или нет, когда ответят, часы на неделю.
public struct DeskusSchedule: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let day: String
        /// nil — выходной.
        public let hours: String?
        public let today: Bool
    }

    public let online: Bool
    /// «завтра с 9:00»
    public let answerAt: String?
    /// «завтра в 09:00»
    public let openAt: String?
    /// «09:00–18:00», «круглосуточно» или nil — сегодня выходной.
    public let todayHours: String?
    public let week: [Day]
    /// Часы переведены на время пользователя.
    public let viewerTime: Bool

    static let alwaysOnline = DeskusSchedule(online: true, answerAt: nil, openAt: nil, todayHours: nil, week: [], viewerTime: false)

    init(online: Bool, answerAt: String?, openAt: String?, todayHours: String?, week: [Day], viewerTime: Bool) {
        self.online = online
        self.answerAt = answerAt
        self.openAt = openAt
        self.todayHours = todayHours
        self.week = week
        self.viewerTime = viewerTime
    }

    init?(json: JSON?) {
        guard let json else { return nil }
        online = J.bool(json["online"], true)
        answerAt = J.str(json["answerAt"])
        openAt = J.str(json["openAt"])
        todayHours = J.str(json["todayHours"])
        week = J.array(json["week"]).map { Day(day: J.string($0["day"]), hours: J.str($0["hours"]), today: J.bool($0["today"])) }
        viewerTime = J.bool(json["viewerTime"])
    }
}

/// Настройки виджета приложения: тексты, разговор, контакты, справка, звонок.
public struct DeskusWidgetSettings: Equatable, Sendable {
    public enum AskContacts: String, Sendable { case before, after, never }

    public struct Contacts: Equatable, Sendable {
        public let phone: String
        public let email: String
        public let address: String
        public let telegram: String
        public let whatsapp: String
        public let vk: String
        public let instagram: String
        public let max: String
        public let viber: String
        public let avito: String

        var hasAny: Bool {
            [phone, email, address, telegram, whatsapp, vk, instagram, max, viber, avito].contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    /// Название в шапке; пусто — название компании.
    public let brandName: String
    public let logoText: String?
    public let logoUrl: URL?
    public let branding: Bool
    public let homeTitle: String
    public let homeSubtitle: String
    public let knowledgeBase: Bool
    public let contactsCard: Bool
    public let calls: Bool
    public let messengers: Bool
    /// Где кнопки мессенджеров: `inside` — сразу под «Позвонить».
    public let messengersPlacement: String
    public let team: Bool
    /// auto | minutes | hour | day | hidden
    public let replyTime: String
    public let contacts: Contacts
    /// Первое сообщение от поддержки ({name} — имя сотрудника).
    public let greeting: String
    public let askContacts: AskContacts
    public let askName: Bool
    public let askEmail: Bool
    public let askPhone: Bool
    public let formTitle: String
    public let formText: String
    /// Нужны галочки согласия по 152-ФЗ.
    public let consent: Bool
    public let policyText: String
    public let consentText: String
    public let policyLabel: String
    public let consentLabel: String
    /// Автоответ после первого сообщения.
    public let afterSend: String
    public let rating: Bool
    /// emoji | stars
    public let ratingScale: String
    public let ratingTitle: String
    public let ratingText: String
    public let ratingThanks: String
    public let askCsat: Bool
    public let askCes: Bool
    public let cesQuestion: String
    public let historyLimit: Int
    /// chat | form | messengers
    public let onlineMode: String
    /// message | form | messengers | hidden
    public let offlineMode: String
    /// Текст нерабочего времени.
    public let offlineText: String
    /// Что делать, если звонок никто не взял: hide — ничего не предлагать.
    public let callNobody: String

    init(json: JSON, base: URL?) {
        let home = J.dict(json["home"]) ?? [:]
        let dialog = J.dict(json["dialog"]) ?? [:]
        let c = J.dict(json["contacts"]) ?? [:]
        let fields = J.dict(dialog["fields"]) ?? [:]
        let calls = J.dict(json["calls"]) ?? [:]
        brandName = J.string(json["brandName"]).trimmingCharacters(in: .whitespacesAndNewlines)
        logoText = J.str(json["logoText"]).flatMap { $0.isEmpty ? nil : $0 }
        logoUrl = J.url(json["logoUrl"], base: base)
        branding = J.bool(json["branding"], true)
        homeTitle = J.string(home["title"])
        homeSubtitle = J.string(home["subtitle"])
        knowledgeBase = J.bool(home["kb"])
        contactsCard = J.bool(home["contacts"])
        self.calls = J.bool(home["calls"])
        messengers = J.bool(home["messengers"])
        messengersPlacement = J.string(home["messengersPlacement"], "launcher")
        team = J.bool(home["team"])
        replyTime = J.string(home["replyTime"], "auto")
        contacts = Contacts(
            phone: J.string(c["phone"]), email: J.string(c["email"]), address: J.string(c["address"]),
            telegram: J.string(c["telegram"]), whatsapp: J.string(c["whatsapp"]), vk: J.string(c["vk"]),
            instagram: J.string(c["instagram"]), max: J.string(c["max"]), viber: J.string(c["viber"]), avito: J.string(c["avito"])
        )
        greeting = J.string(dialog["greeting"])
        askContacts = AskContacts(rawValue: J.string(dialog["askContacts"])) ?? .before
        askName = J.bool(fields["name"], true)
        askEmail = J.bool(fields["email"], true)
        askPhone = J.bool(fields["phone"])
        formTitle = J.string(dialog["formTitle"])
        formText = J.string(dialog["formText"])
        consent = J.bool(dialog["consent"])
        policyText = J.string(dialog["policyText"])
        consentText = J.string(dialog["consentText"])
        policyLabel = J.str(dialog["policyLabel"]).flatMap { $0.isEmpty ? nil : $0 } ?? "Я ознакомлен (-на) с [Политикой обработки персональных данных](policy)"
        consentLabel = J.str(dialog["consentLabel"]).flatMap { $0.isEmpty ? nil : $0 } ?? "Я даю [согласие на обработку персональных данных](consent)"
        afterSend = J.string(dialog["afterSend"])
        rating = J.bool(dialog["rating"], true)
        ratingScale = J.string(dialog["ratingScale"], "emoji")
        ratingTitle = J.string(dialog["ratingTitle"])
        ratingText = J.string(dialog["ratingText"])
        ratingThanks = J.string(dialog["ratingThanks"])
        askCsat = dialog["csat"] as? Bool != false
        askCes = J.bool(dialog["ces"])
        cesQuestion = J.string(dialog["cesQuestion"])
        historyLimit = max(1, min(5, J.int(dialog["historyLimit"]) ?? 3))
        onlineMode = J.string(dialog["onlineMode"], "chat")
        offlineMode = J.string(dialog["offlineMode"], "message")
        offlineText = J.string(dialog["offlineText"])
        callNobody = J.string(calls["nobody"], "callback")
    }

    /// Вошедшему пользователю приложения форма контактов и галочки не нужны —
    /// его знает сервер компании (как в виджете у вошедшего).
    func forSignedInUser() -> DeskusWidgetSettings {
        var copy = self
        copy.askContactsOverride = .never
        copy.consentOverride = false
        return copy
    }

    // Поправки для вошедшего: хранятся отдельно, чтобы поля оставались let.
    private var askContactsOverride: AskContacts?
    private var consentOverride: Bool?

    var effectiveAskContacts: AskContacts { askContactsOverride ?? askContacts }
    var effectiveConsent: Bool { consentOverride ?? consent }

    /// Режим разговора сейчас: в сети — onlineMode, нет — offlineMode.
    func chatMode(offline: Bool) -> DeskusChatMode {
        if offline { return DeskusChatMode(rawValue: offlineMode) ?? .message }
        if onlineMode == "messengers" { return .messengers }
        return onlineMode == "form" ? .form : .chat
    }
}

/// Всё, что окну нужно о компании прямо сейчас: название, логотип, команда, график.
public struct DeskusRuntime: Equatable, Sendable {
    public let companyName: String
    public let companyLogo: URL?
    public let team: [DeskusPerson]
    /// Медиана первого ответа, минуты.
    public let medianMinutes: Double?
    public let intakeOpen: Bool
    public let uploadMaxMb: Int
    public let formFields: [DeskusFormField]
    public let callRecording: Bool
    public let schedule: DeskusSchedule
    /// Что сделает кнопка звонка: call, queue, callback; nil — звонка нет.
    public let callMode: String?
    /// Сервер прислал callMode (иначе SDK спросит call-availability сам).
    let callModeKnown: Bool

    init(json: JSON?, base: URL?) {
        let json = json ?? [:]
        companyName = J.string(json["companyName"])
        companyLogo = J.url(json["companyLogo"], base: base)
        team = J.array(json["team"]).compactMap { DeskusPerson(json: $0, base: base) }
        medianMinutes = J.double(json["medianMinutes"])
        intakeOpen = J.bool(json["intakeOpen"], true)
        uploadMaxMb = max(1, J.int(json["uploadMaxMb"]) ?? 20)
        formFields = J.array(json["formFields"]).compactMap { f in
            guard let id = J.str(f["id"]), let type = DeskusFormField.FieldType(rawValue: J.string(f["type"])) else { return nil }
            return DeskusFormField(id: id, name: J.string(f["name"]), type: type, options: J.strings(f["options"]), required: J.bool(f["required"]))
        }
        callRecording = J.bool(json["callRecording"])
        schedule = DeskusSchedule(json: J.dict(json["scheduleState"]) ?? J.dict(json["schedule"])) ?? .alwaysOnline
        callModeKnown = json.keys.contains("callMode")
        callMode = J.str(json["callMode"])
    }
}

/// Настройки окна чата: виджет приложения, вид, цвета, адрес живых событий.
public struct DeskusConfig: Equatable, Sendable {
    public let widgetId: String
    /// Вид из кабинета (без поправок из кода).
    public let serverAppearance: DeskusAppearance
    /// Палитры из кабинета (без поправок из кода).
    public let serverPalettes: DeskusPalettes
    /// Адрес socket.io для живых событий.
    public let realtimeURL: URL?
    public let widget: DeskusWidgetSettings
    public let runtime: DeskusRuntime
    /// Разделы, которые есть у виджета (для «Чата с разделами»); пусто в «Только чат».
    public let serverSections: [DeskusAppearance.Section]

    init(json: JSON, host: URL) throws {
        guard let widgetId = J.str(json["widgetId"]), !widgetId.isEmpty else {
            throw DeskusError.server(status: 200, message: "нет виджета в ответе")
        }
        self.widgetId = widgetId
        serverAppearance = DeskusAppearance(json: J.dict(json["appearance"]) ?? [:])
        let palettes = J.dict(json["palettes"])
        serverPalettes = DeskusPalettes(
            light: DeskusPalette(json: J.dict(palettes?["light"])) ?? .defaultLight,
            dark: DeskusPalette(json: J.dict(palettes?["dark"])) ?? .defaultDark
        )
        realtimeURL = J.url(json["realtimeUrl"], base: host) ?? host
        widget = DeskusWidgetSettings(json: J.dict(json["widget"]) ?? [:], base: host)
        runtime = DeskusRuntime(json: J.dict(json["runtime"]), base: host)
        serverSections = J.strings(json["sections"]).compactMap(DeskusAppearance.Section.init(rawValue:))
    }

    /// Название в шапке: своё у виджета, иначе компании.
    public var brandName: String {
        if !widget.brandName.isEmpty { return widget.brandName }
        let company = runtime.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        return company.isEmpty ? "Поддержка" : company
    }

    public var logoURL: URL? { runtime.companyLogo ?? widget.logoUrl }

    /// Какие разделы есть у виджета: главная и сообщения — всегда, помощь — с базой
    /// знаний, контакты — если есть хоть один контакт.
    func available(_ section: DeskusAppearance.Section) -> Bool {
        switch section {
        case .home, .messages: return true
        case .help: return widget.knowledgeBase
        case .contacts: return widget.contacts.hasAny || !runtime.schedule.week.isEmpty && widget.contactsCard
        }
    }
}

// MARK: - Форматы

enum DeskusFormat {
    static let locale = Locale(identifier: "ru_RU")

    static func fileSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) Б" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return "\(Int(kb.rounded())) КБ" }
        let mb = kb / 1024
        return mb < 10 ? String(format: "%.1f МБ", mb).replacingOccurrences(of: ".", with: ",") : "\(Int(mb.rounded())) МБ"
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = n % 10
        let mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && (mod100 < 10 || mod100 >= 20) { return few }
        return many
    }

    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayMonth = formatter("d MMMM")
    private static let dayMonthShort = formatter("d MMM")

    /// «13:56» по часам телефона.
    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    /// «Сегодня», «Вчера», «12 сентября».
    static func dayLabel(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "Сегодня" }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return "Вчера" }
        return dayMonth.string(from: date)
    }

    /// Для списка разговоров: «только что», «14 мин», «14:36», «вчера», «12 сент.».
    static func shortStamp(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "только что" }
        if minutes < 60 { return "\(minutes) мин" }
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return clock(date) }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return "вчера" }
        return dayMonthShort.string(from: date)
    }

    /// «Обновлено 3 декабря».
    static func updated(_ date: Date?) -> String? {
        guard let date else { return nil }
        return "Обновлено \(dayMonth.string(from: date))"
    }

    static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func minutesWord(_ n: Int) -> String {
        let m10 = n % 10
        let m100 = n % 100
        if m10 == 1 && m100 != 11 { return "минуту" }
        if (2...4).contains(m10) && (m100 < 12 || m100 > 14) { return "минуты" }
        return "минут"
    }

    /// Медиана первого ответа → «за 5 минут», «в течение часа».
    static func replyDuration(_ minutes: Double?) -> String? {
        guard let minutes, minutes.isFinite, minutes >= 0 else { return nil }
        if minutes < 1.5 { return "за минуту" }
        if minutes < 55 {
            let rounded = [2, 3, 5, 10, 15, 20, 30, 45].first { minutes <= Double($0) } ?? 45
            return "за \(rounded) \(minutesWord(rounded))"
        }
        if minutes < 120 { return "в течение часа" }
        if minutes < 60 * 8 { return "в течение нескольких часов" }
        return "в течение дня"
    }

    /// Подпись у команды: «обычно отвечают за 5 минут»; nil — не показывать.
    static func teamLabel(replyTime: String, median: Double?) -> String? {
        switch replyTime {
        case "hidden": return nil
        case "minutes": return "отвечают за несколько минут"
        case "hour": return "отвечают в течение часа"
        case "day": return "отвечают в течение дня"
        default: return replyDuration(median).map { "обычно отвечают \($0)" }
        }
    }

    /// Обещание на карточке «Напишите нам» и во вступлении чата.
    static func promise(replyTime: String, median: Double?, offline: Bool, answerAt: String?) -> String {
        if offline { return answerAt.map { "Сейчас мы не на связи — ответим \($0)" } ?? "Сейчас не в сети — ответим в рабочее время" }
        switch replyTime {
        case "hour": return "Обычно отвечаем в течение часа"
        case "day": return "Обычно отвечаем в течение дня"
        case "hidden": return "Ответим в этом окне"
        case "auto": return replyDuration(median).map { "Обычно отвечаем \($0)" } ?? "Обычно отвечаем в течение нескольких минут"
        default: return "Обычно отвечаем в течение нескольких минут"
        }
    }

    /// Статус в шапке переписки: «В сети · отвечает за ~5 мин».
    static func operatorStatus(replyTime: String, median: Double?) -> String {
        if replyTime == "hidden" { return "В сети" }
        if replyTime == "hour" { return "В сети · отвечает в течение часа" }
        if replyTime == "day" { return "В сети · отвечает в течение дня" }
        if replyTime == "auto", let median, median.isFinite, median < 55 { return "В сети · отвечает за ~\(max(1, Int(median.rounded()))) мин" }
        return "В сети · отвечает за несколько минут"
    }

    /// «Анна, Игорь и ещё 3 · обычно отвечают за 5 минут».
    static func teamLine(_ people: [DeskusPerson], label: String?) -> String {
        let names = people.map(\.short).filter { !$0.isEmpty }
        if names.isEmpty { return label.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "" }
        let rest = names.count - 2
        let who = rest > 0 ? "\(names[0]), \(names[1]) и ещё \(rest)" : names.joined(separator: " и ")
        return label.map { "\(who) · \($0)" } ?? who
    }
}
