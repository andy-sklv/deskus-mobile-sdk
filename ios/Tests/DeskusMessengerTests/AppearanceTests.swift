import XCTest
@testable import DeskusMessenger

/// Палитра и вид окна: значения сверены с buildPalette / resolveMobileAppPalettes сервера.
final class AppearanceTests: XCTestCase {
    func testDefaultLightPaletteMatchesWidget() {
        let p = DeskusPalette.build(primary: "#2F5BEA", background: "#FFFFFF", text: "#1D2433")
        XCTAssertEqual(p.onPrimary, "#FFFFFF")
        XCTAssertEqual(p.primary2, "#6182EF")
        XCTAssertEqual(p.ink, "#2F5BEA")
        XCTAssertEqual(p.canvas, "#F7F7F8")
        XCTAssertEqual(p.bubble, "#F1F2F3")
        XCTAssertEqual(p.border, "#E8E9EB")
        XCTAssertEqual(p.muted, "#777C85")
        XCTAssertEqual(p.subtle, "#A0A3A9")
        XCTAssertEqual(p, DeskusPalette.defaultLight)
    }

    func testDefaultDarkPaletteMatchesServer() {
        let p = DeskusPalette.defaultDark
        XCTAssertEqual(p.background, "#16181D")
        XCTAssertEqual(p.text, "#E8EAF0")
        XCTAssertEqual(p.canvas, "#1D1F24")
        XCTAssertEqual(p.bubble, "#23252A")
        XCTAssertEqual(p.border, "#2B2D32")
        XCTAssertEqual(p.muted, "#94969C")
        XCTAssertEqual(p.subtle, "#6E7076")
    }

    func testLightPrimaryGetsDarkTextAndShadowHeader() {
        // Жёлтый основной: белый не читается — тёмный текст, шапка темнее, ссылки — цветом текста.
        let p = DeskusPalette.build(primary: "#f5d90a", background: "#fffaf0", text: "#1D2433")
        XCTAssertEqual(p.primary, "#F5D90A")
        XCTAssertEqual(p.onPrimary, "#1F2933")
        XCTAssertEqual(p.primary2, "#E1C809")
        XCTAssertEqual(p.ink, "#1D2433")
        XCTAssertEqual(p.canvas, "#F7F3E9")
        XCTAssertEqual(p.bubble, "#F1EDE5")
        XCTAssertEqual(p.border, "#E8E5DD")
        XCTAssertEqual(p.muted, "#777A7F")
        XCTAssertEqual(p.subtle, "#A0A0A1")
    }

    func testBrownPrimaryHeader() {
        XCTAssertEqual(DeskusPalette.build(primary: "#7A4A2E", background: "#FFFFFF", text: "#1D2433").primary2, "#9A7560")
    }

    func testCodeColorsRecomputePalettesOverServer() {
        let server = DeskusPalettes(light: .defaultLight, dark: .defaultDark)
        let colors = DeskusAppearance.Colors(primary: "#f5d90a", background: "#fffaf0", darkText: "#ffffff")
        let result = server.applying(colors)
        XCTAssertEqual(result.light, DeskusPalette.build(primary: "#F5D90A", background: "#FFFAF0", text: "#1D2433"))
        XCTAssertEqual(result.dark.primary, "#F5D90A")
        XCTAssertEqual(result.dark.background, "#16181D")
        XCTAssertEqual(result.dark.text, "#FFFFFF")
        XCTAssertEqual(result.dark.onPrimary, "#1F2933")
        XCTAssertEqual(result.dark.ink, "#F5D90A")
        XCTAssertEqual(result.dark.canvas, "#1E2025")
        XCTAssertEqual(result.dark.bubble, "#24262B")
        XCTAssertEqual(result.dark.border, "#2D2F34")
        XCTAssertEqual(result.dark.muted, "#A2A3A5")
        XCTAssertEqual(result.dark.subtle, "#78797C")
        // Без своих цветов — палитры сервера как есть.
        XCTAssertEqual(server.applying(nil), server)
        XCTAssertEqual(server.applying(.init(primary: "не цвет")), server)
    }

    func testContrastAndReadableOn() {
        XCTAssertEqual(ColorMath.contrast("#000000", "#FFFFFF"), 21, accuracy: 0.001)
        XCTAssertEqual(ColorMath.contrast("#FFFFFF", "#FFFFFF"), 1, accuracy: 0.001)
        XCTAssertEqual(ColorMath.readableOn("#2F5BEA"), "#FFFFFF")
        XCTAssertEqual(ColorMath.readableOn("#FFFFFF"), "#1F2933")
        XCTAssertEqual(ColorMath.readableOn("ерунда"), "#FFFFFF")
        XCTAssertEqual(ColorMath.mix("#000000", "#FFFFFF", 0.5), "#808080")
        XCTAssertEqual(ColorMath.mix("#000000", "#FFFFFF", 2), "#FFFFFF")
    }

    func testHexParsing() {
        XCTAssertEqual(ColorMath.normalizeHex("abc"), "#AABBCC")
        XCTAssertEqual(ColorMath.normalizeHex(" #7a4a2e "), "#7A4A2E")
        XCTAssertNil(ColorMath.normalizeHex("#12"))
        XCTAssertNil(ColorMath.normalizeHex("#GGGGGG"))
        XCTAssertNil(ColorMath.normalizeHex(nil))
        XCTAssertEqual(ColorMath.hex(of: UIColor(red: 1, green: 0, blue: 0, alpha: 1)), "#FF0000")
    }

    func testNormalizesAppearanceLikeServer() {
        // Как normalizeMobileAppAppearance: повторы и чужое — прочь, «Сообщения» — вторыми.
        let raw: [String: Any] = ["mode": "chat", "sections": ["help", "home", "help", "bogus"], "theme": "dark", "colors": ["primary": "abc", "text": "#12"]]
        let appearance = DeskusAppearance(json: raw)
        XCTAssertEqual(appearance.mode, .chat)
        XCTAssertEqual(appearance.sections, [.help, .messages, .home])
        XCTAssertEqual(appearance.theme, .dark)
        XCTAssertEqual(appearance.colors?.primary, "#AABBCC")
        XCTAssertNil(appearance.colors?.text)

        let code = DeskusAppearance(sections: [.contacts, .contacts], colors: .init(primary: "nope")).normalized()
        XCTAssertEqual(code.sections, [.contacts, .messages])
        XCTAssertNil(code.colors)
        XCTAssertEqual(DeskusAppearance(sections: []).normalized().sections, [.messages])
    }

    func testCodeAppearanceWinsFieldByField() {
        let server = DeskusAppearance(mode: .sections, sections: [.home, .messages, .help], theme: .system, colors: .init(primary: "#111111", background: "#FAFAFA"))
        let code = DeskusAppearance(theme: .dark, colors: .init(primary: "#7A4A2E"))
        let merged = code.over(server)
        XCTAssertEqual(merged.mode, .sections)
        XCTAssertEqual(merged.sections, [.home, .messages, .help])
        XCTAssertEqual(merged.theme, .dark)
        XCTAssertEqual(merged.colors?.primary, "#7A4A2E")
        XCTAssertEqual(merged.colors?.background, "#FAFAFA")
        XCTAssertEqual(DeskusAppearance(mode: .chat).over(nil).mode, .chat)
    }

    func testPaletteFromServerJSONFillsMissingDerivedColors() {
        let p = DeskusPalette(json: ["primary": "#2F5BEA", "background": "#FFFFFF", "text": "#1D2433", "bubble": "#EEEEEE"])
        XCTAssertEqual(p?.bubble, "#EEEEEE")
        XCTAssertEqual(p?.canvas, "#F7F7F8")
        XCTAssertNil(DeskusPalette(json: ["primary": "#2F5BEA"]))
    }
}
