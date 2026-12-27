plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

// Explicit opt-in for a separately installable, differently signed preview.
// The production/default application ID is deliberately unchanged.
val rdfzPreview = providers.gradleProperty("rdfzPreview").orNull == "true"

android {
    // Exact: package / applicationId from the APK manifest.
    namespace = "campus.rdfz.forum"
    compileSdk = 35
    buildToolsVersion = "35.0.0"
    lint { checkReleaseBuilds = false }
    // ndkVersion = flutter.ndkVersion  // pinned by Flutter Gradle plugin (NDK 27.0.12077973)

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        applicationId = "campus.rdfz.forum"
        if (rdfzPreview) { applicationId = "campus.rdfz.forum.preview" }
        manifestPlaceholders["rdfzAppLabel"] = if (rdfzPreview) "人大附中论坛（测试）" else "人大附中论坛"
        minSdk = 23        // exact (APK)
        targetSdk = 35     // exact (APK)
        versionCode = flutter.versionCode   // pubspec 0.2.0+3 -> 3 (exact)
        versionName = flutter.versionName   // 0.2.0 (exact)
    }

    signingConfigs {
        // keys/debug.keystore = the key that signed RDFZ-Forum-0.2.0-rebuilt.apk
        // (public Android debug passwords) → 0.3.0 installs over the 0.2.0 rebuild.
        create("rdfzDebug") {
            storeFile = file("../../../keys/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        getByName("debug") { signingConfig = signingConfigs.getByName("rdfzDebug") }
        release {
            // The original release was signed with a self-made certificate
            // "CN=School Forum Local Test Build". That key is NOT recoverable from
            // the APK. A different certificate cannot update that installation.
            // Keep the old installation/data; use -PrdfzPreview=true for isolated tests.
            signingConfig = signingConfigs.getByName("rdfzDebug")
        }
    }
}

flutter {
    source = "../.."
}
