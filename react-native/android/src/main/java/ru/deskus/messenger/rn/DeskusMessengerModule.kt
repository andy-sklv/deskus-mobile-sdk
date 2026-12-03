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
import ru.deskus.messenger.Deskus

/** Мост React Native → SDK Дескуса для Android. JS-сторона — src/index.ts. */
class DeskusMessengerModule(private val context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var unreadJob: Job? = null
    private var listeners = 0

    override fun getName() = "DeskusMessenger"

    @ReactMethod
    fun configure(appKey: String, host: String) {
        Deskus.configure(context, appKey, host)
    }

    @ReactMethod
    fun login(userToken: String, promise: Promise) = run(promise) { Deskus.login(userToken) }

    @ReactMethod
    fun loginAnonymous(promise: Promise) = run(promise) { Deskus.loginAnonymous() }

    @ReactMethod
    fun logout(promise: Promise) = run(promise) { Deskus.logout() }

    @ReactMethod
    fun present(ticket: String?) {
        Deskus.present(context.currentActivity ?: context, ticket)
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
