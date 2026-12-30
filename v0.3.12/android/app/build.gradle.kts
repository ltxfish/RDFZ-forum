plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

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
        applicationId = "campus.rdfz.forum.offline"
        // Use a separate sandbox when the original signing key isn't available.
        val parallelInstall = providers.gradleProperty("parallelInstall").orNull == "true"
        // Optional, separate UX-review sandbox. Existing release/preview IDs remain unchanged.
        val experiencePreview = providers.gradleProperty("experiencePreview").orNull == "true"
        require(!(parallelInstall && experiencePreview)) { "Choose only one preview package." }
        if (experiencePreview) applicationIdSuffix = ".preview.ux27"
        else if (parallelInstall) applicationIdSuffix = ".preview.menu"
        manifestPlaceholders["rdfzAppLabel"] = when {
            experiencePreview -> "附中论坛·动效28"
            parallelInstall -> "附中论坛 0.3.12"
            else -> "人大附中论坛（离线）"
        }
        minSdk = 23
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Local tests only. Each build machine uses its own test key.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
