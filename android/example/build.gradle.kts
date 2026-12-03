import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Ключ приложения, адрес кабинета и демо-токен — в local.properties (не в git):
//   deskus.appKey=dma_…
//   deskus.host=https://app.deskus.ru   (локальный кабинет: http://localhost:3000 и adb reverse tcp:3000 tcp:3000)
//   deskus.demoToken=<токен пользователя, подписанный ключом приложения>
val local = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
fun prop(name: String, fallback: String = "") = (local.getProperty(name) ?: fallback).replace("\"", "\\\"")

android {
    namespace = "ru.deskus.example.zerno"
    compileSdk = 36

    defaultConfig {
        applicationId = "ru.deskus.example.zerno"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        buildConfigField("String", "DESKUS_APP_KEY", "\"${prop("deskus.appKey", "dma_xxxxxxxx")}\"")
        buildConfigField("String", "DESKUS_HOST", "\"${prop("deskus.host", "https://app.deskus.ru")}\"")
        buildConfigField("String", "DESKUS_DEMO_TOKEN", "\"${prop("deskus.demoToken")}\"")
    }
    buildFeatures { buildConfig = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlin { jvmToolchain(17) }
}

dependencies {
    implementation(project(":deskus-messenger"))
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}
