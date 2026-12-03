// Плагин Flutter: обёртка + исходники SDK для Android (android/sdk, кладёт tool/sync-sdk.sh).
// Kotlin — встроенный в AGP 9 (как в шаблоне плагина Flutter 3.47): плагин Kotlin
// здесь не подключается, в приложениях со старой схемой его добавляет Flutter.
group = "ru.deskus.messenger.flutter"
version = "1.0.0"

buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.4.0")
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

android {
    // Пространство имён SDK: исходники SDK ссылаются на его BuildConfig и R.
    namespace = "ru.deskus.messenger"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        buildConfigField("String", "SDK_VERSION", "\"1.0.0\"")
    }
    buildFeatures {
        buildConfig = true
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
}
