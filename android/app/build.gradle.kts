import java.util.Properties

import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigningFile = rootProject.file("key.properties")
val releaseSigning = Properties().apply {
    if (releaseSigningFile.isFile) {
        releaseSigningFile.reader(Charsets.UTF_8).use { load(it) }
    }
}
val signingKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val signingReady = signingKeys.all { !releaseSigning.getProperty(it).isNullOrBlank() } &&
    releaseSigning.getProperty("storeFile")?.let { rootProject.file(it).isFile } == true

// Do not let a normal release APK/AAB build fall back to a debug key.
if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    check(signingReady) { "Release signing requires android/key.properties and the dedicated keystore." }
}

@Suppress("DEPRECATION")
android {
    namespace = "com.example.nkoteng_farm_app"

    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.nkoteng_farm_app"

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion

        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (signingReady) {
                storeFile = rootProject.file(releaseSigning.getProperty("storeFile"))
                storePassword = releaseSigning.getProperty("storePassword")
                keyAlias = releaseSigning.getProperty("keyAlias")
                keyPassword = releaseSigning.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// Also cover aggregate tasks such as assemble or build.
tasks.configureEach {
    if (name.startsWith("package", ignoreCase = true) && name.contains("release", ignoreCase = true) ||
        name.startsWith("bundle", ignoreCase = true) && name.contains("release", ignoreCase = true)) {
        doFirst {
            check(signingReady) { "Release signing is not configured." }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}
