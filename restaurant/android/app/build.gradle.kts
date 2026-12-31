import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val envStoreFile = System.getenv("P1_KEYSTORE_PATH")
val envStorePassword = System.getenv("P1_KEYSTORE_PASSWORD")
val envKeyAlias = System.getenv("P1_KEY_ALIAS")
val envKeyPassword = System.getenv("P1_KEY_PASSWORD")

val resolvedStorePath = (keystoreProperties["storeFile"] as String?) ?: envStoreFile
val resolvedStorePassword = (keystoreProperties["storePassword"] as String?) ?: envStorePassword
val resolvedKeyAlias = (keystoreProperties["keyAlias"] as String?) ?: envKeyAlias
val resolvedKeyPassword = (keystoreProperties["keyPassword"] as String?) ?: envKeyPassword

val hasProductionReleaseKeystore =
    !resolvedStorePath.isNullOrBlank() &&
    !resolvedStorePassword.isNullOrBlank() &&
    !resolvedKeyAlias.isNullOrBlank() &&
    !resolvedKeyPassword.isNullOrBlank() &&
    file(resolvedStorePath).exists()

val requireProductionReleaseSigning =
    System.getenv("QADORA_REQUIRE_RELEASE_SIGNING") == "true"
if (requireProductionReleaseSigning && !hasProductionReleaseKeystore) {
    throw GradleException(
        "Production release signing keystore is required; refusing to publish a debug-signed APK."
    )
}

android {
    namespace = "com.mohamed.p1_restaurant"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.mohamed.p1_restaurant"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasProductionReleaseKeystore) {
            create("release") {
                storeFile = file(resolvedStorePath!!)
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
            }
        }
    }

    lint {
        // AGP 9.3.1 lint crashes in image_picker_android's CommentDetector
        // (NoSuchMethodError in JavaDocParser) during lintVitalAnalyzeRelease.
        // Flutter analyze/tests still gate CI; revisit when AGP/plugin updates.
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            signingConfig = if (hasProductionReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                println("[Qadora Signing] Production keystore not provided; falling back to debug signing for verification build.")
                signingConfigs.getByName("debug")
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
