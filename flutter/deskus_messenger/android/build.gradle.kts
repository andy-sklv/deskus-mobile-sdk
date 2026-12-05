// Плагин Flutter: обёртка + исходники SDK для Android (android/sdk, кладёт tool/sync-sdk.sh).
// Kotlin — встроенный в AGP 9 (как в шаблоне плагина Flutter 3.47): плагин Kotlin
// здесь не подключается, в приложениях со старой схемой его добавляет Flutter.
// Нативное окно чата SDK — Jetpack Compose: компилятор Compose той же версии, что Kotlin.
group = "ru.deskus.messenger.flutter"
version = "1.1.0"

buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.4.0")
        classpath("org.jetbrains.kotlin:compose-compiler-gradle-plugin:2.4.0")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

// Компилятор Compose — из classpath выше (в блоке plugins его не найти: плагин Flutter
// подключается подпроектом приложения). Версия — как у Kotlin шаблона Flutter 3.47.
apply(plugin = "org.jetbrains.kotlin.plugin.compose")

android {
    // Пространство имён SDK: исходники SDK ссылаются на его BuildConfig и R.
    namespace = "ru.deskus.messenger"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        buildConfigField("String", "SDK_VERSION", "\"1.1.0\"")
        consumerProguardFiles("sdk/consumer-rules.pro")
    }
    buildFeatures {
        buildConfig = true
        compose = true
    }
    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin", "sdk/java")
            res.srcDirs("sdk/res")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("androidx.webkit:webkit:1.14.0")
    // Нативное окно чата: Compose и сокет живых событий (OkHttp).
    implementation(platform("androidx.compose:compose-bom:2025.08.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}
