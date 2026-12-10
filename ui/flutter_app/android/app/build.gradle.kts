import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.example.bova_player_flutter"
    compileSdk = 36
    // ndkVersion = "27.0.12077973"  // 使用默认 NDK 版本以加快构建

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.bova_player_flutter"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion  // mpv-android-lib 支持 API 21+
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        getByName("debug") {
            // 显式开启 V1 + V2 + V3 签名，避免 minSdk >= 24 时 AGP 默认关闭 V1/V3 导致部分国产系统（如 ColorOS/HarmonyOS）报「安装包没有签名文件」
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
        val releaseStoreFile = keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            // 若配置了 key.properties 则使用正式签名证书，否则回退到已开启 V1+V2+V3 的 debug 签名
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // 禁用混淆和资源压缩以加快 CI 构建速度
            isMinifyEnabled = false
            isShrinkResources = false
            // proguardFiles(
            //     getDefaultProguardFile("proguard-android-optimize.txt"),
            //     "proguard-rules.pro"
            // )
        }
    }
    
    androidResources {
        // 默认 ignoreAssetsPattern 包含 `.*`，会把 flutter_assets/.env 静默过滤掉，导致 Android 端无法读取 SUPABASE_URL / ANON_KEY
        ignoreAssetsPattern = "!*.scc:!.svn:!.git:!.ds_store:!CVS:!thumbs.db:!picasa.ini:!*~"
    }

    // 排除重复的依赖
    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/license.txt",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "META-INF/notice.txt",
                "META-INF/ASL2.0",
                "META-INF/*.kotlin_module"
            )
        }
        // 仅针对 NDK C++ 运行时库去重，避免通配符掩盖原生解码器 .so ABI 冲突
        jniLibs {
            pickFirsts += setOf("**/libc++_shared.so")
        }
        dex {
            useLegacyPackaging = false
        }
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")

    // SMB 支持所需依赖
    implementation("eu.agno3.jcifs:jcifs-ng:2.1.10")
    
    // MPV Android 播放器（来自 mpvKt 项目）
    implementation("io.github.abdallahmehiz:mpv-android-lib:0.1.9")

    // 强制使用统一版本的依赖，避免冲突
    constraints {
        implementation("org.checkerframework:checker-qual:3.42.0") {
            because("解决多个版本冲突")
        }
        implementation("com.google.guava:guava:32.1.3-android") {
            because("解决多个版本冲突")
        }
    }
}

flutter {
    source = "../.."
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

// 强制所有配置使用统一版本
configurations.all {
    resolutionStrategy {
        force("org.checkerframework:checker-qual:3.42.0")
        force("com.google.guava:guava:32.1.3-android")
        force("com.google.code.findbugs:jsr305:3.0.2")
    }
}
