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
import java.io.Closeable

/** Слушатель числа непрочитанных — для Java и тех, кто не пишет на Flow. */
fun interface DeskusUnreadListener {
    fun onUnreadChanged(count: Int)
}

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
 * [handleIntent] / [handlePush]; число непрочитанных — [unread].
 *
 * Окно чата — нативное (Compose): вид и разделы — из кабинета, а то, что задано
 * в [DeskusAppearance] из кода, главнее. Прежнее веб-окно — `renderer = Renderer.WEB`.
 * Своё окно поверх данных — [chat].
 */
object Deskus {
    /** Канал уведомлений об ответах поддержки — его же указывает сервер в пуше FCM. */
    const val NOTIFICATION_CHANNEL = "deskus_support"

    private const val COOKIE = "deskus_app"

    @Volatile internal var client: DeskusClient? = null
        private set

    internal val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val unreadState = MutableStateFlow(0)

    /** Вид из кода: configure и setAppearance. */
    internal val codeAppearance = MutableStateFlow<DeskusAppearance?>(null)

    /** Вид, заданный в present, — для этого окна, до следующего present или setAppearance. */
    internal val windowAppearance = MutableStateFlow<DeskusAppearance?>(null)

    @Volatile internal var defaultRenderer: Renderer = Renderer.NATIVE
        private set

    /** Сколько ответов поддержки пользователь ещё не прочитал. */
    @JvmStatic
    val unread: StateFlow<Int> = unreadState.asStateFlow()

    /** Данные чата для своего окна: разговоры, сообщения, вложения, база знаний, события. */
    @JvmStatic
    val chat: DeskusChat = DeskusChat()

    /**
     * Ключ приложения (dma_…) и адрес кабинета. Звать до остальных методов.
     * appearance — вид окна из кода (главнее настроек кабинета); renderer —
     * каким окном открывать чат: нативным (по умолчанию) или прежним веб-окном.
     */
    @JvmStatic
    @JvmOverloads
    fun configure(
        context: Context,
        appKey: String,
        host: String = "https://app.deskus.ru",
        appearance: DeskusAppearance? = null,
        renderer: Renderer = Renderer.NATIVE,
    ) {
        val app = context.applicationContext
        client = DeskusClient(app, appKey.trim().lowercase(), host.trimEnd('/'), DeskusStorage(app))
        chat.forget()
        // Без appearance — что задано раньше (setAppearance до configure) остаётся.
        if (appearance != null) codeAppearance.value = appearance.normalized()
        windowAppearance.value = null
        defaultRenderer = renderer
        createChannel(app)
    }

    /**
     * Сменить вид окна на лету — открытое окно перекрашивается сразу (например,
     * приложение сменило тему). null — снова как в кабинете.
     */
    @JvmStatic
    fun setAppearance(appearance: DeskusAppearance?) {
        codeAppearance.value = appearance?.normalized()
        windowAppearance.value = null
    }

    /** Вид из кода, который сейчас действует (configure / present / setAppearance). */
    @JvmStatic
    val appearance: DeskusAppearance?
        get() = windowAppearance.value?.over(codeAppearance.value) ?: codeAppearance.value

    /**
     * Вошёл пользователь приложения. `userToken` — JWT (HS256), который подписал
     * ваш сервер: `sub` — id пользователя, по желанию `email`, `name`, `phone`,
     * обязательно `exp` (не дальше 30 дней). Переписка пользователя общая на все
     * его телефоны и личный кабинет (портал клиента).
     */
    suspend fun login(userToken: String) {
        (client ?: throw DeskusException.NotConfigured()).login(userToken)
        chat.forget()
    }

    /** Анонимный пользователь — пишет как посетитель сайта. [present] входит так сам. */
    suspend fun loginAnonymous() {
        (client ?: throw DeskusException.NotConfigured()).login(null)
        chat.forget()
    }

    /** Пользователь вышел из приложения: его переписка и пуши больше не на этом телефоне. */
    suspend fun logout() {
        val current = client ?: return
        current.logout()
        chat.forget()
        // Контакты и согласие анонимного посетителя в окне — тоже его, забываем.
        ru.deskus.messenger.ui.WindowMemory.clear()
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
     * (`T-1042`): окно откроется сразу на этом разговоре. appearance — вид этого
     * окна поверх заданного в configure; renderer — нативное или веб-окно
     * (по умолчанию — как в configure).
     */
    @JvmStatic
    @JvmOverloads
    fun present(context: Context, ticket: String? = null, appearance: DeskusAppearance? = null, renderer: Renderer? = null) {
        if (client == null) throw DeskusException.NotConfigured()
        // Вид этого окна — поверх вида из configure / setAppearance, только для него.
        windowAppearance.value = appearance?.normalized()
        val intent = messengerIntent(context, ticket, renderer ?: defaultRenderer)
        if (context !is android.app.Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    /** Окно чата нужного вида: нативное или прежнее веб-окно. */
    internal fun messengerIntent(context: Context, ticket: String?, renderer: Renderer): Intent {
        val target = if (renderer == Renderer.WEB) MessengerActivity::class.java else NativeMessengerActivity::class.java
        val intent = Intent(context, target)
        if (!ticket.isNullOrBlank()) intent.putExtra(MessengerActivity.EXTRA_TICKET, ticket)
        return intent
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
        val open = messengerIntent(app, data["deskus_ticket"], defaultRenderer)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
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

    /**
     * Нажали на пуш Дескуса (данные пуша — как в FCM): открыть чат на разговоре
     * из пуша. `false` — пуш не наш.
     */
    @JvmStatic
    fun handlePush(context: Context, data: Map<String, String>): Boolean {
        if (!isDeskusPush(data)) return false
        present(context, data["deskus_ticket"])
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

    /** То же, что [refreshUnread], — имя как в SDK для iOS, React Native и Flutter. */
    suspend fun getUnreadCount(): Int = refreshUnread()

    /**
     * Слушать число непрочитанных (в главном потоке; сразу приходит текущее).
     * Перестать — close() у ответа. В Kotlin удобнее [unread].
     */
    @JvmStatic
    fun addUnreadListener(listener: DeskusUnreadListener): Closeable {
        val job = scope.launch { unread.collect { listener.onUnreadChanged(it) } }
        return Closeable { job.cancel() }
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
