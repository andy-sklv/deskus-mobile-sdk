package ru.deskus.messenger

import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/** Каким окном открывается чат: нативным (по умолчанию) или прежним веб-окном виджета. */
enum class Renderer { NATIVE, WEB }

/** «Только чат» — сразу разговор; «Чат с разделами» — нижние вкладки. */
enum class DeskusMode(val key: String) {
    CHAT("chat"),
    SECTIONS("sections");

    companion object {
        fun of(key: String?): DeskusMode? = entries.firstOrNull { it.key == key }
    }
}

/** Разделы окна: «Главная», «Сообщения», «Помощь» (база знаний), «Контакты». */
enum class DeskusSection(val key: String, val title: String) {
    HOME("home", "Главная"),
    MESSAGES("messages", "Сообщения"),
    HELP("help", "Помощь"),
    CONTACTS("contacts", "Контакты");

    companion object {
        fun of(key: String?): DeskusSection? = entries.firstOrNull { it.key == key }
    }
}

/** Тема окна: как в системе (меняется на лету), всегда светлая или всегда тёмная. */
enum class DeskusTheme(val key: String) {
    SYSTEM("system"),
    LIGHT("light"),
    DARK("dark");

    companion object {
        fun of(key: String?): DeskusTheme? = entries.firstOrNull { it.key == key }
    }
}

/**
 * Свои цвета окна, `#RRGGBB`. primary — шапка, свои сообщения и кнопки;
 * background и text — светлая тема; darkBackground и darkText — тёмная.
 * null — как в настройках приложения в кабинете, а там — как у виджета.
 */
data class DeskusColors @JvmOverloads constructor(
    val primary: String? = null,
    val background: String? = null,
    val text: String? = null,
    val darkBackground: String? = null,
    val darkText: String? = null,
) {
    internal fun normalized() = DeskusColors(
        primary = Palettes.normalizeHex(primary),
        background = Palettes.normalizeHex(background),
        text = Palettes.normalizeHex(text),
        darkBackground = Palettes.normalizeHex(darkBackground),
        darkText = Palettes.normalizeHex(darkText),
    )

    /** Заданные здесь цвета поверх [base]. */
    internal fun over(base: DeskusColors) = DeskusColors(
        primary = primary ?: base.primary,
        background = background ?: base.background,
        text = text ?: base.text,
        darkBackground = darkBackground ?: base.darkBackground,
        darkText = darkText ?: base.darkText,
    )

    internal val isEmpty: Boolean
        get() = primary == null && background == null && text == null && darkBackground == null && darkText == null
}

/**
 * Вид окна чата из кода приложения. Всё необязательное: незаданное берётся из
 * «Настройки → Каналы → Мобильные приложения → Вид» в кабинете. Заданное здесь
 * главнее настроек кабинета.
 *
 * ```kotlin
 * Deskus.configure(this, appKey = "dma_…", appearance = DeskusAppearance(
 *     mode = DeskusMode.SECTIONS,
 *     sections = listOf(DeskusSection.HOME, DeskusSection.MESSAGES, DeskusSection.HELP),
 *     theme = DeskusTheme.SYSTEM,
 *     colors = DeskusColors(primary = "#784A2E"),
 * ))
 * ```
 */
data class DeskusAppearance @JvmOverloads constructor(
    val mode: DeskusMode? = null,
    val sections: List<DeskusSection>? = null,
    val theme: DeskusTheme? = null,
    val colors: DeskusColors? = null,
) {
    /** Правильный вид: разделы без повторов и всегда с «Сообщениями», цвета — `#RRGGBB` или null. */
    fun normalized(): DeskusAppearance = DeskusAppearance(
        mode = mode,
        sections = sections?.let { normalizeSections(it) },
        theme = theme,
        colors = colors?.normalized()?.takeUnless { it.isEmpty },
    )

    /** Заданное здесь поверх [base]: поле за полем, цвета — по одному. */
    fun over(base: DeskusAppearance?): DeskusAppearance {
        if (base == null) return this
        val mergedColors = when {
            colors == null -> base.colors
            base.colors == null -> colors
            else -> colors.over(base.colors)
        }
        return DeskusAppearance(
            mode = mode ?: base.mode,
            sections = sections ?: base.sections,
            theme = theme ?: base.theme,
            colors = mergedColors,
        )
    }

    companion object {
        /** Без «Сообщений» разговор не найти: в «Чате с разделами» они есть всегда (второй вкладкой). */
        @JvmStatic
        fun normalizeSections(input: List<DeskusSection>): List<DeskusSection> {
            val out = ArrayList<DeskusSection>()
            for (item in input) if (item !in out) out.add(item)
            if (DeskusSection.MESSAGES !in out) out.add(min(1, out.size), DeskusSection.MESSAGES)
            return out
        }
    }
}

/**
 * Палитра одной темы — как у виджета (components/widget/messenger/palette.ts):
 * три базовых цвета и выведенные из них. Свои сообщения — пузырь [primary] и
 * текст [onPrimary]; сообщения поддержки — пузырь [bubble] и текст [text].
 */
data class DeskusPalette(
    val primary: String,
    val background: String,
    val text: String,
    val onPrimary: String,
    /** Шапка: основной цвет чуть светлее (или темнее на светлом основном). */
    val primary2: String,
    /** Ссылки и значки на фоне: основной, если читается, иначе текст. */
    val ink: String,
    val canvas: String,
    val bubble: String,
    val border: String,
    val muted: String,
    val subtle: String,
)

data class DeskusPalettes(val light: DeskusPalette, val dark: DeskusPalette)

/** Формулы палитры виджета: смешивание, контраст WCAG, читаемый цвет на заливке. */
internal object Palettes {
    const val WHITE = "#FFFFFF"
    const val BLACK = "#000000"
    const val DARK_ON_COLOR = "#1F2933"
    const val DEFAULT_PRIMARY = "#2F5BEA"
    const val DEFAULT_BACKGROUND = "#FFFFFF"
    const val DEFAULT_TEXT = "#1D2433"
    const val DARK_BACKGROUND = "#16181D"
    const val DARK_TEXT = "#E8EAF0"

    private val HEX = Regex("^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$")

    fun parse(value: String?): IntArray? {
        val m = HEX.matchEntire(value?.trim().orEmpty()) ?: return null
        var hex = m.groupValues[1]
        if (hex.length == 3) hex = hex.map { "$it$it" }.joinToString("")
        return intArrayOf(hex.substring(0, 2).toInt(16), hex.substring(2, 4).toInt(16), hex.substring(4, 6).toInt(16))
    }

    private fun toHex(r: Double, g: Double, b: Double): String {
        fun p(v: Double) = min(255, max(0, v.roundToInt())).toString(16).padStart(2, '0')
        return "#${p(r)}${p(g)}${p(b)}".uppercase(Locale.ROOT)
    }

    /** `#RRGGBB` заглавными или null, если это не цвет. */
    fun normalizeHex(value: String?): String? {
        val rgb = parse(value) ?: return null
        return toHex(rgb[0].toDouble(), rgb[1].toDouble(), rgb[2].toDouble())
    }

    /** Смесь: t = 0 — первый цвет, 1 — второй; по каналам RGB с округлением. */
    fun mix(from: String, to: String, t: Double): String {
        val a = parse(from) ?: return from
        val b = parse(to) ?: return from
        val k = min(1.0, max(0.0, t))
        return toHex(a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k)
    }

    private fun luminance(rgb: IntArray): Double {
        fun ch(v: Int): Double {
            val s = v / 255.0
            return if (s <= 0.03928) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * ch(rgb[0]) + 0.7152 * ch(rgb[1]) + 0.0722 * ch(rgb[2])
    }

    /** Контраст WCAG: (светлее + 0,05) / (темнее + 0,05). */
    fun contrast(a: String, b: String): Double {
        val x = parse(a) ?: return 1.0
        val y = parse(b) ?: return 1.0
        val lx = luminance(x)
        val ly = luminance(y)
        return (max(lx, ly) + 0.05) / (min(lx, ly) + 0.05)
    }

    /** Белый, пока читается хотя бы как крупный текст (3:1), иначе тёмный. */
    fun readableOn(background: String): String {
        if (parse(background) == null) return WHITE
        return if (contrast(background, WHITE) >= 3) WHITE else DARK_ON_COLOR
    }

    /** Палитра темы из трёх цветов — те же формулы, что buildPalette виджета. */
    fun build(primaryIn: String?, backgroundIn: String?, textIn: String?): DeskusPalette {
        val primary = normalizeHex(primaryIn) ?: DEFAULT_PRIMARY
        val bg = normalizeHex(backgroundIn) ?: DEFAULT_BACKGROUND
        val text = normalizeHex(textIn) ?: DEFAULT_TEXT
        val onPrimary = readableOn(primary)
        return DeskusPalette(
            primary = primary,
            background = bg,
            text = text,
            onPrimary = onPrimary,
            primary2 = if (onPrimary == WHITE) mix(primary, WHITE, 0.24) else mix(primary, BLACK, 0.08),
            ink = if (contrast(primary, bg) >= 3) primary else text,
            canvas = mix(bg, text, 0.035),
            bubble = mix(bg, text, 0.06),
            border = mix(bg, text, 0.1),
            muted = mix(text, bg, 0.4),
            subtle = mix(text, bg, 0.58),
        )
    }

    /**
     * Палитры окна: цветов из кода нет — готовые из кабинета (config.palettes);
     * есть — пересчёт теми же формулами: код поверх своих цветов приложения
     * в кабинете, те — поверх цветов виджета.
     */
    fun effective(config: DeskusConfig?, code: DeskusAppearance?): DeskusPalettes {
        val codeColors = code?.colors?.normalized()?.takeUnless { it.isEmpty }
        if (config == null) return resolve(codeColors, null, null, null)
        if (codeColors == null) return config.palettes
        val merged = config.appearance.colors?.let { codeColors.over(it) } ?: codeColors
        return resolve(merged, config.widget.primaryColor, config.widget.backgroundColor, config.widget.textColor)
    }

    /**
     * Обе темы: свои цвета ([colors] — уже код поверх кабинета) поверх цветов
     * виджета; тёмная без своих цветов — #16181D / #E8EAF0, основной — тот же.
     */
    fun resolve(colors: DeskusColors?, widgetPrimary: String?, widgetBackground: String?, widgetText: String?): DeskusPalettes {
        val c = colors ?: DeskusColors()
        val primary = c.primary ?: normalizeHex(widgetPrimary) ?: DEFAULT_PRIMARY
        return DeskusPalettes(
            light = build(primary, c.background ?: widgetBackground, c.text ?: widgetText),
            dark = build(primary, c.darkBackground ?: DARK_BACKGROUND, c.darkText ?: DARK_TEXT),
        )
    }
}
