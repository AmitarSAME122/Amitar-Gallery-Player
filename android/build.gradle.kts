val configuredGoogleMavenMirror = System.getenv("AMITAR_GOOGLE_MAVEN_MIRROR")?.trim().orEmpty()
if (configuredGoogleMavenMirror.isNotEmpty()) {
    require(configuredGoogleMavenMirror.startsWith("https://", ignoreCase = true)) {
        "AMITAR_GOOGLE_MAVEN_MIRROR must use HTTPS."
    }
}
val googleMavenMirrors = buildList {
    if (configuredGoogleMavenMirror.isNotEmpty()) add(configuredGoogleMavenMirror)
    add("https://maven.aliyun.com/repository/google")
}.distinct()

allprojects {
    repositories {
        // AndroidX and AGP artifacts belong to Google Maven. Try a Google-Maven
        // mirror first, then keep the canonical google() repository enabled.
        // Maven Central is not a source for every AndroidX artifact.
        googleMavenMirrors.forEachIndexed { index, mirror ->
            maven {
                name = "AmitarGoogleMavenMirror$index"
                url = uri(mirror)
            }
        }
        google()
        mavenCentral()
    }
}

val newBuildDir = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
