import Foundation
import UniformTypeIdentifiers

/// Значение своего поля формы контактов: текст (число и дата — тоже строкой, дата как «ДД.ММ.ГГГГ») или флажок.
public enum DeskusFieldValue: Equatable, Sendable {
    case text(String)
    case flag(Bool)

    var json: Any {
        switch self {
        case .text(let value): return value
        case .flag(let value): return value
        }
    }
}

/// Контакты пользователя: имя, почта, телефон и свои поля формы.
public struct DeskusContacts: Equatable, Sendable {
    public var name: String
    public var email: String
    public var phone: String
    public var fields: [String: DeskusFieldValue]

    public init(name: String = "", email: String = "", phone: String = "", fields: [String: DeskusFieldValue] = [:]) {
        self.name = name
        self.email = email
        self.phone = phone
        self.fields = fields
    }

    var isEmpty: Bool { name.isEmpty && email.isEmpty && phone.isEmpty }
}

/// Согласие по 152-ФЗ: когда пользователь отметил каждую из двух галочек.
public struct DeskusConsent: Equatable, Sendable {
    public var policyAcceptedAt: Date
    public var personalDataAcceptedAt: Date

    public init(policyAcceptedAt: Date = Date(), personalDataAcceptedAt: Date = Date()) {
        self.policyAcceptedAt = policyAcceptedAt
        self.personalDataAcceptedAt = personalDataAcceptedAt
    }

    /// Тело `consent` как у виджета: обе галочки со своим временем и «отмечены обе».
    var body: JSON {
        let policy = J.iso(policyAcceptedAt)
        let personal = J.iso(personalDataAcceptedAt)
        return [
            "policy": ["accepted": true, "accepted_at": policy],
            "personal_data": ["accepted": true, "accepted_at": personal],
            "accepted": true,
            "accepted_at": policy > personal ? policy : personal,
        ]
    }
}

/// Кто печатает: сотрудник или помощник Нейтрона (`isAI`).
public struct DeskusTypingAuthor: Equatable, Sendable {
    public let name: String
    public let isAI: Bool
    public let avatar: URL?
}

/// События разговора для подписки `Deskus.chat.subscribe`.
public enum DeskusChatEvent: Sendable {
    /// Новая или изменённая часть нити: `incremental == false` — нить целиком.
    /// Сообщения с `deleted == true` нужно убрать.
    case thread(DeskusThread, incremental: Bool)
    /// Поддержка печатает (или перестала). `hold` — сколько держать «печатает» без новых событий.
    case typing(active: Bool, author: DeskusTypingAuthor?, hold: TimeInterval)
    /// Поддержка поставила или сняла реакцию на сообщение пользователя.
    case reaction(messageId: String, reaction: String?)
    /// Разговор закрыли.
    case closed
    /// Живые события подключены (`true`) или идёт опрос (`false`).
    case connection(live: Bool)
}

/// Подписка: держите ссылку, пока нужны события; `cancel()` — отписаться.
public final class DeskusSubscription {
    private var onCancel: (() -> Void)?

    init(_ onCancel: @escaping () -> Void) { self.onCancel = onCancel }

    public func cancel() {
        let action = onCancel
        onCancel = nil
        action?()
    }

    deinit { cancel() }
}

/// Слой данных чата — для своего окна поддержки. Нативные экраны SDK работают поверх него.
///
/// ```swift
/// let config = try await Deskus.chat.config()
/// let list = try await Deskus.chat.conversations()
/// let sent = try await Deskus.chat.send("Где мой заказ?")
/// let sub = Deskus.chat.subscribe(sessionId: sent.sessionId) { event in … }
/// ```
public final class DeskusChat: @unchecked Sendable {
    private let lock = NSLock()
    private var cachedConfig: (config: DeskusConfig, at: Date)?
    private var helpAnswers: [String: Task<DeskusHelpAnswer?, Error>] = [:]

    init() {}

    private func client() throws -> DeskusClient {
        guard let client = Deskus.client else { throw DeskusError.notConfigured }
        return client
    }

    /// Новый id разговора: разговор появится на сервере с первым сообщением.
    public static func newSessionId() -> String { UUID().uuidString.lowercased() }

    // MARK: Настройки

    /// Настройки окна: виджет, вид из кабинета, палитры, график. Кэш — 2 минуты.
    public func config(refresh: Bool = false) async throws -> DeskusConfig {
        if !refresh, let cached = lock.locked({ cachedConfig }), Date().timeIntervalSince(cached.at) < 120 {
            return cached.config
        }
        let client = try client()
        let json = try await mapped { try await client.config() }
        let config = try DeskusConfig(json: json, host: client.host)
        lock.locked { cachedConfig = (config, Date()) }
        return config
    }

    func forgetConfig() {
        lock.locked {
            cachedConfig = nil
            helpAnswers = [:]
        }
    }

    private func widgetId() async throws -> String { try await config().widgetId }

    // MARK: Разговоры

    /// Последние разговоры пользователя (сколько — из настроек виджета, 1–5).
    public func conversations(known sessionIds: [String] = []) async throws -> [DeskusConversation] {
        let client = try client()
        let id = try await widgetId()
        var query: [URLQueryItem] = []
        if !sessionIds.isEmpty { query.append(URLQueryItem(name: "sessions", value: sessionIds.prefix(10).joined(separator: ","))) }
        let json = try await mapped { try await client.widget("GET", id, "/conversations", query: query, timeout: 25) }
        return J.array(json["conversations"]).compactMap { DeskusConversation(json: $0, base: client.host) }
    }

    /// Нить разговора целиком или догрузка изменений после `since`.
    public func thread(sessionId: String, since: Date? = nil) async throws -> DeskusThread {
        let client = try client()
        let id = try await widgetId()
        var query = [URLQueryItem(name: "v", value: "2"), URLQueryItem(name: "session_id", value: sessionId)]
        if let since { query.append(URLQueryItem(name: "since", value: J.iso(since))) }
        let json = try await mapped { try await client.widget("GET", id, "/messages", query: query, timeout: 25) }
        return DeskusThread(json: json, base: client.host)
    }

    /// Разговор по номеру обращения (`T-1042`) — из пуша. nil — не найден или чужой.
    public func conversation(forTicket ticket: String) async throws -> String? {
        let client = try client()
        return try await mapped { try await client.conversation(forTicket: ticket) }
    }

    // MARK: Отправка

    /// Отправить сообщение. `sessionId == nil` — новый разговор. Разговор уже
    /// закрыт — сообщение уходит в новый (как в виджете), если `startNewIfClosed`.
    /// `contacts` и `consent` — с первым сообщением, если виджет их спрашивает.
    @discardableResult
    public func send(
        _ text: String,
        attachments: [DeskusAttachment] = [],
        sessionId: String? = nil,
        replyTo: (messageId: String?, text: String)? = nil,
        contacts: DeskusContacts? = nil,
        consent: DeskusConsent? = nil,
        startNewIfClosed: Bool = true
    ) async throws -> DeskusSendResult {
        do {
            return try await sendRaw(text, attachments: attachments, sessionId: sessionId ?? Self.newSessionId(), replyTo: replyTo, contacts: contacts, consent: consent)
        } catch let failure as DeskusAPIFailure where failure.status == 409 && failure.code == "conversation_closed" && startNewIfClosed {
            return try await mapped { try await self.sendRaw(text, attachments: attachments, sessionId: Self.newSessionId(), replyTo: replyTo, contacts: contacts, consent: consent) }
        } catch let failure as DeskusAPIFailure {
            throw failure.asDeskusError
        }
    }

    /// Отправка без перевода ошибок: окну SDK нужны коды `conversation_closed` и `consent_required`.
    func sendRaw(_ text: String, attachments: [DeskusAttachment], sessionId: String, replyTo: (messageId: String?, text: String)?, contacts: DeskusContacts?, consent: DeskusConsent?) async throws -> DeskusSendResult {
        let client = try client()
        let id = try await widgetId()
        var body: JSON = [
            "session_id": sessionId,
            "message": text,
            "attachments": attachments.map(\.outgoing),
            "client_context": Self.clientContext(),
        ]
        if let replyTo {
            var quote: JSON = ["text": replyTo.text]
            if let messageId = replyTo.messageId, !messageId.hasPrefix("local-") { quote["message_id"] = messageId }
            body["reply_to"] = quote
        }
        if let contacts {
            if !contacts.name.isEmpty { body["name"] = contacts.name }
            if !contacts.email.isEmpty { body["email"] = contacts.email }
            if !contacts.phone.isEmpty { body["phone"] = contacts.phone }
            if !contacts.fields.isEmpty { body["fields"] = contacts.fields.mapValues(\.json) }
        }
        if let consent { body["consent"] = consent.body }
        let json = try await client.widget("POST", id, "/messages", body: body, timeout: 25)
        let message = J.dict(json["message"]) ?? [:]
        return DeskusSendResult(
            sessionId: J.str(json["session_id"]) ?? sessionId,
            messageId: J.str(message["id"]) ?? "",
            at: J.date(message["at"]) ?? Date(),
            created: J.bool(json["created"])
        )
    }

    /// Загрузить файл в папку виджета — вложение для `send`. Картинки, PDF и текстовые файлы.
    public func upload(data: Data, fileName: String, mimeType: String) async throws -> DeskusAttachment {
        let client = try client()
        let config = try await config()
        let limit = config.runtime.uploadMaxMb
        if data.count > limit * 1024 * 1024 { throw DeskusError.server(status: 413, message: "Файл больше \(limit) МБ — сожмите его или пришлите ссылкой") }
        let json = try await mapped { try await client.upload(widgetId: config.widgetId, data: data, fileName: fileName, mimeType: mimeType) }
        guard let attachment = DeskusAttachment(uploadJSON: json, base: client.host) else {
            throw DeskusError.server(status: 200, message: "Файл не загрузился — попробуйте ещё раз")
        }
        return attachment
    }

    /// Загрузить файл с диска (тип — по расширению).
    public func upload(fileURL: URL) async throws -> DeskusAttachment {
        let access = fileURL.startAccessingSecurityScopedResource()
        defer { if access { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        let type = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return try await upload(data: data, fileName: fileURL.lastPathComponent, mimeType: type)
    }

    // MARK: Состояние разговора

    /// Пользователь видит ответы: у поддержки — «Прочитано», у пользователя гаснет непрочитанное.
    public func markRead(sessionId: String) async throws {
        let client = try client()
        let id = try await widgetId()
        _ = try await mapped { try await client.widget("POST", id, "/read", body: ["session_id": sessionId]) }
        Deskus.refreshUnread()
    }

    /// «Печатает» пользователя — у поддержки. Ошибки молча пропускаются.
    public func typing(sessionId: String, active: Bool) async {
        guard let client = try? client(), let id = try? await widgetId() else { return }
        _ = try? await client.widget("POST", id, "/typing", body: ["session_id": sessionId, "active": active], timeout: 8)
    }

    /// Пользователь завершил разговор сам.
    public func close(sessionId: String) async throws {
        let client = try client()
        let id = try await widgetId()
        _ = try await mapped { try await client.widget("POST", id, "/close", body: ["session_id": sessionId]) }
    }

    /// Оценка закрытого разговора: `score` 1–5 и/или `effort` 1–7 (лёгкость решения), комментарий.
    public func rate(sessionId: String, score: Int?, effort: Int? = nil, comment: String? = nil) async throws {
        let client = try client()
        let id = try await widgetId()
        var body: JSON = ["session_id": sessionId, "comment": comment ?? ""]
        body["score"] = score ?? NSNull()
        body["effort_score"] = effort ?? NSNull()
        do {
            _ = try await client.widget("POST", id, "/rating", body: body)
        } catch let failure as DeskusAPIFailure where failure.status == 409 {
            // Уже оценён — для пользователя это успех.
        } catch let failure as DeskusAPIFailure {
            throw failure.asDeskusError
        }
    }

    /// Контакты пользователя — в карточку клиента и тикет начатого разговора.
    public func saveContacts(sessionId: String, contacts: DeskusContacts, consent: DeskusConsent? = nil) async throws {
        let client = try client()
        let id = try await widgetId()
        var body: JSON = ["session_id": sessionId, "name": contacts.name, "email": contacts.email, "phone": contacts.phone]
        if !contacts.fields.isEmpty { body["fields"] = contacts.fields.mapValues(\.json) }
        if let consent { body["consent"] = consent.body }
        _ = try await mapped { try await client.widget("POST", id, "/contacts", body: body) }
    }

    /// Что сделает кнопка звонка: `call`, `queue`, `callback`; nil — звонка нет.
    public func callAvailability() async throws -> String? {
        let config = try await config()
        guard config.widget.calls else { return nil }
        if config.runtime.callModeKnown { return config.runtime.callMode }
        let client = try client()
        let json = try await mapped { try await client.widget("GET", config.widgetId, "/call-availability", timeout: 8) }
        switch J.string(json["action"]) {
        case "call", "": return "call"
        case "queue": return "queue"
        case "callback": return "callback"
        default: return nil
        }
    }

    // MARK: Помощь

    /// База знаний: разделы, статьи и популярные. `query` — поиск на сервере.
    public func knowledgeBase(query: String? = nil) async throws -> DeskusKnowledgeBase {
        let client = try client()
        let id = try await widgetId()
        let items = query.flatMap { $0.isEmpty ? nil : [URLQueryItem(name: "q", value: $0)] } ?? []
        let json = try await mapped { try await client.widget("GET", id, "/knowledge-base", query: items, timeout: 15) }
        return DeskusKnowledgeBase(json: json)
    }

    /// Статья целиком.
    public func article(id articleId: String) async throws -> DeskusArticle {
        let client = try client()
        let id = try await widgetId()
        let json = try await mapped { try await client.widget("GET", id, "/knowledge-base", query: [URLQueryItem(name: "article", value: articleId)]) }
        guard let article = DeskusArticle(json: J.dict(json["article"]), base: client.host) else {
            throw DeskusError.server(status: 404, message: "Статья не найдена")
        }
        return article
    }

    /// Статью открыли — для статистики базы знаний.
    public func articleViewed(id articleId: String) async {
        guard let client = try? client(), let id = try? await widgetId() else { return }
        _ = try? await client.widget("POST", id, "/knowledge-base/view", body: ["article_id": articleId])
    }

    /// «Статья помогла?» — да или нет.
    public func articleFeedback(id articleId: String, helpful: Bool) async {
        guard let client = try? client(), let id = try? await widgetId() else { return }
        _ = try? await client.widget("POST", id, "/knowledge-base/feedback", body: ["article_id": articleId, "value": helpful ? "up" : "down"])
    }

    /// Ответ Нейтрона по статьям; nil — ответа нет. Один вопрос за запуск — один запрос.
    public func askHelp(_ question: String) async throws -> DeskusHelpAnswer? {
        let key = question.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let task: Task<DeskusHelpAnswer?, Error> = lock.locked {
            if let known = helpAnswers[key] { return known }
            let created = Task { () -> DeskusHelpAnswer? in
                let client = try self.client()
                let id = try await self.widgetId()
                let json = try await self.mapped { try await client.widget("POST", id, "/knowledge-base/answer", body: ["q": question], timeout: 30) }
                guard J.string(json["status"]) == "answered", let text = J.str(json["text"]) else { return nil }
                let sources = J.array(json["sources"]).compactMap { s -> DeskusHelpAnswer.Source? in
                    guard let articleId = J.str(s["articleId"]) else { return nil }
                    return DeskusHelpAnswer.Source(articleId: articleId, title: J.string(s["title"]), heading: J.str(s["heading"]), url: J.url(s["href"], base: client.host))
                }
                return DeskusHelpAnswer(text: text, sources: sources)
            }
            helpAnswers[key] = created
            return created
        }
        return try await task.value
    }

    // MARK: Подписки

    /// События разговора: новые сообщения, «печатает», реакции, закрытие. Живые
    /// события — по socket.io; пока сокета нет — опрос (каждые 5 с, если
    /// `foreground`, иначе 20 с). Держите подписку, пока нужны события.
    @MainActor
    public func subscribe(sessionId: String, foreground: Bool = true, _ handler: @escaping @MainActor (DeskusChatEvent) -> Void) -> DeskusSubscription {
        let feed = ConversationFeed(chat: self, sessionId: sessionId, handler: handler)
        feed.foreground = foreground
        feed.start()
        return DeskusSubscription { Task { @MainActor in feed.stop() } }
    }

    /// Число непрочитанных ответов поддержки изменилось.
    @MainActor
    public func subscribeUnread(_ handler: @escaping @MainActor (Int) -> Void) -> DeskusSubscription {
        Deskus.addUnreadListener(handler)
    }

    @MainActor
    func feed(sessionId: String, handler: @escaping @MainActor (DeskusChatEvent) -> Void) -> ConversationFeed {
        ConversationFeed(chat: self, sessionId: sessionId, handler: handler)
    }

    // MARK: Помощники

    /// Ошибки API виджета — в ошибки SDK.
    func mapped<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let failure as DeskusAPIFailure {
            throw failure.asDeskusError
        }
    }

    static func clientContext() -> JSON {
        [
            "language": Locale.preferredLanguages.first ?? Locale.current.identifier,
            "timezone": TimeZone.current.identifier,
            "os": "iOS",
            "userAgent": DeskusClient.sdkHeader,
        ]
    }
}

/// Живая лента одного разговора: сокет, опрос, догрузка нити по `since`.
@MainActor
final class ConversationFeed {
    let sessionId: String
    private weak var chat: DeskusChat?
    private let handler: @MainActor (DeskusChatEvent) -> Void
    private var socket: DeskusSocket?
    private var timer: Timer?
    private var lastServerNow: Date?
    private var wasClosed: Bool?
    private var loading = false
    private var reloadAgain = false
    private var running = false
    private(set) var live = false

    /// Разговор на экране: без сокета опрос каждые 5 с, иначе 20 с.
    var foreground = false {
        didSet { if oldValue != foreground { schedulePolling() } }
    }

    init(chat: DeskusChat, sessionId: String, handler: @escaping @MainActor (DeskusChatEvent) -> Void) {
        self.chat = chat
        self.sessionId = sessionId
        self.handler = handler
    }

    func start() {
        guard !running else { return }
        running = true
        refresh(incremental: false)
        Task { await connectSocket() }
        schedulePolling()
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        socket?.disconnect()
        socket = nil
    }

    /// Перечитать нить: целиком или изменения с прошлого раза (с запасом 3 с).
    func refresh(incremental: Bool = true) {
        guard running, let chat else { return }
        if loading {
            reloadAgain = true
            return
        }
        loading = true
        let since = incremental ? lastServerNow.map { $0.addingTimeInterval(-3) } : nil
        Task {
            defer {
                loading = false
                if reloadAgain {
                    reloadAgain = false
                    refresh(incremental: true)
                }
            }
            guard let thread = try? await chat.thread(sessionId: sessionId, since: since), running else { return }
            if let now = thread.serverNow { lastServerNow = now }
            handler(.thread(thread, incremental: since != nil))
            if let closed = thread.conversation?.isClosed {
                if closed && wasClosed == false { handler(.closed) }
                wasClosed = closed
            }
        }
    }

    private func connectSocket() async {
        guard socket == nil, let chat, let config = try? await chat.config(), running else { return }
        guard let base = config.realtimeURL, let socket = DeskusSocket(baseURL: base, auth: ["widgetId": config.widgetId, "sessionId": sessionId]) else { return }
        self.socket = socket
        socket.onConnection = { [weak self] up in
            guard let self else { return }
            self.live = up
            self.handler(.connection(live: up))
            self.schedulePolling()
        }
        socket.onEvent = { [weak self] name, payload in self?.handle(name, payload) }
        socket.connect()
    }

    private func handle(_ name: String, _ payload: Any?) {
        switch name {
        case "ready", "message.created", "ticket.closed", "ticket.opened", "ticket.updated", "ticket.delayed", "rating.submitted":
            refresh(incremental: true)
            Deskus.refreshUnread()
        case "message.reaction":
            let json = payload as? JSON ?? [:]
            guard let id = J.str(json["id"]), !id.isEmpty else { return }
            let raw = J.str(json["reaction"])
            handler(.reaction(messageId: id, reaction: raw.flatMap { $0.isEmpty || $0.count > 16 ? nil : $0 }))
        case "operator.typing":
            let json = payload as? JSON ?? [:]
            let active = J.bool(json["active"])
            var author: DeskusTypingAuthor?
            if let a = J.dict(json["author"]), J.bool(a["ai"]), let name = J.str(a["name"]), !name.isEmpty {
                author = DeskusTypingAuthor(name: String(name.prefix(60)), isAI: true, avatar: J.url(a["avatar"], base: Deskus.configuredHost))
            }
            let holdMs = J.double(json["hold_ms"]) ?? 0
            let hold = holdMs > 0 ? min(holdMs, 120_000) / 1000 : 3.5
            handler(.typing(active: active, author: author, hold: hold))
        default:
            break
        }
    }

    private func schedulePolling() {
        timer?.invalidate()
        guard running else { return }
        let interval: TimeInterval = live ? (foreground ? 20 : 60) : (foreground ? 5 : 20)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(incremental: true) }
        }
    }
}

extension NSLock {
    func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
