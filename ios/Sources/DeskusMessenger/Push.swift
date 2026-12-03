import Foundation

/// Пуш Дескуса о новом ответе поддержки.
///
/// Сервер кладёт в уведомление свой ключ `deskus`:
/// `{"aps": {...}, "deskus": {"v": 1, "ticket": "T-1042", "app": "dma_…"}}`.
/// Всё остальное в `userInfo` — пуши самого приложения, SDK их не трогает.
public struct DeskusPush: Equatable {
    /// Номер обращения, в котором ответили (`T-1042`), — чтобы открыть сразу его.
    public let ticketCode: String?
    /// Ключ приложения, для которого отправлен пуш.
    public let appKey: String?

    static func parse(_ userInfo: [AnyHashable: Any]) -> DeskusPush? {
        guard let raw = userInfo["deskus"] else { return nil }
        if let dict = raw as? [String: Any] {
            return DeskusPush(ticketCode: dict["ticket"] as? String, appKey: dict["app"] as? String)
        }
        // Пуш, пересланный из уведомления с плоскими строковыми полями.
        if let flag = raw as? String, flag == "1" {
            return DeskusPush(ticketCode: userInfo["deskus_ticket"] as? String, appKey: userInfo["deskus_app"] as? String)
        }
        return nil
    }
}

extension Data {
    /// Токен APNs строкой, как его ждёт сервер: шестнадцатеричные байты подряд.
    var deskusHexToken: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
