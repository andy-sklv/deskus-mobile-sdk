import SwiftUI
import UserNotifications
import DeskusMessenger

/// Пример: приложение обжарки «Зерно» с чатом поддержки Дескуса.
/// Ключ приложения, адрес и демо-токен — в Config.xcconfig / Local.xcconfig.
@main
struct ZernoExampleApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let appKey = info["DeskusAppKey"] as? String ?? ""
        let host = URL(string: info["DeskusHost"] as? String ?? "") ?? URL(string: "https://app.deskus.ru")!
        Deskus.configure(appKey: appKey, host: host)

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { application.registerForRemoteNotifications() }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Deskus.setDeviceToken(deviceToken)
    }

    /// Пуш пришёл, когда приложение открыто: показываем баннер и обновляем значок.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if Deskus.isDeskusPush(notification.request.content.userInfo) { _ = await Deskus.unreadCount() }
        return [.banner, .sound, .badge]
    }

    /// Нажали на пуш: пуш Дескуса открывает чат.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        await MainActor.run { _ = Deskus.handlePush(userInfo) }
    }
}
