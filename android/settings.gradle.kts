pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        val localProperties = file("local.properties")
        require(localProperties.isFile) {
            "android/local.properties is missing. Run Flutter tooling from the project root first."
        }
        localProperties.inputStream().use { properties.load(it) }
        val path = properties.getProperty("flutter.sdk")
        require(!path.isNullOrBlank()) {
            "flutter.sdk is not configured in android/local.properties. Run `flutter pub get` first."
        }
        path
    }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    // Resolve Google's Android Gradle Plugin from its canonical module coordinate.
    // This avoids depending on the com.android.application plugin-marker POM,
    // which some Google Maven mirrors/proxies fail to expose even when the AGP
    // implementation artifact itself is available.
    resolutionStrategy {
        eachPlugin {
            if (requested.id.namespace == "com.android") {
                useModule("com.android.tools.build:gradle:${requested.version}")
            }
        }
    }

    // Google Maven mirror first, followed by Google's canonical repository.
    // The public Aliyun endpoint mirrors Google's Maven repository. It is a
    // third-party mirror, so callers may replace it with their own trusted
    // HTTPS endpoint through AMITAR_GOOGLE_MAVEN_MIRROR.
    val configuredMirror = System.getenv("AMITAR_GOOGLE_MAVEN_MIRROR")?.trim().orEmpty()
    if (configuredMirror.isNotEmpty()) {
        require(configuredMirror.startsWith("https://", ignoreCase = true)) {
            "AMITAR_GOOGLE_MAVEN_MIRROR must use HTTPS."
        }
    }
    val googleMavenMirrors = buildList {
        if (configuredMirror.isNotEmpty()) add(configuredMirror)
        add("https://maven.aliyun.com/repository/google")
    }.distinct()

    repositories {
        googleMavenMirrors.forEachIndexed { index, mirror ->
            maven {
                name = "AmitarGoogleMavenMirror$index"
                url = uri(mirror)
            }
        }
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
}

rootProject.name = "AmitarGalleryPlayer"
include(":app")
