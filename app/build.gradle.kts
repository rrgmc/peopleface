plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.ksp)
    // Writes the licenses of all libraries into res/raw, for the Licenses screen.
    alias(libs.plugins.oss.licenses)
}

android {
    namespace = "com.rrgmc.peopleface"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.rrgmc.peopleface"
        minSdk = 26
        targetSdk = 36
        // The version comes from the release tag: CI passes -PappVersion=X.Y.Z. Never edit it here.
        // versionCode is MAJOR*10000 + MINOR*100 + PATCH, above the 27 of the last release (1.26).
        val appVersion = providers.gradleProperty("appVersion").orNull ?: "0.0.0"
        val (major, minor, patch) = appVersion.substringBefore('-').split('.').map { it.toInt() }
        versionName = appVersion
        versionCode = (major * 10_000 + minor * 100 + patch).coerceAtLeast(1)
    }

    // APK file name: peopleface-<version>-<build type>.apk
    base.archivesName = "peopleface-${defaultConfig.versionName}"

    // The release key stays outside the repository. Its location and passwords come from Gradle
    // properties: the user's gradle.properties locally, -P flags filled from secrets in CI.
    // Without them the release APK is built unsigned.
    val signingStoreFile = providers.gradleProperty("peopleface.signing.storeFile").orNull

    signingConfigs {
        if (signingStoreFile != null) {
            create("release") {
                storeFile = file(signingStoreFile)
                storePassword = providers.gradleProperty("peopleface.signing.storePassword").get()
                keyAlias = providers.gradleProperty("peopleface.signing.keyAlias").get()
                keyPassword = providers.gradleProperty("peopleface.signing.keyPassword").get()
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    buildFeatures {
        compose = true
    }
    testOptions {
        unitTests.isIncludeAndroidResources = true
        // SharedTestDataTest reads these; without this, Gradle would skip the tests after changing them.
        unitTests.all { it.inputs.dir(rootProject.file("testdata")) }
    }
}

ksp {
    arg("room.schemaLocation", "$projectDir/schemas")
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.navigation.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.extended)
    implementation(libs.androidx.room.runtime)
    implementation(libs.androidx.room.ktx)
    ksp(libs.androidx.room.compiler)
    implementation(libs.androidx.exifinterface)
    implementation(libs.mlkit.face.detection)
    debugImplementation(libs.androidx.compose.ui.tooling)
    debugImplementation(libs.androidx.compose.ui.test.manifest)

    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.androidx.test.core)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(platform(libs.androidx.compose.bom))
    testImplementation(libs.androidx.compose.ui.test.junit4)
}
