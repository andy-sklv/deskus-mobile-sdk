package ru.deskus.messenger.flutter

import android.app.Activity
import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.json.JSONObject
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusAppearance
import ru.deskus.messenger.DeskusJson
import ru.deskus.messenger.Renderer

/** Мост Flutter → SDK Дескуса для Android. Dart-сторона — lib/deskus_messenger.dart. */
class DeskusMessengerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, EventChannel.StreamHandler {
    private lateinit var channel: MethodChannel
    private lateinit var events: EventChannel
    private lateinit var context: Context
    private var activity: Activity? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var unreadJob: Job? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "deskus_messenger").also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, "deskus_messenger/unread").also { it.setStreamHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "configure" -> {
                val renderer = if (call.argument<String>("renderer") == "web") Renderer.WEB else Renderer.NATIVE
                Deskus.configure(
                    context,
                    call.argument<String>("appKey").orEmpty(),
                    call.argument<String>("host") ?: "https://app.deskus.ru",
                    appearanceOf(call.argument<Map<String, Any?>>("appearance")),
                    renderer,
                )
                result.success(null)
            }
            "setAppearance" -> {
                Deskus.setAppearance(appearanceOf(call.argument<Map<String, Any?>>("appearance")))
                result.success(null)
            }
            "login" -> launch(result) { Deskus.login(call.argument<String>("userToken").orEmpty()) }
            "loginAnonymous" -> launch(result) { Deskus.loginAnonymous() }
            "logout" -> launch(result) { Deskus.logout() }
            "present" -> {
                Deskus.present(activity ?: context, call.argument<String>("ticket"), appearanceOf(call.argument<Map<String, Any?>>("appearance")))
                result.success(null)
            }
            "setPushToken" -> {
                Deskus.setPushToken(call.argument<String>("token").orEmpty())
                result.success(null)
            }
            "showPush" -> {
                val data = call.argument<Map<String, String>>("data").orEmpty()
                result.success(Deskus.showPush(context, data))
            }
            "unreadCount" -> scope.launch { result.success(Deskus.refreshUnread()) }
            else -> result.notImplemented()
        }
    }

    /** Вид окна из Dart (DeskusAppearance.toMap) — тот же разбор, что у ответа сервера. */
    private fun appearanceOf(map: Map<String, Any?>?): DeskusAppearance? =
        map?.let { DeskusJson.appearance(JSONObject(it)) }

    private fun launch(result: MethodChannel.Result, block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
                result.success(null)
            } catch (error: Exception) {
                result.error("deskus", error.message, null)
            }
        }
    }

    // Число непрочитанных — в поток Dart, пока на него подписаны.
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        unreadJob?.cancel()
        unreadJob = scope.launch { Deskus.unread.collect { sink.success(it) } }
    }

    override fun onCancel(arguments: Any?) {
        unreadJob?.cancel()
        unreadJob = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}
