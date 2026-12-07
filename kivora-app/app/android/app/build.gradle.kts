plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "com.kivora.kivora_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.kivora.kivora_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// Always recompile the Dart code. Flutter's Gradle task decides whether the
// Dart code changed from build/app/intermediates/flutter/<mode>/flutter_build.d,
// but it un-escapes spaces in Windows paths wrongly ("my\ projects"), so every
// Dart file it watches looks missing and Gradle reports the task UP-TO-DATE.
// The APK then silently ships the previously compiled app.so while the web
// build (which calls `flutter assemble` directly) has the new code. Running the
// task every time is cheap: `flutter assemble` underneath keeps its own correct
// change tracking and only recompiles when the Dart sources really changed.
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    outputs.upToDateWhen { false }
}
