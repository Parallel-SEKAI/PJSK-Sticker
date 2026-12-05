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

// Plugin subprojects (e.g. file_picker) compile against whatever compileSdk
// they were shipped with, which can be lower than what sibling plugins'
// metadata requires (flutter_plugin_android_lifecycle needs 36+). Align every
// Android library to compileSdk 36 so AAR metadata checks pass. This only
// affects compilation, not minSdk/targetSdk.
//
// The hook must be registered before evaluationDependsOn below: that call
// evaluates the subprojects eagerly, after which afterEvaluate can no longer
// be added.
subprojects {
    afterEvaluate {
        extensions.findByName("android")?.let { ext ->
            if (ext is com.android.build.gradle.BaseExtension) {
                val current = (ext.compileSdkVersion ?: "0")
                    .removePrefix("android-").toIntOrNull() ?: 0
                if (current in 1..35) {
                    ext.compileSdkVersion = "android-36"
                }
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
