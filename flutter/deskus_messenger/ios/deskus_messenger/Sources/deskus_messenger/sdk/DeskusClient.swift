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

/// Сеть SDK: вход, сессия, токен пушей, непрочитанное. Все запросы — к одному
/// серверу Дескуса, сессия — в Keychain.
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

    static let sdkVersion = "1.0.0"

    init(appKey: String, host: URL, pushEnvironment: DeskusPushEnvironment, storage: DeskusStorage = DeskusStorage()) {
        self.appKey = appKey
        self.host = host
        self.pushEnvironment = pushEnvironment
        self.storage = storage
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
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
        storage.session = value
        storage.sessionAppKey = appKey
        storage.sessionUserId = token == nil ? nil : "signed-in"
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
        userToken = nil
    }

    var isSignedIn: Bool { storage.sessionUserId != nil && storage.sessionAppKey == appKey }

    // MARK: Окно чата

    /// Запрос, которым WebView открывает окно чата: сервер ставит куку сессии и ведёт на виджет.
    /// `ticket` — номер обращения из пуша: окно откроется сразу на этом разговоре.
    func messengerRequest(ticket: String? = nil) async throws -> URLRequest {
        let value = try await ensureSession()
        var components = URLComponents(url: host.appendingPathComponent("api/mobile/v1/messenger"), resolvingAgainstBaseURL: false)!
        if let ticket, !ticket.isEmpty { components.queryItems = [URLQueryItem(name: "ticket", value: ticket)] }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
        request.setValue("DeskusMessenger/\(Self.sdkVersion) iOS", forHTTPHeaderField: "X-Deskus-SDK")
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

    // MARK: HTTP

    private func send(_ method: String, _ path: String, body: [String: Any]?, authorized: Bool, retry: Bool = true) async throws -> [String: Any] {
        var request = URLRequest(url: host.appendingPathComponent(String(path.dropFirst())))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(appKey, forHTTPHeaderField: "X-Deskus-App-Key")
        request.setValue("DeskusMessenger/\(Self.sdkVersion) iOS", forHTTPHeaderField: "X-Deskus-SDK")
        if authorized, let value = storage.session {
            request.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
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
                return try await send(method, path, body: body, authorized: authorized, retry: false)
            }
            throw DeskusError.sessionExpired
        case "app_unavailable": throw DeskusError.appUnavailable
        case "identity_required": throw DeskusError.identityRequired
        case "token_rejected": throw DeskusError.tokenRejected(reason: json["reason"] as? String ?? "")
        case "rate_limited": throw DeskusError.rateLimited
        default: throw DeskusError.server(status: status, message: message)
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
