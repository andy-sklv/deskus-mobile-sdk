import UIKit
import WebKit

/// Чат поддержки Дескуса в приложении.
///
/// ```swift
/// // AppDelegate / @main App — один раз при запуске:
/// Deskus.configure(appKey: "dma_…")
///
/// // Пользователь вошёл в приложение: токен подписывает ваш сервер ключом из
/// // «Настройки → Каналы → Мобильные приложения → Установка».
/// try await Deskus.login(userToken: token)
///
/// // Кнопка «Чат с поддержкой»:
/// Deskus.present()
///
/// // Выход из приложения:
/// await Deskus.logout()
/// ```
///
/// Без `login` пользователь пишет анонимно, как посетитель сайта. Пуши — через
/// `setDeviceToken` и `handlePush`; число непрочитанных — `unreadCount()` и
/// уведомление `Deskus.unreadCountDidChange`.
public enum Deskus {
    /// Число непрочитанных ответов изменилось: `userInfo["unread"] as? Int`.
    public static let unreadCountDidChange = Notification.Name("DeskusUnreadCountDidChange")

    private static let lock = NSLock()
    private static var _client: DeskusClient?
    private static var _host: URL?
    private static var lastUnread: Int?

    static var client: DeskusClient? {
        lock.lock(); defer { lock.unlock() }
        return _client
    }

    static var configuredHost: URL? {
        lock.lock(); defer { lock.unlock() }
        return _host
    }

    /// Ключ приложения (dma_…) и адрес кабинета. Звать до остальных методов.
    public static func configure(appKey: String, host: URL = URL(string: "https://app.deskus.ru")!, pushEnvironment: DeskusPushEnvironment = .automatic) {
        lock.lock()
        _client = DeskusClient(appKey: appKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), host: host, pushEnvironment: pushEnvironment)
        _host = host
        lock.unlock()
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            refreshUnread()
        }
    }

    /// Вошёл пользователь приложения. `userToken` — JWT (HS256), который
    /// подписал ваш сервер: `sub` — id пользователя, по желанию `email`, `name`,
    /// `phone`, обязательно `exp` (не дальше 30 дней). Переписка этого
    /// пользователя — общая на все его телефоны и личный кабинет (портал клиента).
    public static func login(userToken: String) async throws {
        guard let client else { throw DeskusError.notConfigured }
        try await client.login(userToken: userToken)
    }

    /// Анонимный пользователь — пишет как посетитель сайта. `present()` входит так сам.
    public static func loginAnonymous() async throws {
        guard let client else { throw DeskusError.notConfigured }
        try await client.login(userToken: nil)
    }

    /// Пользователь вышел из приложения: его переписка и пуши больше не на этом телефоне.
    public static func logout() async {
        guard let client else { return }
        await client.logout()
        // Кука окна чата — сессия вышедшего: убираем из хранилища WebView.
        await MainActor.run {
            let store = WKWebsiteDataStore.default().httpCookieStore
            store.getAllCookies { cookies in
                for cookie in cookies where cookie.name == "deskus_app" { store.delete(cookie) }
            }
        }
        publishUnread(0)
    }

    /// Открыть чат поддержки поверх текущего экрана. `ticket` — номер обращения
    /// (`T-1042`): окно откроется сразу на этом разговоре.
    @MainActor
    public static func present(from presenter: UIViewController? = nil, ticket: String? = nil) {
        guard let client else {
            assertionFailure(DeskusError.notConfigured.description)
            return
        }
        guard let host = presenter ?? topViewController() else { return }
        host.present(MessengerViewController(client: client, ticket: ticket), animated: true)
    }

    // MARK: Пуши

    /// Токен APNs из `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`.
    public static func setDeviceToken(_ token: Data) {
        guard let client else { return }
        let hex = token.deskusHexToken
        Task { try? await client.registerPush(hexToken: hex) }
    }

    /// Это пуш Дескуса? Остальные пуши приложение обрабатывает само.
    public static func isDeskusPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        DeskusPush.parse(userInfo) != nil
    }

    /// Нажали на пуш Дескуса — открыть чат на разговоре из пуша. `false` — пуш не наш.
    @MainActor
    @discardableResult
    public static func handlePush(_ userInfo: [AnyHashable: Any], from presenter: UIViewController? = nil) -> Bool {
        guard let push = DeskusPush.parse(userInfo) else { return false }
        // Окно уже открыто — закрываем и открываем заново на нужном разговоре.
        if let open = topViewController() as? MessengerViewController {
            open.dismiss(animated: false) { present(from: presenter, ticket: push.ticketCode) }
        } else {
            present(from: presenter, ticket: push.ticketCode)
        }
        return true
    }

    // MARK: Непрочитанное

    /// Сколько ответов поддержки пользователь ещё не прочитал.
    public static func unreadCount() async -> Int {
        guard let client else { return 0 }
        let value = (try? await client.unreadCount()) ?? lastUnread ?? 0
        publishUnread(value)
        return value
    }

    static func refreshUnread() {
        Task { _ = await unreadCount() }
    }

    static func publishUnread(_ value: Int) {
        Task { @MainActor in publishUnreadOnMain(value) }
    }

    @MainActor
    static func publishUnreadOnMain(_ value: Int) {
        lock.lock()
        let changed = lastUnread != value
        lastUnread = value
        lock.unlock()
        guard changed else { return }
        NotificationCenter.default.post(name: unreadCountDidChange, object: nil, userInfo: ["unread": value])
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
