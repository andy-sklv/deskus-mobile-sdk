import SwiftUI
import UIKit

/// Цвета окна: палитры обеих тем и какая тема сейчас. Окно перекрашивается
/// на лету — при смене темы системы, `Deskus.setAppearance` и новых настройках.
@MainActor
final class ThemeStore: ObservableObject {
    @Published private(set) var palettes: DeskusPalettes = .default
    @Published private(set) var theme: DeskusAppearance.Theme = .system

    func update(palettes: DeskusPalettes, theme: DeskusAppearance.Theme) {
        if self.palettes != palettes { self.palettes = palettes }
        if self.theme != theme { self.theme = theme }
    }

    func palette(for scheme: ColorScheme) -> DeskusPalette {
        switch theme {
        case .light: return palettes.light
        case .dark: return palettes.dark
        case .system: return scheme == .dark ? palettes.dark : palettes.light
        }
    }

    func palette(for traits: UITraitCollection) -> DeskusPalette {
        palette(for: traits.userInterfaceStyle == .dark ? .dark : .light)
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return .unspecified
        }
    }
}

/// Палитра в цветах SwiftUI и UIKit, плюс оттенки, которые виджет выводит из неё же.
struct Palette: Equatable {
    let source: DeskusPalette

    var primary: Color { Color(hex: source.primary) }
    var onPrimary: Color { Color(hex: source.onPrimary) }
    var primary2: Color { Color(hex: source.primary2) }
    var ink: Color { Color(hex: source.ink) }
    var bg: Color { Color(hex: source.background) }
    var text: Color { Color(hex: source.text) }
    var canvas: Color { Color(hex: source.canvas) }
    var bubble: Color { Color(hex: source.bubble) }
    var border: Color { Color(hex: source.border) }
    var muted: Color { Color(hex: source.muted) }
    var subtle: Color { Color(hex: source.subtle) }
    /// Мягкая подложка основного цвета: значки, выделение.
    var primarySoft: Color { Color(hex: ColorMath.mix(source.background, source.primary, 0.1)) }
    var borderStrong: Color { Color(hex: ColorMath.mix(source.background, source.text, 0.18)) }
    var hover: Color { Color(hex: ColorMath.mix(source.background, source.text, 0.055)) }
    /// Тёмный ли фон — для теней и строки состояния.
    var isDark: Bool { ColorMath.contrast(source.background, "#000000") < 7 }

    static let fallback = Palette(source: .defaultLight)
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.fallback
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    init(hex: String, alpha: Double = 1) {
        self.init(ColorMath.uiColor(hex, alpha: CGFloat(alpha)))
    }
}

/// Корень каждого экрана: палитра по текущей теме и данные окна.
struct Themed<Content: View>: View {
    @ObservedObject var theme: ThemeStore
    @ObservedObject var session: MessengerSession
    @Environment(\.colorScheme) private var scheme
    let content: Content

    init(session: MessengerSession, @ViewBuilder content: () -> Content) {
        self.theme = session.theme
        self.session = session
        self.content = content()
    }

    var body: some View {
        let palette = Palette(source: theme.palette(for: scheme))
        content
            .environment(\.palette, palette)
            .environmentObject(session)
            .tint(palette.ink)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}
