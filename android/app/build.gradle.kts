plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.hd_status"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications (connection reminder) uses java.time.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.example.hd_status"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // AdMob App ID (com.google.android.gms.ads.APPLICATION_ID). Debug
        // builds use Google's sample App ID; release/profile builds use HD
        // Status's own. `-PadmobAppId=...` overrides either.
        manifestPlaceholders["admobAppId"] =
            (project.findProperty("admobAppId") as String?) ?: "ca-app-pub-3940256099942544~3347511713"
    }

    buildTypes {
        release {
            manifestPlaceholders["admobAppId"] =
                (project.findProperty("admobAppId") as String?) ?: "ca-app-pub-2558168101779854~5381641929"
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // Media3 Transformer uses reflection; verify release builds specifically
            // once minification is turned on (plan Phase 11).
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // ComponentActivity for WhatsAppStatusProxyActivity, and androidx.core's
    // FileProvider used by WhatsAppStatusSharer.
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.activity:activity-ktx:1.9.3")
    // MediaProbe.kt: image orientation (Phase 3)
    implementation("androidx.exifinterface:exifinterface:1.3.7")
    // VideoEncoder.kt: hardware-accelerated encode + segment cutting.
    // Pinned to the SAME version video_player_android brings in at runtime:
    // Gradle upgrades every media3 artifact to the highest version on the
    // runtime classpath, so compiling against an older one builds fine and
    // then crashes on any API removed in between (it did: InAppMuxer,
    // removed after 1.4, threw NoClassDefFoundError on the first HD encode).
    // Bump this together with video_player when it updates Media3.
    val media3 = "1.9.2"
    implementation("androidx.media3:media3-transformer:$media3")
    implementation("androidx.media3:media3-effect:$media3")
    implementation("androidx.media3:media3-common:$media3")
    // InAppMp4Muxer (faststart MP4 for the Cloud API) lives in media3-muxer.
    implementation("androidx.media3:media3-muxer:$media3")
    // InstallReferrer.kt: promoter code from the Play Install Referrer (API spec §2.1)
    implementation("com.android.installreferrer:installreferrer:2.2")
}

flutter {
    source = "../.."
}
