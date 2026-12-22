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
// The lint of a release build ends with an error on Java 17 when it reads the
// comments of this plugin (List.removeLast, a method of Java 21): leave out
// the two checks that read comments, for the plugin alone.
subprojects {
    if (name == "image_picker_android") {
        pluginManager.withPlugin("com.android.library") {
            extensions.configure<com.android.build.api.dsl.LibraryExtension>("android") {
                lint { disable += setOf("EasterEgg", "StopShip") }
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
