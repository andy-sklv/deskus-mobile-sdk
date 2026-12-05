import SwiftUI
import UIKit

// MARK: - Картинки

/// Кэш картинок окна: аватары, логотип, превью вложений.
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()

    init() { cache.countLimit = 200 }

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        if let running = inflight[url] { return await running.value }
        let session = self.session
        let task = Task<UIImage?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                  let image = UIImage(data: data)
            else { return nil }
            return image
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

/// Картинка по адресу: пока грузится — подложка, не загрузилась — `fallback`.
struct RemoteImage<Fallback: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var fallback: () -> Fallback
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                fallback()
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let hit = ImageCache.shared.cached(url) {
                image = hit
                return
            }
            image = await ImageCache.shared.load(url)
            failed = image == nil
        }
    }
}

// MARK: - Аватары и логотип

/// Светлые цвета аватаров — от имени, как у виджета.
enum AvatarTone {
    private static let tones: [(String, String)] = [
        ("#E3EAFE", "#2C4ACB"), ("#DDF4EC", "#0B7A55"), ("#FDEBDD", "#B4520C"), ("#EDE7FE", "#6A3FD1"),
        ("#FCE4EC", "#B92A62"), ("#DFF3F8", "#0B6F86"), ("#FFF1CC", "#8A5A00"), ("#E8F0DA", "#4F7A12"),
    ]

    static func of(_ name: String) -> (bg: Color, fg: Color) {
        var h: UInt32 = 0
        for unit in name.utf16 { h = h &* 31 &+ UInt32(unit) }
        let tone = tones[Int(h % UInt32(tones.count))]
        return (Color(hex: tone.0), Color(hex: tone.1))
    }
}

struct AvatarView: View {
    let person: DeskusPerson
    var size: CGFloat = 32
    var presence = false
    @Environment(\.palette) private var palette

    var body: some View {
        let tone = AvatarTone.of(person.name)
        ZStack {
            Circle().fill(tone.bg)
            Text(person.initials)
                .font(.system(size: max(10, size * 0.38), weight: .semibold))
                .foregroundColor(tone.fg)
            if person.avatar != nil {
                RemoteImage(url: person.avatar) { Color.clear }
                    .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if presence {
                Circle().fill(Color(hex: "#22C55E"))
                    .frame(width: size * 0.28, height: size * 0.28)
                    .overlay(Circle().stroke(palette.bg, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Значок помощника Нейтрона: свой аватар или искры ИИ.
struct AIAvatarView: View {
    let avatar: URL?
    var size: CGFloat = 28
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            Circle().fill(palette.primarySoft)
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundColor(palette.ink)
            if avatar != nil {
                RemoteImage(url: avatar) { Color.clear }.clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Логотип компании или буквы названия.
struct LogoMark: View {
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette
    var size: CGFloat = 40
    var onColor = false

    var body: some View {
        let letters = session.config?.widget.logoText ?? String(session.brandName.prefix(1)).uppercased()
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(onColor ? Color.white.opacity(0.92) : palette.primary)
            Text(letters)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundColor(onColor ? Color(hex: session.theme.palettes.light.primary) : palette.onPrimary)
            if let url = session.logoURL {
                RemoteImage(url: url, contentMode: .fit) { Color.clear }
                    .padding(size * 0.08)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Команда в шапке: аватары внахлёст.
struct TeamStack: View {
    let people: [DeskusPerson]
    var size: CGFloat = 30
    var ring: Color = .white

    var body: some View {
        HStack(spacing: -size * 0.22) {
            ForEach(Array(people.prefix(4).enumerated()), id: \.offset) { _, person in
                AvatarView(person: person, size: size)
                    .overlay(Circle().stroke(ring, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Кнопки и шапки

struct IconButton: View {
    let systemName: String
    let label: String
    var color: Color?
    var size: CGFloat = 20
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundColor(color ?? palette.text)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Шапка экрана: слева «Назад» или пусто, по центру заголовок, справа «Закрыть».
struct ScreenHeader<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                Color.clear.frame(width: 44, height: 1)
                leading()
            }
            VStack(spacing: 1) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(palette.text)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundColor(palette.muted).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ZStack(alignment: .trailing) {
                Color.clear.frame(width: 44, height: 1)
                trailing()
            }
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 52)
        .background(palette.bg)
        .overlay(alignment: .bottom) { palette.border.frame(height: 1) }
    }
}

struct BackButton: View {
    @EnvironmentObject private var session: MessengerSession
    var label = "Назад"
    var action: (() -> Void)?

    var body: some View {
        IconButton(systemName: "chevron.left", label: label, size: 19) {
            if let action { action() } else { session.navigator?.back() }
        }
    }
}

struct CloseButton: View {
    @EnvironmentObject private var session: MessengerSession
    var onColor = false
    @Environment(\.palette) private var palette

    var body: some View {
        IconButton(systemName: "xmark", label: "Закрыть чат", color: onColor ? palette.onPrimary : nil, size: 17) {
            session.navigator?.close()
        }
    }
}

/// Карточка-кнопка главной: заголовок, подпись и значок справа.
struct CardButton<Sub: View, Accessory: View>: View {
    let title: String
    @ViewBuilder var sub: () -> Sub
    @ViewBuilder var accessory: () -> Accessory
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundColor(palette.text)
                    sub().font(.footnote).foregroundColor(palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                accessory()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Card())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// Подложка карточки.
struct Card: View {
    @Environment(\.palette) private var palette
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(palette.bg)
            .shadow(color: Color.black.opacity(palette.isDark ? 0.4 : 0.07), radius: 10, x: 0, y: 3)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.border, lineWidth: 1))
    }
}

/// Значок справа на карточке.
struct CardIcon: View {
    let systemName: String
    @Environment(\.palette) private var palette
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .semibold))
            .foregroundColor(palette.ink)
            .frame(width: 40, height: 40)
            .background(Circle().fill(palette.primarySoft))
            .accessibilityHidden(true)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Главная кнопка: основной цвет.
struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    var full = true
    var busy = false
    var disabled = false
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(palette.onPrimary) }
                Text(title).font(.body.weight(.semibold))
                if let systemImage { Image(systemName: systemImage).font(.body.weight(.semibold)) }
            }
            .foregroundColor(palette.onPrimary)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .frame(maxWidth: full ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.primary))
            .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(disabled || busy)
    }
}

struct StatusDot: View {
    enum State { case on, off, live }
    let state: State
    var body: some View {
        Circle()
            .fill(state == .off ? Color(hex: "#A0A3A9") : Color(hex: "#22C55E"))
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

struct CountBadge: View {
    let count: Int
    @Environment(\.palette) private var palette
    var body: some View {
        Text(count > 9 ? "9+" : "\(count)")
            .font(.caption2.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(Color(hex: "#E5484D")))
            .accessibilityLabel("Непрочитанных: \(count)")
    }
}

struct SkeletonLine: View {
    var width: CGFloat? = nil
    var height: CGFloat = 12
    @Environment(\.palette) private var palette
    @State private var dim = false

    var body: some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(palette.bubble)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .opacity(dim ? 0.5 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { dim = true } }
            .accessibilityHidden(true)
    }
}

/// Пустой экран: заголовок, пояснение и кнопка.
struct EmptyNote: View {
    let systemImage: String?
    let title: String
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 34, weight: .light)).foregroundColor(palette.subtle).accessibilityHidden(true)
            }
            Text(title).font(.headline).foregroundColor(palette.text)
            Text(text).font(.subheadline).foregroundColor(palette.muted).multilineTextAlignment(.center)
            if let actionTitle, let action {
                PrimaryButton(title: actionTitle, systemImage: "paperplane.fill", full: false, action: action).padding(.top, 8)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, minHeight: 320)
    }
}

// MARK: - Текст со ссылками

enum RichText {
    /// Текст со ссылками: адреса и почта становятся нажимаемыми. `markdown` — ответ
    /// Нейтрона: **жирное** и [ссылки](адрес) по разметке.
    static func attributed(_ text: String, markdown: Bool, linkColor: Color?) -> AttributedString {
        var result: AttributedString
        if markdown, let parsed = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            result = parsed
        } else {
            result = AttributedString(text)
        }
        let plain = String(result.characters)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue) {
            let ns = plain as NSString
            for match in detector.matches(in: plain, range: NSRange(location: 0, length: ns.length)) {
                guard let range = Range(match.range, in: plain),
                      let lower = AttributedString.Index(range.lowerBound, within: result),
                      let upper = AttributedString.Index(range.upperBound, within: result)
                else { continue }
                if result[lower..<upper].link != nil { continue }
                if let url = match.url {
                    result[lower..<upper].link = url
                } else if let phone = match.phoneNumber, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                    result[lower..<upper].link = url
                }
            }
        }
        for run in result.runs where run.link != nil {
            result[run.range].underlineStyle = .single
            if let linkColor { result[run.range].foregroundColor = linkColor }
        }
        return result
    }
}

// MARK: - Галочки согласия

/// Подпись галочки с разметкой ссылок на документы: «[текст](policy)».
struct ConsentLabel: View {
    let label: String
    var suffix: String?
    let openDoc: (String) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Text(attributed)
            .font(.footnote)
            .foregroundColor(palette.text)
            .environment(\.openURL, OpenURLAction { url in
                openDoc(url.host ?? url.absoluteString)
                return .handled
            })
    }

    private var attributed: AttributedString {
        var out = AttributedString()
        var rest = Substring(label)
        while let open = rest.firstIndex(of: "[") {
            out += AttributedString(String(rest[..<open]))
            guard let close = rest[open...].firstIndex(of: "]"),
                  rest.index(after: close) < rest.endIndex, rest[rest.index(after: close)] == "(",
                  let paren = rest[close...].firstIndex(of: ")")
            else {
                out += AttributedString(String(rest[open...]))
                rest = ""
                break
            }
            let text = String(rest[rest.index(after: open)..<close])
            let doc = String(rest[rest.index(close, offsetBy: 2)..<paren])
            var link = AttributedString(text)
            link.link = URL(string: "deskus-doc://\(doc)")
            link.foregroundColor = palette.ink
            link.underlineStyle = .single
            out += link
            rest = rest[rest.index(after: paren)...]
        }
        out += AttributedString(String(rest))
        if let suffix { out += AttributedString(suffix) }
        return out
    }
}

struct CheckRow<Label: View>: View {
    @Binding var checked: Bool
    var error = false
    let accessibility: String
    @ViewBuilder var label: () -> Label
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                checked.toggle()
            } label: {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(checked ? palette.primary : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(error && !checked ? Color(hex: "#E5484D") : (checked ? palette.primary : palette.borderStrong), lineWidth: 1.5))
                    .overlay(Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundColor(palette.onPrimary).opacity(checked ? 1 : 0))
                    .frame(width: 22, height: 22)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibility)
            .accessibilityValue(checked ? "отмечено" : "не отмечено")
            .accessibilityAddTraits(.isButton)
            label().padding(.top, 5)
        }
    }
}

/// Две галочки по 152-ФЗ. Наружу — время каждой отметки.
struct ConsentChecks: View {
    @Binding var policyAt: Date?
    @Binding var personalAt: Date?
    var error = false
    @EnvironmentObject private var session: MessengerSession
    @State private var doc: ConsentDoc?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CheckRow(checked: binding($policyAt), error: error, accessibility: "Ознакомлен с политикой обработки персональных данных") {
                ConsentLabel(label: session.config?.widget.policyLabel ?? "", openDoc: open)
            }
            CheckRow(checked: binding($personalAt), error: error, accessibility: "Даю согласие на обработку персональных данных") {
                ConsentLabel(label: session.config?.widget.consentLabel ?? "", openDoc: open)
            }
            if error && (policyAt == nil || personalAt == nil) {
                Text("Отметьте обе галочки, чтобы продолжить").font(.caption).foregroundColor(Color(hex: "#E5484D"))
            }
        }
        .sheet(item: $doc) { doc in DocSheet(doc: doc).environmentObject(session) }
    }

    private func binding(_ value: Binding<Date?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { value.wrappedValue = $0 ? Date() : nil })
    }

    private func open(_ name: String) { doc = name == "consent" ? .consent : .policy }
}

enum ConsentDoc: String, Identifiable {
    case policy, consent
    var id: String { rawValue }
    var title: String { self == .policy ? "Политика обработки персональных данных" : "Согласие на обработку персональных данных" }
}

/// Текст политики или согласия на весь экран.
struct DocSheet: View {
    let doc: ConsentDoc
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Themed(session: session) { DocSheetBody(doc: doc, dismiss: { dismiss() }) }
    }
}

private struct DocSheetBody: View {
    let doc: ConsentDoc
    let dismiss: () -> Void
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        let text = (doc == .policy ? session.config?.widget.policyText : session.config?.widget.consentText) ?? ""
        VStack(spacing: 0) {
            ScreenHeader(title: doc.title, leading: { EmptyView() }, trailing: { IconButton(systemName: "xmark", label: "Закрыть", size: 17, action: dismiss) })
            ScrollView {
                Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Текст пока не заполнен." : text)
                    .font(.callout)
                    .foregroundColor(palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .textSelection(.enabled)
            }
            PrimaryButton(title: "Понятно", action: dismiss).padding(16)
        }
        .background(palette.bg.ignoresSafeArea())
    }
}

// MARK: - Поля формы

struct FormField: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var content: UITextContentType?
    var error: String?
    var multiline = false
    @Environment(\.palette) private var palette
    @State private var areaHeight: CGFloat = 80

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if multiline {
                    GrowingTextView(
                        text: $text,
                        height: $areaHeight,
                        placeholder: label,
                        editable: true,
                        textColor: UIColor(palette.text),
                        placeholderColor: UIColor(palette.subtle),
                        tint: UIColor(palette.ink),
                        limit: 2000,
                        focusToken: 0,
                        accessibilityLabel: label
                    )
                    .frame(height: max(80, areaHeight))
                } else {
                    TextField("", text: $text, prompt: Text(label).foregroundColor(palette.subtle))
                        .keyboardType(keyboard)
                        .textContentType(content)
                        .autocapitalization(keyboard == .emailAddress ? .none : .sentences)
                        .disableAutocorrection(keyboard != .default)
                        .accessibilityLabel(label)
                }
            }
            .font(.body)
            .foregroundColor(palette.text)
            .padding(.horizontal, 12)
            .padding(.vertical, multiline ? 6 : 11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(error == nil ? palette.border : Color(hex: "#E5484D"), lineWidth: 1))
            if let error {
                Text(error).font(.caption).foregroundColor(Color(hex: "#E5484D"))
            }
        }
    }
}

/// Значок раздела справки по ключу.
enum SectionIcon {
    static func symbol(_ key: String) -> String {
        switch key {
        case "rocket": return "airplane"
        case "signature": return "signature"
        case "send": return "paperplane"
        case "messages", "message": return "bubble.left.and.bubble.right"
        case "receipt": return "creditcard"
        case "plug": return "powerplug"
        case "bolt": return "bolt"
        case "code", "webhook": return "chevron.left.forwardslash.chevron.right"
        case "package": return "shippingbox"
        case "shield": return "checkmark.shield"
        case "settings": return "gearshape"
        case "help": return "questionmark.circle"
        case "id": return "person.text.rectangle"
        case "star": return "star"
        case "phone": return "phone"
        case "users": return "person.2"
        case "video": return "video"
        case "checklist": return "checklist"
        case "chart": return "chart.bar"
        case "notebook": return "note.text"
        case "briefcase": return "briefcase"
        default: return "book"
        }
    }
}

/// Мессенджеры виджета: подпись, цвет и ключ контакта.
struct MessengerLink: Identifiable {
    let key: String
    let label: String
    let action: String
    let color: String
    let glyph: String
    var id: String { key }

    static let messengers: [MessengerLink] = [
        MessengerLink(key: "telegram", label: "Telegram", action: "Написать в Telegram", color: "#26A5E4", glyph: "paperplane.fill"),
        MessengerLink(key: "whatsapp", label: "WhatsApp", action: "Написать в WhatsApp", color: "#25D366", glyph: "phone.fill"),
        MessengerLink(key: "max", label: "MAX", action: "Написать в MAX", color: "#7B5CFF", glyph: "bubble.left.fill"),
        MessengerLink(key: "vk", label: "ВКонтакте", action: "Написать во ВКонтакте", color: "#0077FF", glyph: "bubble.left.fill"),
        MessengerLink(key: "viber", label: "Viber", action: "Написать в Viber", color: "#7360F2", glyph: "phone.circle.fill"),
    ]
    static let instagram = MessengerLink(key: "instagram", label: "Instagram", action: "Написать в Instagram", color: "#E1306C", glyph: "camera.fill")
    static let avito = MessengerLink(key: "avito", label: "Авито", action: "Открыть профиль на Авито", color: "#00AAFF", glyph: "bag.fill")

    func value(in c: DeskusWidgetSettings.Contacts) -> String {
        switch key {
        case "telegram": return c.telegram
        case "whatsapp": return c.whatsapp
        case "max": return c.max
        case "vk": return c.vk
        case "viber": return c.viber
        case "instagram": return c.instagram
        case "avito": return c.avito
        default: return ""
        }
    }

    static func available(_ c: DeskusWidgetSettings.Contacts?) -> [MessengerLink] {
        guard let c else { return [] }
        return messengers.filter { !$0.value(in: c).trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// Кнопки мессенджеров в ряд.
struct MessengerPills: View {
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        let list = MessengerLink.available(session.config?.widget.contacts)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(list) { link in
                MessengerButton(link: link)
            }
        }
    }
}

struct MessengerButton: View {
    let link: MessengerLink
    @EnvironmentObject private var session: MessengerSession
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            guard let contacts = session.config?.widget.contacts else { return }
            let value = link.value(in: contacts)
            if let url = MessengerSession.messengerURL(link.key, value) {
                session.navigator?.open(url)
            } else {
                session.toast("\(link.label): \(value)")
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: link.glyph)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color(hex: link.color)))
                Text(link.label).font(.subheadline.weight(.medium)).foregroundColor(palette.text).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(link.action)
    }
}
