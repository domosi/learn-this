import java.util.Properties

plugins {
    id("com.android.application")
}

// Release signing: android/keystore.properties (not in git) or, in CI, the same four names in
// upper case with an ANDROID_ prefix. Without either, release builds come out unsigned.
//   storeFile=/path/to/learnthis.jks   storePassword=…   keyAlias=…   keyPassword=…
val keystore = Properties().apply {
    val f = rootProject.file("keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signing(name: String): String? =
    keystore.getProperty(name) ?: System.getenv("ANDROID_" + name.replace(Regex("([A-Z])"), "_$1").uppercase())

android {
    namespace = "dev.domosi.learnthis"
    compileSdk = 37

    defaultConfig {
        applicationId = "dev.domosi.learnthis"
        minSdk = 26
        targetSdk = 37
        // CI passes the tag and the run number: -PversionName=1.2.0 -PversionCode=42
        versionCode = (findProperty("versionCode") as String?)?.toInt() ?: 1
        versionName = (findProperty("versionName") as String?) ?: "0.1.0"
    }

    signingConfigs {
        if (signing("storeFile") != null) create("release") {
            storeFile = file(signing("storeFile")!!)
            storePassword = signing("storePassword")
            keyAlias = signing("keyAlias")
            keyPassword = signing("keyPassword")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
