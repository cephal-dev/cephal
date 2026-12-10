allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// file_picker 11 leaves its Kotlin sources to AGP 9's built-in Kotlin, which
// android.builtInKotlin=false turns off for the plugins still applying KGP.
subprojects {
    if (name == "file_picker") {
        pluginManager.withPlugin("com.android.library") {
            pluginManager.apply("org.jetbrains.kotlin.android")
        }
    }
}
// whisper_ggml asks for NDK 29.0.13113456, a beta: installing it means accepting
// the preview SDK license, which the CI machines have not. It builds with the
// stable r29, the app's own version. Must stay above evaluationDependsOn.
subprojects {
    if (name == "whisper_ggml") {
        afterEvaluate {
            extensions.getByName("android").withGroovyBuilder {
                setProperty("ndkVersion", "29.0.14206865")
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
