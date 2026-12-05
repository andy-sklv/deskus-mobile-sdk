package ru.deskus.messenger

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Вид окна из кода и кабинета: разделы, цвета, слияние. */
class AppearanceTest {
    @Test
    fun sectionsWithoutDuplicatesAndAlwaysWithMessages() {
        assertEquals(
            listOf(DeskusSection.HOME, DeskusSection.MESSAGES, DeskusSection.HELP),
            DeskusAppearance.normalizeSections(listOf(DeskusSection.HOME, DeskusSection.HELP, DeskusSection.HOME)),
        )
        assertEquals(listOf(DeskusSection.MESSAGES), DeskusAppearance.normalizeSections(emptyList()))
        assertEquals(
            listOf(DeskusSection.HELP, DeskusSection.MESSAGES, DeskusSection.CONTACTS),
            DeskusAppearance.normalizeSections(listOf(DeskusSection.HELP, DeskusSection.CONTACTS)),
        )
        assertEquals(
            listOf(DeskusSection.CONTACTS, DeskusSection.MESSAGES),
            DeskusAppearance.normalizeSections(listOf(DeskusSection.CONTACTS, DeskusSection.MESSAGES, DeskusSection.CONTACTS)),
        )
    }

    @Test
    fun colorsAreNormalizedOrDropped() {
        val a = DeskusAppearance(colors = DeskusColors(primary = "#abc", background = "white", darkText = "e8eaf0")).normalized()
        assertEquals("#AABBCC", a.colors?.primary)
        assertNull(a.colors?.background)
        assertEquals("#E8EAF0", a.colors?.darkText)
        // Ни одного годного цвета — цветов нет вовсе.
        assertNull(DeskusAppearance(colors = DeskusColors(primary = "nope")).normalized().colors)
    }

    @Test
    fun codeOverCabinetFieldByField() {
        val cabinet = DeskusAppearance(
            mode = DeskusMode.SECTIONS,
            sections = listOf(DeskusSection.HOME, DeskusSection.MESSAGES),
            theme = DeskusTheme.LIGHT,
            colors = DeskusColors(primary = "#111111", background = "#FAFAF5"),
        )
        val code = DeskusAppearance(theme = DeskusTheme.DARK, colors = DeskusColors(primary = "#784A2E"))
        val merged = code.over(cabinet)
        assertEquals(DeskusMode.SECTIONS, merged.mode)
        assertEquals(listOf(DeskusSection.HOME, DeskusSection.MESSAGES), merged.sections)
        assertEquals(DeskusTheme.DARK, merged.theme)
        assertEquals("#784A2E", merged.colors?.primary)
        assertEquals("#FAFAF5", merged.colors?.background)
        assertEquals(cabinet, DeskusAppearance().over(cabinet))
    }

    @Test
    fun parsesCabinetAppearanceLeniently() {
        val a = DeskusJson.appearance(JSONObject("""{"mode":"chat","sections":["help","oops","help"],"theme":"neon","colors":{"primary":"#2f5bea","text":12}}"""))
        assertEquals(DeskusMode.CHAT, a.mode)
        assertEquals(listOf(DeskusSection.HELP, DeskusSection.MESSAGES), a.sections)
        assertNull(a.theme)
        assertEquals("#2F5BEA", a.colors?.primary)
        assertNull(a.colors?.text)
    }
}
