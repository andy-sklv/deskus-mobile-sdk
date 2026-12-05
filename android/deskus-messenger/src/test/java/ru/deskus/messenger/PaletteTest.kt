package ru.deskus.messenger

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Формулы палитры — те же, что buildPalette виджета (components/widget/messenger/palette.ts). */
class PaletteTest {
    @Test
    fun normalizesHex() {
        assertEquals("#AABBCC", Palettes.normalizeHex("#abc"))
        assertEquals("#2F5BEA", Palettes.normalizeHex("2f5bea"))
        assertEquals("#2F5BEA", Palettes.normalizeHex("  #2F5BEA "))
        assertNull(Palettes.normalizeHex("blue"))
        assertNull(Palettes.normalizeHex("#12345"))
        assertNull(Palettes.normalizeHex(null))
    }

    @Test
    fun mixesByChannelWithRounding() {
        assertEquals("#FFFFFF", Palettes.mix("#FFFFFF", "#000000", 0.0))
        assertEquals("#000000", Palettes.mix("#FFFFFF", "#000000", 1.0))
        assertEquals("#808080", Palettes.mix("#FFFFFF", "#000000", 0.5))
        // За пределами 0…1 — по краям.
        assertEquals("#000000", Palettes.mix("#FFFFFF", "#000000", 7.0))
    }

    @Test
    fun contrastIsWcag() {
        assertEquals(21.0, Palettes.contrast("#000000", "#FFFFFF"), 0.01)
        assertEquals(1.0, Palettes.contrast("#2F5BEA", "#2F5BEA"), 0.0001)
        assertEquals(5.518, Palettes.contrast("#2F5BEA", "#FFFFFF"), 0.001)
    }

    @Test
    fun readableOnPicksWhiteOrDark() {
        assertEquals("#FFFFFF", Palettes.readableOn("#2F5BEA"))
        assertEquals("#1F2933", Palettes.readableOn("#FFD60A"))
        assertEquals("#FFFFFF", Palettes.readableOn("не цвет"))
    }

    @Test
    fun buildsWidgetPalette() {
        val p = Palettes.build("#2F5BEA", "#FFFFFF", "#1D2433")
        assertEquals("#2F5BEA", p.primary)
        assertEquals("#FFFFFF", p.onPrimary)
        assertEquals("#6182EF", p.primary2)
        assertEquals("#2F5BEA", p.ink)
        assertEquals("#F7F7F8", p.canvas)
        assertEquals("#F1F2F3", p.bubble)
        assertEquals("#E8E9EB", p.border)
        assertEquals("#777C85", p.muted)
        assertEquals("#A0A3A9", p.subtle)
    }

    @Test
    fun lightPrimaryGetsDarkTextAndInkFromText() {
        val p = Palettes.build("#FFD60A", "#FFFFFF", "#1D2433")
        assertEquals("#1F2933", p.onPrimary)
        assertEquals("#EBC509", p.primary2)
        assertEquals("#1D2433", p.ink)
    }

    @Test
    fun invalidColorsFallBackToDefaults() {
        val p = Palettes.build("нет", null, "")
        assertEquals("#2F5BEA", p.primary)
        assertEquals("#FFFFFF", p.background)
        assertEquals("#1D2433", p.text)
    }

    @Test
    fun darkThemeUsesDefaultsWithoutOwnColors() {
        val palettes = Palettes.resolve(null, "#2F5BEA", "#FFFFFF", "#1D2433")
        assertEquals("#16181D", palettes.dark.background)
        assertEquals("#E8EAF0", palettes.dark.text)
        assertEquals("#2F5BEA", palettes.dark.primary)
        // Основной на тёмном фоне читается (3,2:1) — им и красятся ссылки.
        assertEquals("#2F5BEA", palettes.dark.ink)
        assertEquals("#FFFFFF", palettes.light.background)
    }

    @Test
    fun ownColorsOverWidget() {
        val palettes = Palettes.resolve(DeskusColors(primary = "#784A2E", darkBackground = "#000000"), "#2F5BEA", "#FFFFFF", "#1D2433")
        assertEquals("#784A2E", palettes.light.primary)
        assertEquals("#784A2E", palettes.dark.primary)
        assertEquals("#000000", palettes.dark.background)
        assertEquals("#E8EAF0", palettes.dark.text)
    }

    @Test
    fun effectiveUsesServerPalettesWithoutCodeColors() {
        val config = DeskusJson.config(JsonSamples.config())
        assertSame(config.palettes, Palettes.effective(config, null))
        assertSame(config.palettes, Palettes.effective(config, DeskusAppearance(theme = DeskusTheme.DARK)))
    }

    @Test
    fun effectiveRecomputesWithCodeColorsOverCabinet() {
        val config = DeskusJson.config(JsonSamples.config())
        // В кабинете свой фон #FAFAF5; из кода — основной цвет.
        val palettes = Palettes.effective(config, DeskusAppearance(colors = DeskusColors(primary = "#784a2e")))
        assertEquals("#784A2E", palettes.light.primary)
        assertEquals("#FAFAF5", palettes.light.background)
        assertEquals("#1D2433", palettes.light.text)
        assertTrue(palettes.light.onPrimary == "#FFFFFF")
    }
}
