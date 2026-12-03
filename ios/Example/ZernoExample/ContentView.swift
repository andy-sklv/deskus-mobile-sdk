import SwiftUI
import DeskusMessenger

/// Главный экран примера: заказы «Зерна» и кнопка «Чат с поддержкой» с числом непрочитанных.
struct ContentView: View {
    @State private var unread = 0
    @State private var signedIn = false
    @State private var status: String?
    @State private var busy = false

    private let brown = Color(red: 0.47, green: 0.29, blue: 0.18)
    private var demoToken: String { (Bundle.main.infoDictionary?["DeskusDemoToken"] as? String ?? "").trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                Section("Мои заказы") {
                    order("Бразилия Сантос, 1 кг", "Доставлен 26 ноября")
                    order("Эфиопия Иргачефф, 250 г", "Обжариваем · отправим завтра")
                }
                Section("Поддержка") {
                    Button {
                        Deskus.present()
                    } label: {
                        HStack {
                            Label("Чат с поддержкой", systemImage: "bubble.left.and.bubble.right.fill")
                            Spacer()
                            if unread > 0 {
                                Text("\(unread)")
                                    .font(.footnote.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(brown))
                                    .accessibilityLabel("Непрочитанных: \(unread)")
                            }
                        }
                    }
                    .accessibilityIdentifier("support-chat")
                }
                Section {
                    if signedIn {
                        Button("Выйти", role: .destructive) { Task { await logout() } }
                            .accessibilityIdentifier("logout")
                    } else {
                        Button("Войти как Мария") { Task { await login() } }
                            .disabled(demoToken.isEmpty || busy)
                            .accessibilityIdentifier("login")
                    }
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Аккаунт")
                } footer: {
                    Text(signedIn ? "Переписка общая на все ваши телефоны и личный кабинет." : "Без входа вы пишете в поддержку анонимно.")
                }
            }
            .navigationTitle("Зерно")
            .tint(brown)
        }
        .task { unread = await Deskus.unreadCount() }
        .onReceive(NotificationCenter.default.publisher(for: Deskus.unreadCountDidChange)) { note in
            unread = note.userInfo?["unread"] as? Int ?? unread
        }
    }

    private func order(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func login() async {
        busy = true
        defer { busy = false }
        do {
            try await Deskus.login(userToken: demoToken)
            signedIn = true
            status = "Вы вошли как Мария"
            unread = await Deskus.unreadCount()
        } catch {
            status = "\(error)"
        }
    }

    private func logout() async {
        await Deskus.logout()
        signedIn = false
        status = "Вы вышли"
        unread = await Deskus.unreadCount()
    }
}
