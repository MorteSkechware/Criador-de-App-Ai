package com.criadorappsia.criador_apps_ia

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Environment
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.speech.RecognizerIntent
import java.util.Locale
import androidx.core.content.FileProvider
import com.criadorappsia.build.LvlBuilder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/** Ponte Flutter <-> compilador de APK no aparelho (aapt2 + ECJ + D8 + apksig). */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var building = false
    /** Resposta pendente do comando de voz (RecognizerIntent, sem pedir permissão de microfone ao Criador). */
    private var voiceResult: MethodChannel.Result? = null
    private val voiceCode = 7301

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == voiceCode) {
            val r = voiceResult; voiceResult = null
            val text = if (resultCode == RESULT_OK)
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            r?.success(text)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "criadorapps/builder")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "build" -> {
                    if (building) {
                        result.error("busy", "Já existe um build em andamento.", null); return@setMethodCallHandler
                    }
                    building = true
                    val cfg = LvlBuilder.Config().apply {
                        projectDir = File(call.argument<String>("projectDir")!!)
                        outApk = File(call.argument<String>("outApk")!!)
                        versionCode = call.argument<Int>("versionCode") ?: 1
                        versionName = call.argument<String>("versionName") ?: "1.0"
                        workDir = File(cacheDir, "build")
                        keyDir = File(filesDir, "keys")
                        aapt2 = File(applicationInfo.nativeLibraryDir, "libaapt2.so")
                    }
                    val useLibs = call.argument<Boolean>("androidx") ?: false
                    // Bibliotecas locais ligadas no projeto (como o local_libs do Sketchware Pro)
                    val localLibs = (call.argument<List<String>>("libs") ?: emptyList()).map { File(it) }.filter { it.isDirectory }
                    Thread {
                        try {
                            cfg.androidJar = androidJar { line -> log(ch, line) }
                            if (useLibs) cfg.libs = androidxLibs { line -> log(ch, line) }
                            cfg.libs.addAll(localLibs)
                            LvlBuilder.build(cfg) { line -> log(ch, line) }
                            main.post { result.success(cfg.outApk.absolutePath) }
                        } catch (t: Throwable) {
                            val msg = t.message ?: t.toString()
                            main.post { result.error("build", msg, t.stackTraceToString().take(4000)) }
                        } finally {
                            building = false
                        }
                    }.start()
                }
                // Biblioteca local importada (.jar/.aar): gera o classes.dex uma vez, na própria pasta.
                "dexLib" -> {
                    val dir = File(call.argument<String>("dir")!!)
                    Thread {
                        try {
                            LvlBuilder.dexLibrary(dir, androidJar { line -> log(ch, line) })
                            main.post { result.success("ok") }
                        } catch (t: Throwable) {
                            main.post { result.error("dex", t.message ?: t.toString(), null) }
                        }
                    }.start()
                }
                "install" -> {
                    val apk = File(call.argument<String>("apk")!!)
                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("permission")
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(this, "$packageName.apkprovider", apk)
                    startActivity(Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                    result.success("ok")
                }
                // Oficina de APK: assina de novo (v1+v2, realinhado) um APK editado, com a chave do Criador.
                "resignApk" -> {
                    val input = File(call.argument<String>("input")!!)
                    val output = File(call.argument<String>("output")!!)
                    Thread {
                        try {
                            com.criadorappsia.build.ApkResigner.resign(input, output, File(filesDir, "keys")) { line -> log(ch, line) }
                            main.post { result.success(output.absolutePath) }
                        } catch (t: Throwable) {
                            main.post { result.error("resign", t.message ?: t.toString(), null) }
                        }
                    }.start()
                }
                // Acesso às pastas do armazenamento (para achar projetos do Sketchware).
                "vibrate" -> {
                    // vibração da área de trabalho, igual ao Pro (Vibrator.vibrate(100) ao pegar um widget/bloco)
                    val ms = (call.argument<Int>("ms") ?: 100).coerceIn(1, 1000).toLong()
                    try {
                        val v = vibrator()
                        if (v == null || !v.hasVibrator()) { result.success(false); return@setMethodCallHandler }
                        v.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
                        result.success(true)
                    } catch (t: Throwable) {
                        result.success(false)
                    }
                }
                "voice" -> {
                    // comando de voz: abre o reconhecedor do Android e devolve o texto falado (ou null)
                    voiceResult?.success(null)
                    val prompt = call.argument<String>("prompt") ?: "Fale com a IA"
                    val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("lang") ?: Locale.getDefault().toLanguageTag())
                        putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    }
                    try {
                        voiceResult = result
                        @Suppress("DEPRECATION") startActivityForResult(i, voiceCode)
                    } catch (e: Exception) {
                        voiceResult = null
                        result.error("voice", "Este aparelho não tem reconhecimento de voz (instale o app Google).", null)
                    }
                }
                "storageStatus" -> result.success(hasStorage())
                "requestStorage" -> {
                    if (hasStorage()) { result.success(true); return@setMethodCallHandler }
                    if (Build.VERSION.SDK_INT >= 30) {
                        try {
                            startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")))
                        } catch (e: Exception) {
                            startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                        }
                    } else {
                        requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE), 77)
                    }
                    result.success(false)
                }
                "keyInfo" -> {
                    val dir = File(filesDir, "keys")
                    val crt = File(dir, "lvl_cert.der")
                    var fp: String? = null
                    var subject: String? = null
                    var until: String? = null
                    if (crt.exists()) {
                        fp = MessageDigest.getInstance("SHA-256").digest(crt.readBytes()).joinToString(":") { "%02X".format(it) }
                        try {
                            val c = java.security.cert.CertificateFactory.getInstance("X.509")
                                .generateCertificate(crt.inputStream()) as java.security.cert.X509Certificate
                            subject = c.subjectX500Principal.name
                            until = java.text.SimpleDateFormat("dd/MM/yyyy", java.util.Locale.US).format(c.notAfter)
                        } catch (_: Exception) {}
                    }
                    result.success(mapOf("dir" to dir.absolutePath, "sha256" to fp, "subject" to subject, "until" to until))
                }
                // Chave de assinatura: criar nova, backup (.p12) e usar uma sua (.p12/.jks/.bks).
                "newKey", "exportKey", "importKey" -> {
                    val dir = File(filesDir, "keys")
                    Thread {
                        try {
                            val r: Any? = when (call.method) {
                                "newKey" -> {
                                    val crt = File(dir, "lvl_cert.der"); val pk = File(dir, "lvl_key.pk8")
                                    val ts = System.currentTimeMillis()
                                    if (crt.exists()) crt.renameTo(File(dir, "antiga_$ts.der"))
                                    if (pk.exists()) pk.renameTo(File(dir, "antiga_$ts.pk8"))
                                    LvlBuilder.createKey(dir, call.argument<String>("name")); "ok"
                                }
                                "exportKey" -> LvlBuilder.exportKey(dir, (call.argument<String>("password") ?: "").toCharArray())
                                else -> LvlBuilder.importKey(dir, call.argument<ByteArray>("bytes")!!,
                                    (call.argument<String>("password") ?: "").toCharArray(),
                                    call.argument<String>("keyPassword")?.toCharArray())
                            }
                            main.post { result.success(r) }
                        } catch (t: Throwable) {
                            main.post { result.error("key", t.message ?: t.toString(), null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasStorage(): Boolean =
        if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
        else checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    @Suppress("DEPRECATION")
    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= 31) (getSystemService(VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        else getSystemService(VIBRATOR_SERVICE) as? Vibrator

    private fun log(ch: MethodChannel, line: String) = main.post { ch.invokeMethod("log", line) }

    /**
     * Marca da versão instalada do Criador: muda a cada atualização, para refazer as pastas
     * preparadas com os arquivos novos do APK (antes ficavam as da versão antiga).
     */
    private fun installStamp(): String = try {
        val pi = packageManager.getPackageInfo(packageName, 0)
        "${pi.lastUpdateTime}"
    } catch (_: Exception) { "0" }

    /**
     * Bibliotecas AndroidX/Material (Apache 2.0, do Google Maven): já vêm dentro do Criador e são
     * extraídas dos assets sem internet. Cada pasta tem classes.jar (para o ECJ), classes.dex (já pronto),
     * res/ e package.txt. Extrai numa pasta temporária e só troca no fim: se o celular desligar
     * ou faltar espaço no meio, a próxima vez começa de novo em vez de usar uma pasta pela metade.
     */
    @Synchronized
    private fun androidxLibs(log: (String) -> Unit): MutableList<File> {
        val base = File(filesDir, "libs")
        val dir = File(base, "androidx")
        val marker = File(dir, ".ok")
        val stamp = installStamp()
        val ready = marker.exists() && marker.readText().trim() == stamp && File(dir, "order.txt").isFile
        if (!ready) {
            log("Preparando as bibliotecas AndroidX/Material (sem internet, só depois de instalar ou atualizar)…")
            base.listFiles()?.forEach { LvlBuilder.deleteRecursive(it) } // versões antigas e restos
            val tmp = File(base, "androidx.tmp")
            tmp.mkdirs()
            val root = tmp.canonicalPath + File.separator
            try {
                java.util.zip.ZipInputStream(assets.open("androidx_libs.zip").buffered()).use { zis ->
                    while (true) {
                        val e = zis.nextEntry ?: break
                        val out = File(tmp, e.name)
                        // nada fora da pasta (zip com "../")
                        if (!out.canonicalPath.startsWith(root)) throw SecurityException("entrada inválida: ${e.name}")
                        if (e.isDirectory) out.mkdirs() else {
                            out.parentFile?.mkdirs()
                            out.outputStream().use { zis.copyTo(it) }
                        }
                    }
                }
            } catch (e: java.io.IOException) {
                LvlBuilder.deleteRecursive(tmp)
                throw IllegalStateException(
                    if (e is java.io.FileNotFoundException) "Este APK do Criador veio sem as bibliotecas AndroidX. Atualize o Criador de Apps IA."
                    else "Não deu para preparar as bibliotecas AndroidX (${e.message}). Veja se há espaço livre no celular e tente de novo."
                )
            }
            if (!tmp.renameTo(dir)) throw IllegalStateException("Não deu para preparar as bibliotecas AndroidX. Tente de novo.")
            marker.writeText(stamp)
        }
        return File(dir, "order.txt").readLines().map { it.trim() }.filter { it.isNotEmpty() }
            .map { File(dir, it) }.filter { it.isDirectory }.toMutableList()
    }

    /** Copia o android.jar dos assets (é o classpath do compilador). Sem internet; refeito a cada atualização. */
    @Synchronized
    private fun androidJar(log: (String) -> Unit): File {
        val out = File(filesDir, "sdk/android.jar")
        val marker = File(filesDir, "sdk/android.jar.ok")
        val stamp = installStamp()
        if (out.isFile && out.length() > 0 && marker.exists() && marker.readText().trim() == stamp) return out
        log("Preparando o SDK (sem internet, só depois de instalar ou atualizar)…")
        out.parentFile?.mkdirs()
        marker.delete()
        val input = try {
            assets.open("android.jar")
        } catch (e: java.io.FileNotFoundException) {
            throw IllegalStateException("Este APK do Criador veio sem o android.jar. Atualize o Criador de Apps IA para a versão mais nova.")
        }
        val tmp = File(out.parentFile, "android.jar.tmp")
        try {
            input.use { tmp.outputStream().use { o -> it.copyTo(o) } }
        } catch (e: java.io.IOException) {
            tmp.delete()
            throw IllegalStateException("Não deu para preparar o SDK (${e.message}). Veja se há espaço livre no celular e tente de novo.")
        }
        out.delete()
        if (!tmp.renameTo(out)) throw IllegalStateException("Não deu para preparar o SDK. Tente de novo.")
        marker.writeText(stamp)
        return out
    }
}
