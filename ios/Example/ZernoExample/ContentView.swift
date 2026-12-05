import SwiftUI
import DeskusMessenger

/// Главный экран примера: заказы «Зерна», кнопка «Чат с поддержкой» с числом
/// непрочитанных и настройки вида окна чата из кода.
struct ContentView: View {
    @State private var unread = 0
    @State private var signedIn = false
    @State private var status: String?
    @State private var busy = false
    @State private var unreadSubscription: DeskusSubscription?
    @State private var recent: [DeskusConversation] = []

    /// Вид окна из кода: «как в кабинете» — значит, не задавать.
    @AppStorage("zerno.chat.mode") private var mode = "cabinet"
    @AppStorage("zerno.chat.theme") private var theme = "cabinet"
    @AppStorage("zerno.chat.brand") private var brandColors = false
    @AppStorage("zerno.chat.web") private var webWindow = false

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
                        Deskus.present(renderer: webWindow ? .web : nil)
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
                    // Свой экран на слое данных Deskus.chat: последние разговоры.
                    ForEach(recent) { row in
                        Button {
                            Deskus.present()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.previewLine).lineLimit(1)
                                Text(row.isClosed ? "Завершён" : "Открыт").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
                Section {
                    Picker("Окно", selection: $mode) {
                        Text("Как в кабинете").tag("cabinet")
                        Text("Только чат").tag("chat")
                        Text("С разделами").tag("sections")
                    }
                    .accessibilityIdentifier("chat-mode")
                    Picker("Тема", selection: $theme) {
                        Text("Как в кабинете").tag("cabinet")
                        Text("Как в системе").tag("system")
                        Text("Светлая").tag("light")
                        Text("Тёмная").tag("dark")
                    }
                    .accessibilityIdentifier("chat-theme")
                    Toggle("Цвета «Зерна»", isOn: $brandColors)
                    Toggle("Прежнее веб-окно", isOn: $webWindow)
                } header: {
                    Text("Вид окна чата")
                } footer: {
                    Text("Заданное здесь главнее настроек приложения в кабинете Дескуса. Открытое окно перекрашивается сразу.")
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
        .task {
            applyAppearance()
            unreadSubscription = Deskus.addUnreadListener { unread = $0 }
            await loadRecent()
        }
        .onChange(of: mode) { _ in applyAppearance() }
        .onChange(of: theme) { _ in applyAppearance() }
        .onChange(of: brandColors) { _ in applyAppearance() }
        .onChange(of: unread) { _ in Task { await loadRecent() } }
    }

    private func order(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle).font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// Вид окна из кода: режим, тема и свои цвета.
    private func applyAppearance() {
        let colors = brandColors
            ? DeskusAppearance.Colors(primary: "#7A4A2E", background: "#FFFBF5", text: "#2B1D14", darkBackground: "#1B1410", darkText: "#F3E9DF")
            : nil
        Deskus.setAppearance(DeskusAppearance(
            mode: DeskusAppearance.Mode(rawValue: mode),
            theme: DeskusAppearance.Theme(rawValue: theme),
            colors: colors
        ))
    }

    private func loadRecent() async {
        recent = Array(((try? await Deskus.chat.conversations()) ?? []).prefix(2))
    }

    private func login() async {
        busy = true
        defer { busy = false }
        do {
            try await Deskus.login(userToken: demoToken)
            signedIn = true
            status = "Вы вошли как Мария"
            unread = await Deskus.unreadCount()
            await loadRecent()
        } catch {
            status = "\(error)"
        }
    }

    private func logout() async {
        await Deskus.logout()
        signedIn = false
        status = "Вы вышли"
        unread = await Deskus.unreadCount()
        recent = []
    }
}
