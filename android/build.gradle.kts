allprojects {
    repositories {
        google()
        mavenCentral()
        // Our WebRTC plugin adds this repository, and we need only its audio routing from there.
        withType<MavenArtifactRepository>().configureEach {
            if (url.host == "jitpack.io") content { includeGroup("com.github.davidliu") }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
