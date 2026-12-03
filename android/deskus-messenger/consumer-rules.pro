# Мост окна чата: методы вызываются из JavaScript по имени.
-keepclassmembers class ru.deskus.messenger.MessengerActivity$Bridge {
    @android.webkit.JavascriptInterface <methods>;
}
