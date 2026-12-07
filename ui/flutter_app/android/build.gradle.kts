allprojects {
    repositories {
        google()
        mavenCentral()
        // mpv-android 仓库
        maven { url = uri("https://jitpack.io") }
    }
}

// 全局依赖解析策略与插件 compileSdk 对齐（避免 file_picker 等旧插件仍编译为 API 34 导致 AAR metadata 校验失败）
subprojects {
    afterEvaluate {
        extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)?.let { androidExt ->
            if ((androidExt.compileSdk ?: 0) < 36) {
                androidExt.compileSdk = 36
            }
        }
        configurations.all {
            resolutionStrategy {
                force("org.checkerframework:checker-qual:3.42.0")
                force("com.google.guava:guava:32.1.3-android")
                force("com.google.code.findbugs:jsr305:3.0.2")
                
                // 处理依赖冲突时优先使用最新版本
                preferProjectModules()
                
                // 缓存动态版本1小时
                cacheDynamicVersionsFor(1, "hours")
                cacheChangingModulesFor(0, "seconds")
            }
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
    
    // 解决依赖冲突
    configurations.all {
        resolutionStrategy {
            force("org.checkerframework:checker-qual:3.42.0")
            force("com.google.guava:guava:32.1.3-android")
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
