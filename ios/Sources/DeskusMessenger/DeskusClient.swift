import Foundation
import UIKit

/// Ошибки SDK. `reason` у `tokenRejected` — что не так с токеном пользователя
/// (подпись, срок, нет `sub`), для разработчика приложения.
public enum DeskusError: Error, Equatable, CustomStringConvertible {
    case notConfigured
    case appUnavailable
    case identityRequired
    case tokenRejected(reason: String)
    case sessionExpired
    case rateLimited
    case server(status: Int, message: String)
    case network(String)

    public var description: String {
        switch self {
        case .notConfigured: return "Deskus: сначала вызовите Deskus.configure(appKey:)"
        case .appUnavailable: return "Deskus: приложение выключено в настройках или у него не выбран виджет"
        case .identityRequired: return "Deskus: в настройках приложения писать могут только вошедшие — вызовите Deskus.login(userToken:)"
        case .tokenRejected(let reason): return "Deskus: токен пользователя не подошёл (\(reason))"
        case .sessionExpired: return "Deskus: сессия истекла — войдите снова"
        case .rateLimited: return "Deskus: слишком много запросов, повторите позже"
        case .server(let status, let message): return "Deskus: ошибка сервера \(status): \(message)"
        case .network(let message): return "Deskus: нет связи с сервером (\(message))"
        }
    }

    /// Текст для пользователя в окне чата.
    var userMessage: String {
        switch self {
        case .network: return "Нет связи с поддержкой. Проверьте интернет."
        case .rateLimited: return "Слишком много сообщений подряд — подождите немного."
        case .sessionExpired: return "Сессия чата истекла — откройте чат ещё раз."
        case .identityRequired: return "Войдите в приложение, чтобы написать в поддержку."
        case .appUnavailable: return "Чат поддержки сейчас недоступен."
        case .server(_, let message): return message.isEmpty ? "Что-то пошло не так — попробуйте ещё раз." : message
        default: return "Что-то пошло не так — попробуйте ещё раз."
        }
    }
}

/// Ответ API виджета с ошибкой: код (`conversation_closed`, `consent_required`, …) и текст для человека.
struct DeskusAPIFailure: Error, Equatable {
    let status: Int
    let code: String
    let message: String?

    var asDeskusError: DeskusError {
        if status == 429 || code == "rate_limited" { return .rateLimited }
        return .server(status: status, message: message ?? code)
    }
}

/// Песочница или боевой сервер APNs: сборки из Xcode получают токены песочницы,
/// TestFlight и App Store — боевые.
public enum DeskusPushEnvironment: String {
    case automatic
    case sandbox
    case production

    /// В сборке есть embedded.mobileprovision с aps-environment = development — песочница.
    /// В App Store профиля нет — боевой.
    var resolved: String {
        switch self {
        case .sandbox: return "sandbox"
        case .production: return "production"
        case .automatic:
            guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
                  let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .isoLatin1)
            else { return "production" }
            if let range = text.range(of: "<key>aps-environment</key>") {
                let tail = text[range.upperBound...].prefix(80)
                return tail.contains("development") ? "sandbox" : "production"
            }
            return "production"
        }
    }
}

/// Сеть SDK: вход, сессия, токен пушей, непрочитанное, API виджета. Все запросы —
/// к одному серверу Дескуса, сессия — в Keychain.
actor DeskusClient {
    let appKey: String
    let host: URL
    let pushEnvironment: DeskusPushEnvironment
    let storage: DeskusStorage
    private let session: URLSession
    /// Токен вошедшего пользователя — чтобы войти снова, если сессия истекла.
    private var userToken: String?
    /// Вход идёт — второй такой же запрос ждёт первый.
    private var pendingLogin: Task<Void, Error>?

    static let sdkVersion = "1.1.0"
    static var sdkHeader: String { "DeskusMessenger/\(sdkVersion) iOS" }

    init(appKey: String, host: URL, pushEnvironment: DeskusPushEnvironment, storage: DeskusStorage = DeskusStorage()) {
        self.appKey = appKey
        self.host = host
        self.pushEnvironment = pushEnvironment
        self.storage = storage
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        self.session = URLSession(configuration: config)
    }

    // MARK: Вход

    func login(userToken token: String?) async throws {
        if let pendingLogin { try await pendingLogin.value }
        let task = Task { try await self.openSession(userToken: token) }
        pendingLogin = task
        defer { pendingLogin = nil }
        try await task.value
    }

    private func openSession(userToken token: String?) async throws {
        var body: [String: Any] = [
            "installId": storage.installId,
            "platform": "ios",
            "device": await Self.deviceInfo(),
        ]
        if let token { body["userToken"] = token }
        let json = try await send("POST", "/api/mobile/v1/session", body: body, authorized: false)
        guard let value = json["session"] as? String else { throw DeskusError.server(status: 200, message: "нет сессии в ответе") }
        let wasSignedIn = storage.sessionUserId != nil
        storage.session = value
        storage.sessionAppKey = appKey
        storage.sessionUserId = token == nil ? nil : "signed-in"
        // Сменился человек — контакты из формы прежнего не подставляем.
        if wasSignedIn != (token != nil) { storage.lead = nil }
        userToken = token
        if let unread = json["unread"] as? Int { Deskus.publishUnread(unread) }
        // Токен пушей мог прийти раньше входа — отправим его теперь.
        if let push = storage.pushToken { try? await registerPush(hexToken: push) }
    }

    /// Сессия есть и выдана этому ключу приложения. Нет — анонимный вход; но
    /// вошедшего пользователя молча в анонима не превращаем: нужен его токен.
    func ensureSession() async throws -> String {
        if let value = storage.session, storage.sessionAppKey == appKey { return value }
        if storage.sessionAppKey == appKey, storage.sessionUserId != nil {
            guard let token = userToken else { throw DeskusError.sessionExpired }
            try await login(userToken: token)
        } else {
            try await login(userToken: nil)
        }
        guard let value = storage.session else { throw DeskusError.sessionExpired }
        return value
    }

    func logout() async {
        if storage.session != nil {
            _ = try? await send("POST", "/api/mobile/v1/logout", body: [:], authorized: true, retry: false)
        }
        storage.clearSession()
        storage.lead = nil
        storage.consent = nil
        userToken = nil
    }

    var isSignedIn: Bool { storage.sessionUserId != nil && storage.sessionAppKey == appKey }

    // MARK: Окно чата (веб)

    /// Запрос, которым WebView открывает окно чата: сервер ставит куку сессии и ведёт на виджет.
    /// `ticket` — номер обращения из пуша: окно откроется сразу на этом разговоре.
    /// `view` — экран, на котором открыть окно (`call` — звонок).
    func messengerRequest(ticket: String? = nil, view: String? = nil) async throws -> URLRequest {
        let value = try await ensureSession()
        var components = URLComponents(url: host.appendingPathComponent("api/mobile/v1/messenger"), resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = []
        if let ticket, !ticket.isEmpty { items.append(URLQueryItem(name: "ticket", value: ticket)) }
        if let view, !view.isEmpty { items.append(URLQueryItem(name: "view", value: view)) }
        if !items.isEmpty { components.queryItems = items }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.sdkHeader, forHTTPHeaderField: "X-Deskus-SDK")
        return request
    }

    // MARK: Пуши и непрочитанное

    func registerPush(hexToken: String) async throws {
        storage.pushToken = hexToken
        guard storage.session != nil else { return }
        _ = try await send("POST", "/api/mobile/v1/push-token", body: ["token": hexToken, "apnsEnv": pushEnvironment.resolved], authorized: true)
    }

    func unreadCount() async throws -> Int {
        _ = try await ensureSession()
        let json = try await send("GET", "/api/mobile/v1/unread", body: nil, authorized: true)
        return json["unread"] as? Int ?? 0
    }

    // MARK: API нативного окна

    /// Настройки окна: виджет, вид, палитры, адрес живых событий. `tz` — пояс телефона:
    /// по нему сервер считает «ответим завтра с 9:00».
    func config() async throws -> JSON {
        _ = try await ensureSession()
        return try await send("GET", "/api/mobile/v1/config", query: [URLQueryItem(name: "tz", value: TimeZone.current.identifier)], body: nil, authorized: true, timeout: 30)
    }

    /// Разговор по номеру обращения из пуша; nil — не свой или не найден.
    func conversation(forTicket ticket: String) async throws -> String? {
        _ = try await ensureSession()
        let json = try await send("GET", "/api/mobile/v1/conversation", query: [URLQueryItem(name: "ticket", value: ticket)], body: nil, authorized: true)
        return (json["sessionId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Публичное API виджета (`/api/widgets/{id}/…`) с сессией SDK в заголовке Authorization.
    /// Ошибки виджета — `DeskusAPIFailure` (с кодом), ошибки сессии и сети — `DeskusError`.
    func widget(_ method: String, _ widgetId: String, _ path: String, query: [URLQueryItem] = [], body: JSON? = nil, timeout: TimeInterval = 30) async throws -> JSON {
        _ = try await ensureSession()
        let full = "/api/widgets/\(widgetId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? widgetId)\(path)"
        return try await send(method, full, query: query, body: body, authorized: true, widgetErrors: true, timeout: timeout)
    }

    /// Файл в папку виджета: `multipart/form-data`, поле `file`.
    func upload(widgetId: String, data: Data, fileName: String, mimeType: String) async throws -> JSON {
        _ = try await ensureSession()
        let boundary = "deskus-\(UUID().uuidString)"
        var body = Data()
        let safeName = fileName.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let path = "/api/widgets/\(widgetId)/upload"
        return try await send("POST", path, query: [], rawBody: (body, "multipart/form-data; boundary=\(boundary)"), authorized: true, widgetErrors: true, timeout: 90)
    }

    // MARK: HTTP

    private func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: [String: Any]?,
        authorized: Bool,
        retry: Bool = true,
        widgetErrors: Bool = false,
        timeout: TimeInterval = 30
    ) async throws -> [String: Any] {
        let raw = try body.map { (try JSONSerialization.data(withJSONObject: $0), "application/json") }
        return try await send(method, path, query: query, rawBody: raw, authorized: authorized, retry: retry, widgetErrors: widgetErrors, timeout: timeout)
    }

    private func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem],
        rawBody: (Data, String)?,
        authorized: Bool,
        retry: Bool = true,
        widgetErrors: Bool = false,
        timeout: TimeInterval = 30
    ) async throws -> [String: Any] {
        var components = URLComponents(url: host.appendingPathComponent(String(path.dropFirst())), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(appKey, forHTTPHeaderField: "X-Deskus-App-Key")
        request.setValue(Self.sdkHeader, forHTTPHeaderField: "X-Deskus-SDK")
        if authorized, let value = storage.session {
            request.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
        }
        if let rawBody {
            request.setValue(rawBody.1, forHTTPHeaderField: "Content-Type")
            request.httpBody = rawBody.0
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DeskusError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (200..<300).contains(status) { return json }

        let code = json["code"] as? String ?? ""
        let message = json["error"] as? String ?? "HTTP \(status)"
        switch code {
        case "session_expired":
            // Сессию забываем, а «кто входил» помним: анонимная восстановится сама,
            // вошедшему нужен свежий токен от приложения (ensureSession).
            storage.session = nil
            if retry, authorized {
                _ = try await ensureSession()
                return try await send(method, path, query: query, rawBody: rawBody, authorized: authorized, retry: false, widgetErrors: widgetErrors, timeout: timeout)
            }
            throw DeskusError.sessionExpired
        case "app_unavailable": throw DeskusError.appUnavailable
        case "identity_required": throw DeskusError.identityRequired
        case "token_rejected": throw DeskusError.tokenRejected(reason: json["reason"] as? String ?? "")
        case "rate_limited": throw DeskusError.rateLimited
        default:
            if widgetErrors {
                throw DeskusAPIFailure(status: status, code: json["error"] as? String ?? "", message: json["message"] as? String)
            }
            if status == 429 { throw DeskusError.rateLimited }
            throw DeskusError.server(status: status, message: message)
        }
    }

    @MainActor
    static func deviceInfo() -> [String: String] {
        var system = utsname()
        uname(&system)
        let model = withUnsafePointer(to: &system.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return [
            "model": model,
            "os": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "appVersion": app,
            "sdkVersion": sdkVersion,
            "locale": Locale.current.identifier,
        ]
    }
}
