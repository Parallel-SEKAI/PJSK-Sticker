import java.util.Properties
import java.io.FileInputStream
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 加载签名配置文件（Kotlin语法）
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        load(FileInputStream(keystorePropertiesFile))
    }
}

// AGP 9 exposes the application extension as ApplicationExtension; the old
// BaseAppModuleExtension accessor is a hard error under android.newDsl.
android {
    namespace = "org.parallel_sekai.pjsk_sticker"
    // flutter_plugin_android_lifecycle (a transitive dependency) requires
    // compileSdk 36+; the filePicker AAR was still on 34. Pinned explicitly
    // instead of following the Flutter default so all subprojects agree.
    compileSdk = 36
    // Flutter plugins (permission_handler, share_plus, etc.) require NDK 28.2+;
// 27.0 made the release build fail at dependency validation.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "org.parallel_sekai.pjsk_sticker"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // 签名配置（Kotlin语法）
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = if (keystoreProperties["storeFile"] != null) {
                file(keystoreProperties["storeFile"] as String)
            } else null
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    // 构建类型（Kotlin语法）
    buildTypes {
        getByName("release") {
            // 只有在签名配置有效的情况下才使用它
            signingConfig = if (signingConfigs["release"]?.keyAlias != null &&
                               signingConfigs["release"]?.storeFile != null) {
                signingConfigs["release"]
            } else {
                null
            }
        }
    }
}

kotlin {
    // kotlinOptions is removed in AGP 9; the compilerOptions DSL replaces it.
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}
