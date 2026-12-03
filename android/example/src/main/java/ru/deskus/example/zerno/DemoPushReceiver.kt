package ru.deskus.example.zerno

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import ru.deskus.messenger.Deskus

/**
 * Только для примера — «пуш» без Firebase. В настоящем приложении то же самое
 * делает FirebaseMessagingService.onMessageReceived:
 *   if (Deskus.isDeskusPush(message.data)) Deskus.showPush(this, message.data)
 */
class DemoPushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val extras = intent.extras ?: return
        val data = extras.keySet().associateWith { extras.getString(it).orEmpty() }
        Deskus.showPush(context, data)
    }
}
