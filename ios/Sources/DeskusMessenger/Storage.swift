import Foundation
import Security

/// Что SDK помнит между запусками приложения.
///
/// Сессия и токен пушей — в Keychain (`ThisDeviceOnly`: не уезжают в резервную
/// копию на другой телефон). Keychain бывает недоступен — сборка без подписи в
/// симуляторе, нестандартные права приложения: тогда значения живут в памяти
/// до конца запуска, а id установки — в UserDefaults, чтобы установка не
/// превращалась в новую при каждом запуске. Сессию в UserDefaults не кладём.
final class DeskusStorage: @unchecked Sendable {
    private let service: String
    private let lock = NSLock()
    private var memory: [String: String] = [:]
    private var loaded: Set<String> = []

    init(service: String = "ru.deskus.messenger") {
        self.service = service
    }

    /// Постоянный идентификатор этой установки приложения: по нему сервер
    /// узнаёт анонимного пользователя и держит токен пушей.
    var installId: String {
        if let saved = value("install_id") { return saved }
        let defaultsKey = "\(service).install_id"
        if let saved = UserDefaults.standard.string(forKey: defaultsKey) {
            set("install_id", saved)
            return saved
        }
        let fresh = "ios-" + UUID().uuidString.lowercased()
        if !set("install_id", fresh) { UserDefaults.standard.set(fresh, forKey: defaultsKey) }
        return fresh
    }

    var session: String? {
        get { value("session") }
        set { set("session", newValue) }
    }

    /// Ключ приложения, для которого выдана сессия: сменили ключ — сессия не годится.
    var sessionAppKey: String? {
        get { value("session_app") }
        set { set("session_app", newValue) }
    }

    /// Кто вошёл: признак вошедшего пользователя или nil для анонимного.
    var sessionUserId: String? {
        get { value("session_user") }
        set { set("session_user", newValue) }
    }

    var pushToken: String? {
        get { value("push_token") }
        set { set("push_token", newValue) }
    }

    /// Контакты из формы «Как к вам обратиться?» анонимного пользователя (JSON):
    /// чтобы не спрашивать их в каждом новом разговоре. Стираются при выходе и смене входа.
    var lead: String? {
        get { value("lead") }
        set { set("lead", newValue) }
    }

    /// Когда пользователь отметил галочки согласия (JSON: отпечаток текстов и время каждой).
    var consent: String? {
        get { value("consent") }
        set { set("consent", newValue) }
    }

    func clearSession() {
        session = nil
        sessionAppKey = nil
        sessionUserId = nil
    }

    // MARK: Память + Keychain

    private func value(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if !loaded.contains(key) {
            loaded.insert(key)
            if let stored = read(key) { memory[key] = stored }
        }
        return memory[key]
    }

    /// `false` — Keychain не принял значение: оно есть только в памяти.
    @discardableResult
    private func set(_ key: String, _ newValue: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        loaded.insert(key)
        memory[key] = newValue
        guard let newValue else {
            delete(key)
            return true
        }
        return write(key, newValue)
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    private func read(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func write(_ key: String, _ value: String) -> Bool {
        let data = Data(value.utf8)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(key)
            q.merge(attrs) { _, new in new }
            status = SecItemAdd(q as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    private func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
