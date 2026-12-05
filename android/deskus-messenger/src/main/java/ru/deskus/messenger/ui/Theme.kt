package ru.deskus.messenger.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import ru.deskus.messenger.DeskusPalette
import ru.deskus.messenger.Palettes

/** Цвета окна — переменные --w-* виджета: всё выводится из палитры темы. */
@Immutable
internal data class WColors(
    val primary: Color,
    val onPrimary: Color,
    val primary2: Color,
    val primarySoft: Color,
    val ink: Color,
    val bg: Color,
    val text: Color,
    val canvas: Color,
    val bubble: Color,
    val hover: Color,
    val border: Color,
    val borderStrong: Color,
    val muted: Color,
    val subtle: Color,
    val dark: Boolean,
) {
    val success = Color(0xFF16A34A)
    val danger = Color(0xFFD92D20)
    val star = Color(0xFFF5B014)
}

internal fun color(hex: String): Color {
    val rgb = Palettes.parse(hex) ?: return Color.Magenta
    return Color(rgb[0], rgb[1], rgb[2])
}

internal fun DeskusPalette.toColors(dark: Boolean) = WColors(
    primary = color(primary),
    onPrimary = color(onPrimary),
    primary2 = color(primary2),
    primarySoft = color(Palettes.mix(background, primary, 0.1)),
    ink = color(ink),
    bg = color(background),
    text = color(text),
    canvas = color(canvas),
    bubble = color(bubble),
    hover = color(Palettes.mix(background, text, 0.055)),
    border = color(border),
    borderStrong = color(Palettes.mix(background, text, 0.18)),
    muted = color(muted),
    subtle = color(subtle),
    dark = dark,
)

internal val LocalW = staticCompositionLocalOf { Palettes.build(null, null, null).toColors(false) }

/** Тема окна: Material 3 в цветах палитры и сами цвета — через [LocalW]. */
@Composable
internal fun DeskusWindowTheme(palette: DeskusPalette, dark: Boolean, content: @Composable () -> Unit) {
    val w = palette.toColors(dark)
    val scheme = if (dark) {
        darkColorScheme(
            primary = w.primary, onPrimary = w.onPrimary, secondary = w.ink, onSecondary = w.onPrimary,
            background = w.bg, onBackground = w.text, surface = w.bg, onSurface = w.text,
            surfaceVariant = w.canvas, onSurfaceVariant = w.muted, outline = w.border, outlineVariant = w.border,
            surfaceContainer = w.bg, surfaceContainerHigh = w.bg, surfaceContainerLow = w.bg,
            surfaceContainerHighest = w.canvas, surfaceContainerLowest = w.bg,
        )
    } else {
        lightColorScheme(
            primary = w.primary, onPrimary = w.onPrimary, secondary = w.ink, onSecondary = w.onPrimary,
            background = w.bg, onBackground = w.text, surface = w.bg, onSurface = w.text,
            surfaceVariant = w.canvas, onSurfaceVariant = w.muted, outline = w.border, outlineVariant = w.border,
            surfaceContainer = w.bg, surfaceContainerHigh = w.bg, surfaceContainerLow = w.bg,
            surfaceContainerHighest = w.canvas, surfaceContainerLowest = w.bg,
        )
    }
    MaterialTheme(colorScheme = scheme) {
        CompositionLocalProvider(LocalW provides w, content = content)
    }
}
