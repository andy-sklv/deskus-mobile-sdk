package ru.deskus.example.zerno

import android.app.Application
import ru.deskus.messenger.Deskus

/** Пример: приложение обжарки «Зерно» с чатом поддержки Дескуса. */
class ZernoApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Deskus.configure(this, appKey = BuildConfig.DESKUS_APP_KEY, host = BuildConfig.DESKUS_HOST)
    }
}
