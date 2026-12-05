import Foundation
import React

/// Мост React Native → SDK Дескуса для iOS. JS-сторона — src/index.ts.
@objc(DeskusMessenger)
final class DeskusMessengerModule: RCTEventEmitter {
    private var observer: NSObjectProtocol?
    private var listening = false

    override static func requiresMainQueueSetup() -> Bool { true }
    override var methodQueue: DispatchQueue { .main }
    override func supportedEvents() -> [String] { ["DeskusUnread"] }

    override func startObserving() {
        listening = true
        observer = NotificationCenter.default.addObserver(forName: Deskus.unreadCountDidChange, object: nil, queue: .main) { [weak self] note in
            guard let self, self.listening else { return }
            self.sendEvent(withName: "DeskusUnread", body: ["unread": note.userInfo?["unread"] as? Int ?? 0])
        }
    }

    override func stopObserving() {
        listening = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// `appearance` — вид окна из кода (главнее кабинета), `renderer` — "native" (по умолчанию) или "web".
    @objc(configure:host:appearance:renderer:)
    func configure(_ appKey: String, host: String, appearance: NSDictionary?, renderer: String?) {
        Deskus.configure(
            appKey: appKey,
            host: URL(string: host) ?? URL(string: "https://app.deskus.ru")!,
            appearance: Self.appearance(appearance),
            renderer: renderer == "web" ? .web : .native
        )
    }

    /// Вид окна на лету: открытое окно перекрашивается сразу; nil — снова как в кабинете.
    @objc(setAppearance:)
    func setAppearance(_ appearance: NSDictionary?) {
        Deskus.setAppearance(Self.appearance(appearance))
    }

    /// Вид из JS ({ mode, sections, theme, colors }) — тот же разбор, что у ответа сервера.
    static func appearance(_ value: NSDictionary?) -> DeskusAppearance? {
        guard let json = value as? [String: Any] else { return nil }
        return DeskusAppearance(json: json)
    }

    @objc(login:resolver:rejecter:)
    func login(_ userToken: String, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        Task { @MainActor in
            do {
                try await Deskus.login(userToken: userToken)
                resolve(nil)
            } catch {
                reject("deskus", String(describing: error), error)
            }
        }
    }

    @objc(loginAnonymous:rejecter:)
    func loginAnonymous(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        Task { @MainActor in
            do {
                try await Deskus.loginAnonymous()
                resolve(nil)
            } catch {
                reject("deskus", String(describing: error), error)
            }
        }
    }

    @objc(logout:rejecter:)
    func logout(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        Task { @MainActor in
            await Deskus.logout()
            resolve(nil)
        }
    }

    @objc(present:appearance:)
    func present(_ ticket: String?, appearance: NSDictionary?) {
        let look = Self.appearance(appearance)
        Task { @MainActor in Deskus.present(ticket: ticket, appearance: look) }
    }

    /// Токен APNs строкой шестнадцатеричных байтов — как отдают библиотеки пушей React Native.
    @objc(setPushToken:)
    func setPushToken(_ token: String) {
        let hex = token.filter(\.isHexDigit)
        guard hex.count % 2 == 0, !hex.isEmpty else { return }
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            if let byte = UInt8(hex[index..<next], radix: 16) { data.append(byte) }
            index = next
        }
        Deskus.setDeviceToken(data)
    }

    /// На iOS уведомление показывает система; здесь — только «пуш наш».
    @objc(showPush:resolver:rejecter:)
    func showPush(_ data: NSDictionary, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        resolve(Deskus.isDeskusPush(data as? [AnyHashable: Any] ?? [:]))
    }

    @objc(getUnreadCount:rejecter:)
    func getUnreadCount(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        Task { @MainActor in resolve(await Deskus.unreadCount()) }
    }
}
