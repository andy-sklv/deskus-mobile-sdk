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
/// `setDeviceToken` и `handlePush`; число непрочитанных — `unreadCount()`,
/// `addUnreadListener` и уведомление `Deskus.unreadCountDidChange`.
///
/// Окно чата нативное: главная, сообщения, чат, помощь и контакты — по виду и
/// поведению как виджет компании. Прежнее веб-окно — `renderer: .web`. Свой
/// экран поддержки можно собрать на слое данных `Deskus.chat`.
public enum Deskus {
    /// Число непрочитанных ответов изменилось: `userInfo["unread"] as? Int`.
    public static let unreadCountDidChange = Notification.Name("DeskusUnreadCountDidChange")
    /// Вид окна из кода поменялся (внутреннее: открытое окно перекрашивается).
    static let appearanceDidChange = Notification.Name("DeskusAppearanceDidChange")

    /// Слой данных чата для своего окна поддержки: разговоры, отправка, вложения,
    /// оценка, помощь и подписки на живые события.
    public static let chat = DeskusChat()

    private static let lock = NSLock()
    private static var _client: DeskusClient?
    private static var _host: URL?
    private static var _appearance: DeskusAppearance?
    private static var _renderer: DeskusRenderer = .native
    private static var lastUnread: Int?
    private static var foregroundObserver: NSObjectProtocol?

    static var client: DeskusClient? {
        lock.lock(); defer { lock.unlock() }
        return _client
    }

    static var configuredHost: URL? {
        lock.lock(); defer { lock.unlock() }
        return _host
    }

    /// Вид окна, заданный в коде (`configure` или `setAppearance`).
    public static var appearance: DeskusAppearance? {
        lock.lock(); defer { lock.unlock() }
        return _appearance
    }

    static var renderer: DeskusRenderer {
        lock.lock(); defer { lock.unlock() }
        return _renderer
    }

    /// Ключ приложения (dma_…) и адрес кабинета. Звать до остальных методов.
    /// `appearance` — вид окна из кода (главнее настроек кабинета), `renderer` —
    /// нативное окно (по умолчанию) или прежнее веб-окно.
    public static func configure(
        appKey: String,
        host: URL = URL(string: "https://app.deskus.ru")!,
        pushEnvironment: DeskusPushEnvironment = .automatic,
        appearance: DeskusAppearance? = nil,
        renderer: DeskusRenderer = .native
    ) {
        lock.lock()
        _client = DeskusClient(appKey: appKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), host: host, pushEnvironment: pushEnvironment)
        _host = host
        _appearance = appearance?.normalized()
        _renderer = renderer
        let observer = foregroundObserver
        foregroundObserver = nil
        lock.unlock()
        chat.forgetConfig()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        let token = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            refreshUnread()
        }
        lock.lock()
        foregroundObserver = token
        lock.unlock()
    }

    /// Поменять вид окна на лету: например, приложение сменило тему — открытое
    /// окно перекрашивается сразу. nil — снова как в кабинете.
    public static func setAppearance(_ appearance: DeskusAppearance?) {
        lock.lock()
        _appearance = appearance?.normalized()
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: appearanceDidChange, object: nil)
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
        await MainActor.run { NativeMessengerController.current?.dismiss(animated: true) }
        await client.logout()
        chat.forgetConfig()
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
    /// (`T-1042`): окно откроется сразу на этом разговоре. `appearance` — вид
    /// только для этого окна (поверх `configure`/`setAppearance`), `renderer` —
    /// нативное или веб-окно (по умолчанию — как в `configure`).
    @MainActor
    public static func present(from presenter: UIViewController? = nil, ticket: String? = nil, appearance: DeskusAppearance? = nil, renderer: DeskusRenderer? = nil) {
        guard let client else {
            assertionFailure(DeskusError.notConfigured.description)
            return
        }
        guard let host = presenter ?? topViewController() else { return }
        switch renderer ?? self.renderer {
        case .web:
            host.present(MessengerViewController(client: client, ticket: ticket), animated: true)
        case .native:
            let window = NativeMessengerController(client: client, ticket: ticket, appearance: appearance?.normalized())
            host.present(window, animated: true)
        }
    }

    // MARK: Пуши

    /// Токен APNs из `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`.
    public static func setDeviceToken(_ token: Data) {
        setPushToken(token.deskusHexToken)
    }

    /// Токен APNs строкой (шестнадцатеричные байты) — если приложение уже перевело его само.
    public static func setPushToken(_ hexToken: String) {
        guard let client else { return }
        let hex = hexToken.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !hex.isEmpty else { return }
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
        // Нативное окно уже открыто — переходим в разговор прямо в нём.
        if let open = NativeMessengerController.current, open.presentingViewController != nil, renderer == .native {
            open.openTicket(push.ticketCode)
            return true
        }
        // Веб-окно уже открыто — закрываем и открываем заново на нужном разговоре.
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
        let value = (try? await client.unreadCount()) ?? lastUnreadValue ?? 0
        publishUnread(value)
        return value
    }

    /// Следить за числом непрочитанных (для значка на кнопке чата). Обработчик
    /// сразу получает последнее известное число; держите подписку, пока нужна.
    @MainActor
    public static func addUnreadListener(_ handler: @escaping @MainActor (Int) -> Void) -> DeskusSubscription {
        let token = NotificationCenter.default.addObserver(forName: unreadCountDidChange, object: nil, queue: .main) { note in
            guard let value = note.userInfo?["unread"] as? Int else { return }
            Task { @MainActor in handler(value) }
        }
        if let last = lastUnreadValue { handler(last) }
        refreshUnread()
        return DeskusSubscription { NotificationCenter.default.removeObserver(token) }
    }

    private static var lastUnreadValue: Int? {
        lock.lock(); defer { lock.unlock() }
        return lastUnread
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
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
