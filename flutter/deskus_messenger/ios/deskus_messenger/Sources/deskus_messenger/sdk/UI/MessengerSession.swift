import Foundation
import SwiftUI
import UIKit

/// Что окно умеет показать: экраны и системные окна. Делает контейнер окна (UIKit).
@MainActor
protocol MessengerNavigator: AnyObject {
    /// Открыть разговор (поверх текущей вкладки).
    func showChat(_ model: ChatThreadModel)
    func showArticle(_ id: String)
    func showHelpSection(_ id: String)
    /// Перейти в раздел: вкладка, если она есть, иначе экран поверх.
    func showSection(_ section: DeskusAppearance.Section)
    func showConversationList()
    func back()
    func close()
    func openCall()
    func open(_ url: URL)
    func showImage(_ url: URL, title: String)
    func share(_ items: [Any])
    func pickPhoto(_ done: @escaping (PickedFile?) -> Void)
    func pickFile(_ done: @escaping (PickedFile?) -> Void)
    func showToast(_ text: String)
}

/// Файл, выбранный пользователем для отправки.
struct PickedFile {
    let data: Data
    let name: String
    let mimeType: String
}

/// Состояние базы знаний в окне.
struct KbState: Equatable {
    enum Status: Equatable { case idle, loading, ready, unavailable }
    var status: Status = .idle
    var base: DeskusKnowledgeBase?
    var votes: [String: Bool] = [:]

    var sections: [DeskusKnowledgeSection] { base?.sections ?? [] }
    var articles: [DeskusArticleSummary] { base?.articles ?? [] }
    var popular: [DeskusArticleSummary] { (base?.popular ?? []).compactMap { id in articles.first { $0.id == id } } }
}

/// Контакты и согласие анонимного пользователя — как их помнит виджет в браузере.
struct VisitorMemory {
    struct Lead: Codable, Equatable {
        var name: String
        var email: String
        var phone: String
    }

    private struct StoredConsent: Codable {
        let fingerprint: String
        let policyAt: Date
        let personalAt: Date
    }

    let storage: DeskusStorage

    var lead: Lead? {
        guard let raw = storage.lead, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Lead.self, from: data)
    }

    func saveLead(_ lead: Lead) {
        guard let data = try? JSONEncoder().encode(lead) else { return }
        storage.lead = String(data: data, encoding: .utf8)
    }

    /// Согласие действует, пока не поменялись тексты политики и согласия.
    func consent(fingerprint: String) -> DeskusConsent? {
        guard let raw = storage.consent, let data = raw.data(using: .utf8),
              let stored = try? JSONDecoder().decode(StoredConsent.self, from: data),
              stored.fingerprint == fingerprint
        else { return nil }
        return DeskusConsent(policyAcceptedAt: stored.policyAt, personalDataAcceptedAt: stored.personalAt)
    }

    func saveConsent(_ consent: DeskusConsent?, fingerprint: String) {
        guard let consent else {
            storage.consent = nil
            return
        }
        let stored = StoredConsent(fingerprint: fingerprint, policyAt: consent.policyAcceptedAt, personalAt: consent.personalDataAcceptedAt)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        storage.consent = String(data: data, encoding: .utf8)
    }

    /// Отпечаток текстов согласия: FNV-1a по обоим текстам.
    static func fingerprint(_ policy: String, _ consent: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (policy + "\u{0}" + consent).utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}

/// Данные открытого окна: настройки, разговоры, справка, звонок, контакты пользователя.
/// Экраны читают его, действия идут через него.
@MainActor
final class MessengerSession: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
    }

    let client: DeskusClient
    let chat: DeskusChat
    let theme = ThemeStore()
    let memory: VisitorMemory
    /// Вид только для этого окна (из `present`).
    let presentAppearance: DeskusAppearance?
    weak var navigator: MessengerNavigator?

    @Published private(set) var state: LoadState = .loading
    @Published private(set) var config: DeskusConfig?
    @Published private(set) var signedIn = false
    @Published private(set) var rows: [DeskusConversation] = []
    @Published private(set) var rowsLoading = true
    @Published private(set) var kb = KbState()
    @Published private(set) var callMode: String?
    /// Отметки согласия — для формы и отправки.
    @Published private(set) var consent: DeskusConsent?
    @Published private(set) var lead: VisitorMemory.Lead?

    /// Открытый на экране разговор — его непрочитанное не считаем.
    var visibleConversation: String?
    /// Автоответы после первого сообщения: живут до конца запуска, как в виджете — до конца вкладки.
    var autoReplies: [String: (at: Date, variant: ChatItem.AutoVariant)] = [:]
    /// Ответы на свои поля формы — уходят один раз, с контактами или первым сообщением.
    var pendingFields: [String: DeskusFieldValue]?

    private var threads: [String: ChatThreadModel] = [:]
    /// Новый разговор без сообщений: «Написать» второй раз открывает его же.
    private var draftThread: ChatThreadModel?
    private var knownSessions: [String] = []
    private var timers: [Timer] = []
    private var appearanceObserver: NSObjectProtocol?

    init(client: DeskusClient, chat: DeskusChat, presentAppearance: DeskusAppearance?) {
        self.client = client
        self.chat = chat
        self.presentAppearance = presentAppearance
        self.memory = VisitorMemory(storage: client.storage)
        appearanceObserver = NotificationCenter.default.addObserver(forName: Deskus.appearanceDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send(); self?.applyTheme() }
        }
        applyTheme()
    }

    deinit {
        if let appearanceObserver { NotificationCenter.default.removeObserver(appearanceObserver) }
    }

    // MARK: Загрузка

    func load() async {
        if config == nil { state = .loading }
        do {
            let config = try await chat.config(refresh: true)
            signedIn = await client.isSignedIn
            self.config = config
            lead = signedIn ? nil : memory.lead
            consent = memory.consent(fingerprint: consentFingerprint)
            applyTheme()
            // «Только чат» по разговорам решает, что открыть, — ждём их; с разделами окно видно сразу.
            if mode == .chat { await refreshRows() }
            state = .ready
            async let rowsDone: Void = mode == .chat ? () : refreshRows()
            async let kbDone: Void = config.widget.knowledgeBase ? loadKb() : ()
            callMode = try? await chat.callAvailability()
            _ = await (rowsDone, kbDone)
        } catch {
            if config == nil { state = .failed((error as? DeskusError)?.userMessage ?? "Не удалось открыть чат поддержки.") }
        }
    }

    /// Пока окно открыто: разговоры — раз в 20 с, настройки (график, команда) — раз в 5 минут.
    func startTimers() {
        stopTimers()
        timers.append(Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshRows() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.reloadConfig() }
        })
    }

    func stopTimers() {
        timers.forEach { $0.invalidate() }
        timers = []
    }

    /// Окно закрыли: таймеры и живые ленты разговоров — стоп.
    func shutdown() {
        stopTimers()
        threads.values.forEach { $0.stop() }
        draftThread?.stop()
    }

    private func reloadConfig() async {
        guard let fresh = try? await chat.config(refresh: true) else { return }
        config = fresh
        applyTheme()
        callMode = try? await chat.callAvailability()
    }

    func refreshRows() async {
        guard config != nil else { return }
        do {
            var list = try await chat.conversations(known: knownSessions)
            if let open = visibleConversation {
                list = list.map { $0.id == open && $0.unread > 0 ? $0.zeroUnread() : $0 }
            }
            rows = list
            for row in list where !knownSessions.contains(row.id) { knownSessions.append(row.id) }
        } catch {}
        rowsLoading = false
    }

    func loadKb() async {
        guard kb.status != .loading else { return }
        if kb.status == .idle { kb.status = .loading }
        do {
            let base = try await chat.knowledgeBase()
            kb.base = base
            kb.status = base.published ? .ready : .unavailable
        } catch {
            if kb.base == nil { kb.status = .unavailable }
        }
    }

    // MARK: Вид

    /// Вид окна: present → код (configure/setAppearance) → кабинет.
    var appearance: DeskusAppearance {
        let code = (presentAppearance ?? DeskusAppearance()).over(Deskus.appearance)
        return code.over(config?.serverAppearance)
    }

    var mode: DeskusAppearance.Mode { appearance.mode ?? .sections }

    /// Вкладки «Чата с разделами»: в порядке вида, только те, что есть у виджета.
    var sections: [DeskusAppearance.Section] {
        guard let config else { return [.messages] }
        let codeSections = (presentAppearance?.sections ?? Deskus.appearance?.sections)
        var list: [DeskusAppearance.Section]
        if let codeSections {
            list = codeSections.filter { config.available($0) }
        } else if !config.serverSections.isEmpty {
            list = config.serverSections
        } else {
            list = (config.serverAppearance.sections ?? DeskusAppearance.Section.allCases).filter { config.available($0) }
        }
        return DeskusAppearance.normalizeSections(list)
    }

    func applyTheme() {
        let look = appearance
        let base = config?.serverPalettes ?? .default
        // Свои цвета из кода — палитры заново теми же формулами; цвета кабинета уже в палитрах сервера.
        let codeColors = (presentAppearance?.colors).map { $0.over(Deskus.appearance?.colors) } ?? Deskus.appearance?.colors
        theme.update(palettes: base.applying(codeColors), theme: look.theme ?? .system)
    }

    // MARK: Производное

    var settings: DeskusWidgetSettings? {
        guard let widget = config?.widget else { return nil }
        return signedIn ? widget.forSignedInUser() : widget
    }

    var offline: Bool { !(config?.runtime.schedule.online ?? true) }
    var schedule: DeskusSchedule { config?.runtime.schedule ?? .alwaysOnline }
    var chatMode: DeskusChatMode { settings?.chatMode(offline: offline) ?? .chat }
    var canWrite: Bool { chatMode != .messengers && chatMode != .hidden }
    var brandName: String { config?.brandName ?? "Поддержка" }
    var logoURL: URL? { config?.logoURL }
    var team: [DeskusPerson] { settings?.team == true ? (config?.runtime.team ?? []) : [] }
    var replyTime: String { settings?.replyTime ?? "auto" }
    var median: Double? { config?.runtime.medianMinutes }
    var promise: String { DeskusFormat.promise(replyTime: replyTime, median: median, offline: offline, answerAt: schedule.answerAt) }
    var operatorStatus: String { DeskusFormat.operatorStatus(replyTime: replyTime, median: median) }
    var teamLine: String { settings?.team == true ? DeskusFormat.teamLine(team, label: DeskusFormat.teamLabel(replyTime: replyTime, median: median)) : "" }
    var formFields: [DeskusFormField] { signedIn ? [] : (config?.runtime.formFields ?? []) }
    var showsCall: Bool { settings?.calls == true && callMode != nil }

    var unreadTotal: Int {
        rows.reduce(0) { $0 + ($1.id == visibleConversation ? 0 : $1.unread) }
    }

    var consentFingerprint: String {
        VisitorMemory.fingerprint(config?.widget.policyText ?? "", config?.widget.consentText ?? "")
    }

    var consentNeeded: Bool { (settings?.effectiveConsent ?? false) && consent == nil }

    /// Контакты известны: форму «Как к вам обратиться?» не спрашиваем.
    var knownContacts: Bool {
        if signedIn { return true }
        guard let lead else { return false }
        return !(lead.name.isEmpty && lead.email.isEmpty && lead.phone.isEmpty)
    }

    /// Что показать в новом разговоре до первого сообщения: форму контактов, только согласие или ничего.
    func prechatForNew() -> ChatThreadModel.Prechat {
        guard let settings else { return .none }
        let ask = settings.effectiveAskContacts
        if ask == .before && (!knownContacts || consentNeeded) { return .form }
        if ask != .before && consentNeeded { return .consent }
        return .none
    }

    // MARK: Контакты и согласие

    func acceptConsent(policyAt: Date?, personalAt: Date?) {
        let now = Date()
        let value = DeskusConsent(policyAcceptedAt: policyAt ?? now, personalDataAcceptedAt: personalAt ?? now)
        consent = value
        memory.saveConsent(value, fingerprint: consentFingerprint)
    }

    func dropConsent() {
        consent = nil
        memory.saveConsent(nil, fingerprint: consentFingerprint)
    }

    func saveLead(_ value: VisitorMemory.Lead) {
        guard !signedIn else { return }
        lead = value
        memory.saveLead(value)
    }

    /// Контакты для отправки с сообщением.
    var outgoingContacts: DeskusContacts? {
        let fields = pendingFields ?? [:]
        guard let lead, !signedIn else { return fields.isEmpty ? nil : DeskusContacts(fields: fields) }
        return DeskusContacts(name: lead.name, email: lead.email, phone: lead.phone, fields: fields)
    }

    var outgoingConsent: DeskusConsent? { settings?.effectiveConsent == true ? consent : nil }

    // MARK: Разговоры

    /// Модель разговора: существующего по id или нового (`nil`).
    func thread(for id: String?) -> ChatThreadModel {
        if let id, let known = threads[id] { return known }
        if id == nil, let draft = draftThread, draft.convId == nil, !draft.hasSentMessages { return draft }
        let model = ChatThreadModel(session: self, sessionId: id)
        if let id { threads[id] = model } else { draftThread = model }
        return model
    }

    /// Модель ушла в новый разговор («Начать новый разговор»): прежний id больше не её —
    /// открыть прежний разговор из списка значит создать для него свою модель.
    func detach(_ model: ChatThreadModel) {
        threads = threads.filter { $0.value !== model }
        draftThread = model
    }

    /// Разговор получил id на сервере (первое сообщение) или ушёл в новый.
    func register(_ model: ChatThreadModel, as id: String) {
        threads = threads.filter { $0.value !== model }
        threads[id] = model
        if !knownSessions.contains(id) { knownSessions.insert(id, at: 0) }
    }

    func openConversation(_ id: String?) {
        guard config != nil else { return }
        let model = thread(for: id)
        if id == nil, model.convId == nil, model.prechat == .none { model.prechat = prechatForNew() }
        if let id { rows = rows.map { $0.id == id ? $0.zeroUnread() : $0 } }
        navigator?.showChat(model)
    }

    /// Разговор из пуша: номер обращения → разговор; не нашёлся — список разговоров.
    func openTicket(_ ticket: String?) async {
        guard let ticket, !ticket.isEmpty else { return }
        if let id = try? await chat.conversation(forTicket: ticket) {
            if mode == .sections { navigator?.showSection(.messages) }
            openConversation(id)
        } else {
            navigator?.showConversationList()
        }
    }

    // MARK: Помощь

    func vote(_ articleId: String, helpful: Bool) {
        kb.votes[articleId] = helpful
        Task { await chat.articleFeedback(id: articleId, helpful: helpful) }
    }

    // MARK: Внешнее

    func toast(_ text: String) { navigator?.showToast(text) }

    /// Ссылка мессенджера по значению из настроек: @username, номер или адрес (как `messengerHref` виджета).
    nonisolated static func messengerURL(_ kind: String, _ value: String) -> URL? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return nil }
        if v.lowercased().hasPrefix("http://") || v.lowercased().hasPrefix("https://") || v.lowercased().hasPrefix("viber://") { return URL(string: v) }
        func strip(_ s: String, _ pattern: String) -> String { s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive]) }
        let digits = v.filter(\.isNumber)
        switch kind {
        case "viber": return URL(string: "viber://chat?number=%2B\(digits)")
        case "max": return URL(string: "https://max.ru/\(strip(strip(v, "^@"), "^(https?://)?max\\.ru/"))")
        case "avito": return URL(string: "https://www.avito.ru/\(strip(strip(v, "^/+"), "^(https?://)?(www\\.)?avito\\.ru/"))")
        case "telegram": return URL(string: "https://t.me/\(strip(strip(v, "^@"), "^t\\.me/"))")
        case "whatsapp": return URL(string: "https://wa.me/\(digits)")
        case "vk": return URL(string: "https://vk.com/\(strip(strip(v, "^@"), "^vk\\.com/"))")
        case "instagram": return URL(string: "https://instagram.com/\(strip(strip(v, "^@"), "^instagram\\.com/"))")
        default: return nil
        }
    }
}

extension DeskusConversation {
    func zeroUnread() -> DeskusConversation {
        DeskusConversation(id: id, isClosed: isClosed, operator: self.operator, title: title, preview: preview, updatedAt: updatedAt, unread: 0, rating: rating)
    }

    init(id: String, isClosed: Bool, operator: DeskusPerson?, title: String, preview: Preview?, updatedAt: Date?, unread: Int, rating: Int?) {
        self.id = id
        self.isClosed = isClosed
        self.operator = `operator`
        self.title = title
        self.preview = preview
        self.updatedAt = updatedAt
        self.unread = unread
        self.rating = rating
    }
}
