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
        applicationId = "campus.rdfz.forum"
        minSdk = 23        // exact (APK)
        targetSdk = 35     // exact (APK)
        versionCode = flutter.versionCode   // pubspec 0.2.0+3 -> 3 (exact)
        versionName = flutter.versionName   // 0.2.0 (exact)
    }

    buildTypes {
        release {
            // The original release was signed with a self-made certificate
            // "CN=School Forum Local Test Build". That key is NOT recoverable from
            // the APK. Debug signing is used here; to install over the old app
            // you must uninstall it first (signatures differ).
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
