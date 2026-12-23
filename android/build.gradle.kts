import org.gradle.testing.jacoco.plugins.JacocoTaskExtension

group = "dev.recepteksi.screen_rest"
version = "0.1.0"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "dev.recepteksi.screen_rest"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
    }

    // ./gradlew :screen_rest:createDebugUnitTestCoverageReport -Pcoverage
    if (project.hasProperty("coverage")) {
        buildTypes { getByName("debug") { enableUnitTestCoverage = true } }
    }

    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all {
                it.outputs.upToDateWhen { false }
                it.maxHeapSize = "3g" // Every Android version is a system of its own in memory.
                it.extensions.findByType(JacocoTaskExtension::class.java)?.run {
                    isIncludeNoLocationClasses = true // Robolectric loads the classes itself.
                    excludes = listOf("jdk.internal.*")
                }

                it.testLogging {
                    events("failed")
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.mockito:mockito-core:5.20.0")
    testImplementation("org.robolectric:robolectric:4.18.1")
}
