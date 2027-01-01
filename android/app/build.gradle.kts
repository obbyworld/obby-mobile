plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "world.obby.mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "world.obby.mobile"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    testBuildType = "release"

    // Android installs an update only when it has the key of the app before.
    val releaseKey = System.getenv("OBBY_KEYSTORE")
    if (releaseKey != null) {
        signingConfigs.create("release") {
            storeFile = file(releaseKey)
            storePassword = System.getenv("OBBY_KEYSTORE_PASSWORD")
            keyAlias = "obby"
            keyPassword = System.getenv("OBBY_KEYSTORE_PASSWORD")
        }
    }

    buildTypes {
        release {
            signingConfig =
                signingConfigs.getByName(if (releaseKey == null) "debug" else "release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

configurations.configureEach {
    resolutionStrategy.dependencySubstitution {
        // The packages for push and for the key store each bring one, with the same classes.
        substitute(module("com.google.crypto.tink:tink"))
            .using(module("com.google.crypto.tink:tink-android:1.24.0"))
    }
}

dependencies {
    // OngoingCall steers the sound of the plugin for calls, which brings both to the app. Take the
    // versions of its build.gradle.
    compileOnly("io.github.webrtc-sdk:android:150.7871.10")
    compileOnly("com.github.davidliu:audioswitch:039a35aefab7747c557242fa216c9ea11743b604")
    // Takes a push from Google on a phone where the reader installed no app for that.
    implementation("org.unifiedpush.android:embedded-fcm-distributor:3.1.0")
    testImplementation("junit:junit:4.13.2")
}

flutter {
    source = "../.."
}
