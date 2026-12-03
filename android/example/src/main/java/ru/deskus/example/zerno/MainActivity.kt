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

/** Главный экран примера: заказы «Зерна» и кнопка «Чат с поддержкой» с числом непрочитанных. */
class MainActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var chat: Button
    private lateinit var account: Button
    private lateinit var status: TextView
    private val brown = Color.rgb(120, 74, 46)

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

    private fun render() {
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
