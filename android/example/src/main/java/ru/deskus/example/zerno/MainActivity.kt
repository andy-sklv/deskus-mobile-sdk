package ru.deskus.example.zerno

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusAppearance
import ru.deskus.messenger.DeskusColors
import ru.deskus.messenger.DeskusMode
import ru.deskus.messenger.DeskusTheme
import ru.deskus.messenger.Renderer

/**
 * Главный экран примера: заказы «Зерна», кнопка «Чат с поддержкой» с числом
 * непрочитанных и вид окна чата из кода — режим, тема и цвет (Deskus.setAppearance).
 */
class MainActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var chat: Button
    private lateinit var account: Button
    private lateinit var status: TextView
    private lateinit var modeButton: Button
    private lateinit var themeButton: Button
    private lateinit var colorButton: Button
    private val brown = Color.rgb(120, 74, 46)

    /** Вид окна из кода; null у поля — как в кабинете. */
    private var mode: DeskusMode? = null
    private var theme: DeskusTheme? = null
    private var brandColor = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "Зерно"

        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 48, 48, 48)
        }
        column.addView(TextView(this).apply {
            text = "Зерно"
            textSize = 34f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.BLACK)
        })
        column.addView(header("Мои заказы"))
        column.addView(line("Бразилия Сантос, 1 кг", "Доставлен 26 ноября"))
        column.addView(line("Эфиопия Иргачефф, 250 г", "Обжариваем · отправим завтра"))
        column.addView(header("Поддержка"))
        chat = Button(this).apply {
            text = "Чат с поддержкой"
            setTextColor(Color.WHITE)
            setBackgroundColor(brown)
            setOnClickListener { Deskus.present(this@MainActivity) }
        }
        column.addView(chat)
        column.addView(Button(this).apply {
            text = "Веб-окно, как в 1.0"
            setOnClickListener { Deskus.present(this@MainActivity, renderer = Renderer.WEB) }
        })
        column.addView(header("Вид окна чата"))
        modeButton = Button(this).apply {
            setOnClickListener {
                mode = when (mode) {
                    null -> DeskusMode.CHAT
                    DeskusMode.CHAT -> DeskusMode.SECTIONS
                    DeskusMode.SECTIONS -> null
                }
                applyAppearance()
            }
        }
        themeButton = Button(this).apply {
            setOnClickListener {
                theme = when (theme) {
                    null -> DeskusTheme.LIGHT
                    DeskusTheme.LIGHT -> DeskusTheme.DARK
                    DeskusTheme.DARK -> DeskusTheme.SYSTEM
                    DeskusTheme.SYSTEM -> null
                }
                applyAppearance()
            }
        }
        colorButton = Button(this).apply {
            setOnClickListener {
                brandColor = !brandColor
                applyAppearance()
            }
        }
        column.addView(modeButton)
        column.addView(themeButton)
        column.addView(colorButton)
        column.addView(header("Аккаунт"))
        account = Button(this).apply { setOnClickListener { toggleAccount() } }
        column.addView(account)
        status = TextView(this).apply {
            setTextColor(Color.GRAY)
            setPadding(0, 16, 0, 0)
        }
        column.addView(status)
        val root = ScrollView(this).apply {
            setBackgroundColor(Color.rgb(242, 242, 247))
            addView(column)
        }
        // Android 15+ рисует от края до края: отступ под строку состояния и жесты.
        root.setOnApplyWindowInsetsListener { view, insets ->
            @Suppress("DEPRECATION")
            view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            insets
        }
        setContentView(root)

        render()
        scope.launch { Deskus.unread.collect { render() } }
        scope.launch { Deskus.refreshUnread() }

        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        // Пуш, который показала система при закрытом приложении, открывает чат.
        Deskus.handleIntent(this, intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Deskus.handleIntent(this, intent)
    }

    override fun onResume() {
        super.onResume()
        scope.launch { Deskus.refreshUnread() }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private fun toggleAccount() {
        scope.launch {
            try {
                if (Deskus.isSignedIn) {
                    Deskus.logout()
                    status.text = "Вы вышли"
                } else {
                    Deskus.login(BuildConfig.DESKUS_DEMO_TOKEN)
                    status.text = "Вы вошли как Мария"
                }
                Deskus.refreshUnread()
            } catch (error: Exception) {
                status.text = error.message
            }
            render()
        }
    }

    /** Вид из кода главнее кабинета; открытое окно перекрашивается сразу. */
    private fun applyAppearance() {
        val appearance = DeskusAppearance(
            mode = mode,
            theme = theme,
            colors = if (brandColor) DeskusColors(primary = "#784A2E") else null,
        )
        Deskus.setAppearance(if (mode == null && theme == null && !brandColor) null else appearance)
        render()
    }

    private fun render() {
        modeButton.text = "Режим: " + when (mode) {
            null -> "как в кабинете"
            DeskusMode.CHAT -> "только чат"
            DeskusMode.SECTIONS -> "чат с разделами"
        }
        themeButton.text = "Тема: " + when (theme) {
            null -> "как в кабинете"
            DeskusTheme.LIGHT -> "светлая"
            DeskusTheme.DARK -> "тёмная"
            DeskusTheme.SYSTEM -> "как в системе"
        }
        colorButton.text = if (brandColor) "Цвет: коричневый «Зерна»" else "Цвет: как в кабинете"
        val unread = Deskus.unread.value
        chat.text = if (unread > 0) "Чат с поддержкой · $unread" else "Чат с поддержкой"
        account.text = if (Deskus.isSignedIn) "Выйти" else "Войти как Мария"
        account.isEnabled = Deskus.isSignedIn || BuildConfig.DESKUS_DEMO_TOKEN.isNotEmpty()
    }

    private fun header(text: String) = TextView(this).apply {
        this.text = text
        setTypeface(typeface, Typeface.BOLD)
        setTextColor(Color.GRAY)
        setPadding(0, 40, 0, 12)
    }

    private fun line(title: String, subtitle: String) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(0, 8, 0, 8)
        addView(TextView(context).apply { text = title; textSize = 17f; setTextColor(Color.BLACK) })
        addView(TextView(context).apply { text = subtitle; setTextColor(Color.GRAY) })
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        gravity = Gravity.START
    }
}
