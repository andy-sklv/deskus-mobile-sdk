package ru.deskus.messenger

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.webkit.CookieManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * Чат поддержки Дескуса в приложении.
 *
 * ```kotlin
 * // Application.onCreate — один раз:
 * Deskus.configure(this, appKey = "dma_…")
 *
 * // Пользователь вошёл: токен подписывает ваш сервер ключом из
 * // «Настройки → Каналы → Мобильные приложения → Установка».
 * lifecycleScope.launch { Deskus.login(userToken = token) }
 *
 * // Кнопка «Чат с поддержкой»:
 * Deskus.present(activity)
 *
 * // Выход:
 * lifecycleScope.launch { Deskus.logout() }
 * ```
 *
 * Без [login] пользователь пишет анонимно, как посетитель сайта. Пуши — через
 * [setPushToken] и [showPush] (из FirebaseMessagingService), нажатие на пуш —
 * [handleIntent]; число непрочитанных — [unread].
 */
object Deskus {
    /** Канал уведомлений об ответах поддержки — его же указывает сервер в пуше FCM. */
    const val NOTIFICATION_CHANNEL = "deskus_support"

    private const val COOKIE = "deskus_app"

    @Volatile internal var client: DeskusClient? = null
        private set

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val unreadState = MutableStateFlow(0)

    /** Сколько ответов поддержки пользователь ещё не прочитал. */
    @JvmStatic
    val unread: StateFlow<Int> = unreadState.asStateFlow()

    /** Ключ приложения (dma_…) и адрес кабинета. Звать до остальных методов. */
    @JvmStatic
    @JvmOverloads
    fun configure(context: Context, appKey: String, host: String = "https://app.deskus.ru") {
        val app = context.applicationContext
        client = DeskusClient(app, appKey.trim().lowercase(), host.trimEnd('/'), DeskusStorage(app))
        createChannel(app)
    }

    /**
     * Вошёл пользователь приложения. `userToken` — JWT (HS256), который подписал
     * ваш сервер: `sub` — id пользователя, по желанию `email`, `name`, `phone`,
     * обязательно `exp` (не дальше 30 дней). Переписка пользователя общая на все
     * его телефоны и личный кабинет (портал клиента).
     */
    suspend fun login(userToken: String) {
        (client ?: throw DeskusException.NotConfigured()).login(userToken)
    }

    /** Анонимный пользователь — пишет как посетитель сайта. [present] входит так сам. */
    suspend fun loginAnonymous() {
        (client ?: throw DeskusException.NotConfigured()).login(null)
    }

    /** Пользователь вышел из приложения: его переписка и пуши больше не на этом телефоне. */
    suspend fun logout() {
        val current = client ?: return
        current.logout()
        // Кука окна чата — сессия вышедшего: убираем из хранилища WebView.
        CookieManager.getInstance().apply {
            setCookie(current.host, "$COOKIE=; Max-Age=0; Path=/")
            flush()
        }
        publishUnread(0)
    }

    val isSignedIn: Boolean get() = client?.isSignedIn == true

    /**
     * Открыть чат поддержки поверх текущего экрана. `ticket` — номер обращения
     * (`T-1042`): окно откроется сразу на этом разговоре.
     */
    @JvmStatic
    @JvmOverloads
    fun present(context: Context, ticket: String? = null) {
        if (client == null) throw DeskusException.NotConfigured()
        val intent = Intent(context, MessengerActivity::class.java)
        if (!ticket.isNullOrBlank()) intent.putExtra(MessengerActivity.EXTRA_TICKET, ticket)
        if (context !is android.app.Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    // ---------- Пуши ----------

    /** Токен FCM из FirebaseMessagingService.onNewToken и FirebaseMessaging.getInstance().token. */
    @JvmStatic
    fun setPushToken(token: String) {
        val current = client ?: return
        scope.launch { runCatching { current.registerPush(token) } }
    }

    /** Это пуш Дескуса? Остальные пуши приложение обрабатывает само. */
    @JvmStatic
    fun isDeskusPush(data: Map<String, String>): Boolean = data["deskus"] == "1"

    /**
     * Показать пуш Дескуса, пришедший в FirebaseMessagingService.onMessageReceived,
     * когда приложение открыто. `false` — пуш не наш или уведомления запрещены.
     */
    @JvmStatic
    @SuppressLint("MissingPermission")
    fun showPush(context: Context, data: Map<String, String>): Boolean {
        if (!isDeskusPush(data)) return false
        val app = context.applicationContext
        createChannel(app)
        data["deskus_unread"]?.toIntOrNull()?.let { publishUnread(it) }
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(app, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false
        val open = Intent(app, MessengerActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra(MessengerActivity.EXTRA_TICKET, data["deskus_ticket"])
        val request = (data["deskus_ticket"] ?: "chat").hashCode()
        val pending = PendingIntent.getActivity(app, request, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = NotificationCompat.Builder(app, NOTIFICATION_CHANNEL)
            .setSmallIcon(R.drawable.deskus_ic_chat)
            .setContentTitle(data["deskus_title"] ?: "Ответ поддержки")
            .setContentText(data["deskus_body"].orEmpty())
            .setStyle(NotificationCompat.BigTextStyle().bigText(data["deskus_body"].orEmpty()))
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setContentIntent(pending)
            .build()
        val tag = "deskus-" + (data["deskus_ticket"] ?: "chat")
        NotificationManagerCompat.from(app).notify(tag, 1, notification)
        return true
    }

    /**
     * Нажали на пуш, который показала сама система (приложение было закрыто):
     * FCM открывает главный экран с полями пуша в extras. Пуш Дескуса — открыть чат.
     */
    @JvmStatic
    fun handleIntent(context: Context, intent: Intent?): Boolean {
        if (intent?.getStringExtra("deskus") != "1") return false
        val ticket = intent.getStringExtra("deskus_ticket")
        intent.removeExtra("deskus")
        present(context, ticket)
        return true
    }

    // ---------- Непрочитанное ----------

    /** Спросить у сервера число непрочитанных; результат — и в [unread]. */
    suspend fun refreshUnread(): Int {
        val current = client ?: return 0
        val value = runCatching { current.unreadCount() }.getOrElse { unreadState.value }
        publishUnread(value)
        return value
    }

    internal fun publishUnread(value: Int) {
        unreadState.value = value.coerceAtLeast(0)
    }

    internal fun refreshUnreadAsync() {
        scope.launch { refreshUnread() }
    }

    private fun createChannel(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL) != null) return
        manager.createNotificationChannel(
            NotificationChannel(NOTIFICATION_CHANNEL, "Ответы поддержки", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Новые ответы в чате поддержки"
            }
        )
    }
}
