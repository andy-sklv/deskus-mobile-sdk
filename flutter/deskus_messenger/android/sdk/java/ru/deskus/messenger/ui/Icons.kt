package ru.deskus.messenger.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * Значки окна — контурные, 24×24 с линией 2, как у виджета. Свои, чтобы не
 * тянуть библиотеку значков ради двух десятков.
 */
internal object WIcons {
    private fun stroke(name: String, vararg paths: String): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
            for (p in paths) {
                addPath(
                    pathData = addPathNodes(p),
                    stroke = SolidColor(Color.Black),
                    strokeLineWidth = 2f,
                    strokeLineCap = StrokeCap.Round,
                    strokeLineJoin = StrokeJoin.Round,
                )
            }
        }.build()

    private fun fill(name: String, vararg paths: String): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
            for (p in paths) addPath(pathData = addPathNodes(p), fill = SolidColor(Color.Black))
        }.build()

    private const val CIRCLE = "M3 12a9 9 0 1 0 18 0a9 9 0 1 0 -18 0"

    val back by lazy { stroke("back", "M15 6l-6 6l6 6") }
    val chevronRight by lazy { stroke("chevron-right", "M9 6l6 6l-6 6") }
    val close by lazy { stroke("close", "M18 6l-12 12", "M6 6l12 12") }
    val check by lazy { stroke("check", "M5 12l5 5l10 -10") }
    val checks by lazy { stroke("checks", "M7 12l5 5l10 -10", "M2 12l5 5m5 -5l5 -5") }
    val search by lazy { stroke("search", "M3 10a7 7 0 1 0 14 0a7 7 0 1 0 -14 0", "M21 21l-6 -6") }
    val send by lazy { stroke("send", "M10 14l11 -11", "M21 3l-6.5 18a.55 .55 0 0 1 -1 0l-3.5 -7l-7 -3.5a.55 .55 0 0 1 0 -1l18 -6.5") }
    val paperclip by lazy {
        stroke("paperclip", "M15 7l-6.5 6.5a1.5 1.5 0 0 0 3 3l6.5 -6.5a3 3 0 0 0 -6 -6l-6.5 6.5a4.5 4.5 0 0 0 9 9l6.5 -6.5")
    }
    val photo by lazy {
        stroke(
            "photo",
            "M15 8h.01",
            "M3 6a3 3 0 0 1 3 -3h12a3 3 0 0 1 3 3v12a3 3 0 0 1 -3 3h-12a3 3 0 0 1 -3 -3v-12z",
            "M3 16l5 -5c.928 -.893 2.072 -.893 3 0l5 5",
            "M14 14l1 -1c.928 -.893 2.072 -.893 3 0l3 3",
        )
    }
    val file by lazy {
        stroke(
            "file",
            "M14 3v4a1 1 0 0 0 1 1h4",
            "M17 21h-10a2 2 0 0 1 -2 -2v-14a2 2 0 0 1 2 -2h7l5 5v11a2 2 0 0 1 -2 2z",
            "M9 13l6 0",
            "M9 17l6 0",
        )
    }
    val phone by lazy {
        stroke("phone", "M5 4h4l2 5l-2.5 1.5a11 11 0 0 0 5 5l1.5 -2.5l5 2v4a2 2 0 0 1 -2 2a16 16 0 0 1 -15 -15a2 2 0 0 1 2 -2")
    }
    val mail by lazy {
        stroke("mail", "M3 7a2 2 0 0 1 2 -2h14a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-10z", "M3 7l9 6l9 -6")
    }
    val clock by lazy { stroke("clock", CIRCLE, "M12 7v5l3 3") }
    val pin by lazy {
        stroke("pin", "M9 11a3 3 0 1 0 6 0a3 3 0 0 0 -6 0", "M17.657 16.657l-4.243 4.243a2 2 0 0 1 -2.827 0l-4.244 -4.243a8 8 0 1 1 11.314 0z")
    }
    val home by lazy {
        stroke("home", "M5 12l-2 0l9 -9l9 9l-2 0", "M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2 -2v-7", "M9 21v-6a2 2 0 0 1 2 -2h2a2 2 0 0 1 2 2v6")
    }
    val messages by lazy {
        stroke(
            "messages",
            "M3 20l1.3 -3.9c-2.324 -3.437 -1.426 -7.872 2.1 -10.374c3.526 -2.501 8.59 -2.296 11.845 .48c3.255 2.777 3.695 7.266 1.029 10.501c-2.666 3.235 -7.615 4.215 -11.574 2.293l-4.7 1",
        )
    }
    val help by lazy { stroke("help", CIRCLE, "M12 17l0 .01", "M12 13.5a1.5 1.5 0 0 1 1 -1.5a2.6 2.6 0 1 0 -3 -4") }
    val contacts by lazy {
        stroke(
            "contacts",
            "M20 6v12a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2h10a2 2 0 0 1 2 2z",
            "M10 16h6",
            "M11 11a2 2 0 1 0 4 0a2 2 0 1 0 -4 0",
            "M4 8h3",
            "M4 12h3",
            "M4 16h3",
        )
    }
    val dots by lazy {
        fill(
            "dots",
            "M5 12m-1.6 0a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0",
            "M12 12m-1.6 0a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0",
            "M19 12m-1.6 0a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0",
        )
    }
    val star by lazy {
        fill("star", "M12 17.75l-6.172 3.245l1.179 -6.873l-5 -4.867l6.9 -1l3.086 -6.253l3.086 6.253l6.9 1l-5 4.867l1.179 6.873z")
    }
    val sparkles by lazy {
        stroke(
            "sparkles",
            "M16 18a2 2 0 0 1 2 2a2 2 0 0 1 2 -2a2 2 0 0 1 -2 -2a2 2 0 0 1 -2 2zm0 -12a2 2 0 0 1 2 2a2 2 0 0 1 2 -2a2 2 0 0 1 -2 -2a2 2 0 0 1 -2 2zm-7 12a6 6 0 0 1 6 -6a6 6 0 0 1 -6 -6a6 6 0 0 1 -6 6a6 6 0 0 1 6 6z",
        )
    }
    val info by lazy { stroke("info", CIRCLE, "M12 9h.01", "M11 12h1v4h1") }
    val moon by lazy { stroke("moon", "M12 3c.132 0 .263 0 .393 0a7.5 7.5 0 0 0 7.92 12.446a9 9 0 1 1 -8.313 -12.454z") }
    val circleCheck by lazy { stroke("circle-check", CIRCLE, "M9 12l2 2l4 -4") }
    val reply by lazy { stroke("reply", "M9 14l-4 -4l4 -4", "M5 10h11a4 4 0 1 1 0 8h-1") }
    val messagePlus by lazy {
        stroke(
            "message-plus",
            "M8 9h8",
            "M8 13h6",
            "M12.01 18.594l-4.01 2.406v-3h-2a3 3 0 0 1 -3 -3v-8a3 3 0 0 1 3 -3h12a3 3 0 0 1 3 3v5.5",
            "M16 19h6",
            "M19 16v6",
        )
    }
    val external by lazy { stroke("external", "M12 6h-6a2 2 0 0 0 -2 2v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2 -2v-6", "M11 13l9 -9", "M15 4h5v5") }
    val book by lazy {
        stroke(
            "book",
            "M3 19a9 9 0 0 1 9 0a9 9 0 0 1 9 0",
            "M3 6a9 9 0 0 1 9 0a9 9 0 0 1 9 0",
            "M3 6l0 13",
            "M12 6l0 13",
            "M21 6l0 13",
        )
    }
    val refresh by lazy { stroke("refresh", "M20 11a8.1 8.1 0 0 0 -15.5 -2m-.5 -4v4h4", "M4 13a8.1 8.1 0 0 0 15.5 2m.5 4v-4h-4") }
}
