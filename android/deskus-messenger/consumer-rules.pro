# Мост окна чата: методы вызываются из JavaScript по имени.
-keepclassmembers class ru.deskus.messenger.MessengerActivity$Bridge {
    @android.webkit.JavascriptInterface <methods>;
}

# Мост статьи «Помощи» в нативном окне: высота тела статьи из JavaScript.
-keepclassmembers class ru.deskus.messenger.ui.ArticleBridge {
    @android.webkit.JavascriptInterface <methods>;
}

# Окна чата открываются по имени класса из манифеста.
-keep class ru.deskus.messenger.NativeMessengerActivity
-keep class ru.deskus.messenger.MessengerActivity
