import SwiftUI
import UIKit

/// Кусок ленты разговора — как собирает `Thread` в виджете.
enum ThreadBlock: Identifiable {
    case intro
    case messengers
    case greeting
    case requestForm
    case prechat
    case day(String, Date)
    case group([ChatItem], showStatus: Bool)
    case auto(ChatItem.AutoVariant, String)
    case event(ChatItem)
    case consentOnly
    case consentAccepted
    case requestDone
    case rating
    case typing

    var id: String {
        switch self {
        case .intro: return "intro"
        case .messengers: return "messengers"
        case .greeting: return "greeting"
        case .requestForm: return "request-form"
        case .prechat: return "prechat"
        case .day(let key, _): return "day-\(key)"
        case .group(let items, _): return "g-\(items.first?.id ?? "")"
        case .auto(_, let id): return id
        case .event(let item): return item.id
        case .consentOnly: return "consent"
        case .consentAccepted: return "consent-ok"
        case .requestDone: return "request-done"
        case .rating: return "rating"
        case .typing: return "typing"
        }
    }

    /// Лента по состоянию разговора и режиму виджета.
    @MainActor
    static func build(model: ChatThreadModel, chatMode: DeskusChatMode, offline: Bool, askBefore: Bool, rating: Bool) -> [ThreadBlock] {
        var out: [ThreadBlock] = []
        let isNew = model.convId == nil
        if isNew { out.append(.intro) }
        if chatMode == .messengers {
            out.append(.messengers)
            return out
        }
        if isNew && chatMode != .form && !offline { out.append(.greeting) }
        if chatMode == .form && !model.formSent { out.append(.requestForm) }
        // Форма «до разговора» — сверху; «после первого сообщения» — под автоответом или в конце.
        let showsPrechat = (model.prechat == .form || model.prechat == .done) && chatMode != .form
        if showsPrechat && askBefore && (model.prechat == .form || isNew) { out.append(.prechat) }
        var prechatPlaced = askBefore

        let lastVisitor = model.items.lastIndex { $0.isMine }
        var group: [ChatItem] = []
        var lastDay = ""
        let calendar = Calendar.current
        func flush() {
            guard let first = group.first else { return }
            let lastIndex = model.items.firstIndex { $0.id == group[group.count - 1].id }
            out.append(.group(group, showStatus: first.isMine && lastIndex == lastVisitor))
            group = []
        }
        for item in model.items {
            let comps = calendar.dateComponents([.year, .month, .day], from: item.at)
            let key = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
            if key != lastDay {
                flush()
                out.append(.day(key, item.at))
                lastDay = key
            }
            switch item.kind {
            case .text:
                if let prev = group.last, prev.from != item.from || (prev.author?.name ?? "") != (item.author?.name ?? "") || prev.isAI != item.isAI { flush() }
                group.append(item)
            case .auto:
                flush()
                out.append(.auto(item.autoVariant ?? .sent, item.id))
                if !prechatPlaced && showsPrechat {
                    out.append(.prechat)
                    prechatPlaced = true
                }
            case .event:
                flush()
                out.append(.event(item))
            }
        }
        flush()
        if !prechatPlaced && showsPrechat { out.append(.prechat) }
        if model.prechat == .consent { out.append(.consentOnly) } else if model.consentJustGiven && lastVisitor == nil { out.append(.consentAccepted) }
        if chatMode == .form && model.formSent { out.append(.requestDone) }
        if model.closed && (rating || model.rating.sent) { out.append(.rating) }
        if model.typing && !model.closed { out.append(.typing) }
        return out
    }
}

/// Разговор: шапка с сотрудником, лента, поле ввода; закрытый — оценка и «Начать новый разговор».
struct ChatScreen: View {
    @ObservedObject var model: ChatThreadModel
    /// Разговор — корень окна «Только чат»: справа «Закрыть», в меню — «Все разговоры».
    var isRoot = false
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var replyTo: (id: String?, author: String, text: String)?
    @State private var showEndConfirm = false
    @StateObject private var keyboard = KeyboardWatcher()

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    // Не ленивый стек: прокрутка к последнему сообщению должна знать высоту всей ленты.
                    VStack(alignment: .leading, spacing: 6) {
                        if session.offline && session.chatMode == .message && !model.closed { offlineBanner }
                        if model.loading && model.items.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                SkeletonLine(width: 200, height: 34)
                                HStack { Spacer(); SkeletonLine(width: 150, height: 34) }
                                SkeletonLine(width: 180, height: 34)
                            }
                            .padding(.vertical, 12)
                        } else {
                            ForEach(blocks) { block in
                                ThreadBlockView(block: block, model: model) { quote in
                                    if !model.closed { replyTo = quote }
                                }
                                .id(block.id)
                            }
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .tapBackgroundHidesKeyboard()
                }
                .background(palette.bg)
                .dismissesKeyboardOnScroll()
                .onAppear { scrollDown(proxy, animated: false) }
                .onChange(of: scrollKey) { _ in scrollDown(proxy, animated: true) }
            }
            if model.closed {
                // Пока пишут комментарий к оценке, кнопка не прыгает над клавиатурой под палец.
                if !keyboard.visible {
                PrimaryButton(title: "Начать новый разговор", systemImage: "plus.bubble") {
                    replyTo = nil
                    model.startNew()
                }
                .padding(12)
                .background(palette.bg)
                .overlay(alignment: .top) { palette.border.frame(height: 1) }
                }
            } else if session.chatMode != .form && session.chatMode != .messengers {
                Composer(model: model, replyTo: $replyTo)
            }
        }
        .background(palette.bg.ignoresSafeArea())
        .onAppear {
            model.visible = true
            model.start()
        }
        .onDisappear {
            model.visible = false
            // Живые события — только у разговора на экране, как у виджета.
            model.stop()
        }
        .confirmationDialog("Завершить разговор?", isPresented: $showEndConfirm, titleVisibility: .visible) {
            Button("Завершить разговор", role: .destructive) { model.end() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Поддержка увидит, что вопрос решён. Написать снова можно в любой момент.")
        }
    }

    /// Вниз ленты — сразу и ещё раз после раскладки (картинки и длинные сообщения меняют высоту).
    private func scrollDown(_ proxy: ScrollViewProxy, animated: Bool) {
        let go = {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        go()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { go() }
    }

    private var blocks: [ThreadBlock] {
        ThreadBlock.build(
            model: model,
            chatMode: session.chatMode,
            offline: session.offline,
            askBefore: session.settings?.effectiveAskContacts == .before,
            rating: session.settings?.rating ?? false
        )
    }

    /// Что меняется в ленте — повод прокрутить вниз.
    private var scrollKey: String {
        "\(model.items.count)-\(model.typing)-\(model.prechat)-\(model.rating.score ?? 0)-\(model.rating.sent)-\(model.closed)-\(model.formSent)"
    }

    // MARK: Шапка

    private var header: some View {
        let person = model.conversationOperator
        return HStack(spacing: 8) {
            if !isRoot { BackButton() } else { Spacer().frame(width: 8) }
            HStack(spacing: 10) {
                if let person {
                    AvatarView(person: person, size: 38, presence: !session.offline && person.online != false)
                } else {
                    LogoMark(size: 38)
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let person {
                        (Text(person.short).foregroundColor(palette.text) + Text(" · \(session.brandName)").foregroundColor(palette.muted))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    } else {
                        Text(session.brandName).font(.subheadline.weight(.semibold)).foregroundColor(palette.text).lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        statusDot
                        Text(statusText).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundColor(palette.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if session.showsCall && (session.chatMode == .chat || session.chatMode == .message) {
                IconButton(systemName: "phone", label: session.callMode == "callback" ? "Заказать обратный звонок" : "Позвонить", color: palette.ink, size: 19) {
                    session.navigator?.openCall()
                }
            }
            Menu {
                if isRoot && !session.rows.isEmpty {
                    Button { session.navigator?.showConversationList() } label: { Label("Все разговоры", systemImage: "list.bullet") }
                }
                if model.hasSentMessages {
                    Button { session.navigator?.share([model.transcript(brand: session.brandName)]) } label: { Label("Поделиться перепиской", systemImage: "square.and.arrow.up") }
                }
                if !model.closed && model.hasSentMessages && session.chatMode != .form && model.convId != nil {
                    Button(role: .destructive) { showEndConfirm = true } label: { Label("Завершить разговор", systemImage: "checkmark.circle") }
                }
                if !model.hasSentMessages && !(isRoot && !session.rows.isEmpty) {
                    Text("Пока нечего показать")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(palette.text)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Ещё действия")
            if isRoot { CloseButton() }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 56)
        .background(palette.bg)
        .overlay(alignment: .bottom) { palette.border.frame(height: 1) }
    }

    private var statusDot: some View {
        Group {
            if session.offline {
                StatusDot(state: .off)
            } else if session.chatMode == .form {
                EmptyView()
            } else if let person = model.conversationOperator {
                StatusDot(state: person.online == false ? .off : .on)
            } else {
                EmptyView()
            }
        }
    }

    private var statusText: String {
        if session.offline {
            return session.schedule.answerAt.map { "Не в сети · ответим \($0)" } ?? "Не в сети · ответим в рабочее время"
        }
        if session.chatMode == .form { return "Ответим на почту в рабочее время" }
        if let person = model.conversationOperator {
            return person.online == false ? "Ответит, как только вернётся" : session.operatorStatus
        }
        return session.promise.replacingOccurrences(of: "Обычно отвечаем в течение", with: "Отвечаем в течение")
    }

    private var offlineBanner: some View {
        let email = session.settings.map { $0.effectiveAskContacts != .never && $0.askEmail } ?? false
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "moon.fill").foregroundColor(palette.ink)
            Text("Сейчас мы не на связи — ответим \(session.schedule.answerAt ?? "в рабочее время"). Сообщение дойдёт, ответ придёт сюда\(email ? " и на почту" : "").")
                .font(.footnote)
                .foregroundColor(palette.text)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.canvas))
        .accessibilityElement(children: .combine)
    }
}

/// Один кусок ленты.
struct ThreadBlockView: View {
    let block: ThreadBlock
    @ObservedObject var model: ChatThreadModel
    let onReply: ((id: String?, author: String, text: String)) -> Void
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        switch block {
        case .intro:
            VStack(spacing: 8) {
                if !session.team.isEmpty { TeamStack(people: session.team, size: 44, ring: palette.bg) } else { LogoMark(size: 52) }
                Text(session.brandName).font(.headline).foregroundColor(palette.text)
                Text(session.promise).font(.footnote).foregroundColor(palette.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .accessibilityElement(children: .combine)
        case .messengers:
            VStack(alignment: .leading, spacing: 6) {
                Text("Напишите нам в мессенджер").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                Text(session.offline ? (session.settings?.offlineText.nonEmpty ?? Self.messengersPromise) : Self.messengersPromise)
                    .font(.footnote).foregroundColor(palette.muted)
                MessengerPills().padding(.top, 6)
            }
            .inlineCard()
        case .greeting:
            greeting
        case .requestForm:
            RequestFormCard(model: model)
        case .prechat:
            PrechatCard(model: model)
        case .day(_, let date):
            Text(DeskusFormat.dayLabel(date))
                .font(.caption.weight(.medium))
                .foregroundColor(palette.subtle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        case .group(let items, let showStatus):
            MessageGroupView(items: items, showStatus: showStatus, model: model, onReply: onReply)
        case .auto(let variant, _):
            let text = variant == .offline ? session.settings?.offlineText ?? "" : session.settings?.afterSend ?? ""
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle").foregroundColor(palette.muted)
                    Text(text).font(.footnote).foregroundColor(palette.muted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        case .event(let item):
            Text("\(item.text) · \(DeskusFormat.clock(item.at))")
                .font(.caption)
                .foregroundColor(palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        case .consentOnly:
            ConsentOnlyCard(model: model)
        case .consentAccepted:
            DoneNote(text: "Согласия приняты. Теперь напишите ваш вопрос.")
        case .requestDone:
            let to = session.lead.flatMap { $0.email.nonEmpty ?? $0.phone.nonEmpty } ?? "указанные контакты"
            let when = session.offline ? (session.schedule.answerAt ?? "в рабочее время") : session.promise.replacingOccurrences(of: "Обычно отвечаем ", with: "").replacingOccurrences(of: "Ответим ", with: "")
            DoneNote(text: "Заявка принята. Ответим \(when) — на \(to).")
        case .rating:
            RatingCard(model: model)
        case .typing:
            TypingRow(model: model)
        }
    }

    static let messengersPromise = "Ответим в мессенджере — так быстрее, и переписка останется у вас в телефоне."

    @ViewBuilder
    private var greeting: some View {
        let name = model.conversationOperator?.short ?? session.team.first?.short ?? session.brandName
        let text = (session.settings?.greeting ?? "").replacingOccurrences(of: "{name}", with: name)
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .bottom, spacing: 8) {
                    LogoMark(size: 28)
                    Text(text)
                        .font(.body)
                        .foregroundColor(palette.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(BubbleShape(mine: false).fill(palette.bubble))
                    Spacer(minLength: 40)
                }
                Text("\(session.brandName) · приветствие").font(.caption2).foregroundColor(palette.subtle).padding(.leading, 36)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct DoneNote: View {
    let text: String
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundColor(Color(hex: "#16A34A"))
            Text(text).font(.footnote).foregroundColor(palette.text)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: "#16A34A").opacity(0.1)))
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Карточка внутри ленты: формы, оценка, мессенджеры.
    func inlineCard() -> some View {
        modifier(InlineCard())
    }
}

private struct InlineCard: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
            .padding(.vertical, 6)
    }
}

extension View {
    /// Клавиатура уходит, когда ленту тянут (iOS 16+).
    func dismissesKeyboardOnScroll() -> some View {
        modifier(KeyboardDismiss())
    }
}

private struct KeyboardDismiss: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollDismissesKeyboard(.interactively)
        } else {
            content
        }
    }
}

extension View {
    /// Касание пустого места ленты убирает клавиатуру (поля и кнопки касания забирают себе).
    func tapBackgroundHidesKeyboard() -> some View {
        background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
        )
    }
}

/// Видна ли клавиатура.
@MainActor
final class KeyboardWatcher: ObservableObject {
    @Published private(set) var visible = false
    private var tokens: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.visible = true }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.visible = false }
        })
    }

    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
}
