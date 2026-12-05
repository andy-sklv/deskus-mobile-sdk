package ru.deskus.messenger

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import ru.deskus.messenger.ui.MessengerModel
import ru.deskus.messenger.ui.MessengerRoot
import ru.deskus.messenger.ui.Screen
import ru.deskus.messenger.ui.WImages
import ru.deskus.messenger.ui.WindowActions
import ru.deskus.messenger.ui.color
import ru.deskus.messenger.ui.isDark
import ru.deskus.messenger.ui.paletteFor

/**
 * Нативное окно чата (Compose): главная, разговоры, чат, помощь, контакты —
 * как виджет компании, но своими экранами. Звонок — прежнее веб-окно
 * ([MessengerActivity]): голос идёт через WebRTC виджета.
 */
class NativeMessengerActivity : ComponentActivity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var model: MessengerModel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Deskus.client == null) {
            finish()
            return
        }
        enableEdgeToEdge()
        val created = MessengerModel(applicationContext, scope)
        model = created
        created.start(intent.getStringExtra(MessengerActivity.EXTRA_TICKET))
        val actions = WindowActions(
            close = { finish() },
            call = ::openCall,
            openUrl = ::openUrl,
            openPhone = { phone -> open(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + phone.replace(Regex("[^\\d+]"), "")))) },
            openMail = { mail -> open(Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:" + mail.trim()))) },
            copy = { text, note ->
                (getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager)?.setPrimaryClip(ClipData.newPlainText(note, text))
                created.toast(note)
            },
        )
        setContent {
            val code by Deskus.codeAppearance.collectAsState()
            val window by Deskus.windowAppearance.collectAsState()
            val appearance = window?.over(code) ?: code
            // Значки строки состояния и жестов — тёмные на светлом верху, светлые на тёмном.
            val dark = isDark(created, appearance)
            val palette = paletteFor(created, appearance, dark)
            val top = if (created.current == Screen.Home && created.config != null) palette.primary else palette.background
            val view = LocalView.current
            SideEffect {
                val controller = WindowCompat.getInsetsController(this.window, view)
                controller.isAppearanceLightStatusBars = color(top).luminance() > 0.5f
                controller.isAppearanceLightNavigationBars = color(palette.background).luminance() > 0.5f
            }
            MessengerRoot(created, appearance, actions)
        }
    }

    override fun onResume() {
        super.onResume()
        model?.onVisible(true)
    }

    override fun onPause() {
        model?.onVisible(false)
        super.onPause()
    }

    /** Пуш пришёл, пока окно открыто: открыть разговор из пуша. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(MessengerActivity.EXTRA_TICKET)?.takeIf { it.isNotBlank() }?.let { model?.openTicket(it) }
    }

    override fun finish() {
        super.finish()
        Deskus.refreshUnreadAsync()
    }

    override fun onDestroy() {
        model?.dispose()
        scope.cancel()
        super.onDestroy()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_BACKGROUND) WImages.clear()
    }

    /** Звонок — единственное веб-окно: прежнее окно виджета сразу на экране звонка. */
    private fun openCall() {
        startActivity(Deskus.messengerIntent(this, null, Renderer.WEB).putExtra(MessengerActivity.EXTRA_VIEW, "call"))
    }

    private fun openUrl(url: String) {
        val absolute = Deskus.client?.absolute(url) ?: url
        open(Intent(Intent.ACTION_VIEW, Uri.parse(absolute)))
    }

    private fun open(intent: Intent) {
        try {
            startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            model?.toast("Нет приложения, чтобы открыть ссылку")
        } catch (_: SecurityException) {
            model?.toast("Не получилось открыть ссылку")
        }
    }
}
