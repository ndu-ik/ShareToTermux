plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.ndu.sharetotermux.video"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.ndu.sharetotermux.video"
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    signingConfigs {
        create("ci") {
            val ks = System.getenv("KEYSTORE_PATH")
            if (ks != null) {
                storeFile = file(ks)
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS")
                keyPassword = System.getenv("KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            // Same key every build, so each APK installs over the last.
            signingConfig = signingConfigs.getByName("ci").takeIf { System.getenv("KEYSTORE_PATH") != null } ?: signingConfigs.getByName("debug")
        }
        release {
            isMinifyEnabled = false
        }
    }

    sourceSets["main"].java.srcDir("../shared/src/main/java")

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}
