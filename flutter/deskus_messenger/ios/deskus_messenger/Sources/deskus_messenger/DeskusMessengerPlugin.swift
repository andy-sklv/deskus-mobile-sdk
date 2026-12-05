import Flutter
import UIKit

/// Мост Flutter → SDK Дескуса для iOS. Dart-сторона — lib/deskus_messenger.dart.
public final class DeskusMessengerPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var observer: NSObjectProtocol?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let plugin = DeskusMessengerPlugin()
        let channel = FlutterMethodChannel(name: "deskus_messenger", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(plugin, channel: channel)
        FlutterEventChannel(name: "deskus_messenger/unread", binaryMessenger: registrar.messenger()).setStreamHandler(plugin)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "configure":
            let host = URL(string: args["host"] as? String ?? "") ?? URL(string: "https://app.deskus.ru")!
            let renderer = DeskusRenderer(rawValue: args["renderer"] as? String ?? "") ?? .native
            Deskus.configure(appKey: args["appKey"] as? String ?? "", host: host, appearance: Self.appearance(args["appearance"]), renderer: renderer)
            result(nil)
        case "setAppearance":
            Deskus.setAppearance(Self.appearance(args["appearance"]))
            result(nil)
        case "login":
            run(result) { try await Deskus.login(userToken: args["userToken"] as? String ?? "") }
        case "loginAnonymous":
            run(result) { try await Deskus.loginAnonymous() }
        case "logout":
            run(result) { await Deskus.logout() }
        case "present":
            let appearance = Self.appearance(args["appearance"])
            Task { @MainActor in Deskus.present(ticket: args["ticket"] as? String, appearance: appearance) }
            result(nil)
        case "setPushToken":
            if let data = Self.bytes(fromHex: args["token"] as? String ?? "") { Deskus.setDeviceToken(data) }
            result(nil)
        case "showPush":
            // На iOS уведомление показывает система; здесь — только «пуш наш».
            result(Deskus.isDeskusPush(args["data"] as? [AnyHashable: Any] ?? [:]))
        case "unreadCount":
            Task { @MainActor in result(await Deskus.unreadCount()) }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func run(_ result: @escaping FlutterResult, _ block: @escaping () async throws -> Void) {
        Task { @MainActor in
            do {
                try await block()
                result(nil)
            } catch {
                result(FlutterError(code: "deskus", message: String(describing: error), details: nil))
            }
        }
    }

    /// Вид окна из Dart (DeskusAppearance.toMap) — тот же разбор, что у ответа сервера.
    static func appearance(_ value: Any?) -> DeskusAppearance? {
        guard let json = value as? [String: Any] else { return nil }
        return DeskusAppearance(json: json)
    }

    /// Токен APNs строкой шестнадцатеричных байтов — как отдают плагины пушей Flutter.
    static func bytes(fromHex token: String) -> Data? {
        let hex = token.filter(\.isHexDigit)
        guard !hex.isEmpty, hex.count % 2 == 0 else { return nil }
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    // MARK: Непрочитанное — потоком в Dart

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        observer = NotificationCenter.default.addObserver(forName: Deskus.unreadCountDidChange, object: nil, queue: .main) { note in
            events(note.userInfo?["unread"] as? Int ?? 0)
        }
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        return nil
    }
}
