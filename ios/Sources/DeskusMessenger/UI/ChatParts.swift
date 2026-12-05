import SwiftUI
import UIKit

// MARK: - Пузыри

/// Пузырь со «срезанным» углом у края, как у виджета.
struct BubbleShape: Shape {
    let mine: Bool

    func path(in rect: CGRect) -> Path {
        let big = min(18, rect.height / 2, rect.width / 2)
        let small = min(6, big)
        let (tl, tr) = (big, big)
        let bl = mine ? big : small
        let br = mine ? small : big
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        p.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Метка ответа помощника Нейтрона.
struct AIMark: View {
    @Environment(\.palette) private var palette
    var body: some View {
        Text("ИИ")
            .font(.caption2.weight(.semibold))
            .foregroundColor(palette.muted)
            .padding(.horizontal, 4)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.borderStrong, lineWidth: 1))
            .accessibilityLabel("ответ ИИ-помощника")
    }
}

/// Группа подряд идущих сообщений одного автора: пузыри, вложения, подпись под последним.
struct MessageGroupView: View {
    let items: [ChatItem]
    let showStatus: Bool
    @ObservedObject var model: ChatThreadModel
    let onReply: ((id: String?, author: String, text: String)) -> Void
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        let first = items[0]
        let last = items[items.count - 1]
        let mine = first.isMine
        let failed = mine ? items.first { $0.status == .failed } : nil
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            ForEach(items) { item in
                HStack(alignment: .bottom, spacing: 8) {
                    if mine { Spacer(minLength: 44) }
                    if !mine {
                        Group {
                            if item.id == last.id {
                                if first.isAI { AIAvatarView(avatar: first.author?.avatar) } else if let author = first.author { AvatarView(person: author, size: 28) } else { LogoMark(size: 28) }
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                        if !item.text.isEmpty || item.quote != nil { bubble(item, mine: mine) }
                        ForEach(Array(item.attachments.enumerated()), id: \.offset) { _, attachment in
                            AttachmentView(attachment: attachment, mine: mine)
                        }
                        if mine, let reaction = item.reaction {
                            Text(reaction)
                                .font(.callout)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.bg).shadow(color: .black.opacity(0.12), radius: 2, y: 1))
                                .offset(y: -10)
                                .padding(.bottom, -10)
                                .accessibilityLabel("Реакция поддержки: \(reaction)")
                        }
                    }
                    .opacity(item.status == .sending ? 0.7 : 1)
                    if !mine { Spacer(minLength: 44) }
                }
            }
            if let failed {
                HStack(spacing: 4) {
                    Text("Не отправлено ·").foregroundColor(Color(hex: "#E5484D"))
                    Button("Повторить") { model.retry(failed.id) }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(palette.ink)
                }
                .font(.caption)
                .accessibilityElement(children: .combine)
            } else {
                meta(first: first, last: last, mine: mine)
                    .font(.caption2)
                    .foregroundColor(palette.subtle)
                    .padding(.leading, mine ? 0 : 36)
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func meta(first: ChatItem, last: ChatItem, mine: Bool) -> some View {
        if mine {
            HStack(spacing: 3) {
                Text(DeskusFormat.clock(last.at))
                if last.status == .sending {
                    Text("· Отправляем…")
                } else if showStatus {
                    Text("·")
                    Image(systemName: last.read ? "checkmark.circle.fill" : "checkmark")
                    Text(last.read ? "Прочитано" : "Отправлено")
                }
            }
            .accessibilityElement(children: .combine)
        } else if first.isAI {
            HStack(spacing: 4) {
                Text(first.author?.name ?? session.brandName)
                AIMark()
                Text("· \(DeskusFormat.clock(last.at))")
            }
        } else {
            Text("\(first.author?.short ?? session.brandName) · \(DeskusFormat.clock(last.at))")
        }
    }

    private func bubble(_ item: ChatItem, mine: Bool) -> some View {
        let fg = mine ? palette.onPrimary : palette.text
        let who = mine ? "Вы" : (item.author?.short ?? session.brandName)
        return VStack(alignment: .leading, spacing: 6) {
            if let quote = item.quote {
                VStack(alignment: .leading, spacing: 1) {
                    if !quote.author.isEmpty { Text(quote.author).font(.caption.weight(.semibold)) }
                    Text(quote.text).font(.caption).lineLimit(2)
                }
                .foregroundColor(fg.opacity(0.85))
                .padding(.leading, 8)
                .overlay(alignment: .leading) { Rectangle().fill(fg.opacity(0.5)).frame(width: 2) }
            }
            if !item.text.isEmpty {
                Text(RichText.attributed(item.text, markdown: item.isAI, linkColor: mine ? palette.onPrimary : palette.ink))
                    .font(.body)
                    .foregroundColor(fg)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(BubbleShape(mine: mine).fill(mine ? palette.primary : palette.bubble))
        .environment(\.openURL, OpenURLAction { url in
            session.navigator?.open(url)
            return .handled
        })
        .contextMenu {
            if !model.closed {
                Button {
                    onReply((item.id, who, item.text.isEmpty ? (item.attachments.first?.name ?? "") : item.text))
                } label: { Label("Ответить", systemImage: "arrowshape.turn.up.left") }
            }
            if !item.text.isEmpty {
                Button {
                    UIPasteboard.general.string = item.text
                    session.toast("Текст скопирован")
                } label: { Label("Скопировать", systemImage: "doc.on.doc") }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(who): \(item.text)")
        .accessibilityValue(DeskusFormat.clock(item.at))
        .accessibilityAction(named: "Ответить") {
            onReply((item.id, who, item.text))
        }
    }
}

/// Вложение: картинка превью (на весь экран по нажатию) или файл ссылкой.
struct AttachmentView: View {
    let attachment: DeskusAttachment
    let mine: Bool
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        switch attachment.kind {
        case .image, .gif:
            Button {
                if let url = attachment.url { session.navigator?.showImage(url, title: attachment.name) }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    RemoteImage(url: attachment.url) {
                        ZStack {
                            palette.bubble
                            Image(systemName: "photo").font(.title2).foregroundColor(palette.subtle)
                        }
                    }
                    .frame(width: 220, height: 160)
                    .clipped()
                    if attachment.kind == .image {
                        HStack(spacing: 6) {
                            Image(systemName: "photo")
                            Text(attachment.name).lineLimit(1)
                            Spacer(minLength: 4)
                            if let size = attachment.size { Text(size) }
                        }
                        .font(.caption)
                        .foregroundColor(palette.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(width: 220)
                        .background(palette.canvas)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: 1))
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Изображение \(attachment.name)")
            .accessibilityHint("Открыть на весь экран")
        case .file:
            Button {
                if let url = attachment.url { session.navigator?.open(url) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(mine ? palette.primary : palette.ink)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(mine ? palette.onPrimary : palette.bg))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(attachment.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let size = attachment.size { Text(size).font(.caption).opacity(0.75) }
                    }
                    .foregroundColor(mine ? palette.onPrimary : palette.text)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: 260, alignment: .leading)
                .background(BubbleShape(mine: mine).fill(mine ? palette.primary : palette.bubble))
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Файл \(attachment.name)\(attachment.size.map { ", \($0)" } ?? "")")
            .accessibilityHint("Открыть")
        }
    }
}

/// «Печатает»: три точки и, у помощника Нейтрона, его имя.
struct TypingRow: View {
    @ObservedObject var model: ChatThreadModel
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var phase = 0.0

    var body: some View {
        let ai = model.typingAuthor?.isAI == true ? model.typingAuthor : nil
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .bottom, spacing: 8) {
                Group {
                    if let ai { AIAvatarView(avatar: ai.avatar) } else if let person = model.conversationOperator { AvatarView(person: person, size: 28) } else { LogoMark(size: 28) }
                }
                .frame(width: 28, height: 28)
                HStack(spacing: 4) {
                    ForEach(0..<3) { index in
                        Circle()
                            .fill(palette.muted)
                            .frame(width: 7, height: 7)
                            .opacity(0.35 + 0.65 * abs(sin(phase + Double(index) * 0.6)))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(BubbleShape(mine: false).fill(palette.bubble))
            }
            if let ai {
                HStack(spacing: 4) {
                    Text(ai.name)
                    AIMark()
                    Text("· печатает…")
                }
                .font(.caption2)
                .foregroundColor(palette.subtle)
                .padding(.leading, 36)
            } else if let person = model.conversationOperator {
                Text("\(person.short) печатает…")
                    .font(.caption2)
                    .foregroundColor(palette.subtle)
                    .padding(.leading, 36)
            }
        }
        .onAppear { withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = .pi } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ai.map { "\($0.name) печатает" } ?? "\(model.conversationOperator?.short ?? "Оператор") печатает")
    }
}

// MARK: - Оценка

struct RatingCard: View {
    @ObservedObject var model: ChatThreadModel
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    private static let emoji: [(Int, String, String)] = [(1, "😞", "Ужасно"), (2, "😕", "Плохо"), (3, "😐", "Нормально"), (4, "🙂", "Хорошо"), (5, "😍", "Отлично")]

    var body: some View {
        let settings = session.settings
        let r = model.rating
        let stars = settings?.ratingScale == "stars"
        let askCsat = settings?.askCsat ?? true
        let askCes = settings?.askCes ?? false
        let ready = askCsat ? r.score != nil : r.effort != nil
        VStack(alignment: .leading, spacing: 10) {
            if r.sent {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Color(hex: "#16A34A"))
                    Text(settings?.ratingThanks.nonEmpty ?? "Спасибо за оценку!").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                }
                if let score = r.score {
                    if stars {
                        scale(stars: true, readonly: true)
                    } else if let picked = Self.emoji.first(where: { $0.0 == score }) {
                        HStack(spacing: 8) {
                            Text(picked.1).font(.largeTitle)
                            Text("Ваша оценка: \(picked.2.lowercased())").font(.footnote).foregroundColor(palette.muted)
                        }
                    }
                }
                if let effort = r.effort { Text("Лёгкость решения: \(effort) из 7").font(.footnote).foregroundColor(palette.muted) }
                if !r.comment.isEmpty { Text("«\(r.comment)»").font(.footnote).italic().foregroundColor(palette.muted) }
            } else {
                if askCsat {
                    Text(settings?.ratingTitle.nonEmpty ?? "Оцените помощь оператора").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                    if let text = settings?.ratingText.nonEmpty { Text(text).font(.footnote).foregroundColor(palette.muted) }
                    scale(stars: stars, readonly: false)
                    if !stars {
                        HStack { Text("Ужасно"); Spacer(); Text("Отлично") }.font(.caption2).foregroundColor(palette.subtle)
                    }
                }
                if askCes && (!askCsat || r.score != nil) {
                    Text(settings?.cesQuestion.nonEmpty ?? "Насколько легко было решить ваш вопрос?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(palette.text)
                        .padding(.top, askCsat ? 6 : 0)
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { n in
                            Button { model.rating.effort = n } label: {
                                Text("\(n)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(r.effort == n ? palette.onPrimary : palette.text)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(r.effort == n ? palette.primary : palette.bg))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(n) из 7")
                            .accessibilityAddTraits(r.effort == n ? .isSelected : [])
                        }
                    }
                    HStack { Text("Очень трудно"); Spacer(); Text("Очень легко") }.font(.caption2).foregroundColor(palette.subtle)
                }
                if ready {
                    FormField(label: "Что можно улучшить? Необязательно", text: Binding(get: { model.rating.comment }, set: { model.rating.comment = String($0.prefix(1000)) }), multiline: true)
                    PrimaryButton(title: r.sending ? "Отправляем…" : "Отправить оценку", busy: r.sending) { model.submitRating() }
                }
            }
        }
        .inlineCard()
    }

    private func scale(stars: Bool, readonly: Bool) -> some View {
        HStack(spacing: stars ? 4 : 8) {
            ForEach(Self.emoji, id: \.0) { entry in
                let (value, emoji, label) = entry
                let picked = model.rating.score == value
                Button {
                    model.rating.score = value
                } label: {
                    Group {
                        if stars {
                            Image(systemName: "star.fill")
                                .font(.system(size: 28))
                                .foregroundColor((model.rating.score ?? 0) >= value ? Color(hex: "#F5B014") : palette.border)
                        } else {
                            Text(emoji)
                                .font(.system(size: 30))
                                .opacity(model.rating.score == nil || picked ? 1 : 0.4)
                                .scaleEffect(picked ? 1.15 : 1)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(readonly)
                .accessibilityLabel("\(value) из 5 — \(label)")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }
}

// MARK: - Форма контактов и согласие

enum FormCheck {
    static let email = try! NSRegularExpression(pattern: "^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$")

    static func validEmail(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return email.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil
    }

    static func digits(_ s: String) -> Int { s.filter(\.isNumber).count }

    /// Ошибки своих полей формы: обязательные, число.
    static func fieldErrors(_ fields: [DeskusFormField], _ values: [String: DeskusFieldValue]) -> [String: String] {
        var errors: [String: String] = [:]
        for field in fields {
            let value = values[field.id]
            var empty = true
            switch value {
            case .text(let text)?:
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                empty = t.isEmpty
                if !empty && field.type == .number && Double(t.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")) == nil {
                    errors[field.id] = "Здесь нужно число"
                    continue
                }
            case .flag(let flag)?:
                empty = !flag
            case nil:
                empty = true
            }
            if field.required && empty {
                errors[field.id] = field.type == .checkbox ? "Отметьте, чтобы продолжить" : field.type == .list ? "Выберите вариант" : "Заполните поле"
            }
        }
        return errors
    }

    static func filled(_ values: [String: DeskusFieldValue]) -> [String: DeskusFieldValue] {
        values.compactMapValues { value in
            switch value {
            case .text(let t):
                let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : .text(trimmed)
            case .flag(let f):
                return f ? .flag(true) : nil
            }
        }
    }
}

/// Свои поля формы: текст, число, список, дата, флажок.
struct CustomFieldsView: View {
    let fields: [DeskusFormField]
    @Binding var values: [String: DeskusFieldValue]
    let errors: [String: String]
    let tried: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        ForEach(fields) { field in
            let error = tried ? errors[field.id] : nil
            let label = field.name + (field.required ? " *" : "")
            switch field.type {
            case .text, .number:
                FormField(label: label, text: textBinding(field.id), keyboard: field.type == .number ? .decimalPad : .default, error: error)
            case .list:
                VStack(alignment: .leading, spacing: 4) {
                    Menu {
                        ForEach(field.options, id: \.self) { option in
                            Button(option) { values[field.id] = .text(option) }
                        }
                    } label: {
                        HStack {
                            Text(textBinding(field.id).wrappedValue.nonEmpty ?? label)
                                .foregroundColor(textBinding(field.id).wrappedValue.isEmpty ? palette.subtle : palette.text)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").foregroundColor(palette.muted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.canvas))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(error == nil ? palette.border : Color(hex: "#E5484D"), lineWidth: 1))
                    }
                    .accessibilityLabel(label)
                    if let error { Text(error).font(.caption).foregroundColor(Color(hex: "#E5484D")) }
                }
            case .date:
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(label).foregroundColor(palette.muted)
                        Spacer()
                        DatePicker("", selection: dateBinding(field.id), displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, DeskusFormat.locale)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.canvas))
                    if let error { Text(error).font(.caption).foregroundColor(Color(hex: "#E5484D")) }
                }
            case .checkbox:
                VStack(alignment: .leading, spacing: 2) {
                    CheckRow(checked: flagBinding(field.id), error: error != nil, accessibility: field.name) {
                        Text(label).font(.footnote).foregroundColor(palette.text)
                    }
                    if let error { Text(error).font(.caption).foregroundColor(Color(hex: "#E5484D")) }
                }
            }
        }
    }

    private func textBinding(_ id: String) -> Binding<String> {
        Binding(get: {
            if case .text(let t)? = values[id] { return t }
            return ""
        }, set: { values[id] = .text($0) })
    }

    private func flagBinding(_ id: String) -> Binding<Bool> {
        Binding(get: {
            if case .flag(let f)? = values[id] { return f }
            return false
        }, set: { values[id] = .flag($0) })
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = DeskusFormat.locale
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()

    private func dateBinding(_ id: String) -> Binding<Date> {
        Binding(get: {
            if case .text(let t)? = values[id], let date = Self.dateFormatter.date(from: t) { return date }
            return Date()
        }, set: { values[id] = .text(Self.dateFormatter.string(from: $0)) })
    }
}

/// «Как к вам обратиться?» — до разговора или после первого сообщения.
struct PrechatCard: View {
    @ObservedObject var model: ChatThreadModel
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var name = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var extra: [String: DeskusFieldValue] = [:]
    @State private var policyAt: Date?
    @State private var personalAt: Date?
    @State private var tried = false
    @State private var prepared = false

    var body: some View {
        let settings = session.settings
        if model.prechat == .done {
            let who = session.lead?.name.nonEmpty.map { "Спасибо, \($0)! " } ?? "Спасибо! "
            let tail = settings?.effectiveAskContacts == .before
                ? "Теперь напишите ваш вопрос."
                : (settings?.askEmail == true ? "Контакты сохранены — если закроете приложение, ответ придёт на почту." : "Контакты сохранены — если закроете приложение, мы перезвоним.")
            DoneNote(text: who + tail)
        } else {
            let consent = settings?.effectiveConsent ?? false
            let errors = (
                name: settings?.askName == true && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Как к вам обращаться?" : nil,
                email: settings?.askEmail == true && !FormCheck.validEmail(email) ? (email.trimmingCharacters(in: .whitespaces).isEmpty ? "Укажите почту для ответа" : "Проверьте адрес почты") : nil,
                phone: settings?.askPhone == true && FormCheck.digits(phone) < 10 ? "Укажите телефон — 10 цифр после +7" : nil
            )
            let extraErrors = FormCheck.fieldErrors(session.formFields, extra)
            let consentOk = !consent || (policyAt != nil && personalAt != nil)
            let valid = errors.name == nil && errors.email == nil && errors.phone == nil && consentOk && extraErrors.isEmpty
            VStack(alignment: .leading, spacing: 10) {
                Text(settings?.formTitle.nonEmpty ?? "Как к вам обратиться?").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                if let text = settings?.formText.nonEmpty { Text(text).font(.footnote).foregroundColor(palette.muted) }
                if settings?.askName == true { FormField(label: "Имя", text: $name, content: .name, error: tried ? errors.name : nil) }
                if settings?.askEmail == true { FormField(label: "Email", text: $email, keyboard: .emailAddress, content: .emailAddress, error: tried ? errors.email : nil) }
                if settings?.askPhone == true { FormField(label: "Телефон", text: $phone, keyboard: .phonePad, content: .telephoneNumber, error: tried ? errors.phone : nil) }
                CustomFieldsView(fields: session.formFields, values: $extra, errors: extraErrors, tried: tried)
                if consent { ConsentChecks(policyAt: $policyAt, personalAt: $personalAt, error: tried && !consentOk) }
                PrimaryButton(title: "Продолжить") {
                    tried = true
                    guard valid else { return }
                    model.submitPrechat(
                        lead: VisitorMemory.Lead(name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces), phone: phone.trimmingCharacters(in: .whitespaces)),
                        fields: FormCheck.filled(extra),
                        consent: consent ? (policyAt, personalAt) : nil
                    )
                }
                if !tried {
                    Text(consent ? "Заполните поля и отметьте согласие, чтобы начать чат" : "Заполните поля, чтобы начать чат")
                        .font(.caption).foregroundColor(palette.subtle).frame(maxWidth: .infinity)
                }
            }
            .inlineCard()
            .onAppear {
                guard !prepared else { return }
                prepared = true
                name = session.lead?.name ?? ""
                email = session.lead?.email ?? ""
                phone = session.lead?.phone ?? ""
                if let given = session.consent {
                    policyAt = given.policyAcceptedAt
                    personalAt = given.personalDataAcceptedAt
                }
            }
        }
    }
}

/// Контакты не спрашиваем, а согласие нужно: сообщение само может содержать персональные данные.
struct ConsentOnlyCard: View {
    @ObservedObject var model: ChatThreadModel
    @Environment(\.palette) private var palette
    @State private var policyAt: Date?
    @State private var personalAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Перед первым сообщением подтвердите согласие на обработку данных.").font(.footnote).foregroundColor(palette.text)
            ConsentChecks(policyAt: $policyAt, personalAt: $personalAt)
        }
        .inlineCard()
        .onChange(of: policyAt != nil && personalAt != nil) { both in
            guard both else { return }
            model.submitPrechat(lead: VisitorMemory.Lead(name: "", email: "", phone: ""), fields: [:], consent: (policyAt, personalAt))
        }
    }
}

/// «Оставить заявку»: контакты, вопрос и согласие одним сообщением.
struct RequestFormCard: View {
    @ObservedObject var model: ChatThreadModel
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    @State private var name = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var message = ""
    @State private var extra: [String: DeskusFieldValue] = [:]
    @State private var policyAt: Date?
    @State private var personalAt: Date?
    @State private var tried = false
    @State private var prepared = false

    var body: some View {
        let settings = session.settings
        let askEmail = (settings?.askEmail ?? true) || !(settings?.askPhone ?? false)
        let consent = settings?.effectiveConsent ?? false
        let nameError = settings?.askName == true && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Как к вам обращаться?" : nil
        let emailError = askEmail && !session.signedIn && !FormCheck.validEmail(email) ? (email.isEmpty ? "Укажите почту для ответа" : "Проверьте адрес почты") : nil
        let phoneError = settings?.askPhone == true && !session.signedIn && FormCheck.digits(phone) < 10 ? "Укажите телефон — 10 цифр после +7" : nil
        let messageError = message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Опишите вопрос" : nil
        let extraErrors = FormCheck.fieldErrors(session.formFields, extra)
        let consentOk = !consent || (policyAt != nil && personalAt != nil)
        let valid = (session.signedIn || nameError == nil) && emailError == nil && phoneError == nil && messageError == nil && consentOk && extraErrors.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            Text(session.offline ? "Оставьте заявку" : "Оставить заявку").font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
            Text(session.offline ? (settings?.offlineText.nonEmpty ?? "Опишите вопрос — ответим в рабочее время.") : "Опишите вопрос — ответим на почту или перезвоним в рабочее время.")
                .font(.footnote).foregroundColor(palette.muted)
            if !session.signedIn {
                if settings?.askName == true { FormField(label: "Имя", text: $name, content: .name, error: tried ? nameError : nil) }
                if askEmail { FormField(label: "Email", text: $email, keyboard: .emailAddress, content: .emailAddress, error: tried ? emailError : nil) }
                if settings?.askPhone == true { FormField(label: "Телефон", text: $phone, keyboard: .phonePad, content: .telephoneNumber, error: tried ? phoneError : nil) }
                CustomFieldsView(fields: session.formFields, values: $extra, errors: extraErrors, tried: tried)
            }
            FormField(label: "Ваш вопрос", text: Binding(get: { message }, set: { message = String($0.prefix(2000)) }), error: tried ? messageError : nil, multiline: true)
            if consent { ConsentChecks(policyAt: $policyAt, personalAt: $personalAt, error: tried && !consentOk) }
            PrimaryButton(title: "Отправить заявку") {
                tried = true
                guard valid else { return }
                model.submitForm(
                    lead: VisitorMemory.Lead(name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces), phone: phone.trimmingCharacters(in: .whitespaces)),
                    fields: FormCheck.filled(extra),
                    message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                    consent: consent ? (policyAt, personalAt) : nil
                )
            }
        }
        .inlineCard()
        .onAppear {
            guard !prepared else { return }
            prepared = true
            name = session.lead?.name ?? ""
            email = session.lead?.email ?? ""
            phone = session.lead?.phone ?? ""
        }
    }
}
