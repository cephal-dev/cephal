import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "fr.cephal.cephal"
    compileSdk = 37
    // The stable NDK r29, newer than Flutter's default: it builds the speech engine of the voice notes
    // (parakeet_ggml's native-assets hook), its libraries aligned on 16 KB pages.
    ndkVersion = "29.0.14206865"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        // Needed by flutter_local_notifications (task reminders, FR-3.22).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The Play Store id: never change it once published.
        applicationId = "fr.cephal.cephal"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            // The upload key (docs/PLAY_STORE.md), from android/key.properties,
            // kept out of git; the Android workflow writes it from its secrets.
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // The upload key when android/key.properties exists, else the debug
            // key: `flutter run --release` and pull request builds still work,
            // and Play refuses such a bundle.
            signingConfig = signingConfigs.getByName(
                if (keystorePropertiesFile.exists()) "release" else "debug"
            )
            // Native symbols in the bundle, so Play shows readable native crashes.
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }

            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // AppCompat launch themes: the biometric prompt of local_auth crashes on
    // Android 8 and below without them (FR-11.11).
    implementation("androidx.appcompat:appcompat:1.7.0")
    // The rules of the vault's filling (src/test), without a phone.
    testImplementation("junit:junit:4.13.2")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
    }
}

flutter {
    source = "../.."
}
