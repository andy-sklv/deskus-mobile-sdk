plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    `maven-publish`
}

android {
    namespace = "ru.deskus.messenger"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
        buildConfigField("String", "SDK_VERSION", "\"1.1.0\"")
    }
    buildFeatures {
        buildConfig = true
        compose = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlin { jvmToolchain(17) }
    testOptions { unitTests.isReturnDefaultValues = true }
    publishing {
        singleVariant("release") { withSourcesJar() }
    }
}

// Исходники SDK собирают и приложения на Kotlin 2.1 (React Native 0.86, Flutter):
// язык и стандартная библиотека — не новее 2.1, компилятор следит за этим сам.
kotlin {
    compilerOptions {
        languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1)
        apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1)
    }
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("androidx.core:core-ktx:1.16.0")
    // Веб-окно: старый режим (Renderer.WEB) и звонок.
    implementation("androidx.webkit:webkit:1.14.0")
    // Нативное окно чата: Compose с Material 3. Значки и картинки — свои, без библиотек.
    implementation(platform("androidx.compose:compose-bom:2025.08.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.10.1")
    // Живые события (socket.io поверх WebSocket): в Android нет своего клиента WebSocket.
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}

// Публикация: JitPack (jitpack.yml) собирает по тегу репозитория
// github.com/andy-sklv/deskus-mobile-sdk → com.github.andy-sklv:deskus-mobile-sdk:<тег>.
afterEvaluate {
    publishing {
        publications {
            create<MavenPublication>("release") {
                from(components["release"])
                groupId = "com.github.andy-sklv"
                artifactId = "deskus-mobile-sdk"
                version = System.getenv("VERSION") ?: "1.1.0"
                pom {
                    name.set("Deskus Messenger")
                    description.set("Чат поддержки Дескуса в приложении Android")
                    url.set("https://github.com/andy-sklv/deskus-mobile-sdk")
                    licenses { license { name.set("MIT"); url.set("https://opensource.org/licenses/MIT") } }
                }
            }
        }
    }
}
