import Foundation
import SwiftUI
import UIKit

/// Строка ленты: сообщение, событие или автоответ.
struct ChatItem: Identifiable, Equatable {
    enum Kind: Equatable { case text, event, auto }
    enum Status: Equatable { case sending, failed }
    enum AutoVariant: Equatable { case offline, sent }

    var id: String
    var kind: Kind
    var from: DeskusMessage.Sender?
    var author: DeskusPerson?
    var isAI = false
    var text = ""
    var quote: DeskusQuote?
    var attachments: [DeskusAttachment] = []
    var at: Date
    var reaction: String?
    var status: Status?
    var read = false
    var autoVariant: AutoVariant?

    var isMine: Bool { from == .visitor }

    init(message m: DeskusMessage, readUpTo: Date?) {
        id = m.id
        kind = m.kind == .event ? .event : .text
        from = m.kind == .event ? nil : m.from
        author = m.author
        isAI = m.isAI
        text = m.text
        quote = m.quote
        attachments = m.attachments
        at = m.at
        reaction = m.reaction
        read = m.from == .visitor && Self.isRead(m.at, readUpTo)
    }

    init(localId: String, text: String, attachments: [DeskusAttachment], quote: DeskusQuote?, at: Date) {
        id = localId
        kind = .text
        from = .visitor
        self.text = text
        self.attachments = attachments
        self.quote = quote
        self.at = at
        status = .sending
    }

    init(autoFor conversation: String, at: Date, variant: AutoVariant) {
        id = "auto-\(conversation)"
        kind = .auto
        self.at = at
        autoVariant = variant
    }

    static func isRead(_ at: Date, _ readUpTo: Date?) -> Bool {
        guard let readUpTo else { return false }
        return readUpTo.timeIntervalSince(at) >= -0.5
    }
}

/// Лента разговора как у виджета (`mergeMessages`, `applyReadUpTo`, `applyReaction`).
enum ChatMerge {
    /// Слить нить в ленту: новые — по времени, исправленные — на место, удалённые — прочь.
    /// Свои неотправленные (со статусом) остаются в конце.
    static func merge(_ current: [ChatItem], _ incoming: [DeskusMessage], readUpTo: Date?) -> [ChatItem] {
        var byId: [String: ChatItem] = [:]
        var order: [String] = []
        var seen = Set<String>()
        for item in current where item.status == nil && item.kind != .auto {
            byId[item.id] = item
            if seen.insert(item.id).inserted { order.append(item.id) }
        }
        let pending = current.filter { $0.status != nil }
        for message in incoming {
            if message.deleted {
                byId[message.id] = nil
                continue
            }
            if seen.insert(message.id).inserted { order.append(message.id) }
            byId[message.id] = ChatItem(message: message, readUpTo: readUpTo)
        }
        // По времени; при равном — в порядке прихода.
        var indexed: [(index: Int, item: ChatItem)] = []
        for (index, id) in order.enumerated() {
            if let item = byId[id] { indexed.append((index, item)) }
        }
        indexed.sort { a, b in a.item.at == b.item.at ? a.index < b.index : a.item.at < b.item.at }
        let confirmed: [ChatItem] = indexed.map { $0.item }
        return confirmed + pending.filter { byId[$0.id] == nil }
    }

    /// «Прочитано» поменялось без новых сообщений — пересчитать у своих.
    static func applyReadUpTo(_ items: [ChatItem], _ readUpTo: Date?) -> [ChatItem] {
        guard let readUpTo else { return items }
        return items.map { item in
            guard item.isMine, !item.read, item.status == nil, ChatItem.isRead(item.at, readUpTo) else { return item }
            var copy = item
            copy.read = true
            return copy
        }
    }

    static func applyReaction(_ items: [ChatItem], id: String, reaction: String?) -> [ChatItem] {
        items.map { item in
            guard item.id == id else { return item }
            var copy = item
            copy.reaction = reaction
            return copy
        }
    }

    /// Автоответ — сразу после первого сообщения пользователя.
    static func placeAuto(_ items: [ChatItem], auto: ChatItem?) -> [ChatItem] {
        var list = items.filter { $0.kind != .auto }
        guard let auto, let first = list.firstIndex(where: { $0.isMine }) else { return list }
        list.insert(auto, at: first + 1)
        return list
    }
}

/// Один разговор в окне: лента, отправка, «печатает», закрытие, оценка, форма контактов.
@MainActor
final class ChatThreadModel: ObservableObject, Identifiable {
    enum Prechat: Equatable { case none, form, done, consent }

    struct Rating: Equatable {
        var score: Int?
        var effort: Int?
        var comment = ""
        var sent = false
        var sending = false
    }

    private struct Outgoing {
        let localId: String
        let text: String
        let attachments: [DeskusAttachment]
        let quote: (id: String?, author: String, text: String)?
        let asForm: Bool
    }

    let id = UUID()
    private weak var session: MessengerSession?

    /// Id разговора: у нового — придуман здесь и станет настоящим с первым сообщением.
    @Published private(set) var sessionId: String
    /// Разговор есть на сервере.
    @Published private(set) var convId: String?
    @Published private(set) var items: [ChatItem] = []
    @Published private(set) var conversationOperator: DeskusPerson?
    @Published private(set) var closed = false
    @Published private(set) var closedBy: String?
    @Published var rating = Rating()
    @Published var prechat: Prechat = .none
    @Published private(set) var typing = false
    @Published private(set) var typingAuthor: DeskusTypingAuthor?
    @Published private(set) var formSent = false
    @Published private(set) var loading = false
    @Published private(set) var live = false
    /// Галочки отмечены в этом разговоре — показать «Согласия приняты» до первого сообщения.
    @Published var consentJustGiven = false

    private var readUpTo: Date?
    private var feed: ConversationFeed?
    private var pending: [String: Outgoing] = [:]
    private var typingReset: DispatchWorkItem?
    private var readTask: DispatchWorkItem?
    private var lastReadOperatorId: String?
    private var typingSent: (at: Date, active: Bool) = (.distantPast, false)

    /// Разговор на экране: опрос чаще, ответы помечаются прочитанными.
    var visible = false {
        didSet {
            feed?.foreground = visible
            if visible {
                session?.visibleConversation = convId
                scheduleRead()
            } else if session?.visibleConversation == convId {
                session?.visibleConversation = nil
            }
        }
    }

    var hasSentMessages: Bool { items.contains { $0.kind == .text } }

    init(session: MessengerSession, sessionId: String?) {
        self.session = session
        self.sessionId = sessionId ?? DeskusChat.newSessionId()
        self.convId = sessionId
        self.loading = sessionId != nil
    }

    func start() {
        guard feed == nil, let convId, let session else { return }
        let feed = session.chat.feed(sessionId: convId) { [weak self] event in self?.handle(event) }
        feed.foreground = visible
        self.feed = feed
        feed.start()
    }

    func stop() {
        feed?.stop()
        feed = nil
    }

    func reload() { feed?.refresh(incremental: false) }

    // MARK: События

    private func handle(_ event: DeskusChatEvent) {
        switch event {
        case .thread(let thread, let incremental):
            apply(thread, incremental: incremental)
        case .typing(let active, let author, let hold):
            guard !closed else { return }
            typingReset?.cancel()
            typing = active
            typingAuthor = active ? author : nil
            if active {
                let item = DispatchWorkItem { [weak self] in
                    self?.typing = false
                    self?.typingAuthor = nil
                }
                typingReset = item
                DispatchQueue.main.asyncAfter(deadline: .now() + hold, execute: item)
            }
        case .reaction(let messageId, let reaction):
            items = ChatMerge.applyReaction(items, id: messageId, reaction: reaction)
        case .closed:
            Task { await session?.refreshRows() }
        case .connection(let up):
            live = up
        }
    }

    private func apply(_ thread: DeskusThread, incremental: Bool) {
        loading = false
        guard let conv = thread.conversation else { return }
        readUpTo = conv.readUpTo
        let incomingOperator = thread.messages.filter { $0.kind == .text && $0.from == .operator && !$0.deleted }
        var list = ChatMerge.merge(incremental ? items : items.filter { $0.status != nil }, thread.messages, readUpTo: conv.readUpTo)
        list = ChatMerge.applyReadUpTo(list, conv.readUpTo)
        if let auto = session?.autoReplies[conv.id] {
            list = ChatMerge.placeAuto(list, auto: ChatItem(autoFor: conv.id, at: auto.at, variant: auto.variant))
        }
        if list != items { items = list }
        if let person = conv.operator { conversationOperator = person }
        closed = conv.isClosed
        closedBy = conv.closedBy
        // Оценка — на закрытие: разговор закрыли снова, а прежняя была — спрашиваем заново.
        if let r = conv.rating {
            rating = Rating(score: r.score, effort: r.effort, comment: r.comment ?? "", sent: true)
        } else if rating.sent {
            rating = Rating()
        }
        if !incomingOperator.isEmpty {
            typing = false
            typingAuthor = nil
        }
        scheduleRead()
    }

    /// Пользователь видит ответы — «Прочитано» у поддержки и ноль непрочитанных.
    private func scheduleRead() {
        guard visible, let convId, let session else { return }
        guard let last = items.last(where: { $0.kind == .text && $0.from == .operator })?.id, last != lastReadOperatorId else { return }
        readTask?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.visible, UIApplication.shared.applicationState == .active else { return }
            self.lastReadOperatorId = last
            Task {
                try? await session.chat.markRead(sessionId: convId)
                await session.refreshRows()
            }
        }
        readTask = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: item)
    }

    // MARK: Отправка

    func send(text: String, attachments: [DeskusAttachment], quote: (id: String?, author: String, text: String)?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        if closed { startNew() }
        let localId = "local-\(UUID().uuidString.prefix(8).lowercased())"
        let shownQuote = quote.map { DeskusQuote(author: $0.author, text: $0.text) }
        items.append(ChatItem(localId: localId, text: trimmed, attachments: attachments, quote: shownQuote, at: Date()))
        let payload = Outgoing(localId: localId, text: trimmed, attachments: attachments, quote: quote, asForm: false)
        pending[localId] = payload
        consentJustGiven = false
        Task { await deliver(payload) }
    }

    func retry(_ localId: String) {
        guard let payload = pending[localId] else { return }
        setStatus(localId, .sending)
        Task { await deliver(payload) }
    }

    /// Заявка (режим «Оставить заявку»): контакты и вопрос одним сообщением.
    func submitForm(lead: VisitorMemory.Lead, fields: [String: DeskusFieldValue], message: String, consent: (Date?, Date?)?) {
        guard let session else { return }
        if let consent { session.acceptConsent(policyAt: consent.0, personalAt: consent.1) }
        session.saveLead(lead)
        if !fields.isEmpty { session.pendingFields = fields }
        if closed { startNew() }
        let localId = "local-\(UUID().uuidString.prefix(8).lowercased())"
        items.append(ChatItem(localId: localId, text: message, attachments: [], quote: nil, at: Date()))
        let payload = Outgoing(localId: localId, text: message, attachments: [], quote: nil, asForm: true)
        pending[localId] = payload
        Task {
            if await deliver(payload) { formSent = true }
        }
    }

    @discardableResult
    private func deliver(_ payload: Outgoing, attempt: Int = 0) async -> Bool {
        guard let session else { return false }
        let target = sessionId
        do {
            let result = try await session.chat.sendRaw(
                payload.text,
                attachments: payload.attachments,
                sessionId: target,
                replyTo: payload.quote.map { (messageId: $0.id, text: $0.text) },
                contacts: session.outgoingContacts,
                consent: session.outgoingConsent
            )
            pending[payload.localId] = nil
            session.pendingFields = nil
            let wasNew = convId == nil
            if result.sessionId != sessionId { sessionId = result.sessionId }
            convId = result.sessionId
            if wasNew || result.created { session.register(self, as: result.sessionId) }
            if !result.messageId.isEmpty && items.contains(where: { $0.id == result.messageId }) {
                // Живые события успели принести это сообщение раньше ответа — своё убираем.
                items.removeAll { $0.id == payload.localId }
            } else {
                items = items.map { item in
                    guard item.id == payload.localId else { return item }
                    var copy = item
                    copy.id = result.messageId.isEmpty ? item.id : result.messageId
                    copy.at = result.at
                    copy.status = nil
                    return copy
                }
            }
            if result.created { afterFirstMessage(result, asForm: payload.asForm) }
            if visible { session.visibleConversation = convId }
            start()
            feed?.refresh(incremental: true)
            await session.refreshRows()
            return true
        } catch let failure as DeskusAPIFailure where failure.status == 409 && failure.code == "conversation_closed" && attempt == 0 {
            // После закрытия — новый разговор: переносим сообщение в него.
            let moved = items.first { $0.id == payload.localId }
            startNew()
            if let moved { items.append(moved) }
            return await deliver(payload, attempt: 1)
        } catch let failure as DeskusAPIFailure where failure.status == 400 && failure.code == "consent_required" {
            session.dropConsent()
            prechat = session.settings?.effectiveAskContacts == .before ? .form : .consent
            setStatus(payload.localId, .failed)
            session.toast("Отметьте согласие — и отправьте ещё раз")
            return false
        } catch {
            setStatus(payload.localId, .failed)
            let message = (error as? DeskusAPIFailure)?.message ?? (error as? DeskusError)?.userMessage
            if let message { session.toast(message) }
            return false
        }
    }

    private func afterFirstMessage(_ result: DeskusSendResult, asForm: Bool) {
        guard let session, let settings = session.settings else { return }
        let variant: ChatItem.AutoVariant = session.chatMode == .message ? .offline : .sent
        session.autoReplies[result.sessionId] = (result.at, variant)
        let text = variant == .offline ? settings.offlineText : settings.afterSend
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !asForm {
            items = ChatMerge.placeAuto(items, auto: ChatItem(autoFor: result.sessionId, at: result.at, variant: variant))
        }
        // Контакты после первого сообщения: спросить, если ещё не знаем.
        if settings.effectiveAskContacts == .after && !session.knownContacts {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self, self.convId == result.sessionId, self.prechat == .none else { return }
                self.prechat = .form
            }
        }
    }

    private func setStatus(_ localId: String, _ status: ChatItem.Status) {
        items = items.map { item in
            guard item.id == localId else { return item }
            var copy = item
            copy.status = status
            return copy
        }
    }

    /// Новый разговор в этом же окне — после закрытого.
    func startNew() {
        stop()
        session?.detach(self)
        if visible, session?.visibleConversation == convId { session?.visibleConversation = nil }
        sessionId = DeskusChat.newSessionId()
        convId = nil
        items = []
        conversationOperator = nil
        closed = false
        closedBy = nil
        rating = Rating()
        typing = false
        typingAuthor = nil
        formSent = false
        readUpTo = nil
        lastReadOperatorId = nil
        prechat = session?.prechatForNew() ?? .none
    }

    // MARK: Форма контактов и согласие

    func submitPrechat(lead: VisitorMemory.Lead, fields: [String: DeskusFieldValue], consent: (Date?, Date?)?) {
        guard let session else { return }
        if let consent { session.acceptConsent(policyAt: consent.0, personalAt: consent.1) }
        let merged = VisitorMemory.Lead(
            name: lead.name.isEmpty ? session.lead?.name ?? "" : lead.name,
            email: lead.email.isEmpty ? session.lead?.email ?? "" : lead.email,
            phone: lead.phone.isEmpty ? session.lead?.phone ?? "" : lead.phone
        )
        let hasContacts = !(merged.name.isEmpty && merged.email.isEmpty && merged.phone.isEmpty)
        if !fields.isEmpty { session.pendingFields = fields }
        if hasContacts { session.saveLead(merged) }
        prechat = prechat == .consent ? .none : .done
        if prechat == .none { consentJustGiven = true }
        guard let convId, hasContacts || !fields.isEmpty else { return }
        let contacts = DeskusContacts(name: merged.name, email: merged.email, phone: merged.phone, fields: fields)
        Task {
            do {
                try await session.chat.saveContacts(sessionId: convId, contacts: contacts, consent: session.outgoingConsent)
                session.pendingFields = nil
            } catch {
                session.toast((error as? DeskusError)?.userMessage ?? "Контакты не сохранились — попробуйте ещё раз")
            }
        }
    }

    // MARK: Завершение и оценка

    func end() {
        guard let convId, let session else { return }
        Task {
            do {
                try await session.chat.close(sessionId: convId)
                closed = true
                closedBy = "visitor"
                typing = false
                feed?.refresh(incremental: true)
                await session.refreshRows()
            } catch {
                session.toast("Не получилось завершить разговор — попробуйте ещё раз")
            }
        }
    }

    func submitRating() {
        guard let convId, let session, rating.score != nil || rating.effort != nil, !rating.sending else { return }
        rating.sending = true
        let value = rating
        Task {
            do {
                try await session.chat.rate(sessionId: convId, score: value.score, effort: value.effort, comment: value.comment)
                rating.sent = true
            } catch {
                session.toast("Оценка не ушла — попробуйте ещё раз")
            }
            rating.sending = false
            await session.refreshRows()
        }
    }

    // MARK: «Печатает» пользователя

    func draftChanged(_ text: String) {
        guard let convId, let session else { return }
        let active = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let now = Date()
        if typingSent.active == active && (!active || now.timeIntervalSince(typingSent.at) < 2.5) { return }
        typingSent = (now, active)
        Task { await session.chat.typing(sessionId: convId, active: active) }
    }

    /// Переписка текстом — «Поделиться перепиской».
    func transcript(brand: String) -> String {
        var lines = ["Переписка с «\(brand)»", ""]
        for item in items {
            switch item.kind {
            case .event:
                lines.append("— \(item.text) (\(DeskusFormat.clock(item.at)))")
            case .text:
                let who = item.isMine ? "Вы" : (item.author?.name ?? brand)
                lines.append("\(who), \(DeskusFormat.dayLabel(item.at)) \(DeskusFormat.clock(item.at)):")
                if !item.text.isEmpty { lines.append(item.text) }
                for file in item.attachments { lines.append("[\(file.name)]\(file.url.map { " \($0.absoluteString)" } ?? "")") }
                lines.append("")
            case .auto:
                continue
            }
        }
        return lines.joined(separator: "\n")
    }
}
