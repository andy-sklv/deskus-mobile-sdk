import SwiftUI

/// «Сообщения»: последние разговоры, непрочитанные, «Написать нам».
struct MessagesScreen: View {
    /// Экран открыт поверх (не вкладкой и не корнем окна) — слева «Назад».
    var pushed = false
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        let limit = session.settings?.historyLimit ?? 3
        let rows = Array(session.rows.prefix(limit))
        VStack(spacing: 0) {
            ScreenHeader(title: "Сообщения", leading: {
                if pushed { BackButton() }
            }, trailing: { CloseButton() })
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if session.rowsLoading && rows.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                SkeletonLine(width: 240)
                                SkeletonLine(width: 180)
                                SkeletonLine(width: 210)
                            }
                            .padding(20)
                        } else if rows.isEmpty {
                            EmptyNote(systemImage: "bubble.left.and.bubble.right", title: "Сообщений пока нет", text: "Напишите нам — ответим здесь, а историю вы найдёте в этом разделе.")
                        } else {
                            ForEach(rows) { row in
                                ConversationRow(row: row)
                                palette.border.frame(height: 1).padding(.leading, 68)
                            }
                            Text(caption(limit))
                                .font(.caption)
                                .foregroundColor(palette.subtle)
                                .multilineTextAlignment(.center)
                                .padding(20)
                        }
                    }
                    .padding(.bottom, 90)
                }
                if session.canWrite {
                    Button {
                        session.openConversation(nil)
                    } label: {
                        HStack(spacing: 8) {
                            Text(session.chatMode == .form ? "Оставить заявку" : "Написать нам").font(.body.weight(.semibold))
                            Image(systemName: "paperplane.fill")
                        }
                        .foregroundColor(palette.onPrimary)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(palette.primary).shadow(color: Color.black.opacity(0.18), radius: 10, y: 4))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.bottom, 16)
                    .accessibilityHint("Новый разговор")
                }
            }
        }
        .background(palette.bg.ignoresSafeArea())
    }

    private func caption(_ limit: Int) -> String {
        let what = limit == 1 ? "последний разговор" : "последние \(limit) \(DeskusFormat.plural(limit, "разговор", "разговора", "разговоров"))"
        return "Здесь \(what) — вся переписка хранится у «\(session.brandName)»."
    }
}

struct ConversationRow: View {
    let row: DeskusConversation
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            session.openConversation(row.id)
        } label: {
            HStack(spacing: 12) {
                // Как у виджета (MessagesView): без сотрудника — круглый аватар компании
                // (логотип или инициалы названия), не плитка логотипа.
                let person = row.operator ?? DeskusPerson(name: session.brandName, avatar: session.logoURL)
                AvatarView(person: person, size: 40, presence: !row.isClosed && !session.offline && row.operator?.online == true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.previewLine)
                        .font(row.unread > 0 ? .subheadline.weight(.semibold) : .subheadline)
                        .foregroundColor(palette.text)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text("\(row.operator?.short ?? session.brandName) · \(DeskusFormat.shortStamp(row.updatedAt))\(row.isClosed ? " · завершён" : "")")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if row.isClosed, let rating = row.rating {
                            Image(systemName: "star.fill").foregroundColor(Color(hex: "#F5B014"))
                            Text("\(rating)").foregroundColor(Color(hex: "#F5B014")).fontWeight(.semibold)
                        }
                    }
                    .font(.caption)
                    .foregroundColor(palette.muted)
                }
                if row.unread > 0 {
                    Circle().fill(Color(hex: "#E5484D")).frame(width: 10, height: 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(row.unread > 0 ? "Есть непрочитанные ответы" : "")
    }
}

/// «Контакты»: телефон, почта, адрес, время работы и мессенджеры.
struct ContactsScreen: View {
    var pushed = false
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    private struct Row: Identifiable {
        let id: String
        let icon: String
        let label: String
        let value: String
        let url: URL?
        let copied: String
    }

    var body: some View {
        let c = session.config?.widget.contacts
        let rows: [Row] = [
            Row(id: "phone", icon: "phone", label: "Телефон", value: c?.phone ?? "", url: URL(string: "tel:\((c?.phone ?? "").filter { $0.isNumber || $0 == "+" })"), copied: "Номер скопирован"),
            Row(id: "email", icon: "envelope", label: "Почта", value: c?.email ?? "", url: URL(string: "mailto:\((c?.email ?? "").trimmingCharacters(in: .whitespaces))"), copied: "Адрес скопирован"),
            Row(id: "address", icon: "mappin.and.ellipse", label: "Адрес", value: c?.address ?? "", url: nil, copied: "Адрес скопирован"),
        ].filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        let messengers = MessengerLink.available(c)
        let links = [MessengerLink.instagram, MessengerLink.avito].filter { link in c.map { !link.value(in: $0).trimmingCharacters(in: .whitespaces).isEmpty } ?? false }
        let schedule = session.schedule

        VStack(spacing: 0) {
            ScreenHeader(title: "Контакты", leading: {
                if pushed { BackButton() }
            }, trailing: { CloseButton() })
            ScrollView {
                VStack(spacing: 12) {
                    if !rows.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(rows) { row in
                                Button {
                                    if let url = row.url { session.navigator?.open(url) } else { copy(row) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: row.icon)
                                            .foregroundColor(palette.ink)
                                            .frame(width: 36, height: 36)
                                            .background(Circle().fill(palette.primarySoft))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(row.label).font(.caption).foregroundColor(palette.muted)
                                            Text(row.value).font(.subheadline.weight(.medium)).foregroundColor(palette.text).multilineTextAlignment(.leading)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button { copy(row) } label: { Label("Скопировать", systemImage: "doc.on.doc") }
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityHint(row.url == nil ? "Скопировать" : "Открыть")
                            }
                        }
                        .background(Card())
                    }
                    if !schedule.week.isEmpty {
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Image(systemName: "clock").foregroundColor(palette.ink)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Время работы").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                                    if schedule.viewerTime { Text("по вашему времени").font(.caption).foregroundColor(palette.muted) }
                                }
                                Spacer()
                                HStack(spacing: 5) {
                                    StatusDot(state: session.offline ? .off : .on)
                                    Text(session.offline ? "Сейчас закрыто" : "Сейчас открыто")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundColor(session.offline ? palette.muted : Color(hex: "#15803D"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(palette.canvas))
                            }
                            .padding(16)
                            ForEach(Array(schedule.week.enumerated()), id: \.offset) { _, day in
                                HStack {
                                    Text(day.day + (day.today ? " · сегодня" : ""))
                                    Spacer()
                                    Text(day.hours ?? "Выходной")
                                }
                                .font(day.today ? .subheadline.weight(.semibold) : .subheadline)
                                .foregroundColor(day.today ? palette.text : palette.muted)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .accessibilityElement(children: .combine)
                            }
                            Spacer().frame(height: 10)
                        }
                        .background(Card())
                    }
                    if !messengers.isEmpty || !links.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("НАПИСАТЬ В МЕССЕНДЖЕР").font(.caption.weight(.semibold)).foregroundColor(palette.muted)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                                ForEach(messengers + links) { MessengerButton(link: $0) }
                            }
                        }
                        .padding(16)
                        .background(Card())
                    }
                    if rows.isEmpty && schedule.week.isEmpty && messengers.isEmpty && links.isEmpty {
                        EmptyNote(systemImage: "person.crop.circle", title: "Контактов пока нет", text: "Напишите нам в чат — ответим здесь.")
                    }
                }
                .padding(16)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func copy(_ row: Row) {
        UIPasteboard.general.string = row.value
        session.toast(row.copied)
    }
}
