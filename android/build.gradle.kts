plugins {
    id("com.android.library") version "8.12.0" apply false
    id("com.android.application") version "8.12.0" apply false
    id("org.jetbrains.kotlin.android") version "2.2.0" apply false
    // Компилятор Compose — той же версии, что Kotlin: нативное окно чата SDK.
    id("org.jetbrains.kotlin.plugin.compose") version "2.2.0" apply false
}
