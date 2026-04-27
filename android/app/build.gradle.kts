import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services")       
    id("dev.flutter.flutter-gradle-plugin")     
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localPropertiesFile.inputStream().use { localProperties.load(it) }
}

val flutterVersionCode = localProperties.getProperty("flutter.versionCode") ?: "1"
val flutterVersionName = localProperties.getProperty("flutter.versionName") ?: "1.0"

android {
    namespace = "com.example.webrtc_app"  
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
        isCoreLibraryDesugaringEnabled = true   
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    defaultConfig {
        applicationId = "com.example.webrtc_app"  
        minSdk = flutter.minSdkVersion          
        targetSdk = 36
        versionCode = flutterVersionCode.toInt()
        versionName = flutterVersionName
        multiDexEnabled = true
    }

    signingConfigs {
        // Uncomment and fill in for release builds:
        // create("release") {
        //     keyAlias     = localProperties.getProperty("keyAlias")
        //     keyPassword  = localProperties.getProperty("keyPassword")
        //     storeFile    = file(localProperties.getProperty("storeFile") ?: "")
        //     storePassword = localProperties.getProperty("storePassword")
        // }
    }

    buildTypes {
        getByName("release") {
            signingConfig     = signingConfigs.getByName("debug")
            isMinifyEnabled   = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        getByName("debug") {
            signingConfig     = signingConfigs.getByName("debug")
            isMinifyEnabled   = false
            isShrinkResources = false
        }
    }

    // Required for WebRTC native shared libraries
    packaging {
        jniLibs {
            pickFirsts += setOf(
                "**/libc++_shared.so",
                "**/libwebrtc.so"
            )
            keepDebugSymbols += setOf(
                "*/armeabi-v7a/libwebrtc.so",
                "*/arm64-v8a/libwebrtc.so",
                "*/x86/libwebrtc.so",
                "*/x86_64/libwebrtc.so"
            )
        }
    }

    splits {
        abi {
            isEnable      = false
            reset()
            include("arm64-v8a", "armeabi-v7a", "x86_64")
            isUniversalApk = true
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
    implementation("androidx.multidex:multidex:2.0.1")
    implementation(platform("com.google.firebase:firebase-bom:33.7.0"))
    implementation("com.google.firebase:firebase-database-ktx")
    implementation("com.google.firebase:firebase-analytics-ktx")
    implementation("org.jetbrains.kotlin:kotlin-stdlib-jdk8:1.9.22")
}
