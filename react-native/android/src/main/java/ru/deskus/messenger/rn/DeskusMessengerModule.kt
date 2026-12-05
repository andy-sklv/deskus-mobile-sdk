package ru.deskus.messenger.rn

import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.modules.core.DeviceEventManagerModule
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONObject
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusAppearance
import ru.deskus.messenger.DeskusJson
import ru.deskus.messenger.Renderer

/** Мост React Native → SDK Дескуса для Android. JS-сторона — src/index.ts. */
class DeskusMessengerModule(private val context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var unreadJob: Job? = null
    private var listeners = 0

    override fun getName() = "DeskusMessenger"

    /** `appearance` — вид окна из кода (главнее кабинета), `renderer` — "native" (по умолчанию) или "web". */
    @ReactMethod
    fun configure(appKey: String, host: String, appearance: ReadableMap?, renderer: String?) {
        Deskus.configure(context, appKey, host, appearanceOf(appearance), if (renderer == "web") Renderer.WEB else Renderer.NATIVE)
    }

    /** Вид окна на лету: открытое окно перекрашивается сразу; null — снова как в кабинете. */
    @ReactMethod
    fun setAppearance(appearance: ReadableMap?) {
        Deskus.setAppearance(appearanceOf(appearance))
    }

    @ReactMethod
    fun login(userToken: String, promise: Promise) = run(promise) { Deskus.login(userToken) }

    @ReactMethod
    fun loginAnonymous(promise: Promise) = run(promise) { Deskus.loginAnonymous() }

    @ReactMethod
    fun logout(promise: Promise) = run(promise) { Deskus.logout() }

    @ReactMethod
    fun present(ticket: String?, appearance: ReadableMap?) {
        Deskus.present(context.currentActivity ?: context, ticket, appearanceOf(appearance))
    }

    @ReactMethod
    fun setPushToken(token: String) {
        Deskus.setPushToken(token)
    }

    @ReactMethod
    fun showPush(data: ReadableMap, promise: Promise) {
        val map = data.toHashMap().mapValues { it.value?.toString().orEmpty() }
        promise.resolve(Deskus.showPush(context, map))
    }

    @ReactMethod
    fun getUnreadCount(promise: Promise) {
        scope.launch { promise.resolve(Deskus.refreshUnread()) }
    }

    // Подписка на число непрочитанных — событие DeskusUnread, пока есть слушатели.
    @ReactMethod
    fun addListener(eventName: String) {
        listeners += 1
        if (unreadJob != null) return
        unreadJob = scope.launch {
            Deskus.unread.collect { value ->
                context.getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter::class.java)
                    .emit("DeskusUnread", Arguments.createMap().apply { putInt("unread", value) })
            }
        }
    }

    @ReactMethod
    fun removeListeners(count: Int) {
        listeners = (listeners - count).coerceAtLeast(0)
        if (listeners == 0) {
            unreadJob?.cancel()
            unreadJob = null
        }
    }

    override fun invalidate() {
        unreadJob?.cancel()
        super.invalidate()
    }

    // Вид из JS ({ mode, sections, theme, colors }) — тот же разбор, что у ответа сервера.
    private fun appearanceOf(map: ReadableMap?): DeskusAppearance? =
        map?.let { DeskusJson.appearance(JSONObject(it.toHashMap())) }

    private fun run(promise: Promise, block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
                promise.resolve(null)
            } catch (error: Exception) {
                promise.reject("deskus", error.message, error)
            }
        }
    }
}
