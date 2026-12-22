pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")

// ── AGP 9 兼容补丁：flutter_inappwebview_android 1.1.3 ─────────────────────
// 该插件的 android/build.gradle 仍在用 getDefaultProguardFile('proguard-android.txt')，
// AGP 9 已禁止该调用（配置阶段直接失败）。上游 master 已改成
// 'proguard-android-optimize.txt'，但还没有发布到 pub。
// 这里在 settings 阶段把插件的 android 工程复制到 .gradle/ 下，替换这两行后
// 把 Gradle 项目目录重定向到副本：不修改 pub cache，等上游发版后可整段删除。
run {
    val pluginProject = findProject(":flutter_inappwebview_android")
    if (pluginProject != null) {
        val sourceDir = pluginProject.projectDir
        val sourceGradle = sourceDir.resolve("build.gradle")
        if (sourceGradle.isFile) {
            val patchedDir =
                rootDir.resolve(".gradle/patched-plugins/flutter_inappwebview_android")
            val patchedGradle = patchedDir.resolve("build.gradle")
            val upToDate = patchedGradle.isFile &&
                patchedGradle.readText().contains("proguard-android-optimize.txt") &&
                patchedGradle.lastModified() >= sourceGradle.lastModified()
            if (!upToDate) {
                sourceDir.copyRecursively(patchedDir, overwrite = true)
                patchedGradle.writeText(
                    patchedGradle.readText()
                        .replace("proguard-android.txt", "proguard-android-optimize.txt"),
                )
                patchedGradle.setLastModified(System.currentTimeMillis())
            }
            pluginProject.projectDir = patchedDir
        }
    }
}
