import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import java.util.Properties

// Release signing material, kept out of the repository. Create
// android/key.properties (gitignored) from key.properties.example to sign a
// release build.
//
// When it is absent the release build is left UNSIGNED, rather than falling
// back to the debug key. F-Droid verifies a release by copying the signature
// off the published APK onto its own build of the same source, which only
// works if its build carries no signature of its own. An unsigned APK cannot
// be installed, so `flutter run --release` needs key.properties present.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        keystorePropertiesFile.inputStream().use { load(it) }
    }
}
val hasReleaseSigning = keystoreProperties.getProperty("storeFile") != null

plugins {
    id("com.android.application")
    // Required for the top-level kotlin { compilerOptions } block below;
    // android.builtInKotlin is off, so nothing else applies Kotlin.
    id("org.jetbrains.kotlin.android")
    // Jetpack Glance, which draws the home-screen widgets, is written in Compose.
    id("org.jetbrains.kotlin.plugin.compose")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.atrium"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        compose = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // The Android Gradle Plugin otherwise writes an encrypted list of the
    // dependency tree into the APK signing block, for Google Play Console to
    // read. Nothing here is ever uploaded to Play, no build reads it back, and
    // F-Droid refuses to publish an APK carrying an opaque blob it cannot
    // inspect.
    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    defaultConfig {
        applicationId = "app.atrium"
        // local_auth + flutter_secure_storage need API 23+ (BiometricPrompt,
        // EncryptedSharedPreferences). Floor at 23 regardless of Flutter's
        // default.
        minSdk = maxOf(23, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Dynamic app label based on project property appName (defaults to "Atrium")
        val appNameProp = if (project.hasProperty("appName")) {
            project.property("appName") as String
        } else {
            "Atrium"
        }
        manifestPlaceholders["appName"] = appNameProp
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                // A relative storeFile resolves against the android/ directory,
                // next to key.properties. An absolute path outside the working
                // tree is safer and is what the example suggests.
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            // Opt-in only, with `-PdebugAppIdSuffix=true`. A debug build is
            // signed with the debug key, so it cannot update an installed
            // release build; without a separate id the only way to try one is
            // to uninstall the real app and lose its configured servers.
            if (project.hasProperty("debugAppIdSuffix")) {
                applicationIdSuffix = ".debug"
            }
        }
        release {
            // No signing config at all leaves the APK unsigned. A config
            // carrying a null storeFile is rejected outright by the Android
            // Gradle Plugin, so the absence has to be expressed here.
            signingConfig = when {
                hasReleaseSigning -> signingConfigs.getByName("release")
                // An unsigned APK cannot be installed, which is unhelpful when
                // you only want to try a release build. Opt into the debug key
                // with `flutter build apk --release -PdebugSignRelease=true`.
                // Never set it for a published build: F-Droid rebuilds this
                // source and needs the result unsigned to verify it against the
                // released APK.
                project.hasProperty("debugSignRelease") ->
                    signingConfigs.getByName("debug")
                else -> null
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // The home-screen widgets. home_widget brings glance-appwidget too; it is
    // named here because the widget code uses it directly.
    implementation("androidx.glance:glance-appwidget:1.2.0")
}

// F-Droid's version code scheme for split APKs, which every Flutter app in
// their repository follows. Flutter offsets the per-ABI version codes itself,
// by +1000/+2000/+4000, but that behaviour has shifted between Flutter
// releases, so the scheme is pinned here instead of inherited from whatever
// the toolchain does this month.
//
// A build number of 6 gives 61, 62, 63. Keep this in step with the
// VercodeOperation in fdroiddata's metadata/app.atrium.yml.
val abiCodes = mapOf("armeabi-v7a" to 1, "arm64-v8a" to 2, "x86_64" to 3)
android.applicationVariants.configureEach {
    val variant = this
    variant.outputs.forEach { output ->
        val abiVersionCode =
            abiCodes[output.filters.find { it.filterType == "ABI" }?.identifier]
        if (abiVersionCode != null) {
            (output as ApkVariantOutputImpl).versionCodeOverride =
                variant.versionCode * 10 + abiVersionCode
        }
    }
}
