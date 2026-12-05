import SwiftUI

/// «Главная»: приветствие, команда, «Продолжить разговор», «Напишите нам»,
/// звонок, поиск по помощи, контакты и мессенджеры — как у виджета.
struct HomeScreen: View {
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        let settings = session.settings
        let onlyMessengers = session.chatMode == .messengers
        let messengersEarly = settings?.messengersPlacement == "inside"
        GeometryReader { geo in
        ScrollView {
            VStack(spacing: 0) {
                hero(top: geo.safeAreaInsets.top)
                VStack(spacing: 12) {
                    if let recent = session.rows.first(where: { !$0.isClosed }), !onlyMessengers {
                        continueCard(recent)
                    }
                    if onlyMessengers {
                        messengersCard(title: "Напишите нам в мессенджер", text: session.offline ? (settings?.offlineText.nonEmpty ?? messengersPromise) : messengersPromise)
                    } else {
                        CardButton(title: session.chatMode == .form ? "Оставить заявку" : "Напишите нам", sub: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                StatusDot(state: session.offline ? .off : .on).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                                Text(session.promise)
                            }
                        }, accessory: { CardIcon(systemName: "paperplane.fill") }) {
                            session.openConversation(nil)
                        }
                        .accessibilityHint("Открыть новый разговор с поддержкой")
                    }
                    if session.showsCall { callCard }
                    if messengersEarly && settings?.messengers == true && !onlyMessengers { messengersCard(title: "Удобнее в мессенджере?", text: "Ответим там же — в привычном приложении") }
                    if settings?.knowledgeBase == true && session.kb.status != .unavailable && (session.kb.status != .ready || !session.kb.articles.isEmpty) {
                        searchCard
                    }
                    if settings?.contactsCard == true { contactsCard }
                    if !messengersEarly && settings?.messengers == true && !onlyMessengers { messengersCard(title: "Удобнее в мессенджере?", text: "Ответим там же — в привычном приложении") }
                    if settings?.branding ?? true {
                        Button {
                            if let url = URL(string: "https://deskus.ru") { session.navigator?.open(url) }
                        } label: {
                            (Text("Работает на ") + Text("Дескус").bold())
                                .font(.caption)
                                .foregroundColor(palette.subtle)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, -28)
                .padding(.bottom, 24)
            }
        }
        // Шапка заходит под строку состояния; при прокрутке там остаётся основной цвет.
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) {
            palette.primary.frame(height: geo.safeAreaInsets.top).ignoresSafeArea(edges: .top)
        }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private var messengersPromise: String { "Ответим в мессенджере — так быстрее, и переписка останется у вас в телефоне." }

    private func hero(top: CGFloat) -> some View {
        let settings = session.settings
        let title = settings?.homeTitle.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Здравствуйте 👋"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LogoMark(size: 40, onColor: true)
                Spacer()
                if !session.team.isEmpty { TeamStack(people: session.team, size: 30, ring: Color.white.opacity(0.92)) }
                CloseButton(onColor: true)
            }
            Text(title)
                .font(.title.weight(.bold))
                .foregroundColor(palette.onPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle = settings?.homeSubtitle.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty {
                Text(subtitle).font(.body).foregroundColor(palette.onPrimary.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
            }
            if !session.teamLine.isEmpty {
                Text(session.teamLine).font(.footnote).foregroundColor(palette.onPrimary.opacity(0.8))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, top + 8)
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [palette.primary, palette.primary2], startPoint: .top, endPoint: .bottom))
    }

    private func continueCard(_ row: DeskusConversation) -> some View {
        Button {
            session.openConversation(row.id)
        } label: {
            HStack(spacing: 12) {
                if let person = row.operator {
                    AvatarView(person: person, size: 40, presence: !session.offline && person.online == true)
                } else {
                    LogoMark(size: 40)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Продолжить разговор").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                    Text(row.previewLine).font(.footnote).foregroundColor(palette.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if row.unread > 0 {
                    CountBadge(count: row.unread)
                } else {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(palette.subtle)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Card())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }

    private var callCard: some View {
        let mode = session.callMode
        return CardButton(title: mode == "callback" ? "Заказать обратный звонок" : "Позвонить", sub: {
            Text(mode == "callback" ? "Сейчас некому ответить — перезвоним вам" : mode == "queue" ? "Все операторы заняты — можно подождать на линии" : "Голосовой звонок прямо из приложения")
        }, accessory: { CardIcon(systemName: "phone.fill") }) {
            session.navigator?.openCall()
        }
    }

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                session.navigator?.showSection(.help)
            } label: {
                HStack {
                    Text("Поиск ответа").foregroundColor(palette.muted)
                    Spacer()
                    Image(systemName: "magnifyingglass").foregroundColor(palette.ink)
                }
                .font(.body)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.canvas))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Поиск по статьям помощи")
            .padding(12)
            if session.kb.status == .ready {
                ForEach(session.kb.popular.prefix(5)) { article in
                    Button {
                        session.navigator?.showArticle(article.id)
                    } label: {
                        HStack {
                            Text(article.title).font(.subheadline).foregroundColor(palette.text).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(palette.subtle)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 6)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonLine(width: 220)
                    SkeletonLine(width: 170)
                    SkeletonLine(width: 190)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(Card())
    }

    private var contactsCard: some View {
        let schedule = session.schedule
        let line = session.offline
            ? (schedule.openAt.map { "Сейчас закрыто · откроемся \($0)" } ?? "Сейчас закрыто")
            : "Сейчас открыто · сегодня \(schedule.todayHours ?? "без перерыва")"
        return CardButton(title: "Контакты и время работы", sub: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                StatusDot(state: session.offline ? .off : .on).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(line)
            }
        }, accessory: { CardIcon(systemName: "clock") }) {
            session.navigator?.showSection(.contacts)
        }
    }

    private func messengersCard(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
            Text(text).font(.footnote).foregroundColor(palette.muted).padding(.bottom, 8)
            MessengerPills()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Card())
    }
}

extension String {
    /// nil вместо пустой строки.
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : self
    }
}
