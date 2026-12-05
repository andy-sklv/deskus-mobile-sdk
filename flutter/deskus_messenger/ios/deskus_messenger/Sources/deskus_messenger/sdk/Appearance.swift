import Foundation
import UIKit

/// Каким окном открывать чат: нативными экранами SDK или прежним веб-окном (виджет в WebView).
public enum DeskusRenderer: String, Sendable {
    /// Нативные экраны: главная, сообщения, чат, помощь, контакты. По умолчанию.
    case native
    /// Прежнее окно: виджет компании в WKWebView, как в SDK 1.0.
    case web
}

/// Вид окна чата из кода приложения. Всё необязательное: незаданное берётся из
/// настроек приложения в кабинете («Настройки → Каналы → Мобильные приложения»),
/// а их незаданное — у виджета. Заданное в коде главнее кабинета.
///
/// ```swift
/// Deskus.configure(appKey: "dma_…", appearance: DeskusAppearance(
///     mode: .sections,
///     sections: [.home, .messages, .help],
///     theme: .system,
///     colors: .init(primary: "#7A4A2E")
/// ))
/// ```
public struct DeskusAppearance: Equatable, Sendable {
    /// «Только чат» или «Чат с разделами».
    public enum Mode: String, CaseIterable, Sendable {
        /// Сразу разговор (или список разговоров, если их несколько), без вкладок.
        case chat
        /// Нижние вкладки: главная, сообщения, помощь, контакты.
        case sections
    }

    /// Разделы окна — вкладки в «Чате с разделами».
    public enum Section: String, CaseIterable, Sendable {
        case home
        case messages
        case help
        case contacts

        /// Подпись вкладки.
        public var title: String {
            switch self {
            case .home: return "Главная"
            case .messages: return "Сообщения"
            case .help: return "Помощь"
            case .contacts: return "Контакты"
            }
        }
    }

    /// Тема окна: как в системе, всегда светлая или всегда тёмная.
    public enum Theme: String, CaseIterable, Sendable {
        case system
        case light
        case dark
    }

    /// Свои цвета, `"#RRGGBB"`. nil — как в кабинете (или у виджета).
    public struct Colors: Equatable, Sendable {
        /// Шапка, свои сообщения, кнопки.
        public var primary: String?
        /// Фон светлой темы.
        public var background: String?
        /// Текст светлой темы.
        public var text: String?
        /// Фон тёмной темы.
        public var darkBackground: String?
        /// Текст тёмной темы.
        public var darkText: String?

        public init(primary: String? = nil, background: String? = nil, text: String? = nil, darkBackground: String? = nil, darkText: String? = nil) {
            self.primary = primary
            self.background = background
            self.text = text
            self.darkBackground = darkBackground
            self.darkText = darkText
        }

        /// Те же цвета из `UIColor` (берутся каналы sRGB, прозрачность не учитывается).
        public init(primary: UIColor?, background: UIColor? = nil, text: UIColor? = nil, darkBackground: UIColor? = nil, darkText: UIColor? = nil) {
            self.init(
                primary: primary.map(ColorMath.hex(of:)),
                background: background.map(ColorMath.hex(of:)),
                text: text.map(ColorMath.hex(of:)),
                darkBackground: darkBackground.map(ColorMath.hex(of:)),
                darkText: darkText.map(ColorMath.hex(of:))
            )
        }

        var isEmpty: Bool { primary == nil && background == nil && text == nil && darkBackground == nil && darkText == nil }

        /// Только правильные цвета, в виде `#RRGGBB`.
        func normalized() -> Colors {
            Colors(
                primary: ColorMath.normalizeHex(primary),
                background: ColorMath.normalizeHex(background),
                text: ColorMath.normalizeHex(text),
                darkBackground: ColorMath.normalizeHex(darkBackground),
                darkText: ColorMath.normalizeHex(darkText)
            )
        }

        /// Заданное здесь — поверх `base`.
        func over(_ base: Colors?) -> Colors {
            Colors(
                primary: primary ?? base?.primary,
                background: background ?? base?.background,
                text: text ?? base?.text,
                darkBackground: darkBackground ?? base?.darkBackground,
                darkText: darkText ?? base?.darkText
            )
        }
    }

    public var mode: Mode?
    /// Порядок вкладок. «Сообщения» в окне с разделами есть всегда — SDK добавит их сам.
    public var sections: [Section]?
    public var theme: Theme?
    public var colors: Colors?

    public init(mode: Mode? = nil, sections: [Section]? = nil, theme: Theme? = nil, colors: Colors? = nil) {
        self.mode = mode
        self.sections = sections
        self.theme = theme
        self.colors = colors
    }

    /// Неправильные цвета убраны, разделы — без повторов и всегда с «Сообщениями»
    /// (как `normalizeMobileAppAppearance` на сервере).
    public func normalized() -> DeskusAppearance {
        var copy = self
        copy.sections = sections.map(Self.normalizeSections)
        if let colors {
            let clean = colors.normalized()
            copy.colors = clean.isEmpty ? nil : clean
        }
        return copy
    }

    /// Заданное здесь — поверх `base` (поле за полем, цвета — по одному).
    public func over(_ base: DeskusAppearance?) -> DeskusAppearance {
        guard let base else { return self }
        let mergedColors: Colors? = colors.map { $0.over(base.colors) } ?? base.colors
        return DeskusAppearance(
            mode: mode ?? base.mode,
            sections: sections ?? base.sections,
            theme: theme ?? base.theme,
            colors: mergedColors
        )
    }

    static func normalizeSections(_ input: [Section]) -> [Section] {
        var out: [Section] = []
        for item in input where !out.contains(item) { out.append(item) }
        // Без «Сообщений» разговор не найти: в окне с разделами они есть всегда.
        if !out.contains(.messages) { out.insert(.messages, at: min(1, out.count)) }
        return out
    }

    /// Вид из ответа сервера (`appearance` в /api/mobile/v1/config).
    init(json: [String: Any]) {
        mode = (json["mode"] as? String).flatMap(Mode.init(rawValue:))
        if let raw = json["sections"] as? [Any] {
            sections = Self.normalizeSections(raw.compactMap { ($0 as? String).flatMap(Section.init(rawValue:)) })
        }
        theme = (json["theme"] as? String).flatMap(Theme.init(rawValue:))
        if let raw = json["colors"] as? [String: Any] {
            let parsed = Colors(
                primary: raw["primary"] as? String,
                background: raw["background"] as? String,
                text: raw["text"] as? String,
                darkBackground: raw["darkBackground"] as? String,
                darkText: raw["darkText"] as? String
            ).normalized()
            colors = parsed.isEmpty ? nil : parsed
        }
    }
}

/// Палитра одной темы окна: три базовых цвета и выведенные из них — те же
/// формулы, что у виджета Дескуса (`buildPalette`). Цвета — строки `#RRGGBB`.
public struct DeskusPalette: Equatable, Sendable {
    public let primary: String
    public let background: String
    public let text: String
    /// Текст на основном цвете: белый, если читается (контраст ≥ 3), иначе тёмный.
    public let onPrimary: String
    /// Шапка: основной цвет чуть светлее (или темнее на светлом основном).
    public let primary2: String
    /// Ссылки и значки на фоне: основной, если читается, иначе цвет текста.
    public let ink: String
    public let canvas: String
    /// Пузырь сообщений поддержки.
    public let bubble: String
    public let border: String
    public let muted: String
    public let subtle: String

    /// Светлая тема по умолчанию — как у виджета без настроек.
    public static let defaultLight = DeskusPalette.build(primary: "#2F5BEA", background: "#FFFFFF", text: "#1D2433")
    /// Тёмная тема по умолчанию: фон #16181D, текст #E8EAF0.
    public static let defaultDark = DeskusPalette.build(primary: "#2F5BEA", background: "#16181D", text: "#E8EAF0")

    /// Палитра из трёх цветов теми же формулами, что у виджета.
    public static func build(primary: String, background: String, text: String) -> DeskusPalette {
        let bg = ColorMath.normalizeHex(background) ?? "#FFFFFF"
        let fg = ColorMath.normalizeHex(text) ?? "#1D2433"
        let main = ColorMath.normalizeHex(primary) ?? "#2F5BEA"
        let onPrimary = ColorMath.readableOn(main)
        return DeskusPalette(
            primary: main,
            background: bg,
            text: fg,
            onPrimary: onPrimary,
            primary2: onPrimary == "#FFFFFF" ? ColorMath.mix(main, "#FFFFFF", 0.24) : ColorMath.mix(main, "#000000", 0.08),
            ink: ColorMath.contrast(main, bg) >= 3 ? main : fg,
            canvas: ColorMath.mix(bg, fg, 0.035),
            bubble: ColorMath.mix(bg, fg, 0.06),
            border: ColorMath.mix(bg, fg, 0.1),
            muted: ColorMath.mix(fg, bg, 0.4),
            subtle: ColorMath.mix(fg, bg, 0.58)
        )
    }

    init(primary: String, background: String, text: String, onPrimary: String, primary2: String, ink: String, canvas: String, bubble: String, border: String, muted: String, subtle: String) {
        self.primary = primary
        self.background = background
        self.text = text
        self.onPrimary = onPrimary
        self.primary2 = primary2
        self.ink = ink
        self.canvas = canvas
        self.bubble = bubble
        self.border = border
        self.muted = muted
        self.subtle = subtle
    }

    /// Палитра из ответа сервера. Нет базовых цветов — nil; выведенных нет — SDK считает их сам.
    init?(json: [String: Any]?) {
        guard let json,
              let primary = ColorMath.normalizeHex(json["primary"] as? String),
              let background = ColorMath.normalizeHex(json["background"] as? String),
              let text = ColorMath.normalizeHex(json["text"] as? String)
        else { return nil }
        let built = DeskusPalette.build(primary: primary, background: background, text: text)
        func pick(_ key: String, _ fallback: String) -> String { ColorMath.normalizeHex(json[key] as? String) ?? fallback }
        self.init(
            primary: primary,
            background: background,
            text: text,
            onPrimary: pick("onPrimary", built.onPrimary),
            primary2: pick("primary2", built.primary2),
            ink: pick("ink", built.ink),
            canvas: pick("canvas", built.canvas),
            bubble: pick("bubble", built.bubble),
            border: pick("border", built.border),
            muted: pick("muted", built.muted),
            subtle: pick("subtle", built.subtle)
        )
    }
}

/// Палитры обеих тем.
public struct DeskusPalettes: Equatable, Sendable {
    public let light: DeskusPalette
    public let dark: DeskusPalette

    public init(light: DeskusPalette, dark: DeskusPalette) {
        self.light = light
        self.dark = dark
    }

    public static let `default` = DeskusPalettes(light: .defaultLight, dark: .defaultDark)

    /// Свои цвета из кода поверх палитр сервера: базовые цвета берутся из
    /// заданного, остальные — у сервера, затем всё выводится заново.
    /// Без своих цветов — палитры сервера как есть.
    func applying(_ colors: DeskusAppearance.Colors?) -> DeskusPalettes {
        guard let colors = colors?.normalized(), !colors.isEmpty else { return self }
        let primary = colors.primary ?? light.primary
        return DeskusPalettes(
            light: .build(primary: primary, background: colors.background ?? light.background, text: colors.text ?? light.text),
            dark: .build(primary: colors.primary ?? dark.primary, background: colors.darkBackground ?? dark.background, text: colors.darkText ?? dark.text)
        )
    }
}

/// Цвета как у виджета: смешивание, контраст WCAG, читаемый текст на заливке.
enum ColorMath {
    struct RGB: Equatable {
        var r: Double
        var g: Double
        var b: Double
    }

    static let darkOnColor = "#1F2933"

    static func parseHex(_ value: String?) -> RGB? {
        guard var raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 3 || raw.count == 6, raw.allSatisfy(\.isHexDigit) else { return nil }
        if raw.count == 3 { raw = raw.map { "\($0)\($0)" }.joined() }
        guard let number = UInt32(raw, radix: 16) else { return nil }
        return RGB(r: Double((number >> 16) & 0xFF), g: Double((number >> 8) & 0xFF), b: Double(number & 0xFF))
    }

    static func toHex(_ c: RGB) -> String {
        // Как Math.round в JS: половина — вверх.
        func p(_ v: Double) -> String {
            let clamped = min(255, max(0, v))
            return String(format: "%02X", Int((clamped + 0.5).rounded(.down)))
        }
        return "#\(p(c.r))\(p(c.g))\(p(c.b))"
    }

    /// `#RRGGBB` заглавными или nil, если это не цвет.
    static func normalizeHex(_ value: String?) -> String? {
        parseHex(value).map(toHex)
    }

    /// Смесь: t = 0 — первый цвет, 1 — второй.
    static func mix(_ from: String, _ to: String, _ amount: Double) -> String {
        guard let a = parseHex(from), let b = parseHex(to) else { return from }
        let t = min(1, max(0, amount))
        return toHex(RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t))
    }

    static func luminance(_ c: RGB) -> Double {
        func ch(_ v: Double) -> Double {
            let s = v / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b)
    }

    static func contrast(_ a: String, _ b: String) -> Double {
        guard let x = parseHex(a), let y = parseHex(b) else { return 1 }
        let l1 = luminance(x)
        let l2 = luminance(y)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// Белый, пока читается хотя бы как крупный текст (3:1), иначе тёмный.
    static func readableOn(_ background: String) -> String {
        guard parseHex(background) != nil else { return "#FFFFFF" }
        return contrast(background, "#FFFFFF") >= 3 ? "#FFFFFF" : darkOnColor
    }

    static func hex(of color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var white: CGFloat = 0
            color.getWhite(&white, alpha: &a)
            r = white; g = white; b = white
        }
        return toHex(RGB(r: Double(r) * 255, g: Double(g) * 255, b: Double(b) * 255))
    }

    static func uiColor(_ hex: String, alpha: CGFloat = 1) -> UIColor {
        guard let c = parseHex(hex) else { return .systemBlue }
        return UIColor(red: CGFloat(c.r / 255), green: CGFloat(c.g / 255), blue: CGFloat(c.b / 255), alpha: alpha)
    }
}
