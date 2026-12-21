plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.criadorappsia.criador_apps_ia"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.criadorappsia.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 26+: o compilador de APK (D8) usa java.nio.file
        minSdk = maxOf(26, flutter.minSdkVersion)
        multiDexEnabled = true
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Chave fixa (segredos CRIADOR_KEYSTORE_BASE64 e CRIADOR_KEY_PASSWORD no GitHub): toda build sai com a
    // mesma assinatura e instala por cima da anterior. Sem os segredos, usa a chave de teste (como antes).
    val fixedKey = System.getenv("CRIADOR_KEYSTORE")?.let { file(it) }?.takeIf { it.exists() }
    signingConfigs {
        if (fixedKey != null) {
            create("fixa") {
                storeFile = fixedKey
                storePassword = System.getenv("CRIADOR_KEY_PASSWORD")
                keyAlias = System.getenv("CRIADOR_KEY_ALIAS") ?: "criador"
                keyPassword = System.getenv("CRIADOR_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (fixedKey != null) signingConfigs.getByName("fixa") else signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    packaging {
        // aapt2 vai em jniLibs como libaapt2.so: precisa ser extraído para poder executar
        jniLibs.useLegacyPackaging = true
        resources.excludes += setOf(
            "META-INF/*.SF", "META-INF/*.RSA", "META-INF/*.DSA", "META-INF/eclipse.inf",
            "META-INF/LICENSE*", "META-INF/NOTICE*", "LICENSE", "META-INF/MANIFEST.MF",
            "META-INF/services/javax.tools.JavaCompiler", "META-INF/versions/**",
        )
    }
}

// O compilador do aparelho (aapt2, ECJ e D8) precisa do android.jar do SDK.
// Ele não fica no repositório (é grande): vai para os assets na hora da build.
val sdkAssets = layout.buildDirectory.dir("generated/sdk_assets")
val sdkDir = android.sdkDirectory
val copyAndroidJar = tasks.register("copyAndroidJar") {
    val out = sdkAssets.get().file("android.jar").asFile
    outputs.file(out)
    doLast {
        val platforms = File(sdkDir, "platforms")
        val jar = File(platforms, "android-34/android.jar").takeIf { it.isFile }
            ?: platforms.listFiles().orEmpty()
                .mapNotNull { d -> d.name.removePrefix("android-").toIntOrNull()?.let { it to File(d, "android.jar") } }
                .filter { it.second.isFile }.maxByOrNull { it.first }?.second
            ?: throw GradleException("android.jar não encontrado em $platforms (instale \"platforms;android-34\")")
        out.parentFile.mkdirs()
        jar.copyTo(out, overwrite = true)
        logger.lifecycle("android.jar copiado de $jar")
    }
}
android.sourceSets.getByName("main").assets.srcDir(sdkAssets.get().asFile)
tasks.named("preBuild") { dependsOn(copyAndroidJar) }

dependencies {
    // Compilador de APK no aparelho: ECJ (Java), D8 (dex) e apksig (assinatura)
    implementation("org.eclipse.jdt:ecj:3.25.0")
    implementation("com.android.tools:r8:8.7.18")
    implementation("com.android.tools.build:apksig:8.7.3")
    implementation("androidx.core:core:1.13.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
