package com.criadorappsia.build;

import com.android.apksig.ApkSigner;
import com.android.tools.r8.CompilationMode;
import com.android.tools.r8.D8;
import com.android.tools.r8.D8Command;
import com.android.tools.r8.OutputMode;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.security.spec.PKCS8EncodedKeySpec;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;

/**
 * Compila um projeto Android simples (Java + res + AndroidManifest) em um APK assinado,
 * sem Gradle: aapt2 (recursos) -> ECJ (Java) -> D8 (dex) -> zip -> apksig (assinatura v1+v2).
 *
 * Roda igual no celular (dentro do LvlSketch) e num PC (para testes).
 */
public final class LvlBuilder {

    /** Classe java.lang.invoke.LambdaMetafactory vazia (só para compilar; escrita pelo próprio Criador). */
    private static final String LAMBDA_STUB = "yv66vgAAADQAIgcAAgEAImphdmEvbGFuZy9pbnZva2UvTGFtYmRhTWV0YWZhY3RvcnkHAAQBABBqYXZhL2xhbmcvT2JqZWN0AQARRkxBR19TRVJJQUxJWkFCTEUBAAFJAQANQ29uc3RhbnRWYWx1ZQMAAAABAQAMRkxBR19NQVJLRVJTAwAAAAIBAAxGTEFHX0JSSURHRVMDAAAABAEABjxpbml0PgEAAygpVgEABENvZGUKAAMAEQwADQAOAQAPTGluZU51bWJlclRhYmxlAQALbWV0YWZhY3RvcnkBAMwoTGphdmEvbGFuZy9pbnZva2UvTWV0aG9kSGFuZGxlcyRMb29rdXA7TGphdmEvbGFuZy9TdHJpbmc7TGphdmEvbGFuZy9pbnZva2UvTWV0aG9kVHlwZTtMamF2YS9sYW5nL2ludm9rZS9NZXRob2RUeXBlO0xqYXZhL2xhbmcvaW52b2tlL01ldGhvZEhhbmRsZTtMamF2YS9sYW5nL2ludm9rZS9NZXRob2RUeXBlOylMamF2YS9sYW5nL2ludm9rZS9DYWxsU2l0ZTsHABYBACdqYXZhL2xhbmcvVW5zdXBwb3J0ZWRPcGVyYXRpb25FeGNlcHRpb24KABUAEQEADmFsdE1ldGFmYWN0b3J5AQCGKExqYXZhL2xhbmcvaW52b2tlL01ldGhvZEhhbmRsZXMkTG9va3VwO0xqYXZhL2xhbmcvU3RyaW5nO0xqYXZhL2xhbmcvaW52b2tlL01ldGhvZFR5cGU7W0xqYXZhL2xhbmcvT2JqZWN0OylMamF2YS9sYW5nL2ludm9rZS9DYWxsU2l0ZTsBAApTb3VyY2VGaWxlAQAWTGFtYmRhTWV0YWZhY3RvcnkuamF2YQEADElubmVyQ2xhc3NlcwcAHgEAJWphdmEvbGFuZy9pbnZva2UvTWV0aG9kSGFuZGxlcyRMb29rdXAHACABAB5qYXZhL2xhbmcvaW52b2tlL01ldGhvZEhhbmRsZXMBAAZMb29rdXAAMQABAAMAAAADABkABQAGAAEABwAAAAIACAAZAAkABgABAAcAAAACAAoAGQALAAYAAQAHAAAAAgAMAAMAAgANAA4AAQAPAAAAHQABAAEAAAAFKrcAELEAAAABABIAAAAGAAEAAAAJAAkAEwAUAAEADwAAACAAAgAGAAAACLsAFVm3ABe/AAAAAQASAAAABgABAAAADQCJABgAGQABAA8AAAAgAAIABAAAAAi7ABVZtwAXvwAAAAEAEgAAAAYAAQAAABEAAgAaAAAAAgAbABwAAAAKAAEAHQAfACEAGQ==";

    public interface Log {
        void line(String s);
    }

    public static final class Config {
        public File projectDir;   // AndroidManifest.xml, res/, src/
        public File workDir;      // pasta temporária do build
        public File aapt2;        // executável aapt2
        public File androidJar;   // android.jar (classpath)
        public File outApk;
        public File keyDir;       // chave do usuário (lvl_key.pk8 + lvl_cert.der)
        /** Bibliotecas (AndroidX/Material): pastas com classes.jar, classes.dex, res/ e package.txt. */
        public List<File> libs = new ArrayList<>();
        public int minSdk = 21;
        public int targetSdk = 28;
        public int versionCode = 1;
        public String versionName = "1.0";
    }

    public static final class BuildException extends Exception {
        public BuildException(String msg) {
            super(msg);
        }
    }

    private LvlBuilder() {}

    public static void build(Config c, Log log) throws Exception {
        long t0 = System.currentTimeMillis();
        deleteRecursive(c.workDir);
        c.workDir.mkdirs();
        File compiled = new File(c.workDir, "compiled.zip");
        File resApk = new File(c.workDir, "res.apk");
        File gen = new File(c.workDir, "gen");
        File classes = new File(c.workDir, "classes");
        File dexDir = new File(c.workDir, "dex");
        File unsigned = new File(c.workDir, "unsigned.apk");
        gen.mkdirs();
        classes.mkdirs();
        dexDir.mkdirs();

        // 1) recursos
        log.line("[1/5] aapt2: compilando recursos…");
        run(log, c.aapt2.getAbsolutePath(), "compile", "--dir", new File(c.projectDir, "res").getAbsolutePath(),
                "-o", compiled.getAbsolutePath());
        // recursos das bibliotecas: compilados uma vez e guardados na própria pasta (cache)
        List<File> libFlats = new ArrayList<>();
        StringBuilder extraPkgs = new StringBuilder();
        List<File> libJars = new ArrayList<>();
        for (File lib : c.libs) {
            File[] jars = lib.listFiles((d, n) -> n.endsWith(".jar"));
            if (jars != null) java.util.Collections.addAll(libJars, jars);
            File res = new File(lib, "res");
            if (!res.isDirectory()) continue;
            File flat = new File(lib, "res.flat.zip");
            if (!flat.isFile()) {
                log.line("  compilando recursos de " + lib.getName() + " (só na primeira vez)…");
                File tmp = new File(lib, "res.flat.tmp");
                run(log, c.aapt2.getAbsolutePath(), "compile", "--dir", res.getAbsolutePath(), "-o", tmp.getAbsolutePath());
                if (!tmp.renameTo(flat)) throw new BuildException("não consegui guardar o cache de " + lib.getName());
            }
            libFlats.add(flat);
            File pkg = new File(lib, "package.txt");
            if (!pkg.isFile()) pkg = new File(lib, "config"); // local_libs do Sketchware Pro
            if (pkg.isFile()) {
                String p = new String(readFile(pkg), StandardCharsets.UTF_8).trim();
                if (!p.isEmpty()) {
                    if (extraPkgs.length() > 0) extraPkgs.append(':');
                    extraPkgs.append(p);
                }
            }
        }
        log.line("[2/5] aapt2: gerando R.java e o manifesto…");
        List<String> link = new ArrayList<>(java.util.Arrays.asList(c.aapt2.getAbsolutePath(), "link",
                "-I", c.androidJar.getAbsolutePath(),
                "--manifest", new File(c.projectDir, "AndroidManifest.xml").getAbsolutePath(),
                "--java", gen.getAbsolutePath(),
                "--min-sdk-version", String.valueOf(c.minSdk),
                "--target-sdk-version", String.valueOf(c.targetSdk),
                "--version-code", String.valueOf(c.versionCode),
                "--version-name", c.versionName,
                "--auto-add-overlay",
                "-o", resApk.getAbsolutePath()));
        File assets = new File(c.projectDir, "assets");
        // assets das bibliotecas locais entram junto (antes ficavam de fora do APK); os do app têm a palavra final
        List<File> libAssets = new ArrayList<>();
        for (File lib : c.libs) {
            File a = new File(lib, "assets");
            if (a.isDirectory()) libAssets.add(a);
        }
        if (!libAssets.isEmpty()) {
            File merged = new File(c.workDir, "assets_all");
            for (File a : libAssets) copyTree(a, merged);
            if (assets.isDirectory()) copyTree(assets, merged);
            assets = merged;
        }
        if (assets.isDirectory()) {
            link.add("-A"); // fontes e arquivos extras (Assets)
            link.add(assets.getAbsolutePath());
        }
        if (extraPkgs.length() > 0) {
            link.add("--extra-packages");
            link.add(extraPkgs.toString());
        }
        // bibliotecas como overlay (na ordem), e os recursos do app por último: o app tem a palavra final
        for (File f : libFlats) {
            link.add("-R");
            link.add(f.getAbsolutePath());
        }
        if (!libFlats.isEmpty()) link.add("-R");
        link.add(compiled.getAbsolutePath());
        run(log, link.toArray(new String[0]));

        // 2) Java
        log.line("[3/5] ECJ: compilando o Java…");
        StringWriter out = new StringWriter();
        StringWriter err = new StringWriter();
        org.eclipse.jdt.internal.compiler.batch.Main ecj = new org.eclipse.jdt.internal.compiler.batch.Main(
                new PrintWriter(out), new PrintWriter(err), false, null, null);
        List<String> ecjArgs = new ArrayList<>(java.util.Arrays.asList(
                "-1.8", "-nowarn", "-proc:none", "-encoding", "UTF-8",
                "-bootclasspath", c.androidJar.getAbsolutePath(),
                "-d", classes.getAbsolutePath()));
        // lambdas (x -> ...) precisam achar java.lang.invoke.LambdaMetafactory ao compilar;
        // o android.jar não traz essa classe e o D8 troca os lambdas por classes comuns depois
        File stubs = new File(c.workDir, "stubs");
        File lmf = new File(stubs, "java/lang/invoke/LambdaMetafactory.class");
        lmf.getParentFile().mkdirs();
        try (FileOutputStream fo = new FileOutputStream(lmf)) {
            fo.write(java.util.Base64.getDecoder().decode(LAMBDA_STUB));
        }
        StringBuilder cp = new StringBuilder(stubs.getAbsolutePath());
        for (File j : libJars) {
            cp.append(File.pathSeparatorChar).append(j.getAbsolutePath());
        }
        ecjArgs.add("-classpath");
        ecjArgs.add(cp.toString());
        ecjArgs.add(new File(c.projectDir, "src").getAbsolutePath());
        ecjArgs.add(gen.getAbsolutePath());
        boolean ok = ecj.compile(ecjArgs.toArray(new String[0]));
        String ecjLog = (out.toString() + err.toString()).trim();
        if (!ok && ecjLog.contains("cannot convert from Object")) {
            // código antigo do Sketchware (compilado como Java 7) com tipos "crus": tenta de novo no modo Java 7
            deleteRecursive(classes);
            classes.mkdirs();
            StringWriter out7 = new StringWriter();
            StringWriter err7 = new StringWriter();
            List<String> args7 = new ArrayList<>(ecjArgs);
            args7.set(0, "-1.7");
            boolean ok7 = new org.eclipse.jdt.internal.compiler.batch.Main(
                    new PrintWriter(out7), new PrintWriter(err7), false, null, null).compile(args7.toArray(new String[0]));
            if (ok7) {
                ok = true;
                ecjLog = ("Compilado no modo Java 7 (código antigo do Sketchware).\n" + out7 + err7).trim();
            } else {
                deleteRecursive(classes);
                classes.mkdirs();
            }
        }
        if (!ecjLog.isEmpty()) log.line(ecjLog);
        if (!ok) throw new BuildException("Erro de compilação no Java (veja acima a linha e o arquivo).");

        // 3) dex
        log.line("[4/5] D8: gerando classes.dex…");
        List<Path> classFiles = new ArrayList<>();
        collect(classes, ".class", classFiles);
        List<Path> cpFiles = new ArrayList<>();
        for (File j : libJars) cpFiles.add(j.toPath());
        D8.run(D8Command.builder()
                .addProgramFiles(classFiles)
                .addClasspathFiles(cpFiles)
                .addLibraryFiles(c.androidJar.toPath())
                .setMinApiLevel(c.minSdk)
                .setMode(CompilationMode.RELEASE)
                .setOutput(dexDir.toPath(), OutputMode.DexIndexed)
                .build());

        // 4) APK
        log.line("[5/5] Montando e assinando o APK…");
        try (ZipOutputStream zos = new ZipOutputStream(new FileOutputStream(unsigned));
             ZipInputStream zis = new ZipInputStream(new FileInputStream(resApk))) {
            ZipEntry e;
            byte[] buf = new byte[65536];
            while ((e = zis.getNextEntry()) != null) {
                byte[] data = readAll(zis, buf);
                boolean store = e.getName().equals("resources.arsc") || e.getName().endsWith(".png");
                putEntry(zos, e.getName(), data, store);
            }
            File[] dexes = dexDir.listFiles();
            int n = 0;
            if (dexes != null) {
                for (File d : dexes) {
                    if (d.getName().endsWith(".dex")) {
                        putEntry(zos, d.getName(), readFile(d), false);
                        n++;
                    }
                }
            }
            // bibliotecas nativas (.so): do projeto (jniLibs/<abi>) e das bibliotecas locais (jni/ ou jniLibs/)
            java.util.Map<String, File> natives = new java.util.LinkedHashMap<>();
            for (File lib : c.libs) {
                collectNative(new File(lib, "jni"), natives);
                collectNative(new File(lib, "jniLibs"), natives);
            }
            collectNative(new File(c.projectDir, "jniLibs"), natives); // o projeto tem a palavra final
            for (java.util.Map.Entry<String, File> ne : natives.entrySet()) {
                putEntry(zos, ne.getKey(), readFile(ne.getValue()), false);
            }
            if (!natives.isEmpty()) log.line("  " + natives.size() + " biblioteca(s) nativa(s) (.so) no APK");
            // dex já prontos das bibliotecas: classes2.dex, classes3.dex… (minSdk 21 carrega todos)
            for (File lib : c.libs) {
                File[] ds = lib.listFiles((dir, name) -> name.matches("classes\\d*\\.dex"));
                if (ds == null) continue;
                java.util.Arrays.sort(ds);
                for (File d : ds) {
                    n++;
                    putEntry(zos, "classes" + n + ".dex", readFile(d), false);
                }
            }
        }

        // 5) assinatura
        Object[] key = loadOrCreateKey(c.keyDir, log);
        ApkSigner.SignerConfig signer = new ApkSigner.SignerConfig.Builder(
                "criadorapps", (PrivateKey) key[0], Collections.singletonList((X509Certificate) key[1])).build();
        if (c.outApk.getParentFile() != null) c.outApk.getParentFile().mkdirs();
        new ApkSigner.Builder(Collections.singletonList(signer))
                .setInputApk(unsigned)
                .setOutputApk(c.outApk)
                .setMinSdkVersion(c.minSdk)
                .setV1SigningEnabled(true)
                .setV2SigningEnabled(true)
                .build()
                .sign();
        log.line("Pronto em " + (System.currentTimeMillis() - t0) / 1000.0 + " s: " + c.outApk.getName()
                + " (" + c.outApk.length() / 1024 + " KB)");
    }

    // -------------------------------------------------------------------------
    private static void run(Log log, String... cmd) throws Exception {
        ProcessBuilder pb = new ProcessBuilder(cmd);
        pb.redirectErrorStream(true);
        Process p = pb.start();
        StringBuilder sb = new StringBuilder();
        try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream(), StandardCharsets.UTF_8))) {
            String l;
            while ((l = r.readLine()) != null) {
                sb.append(l).append('\n');
            }
        }
        int code = p.waitFor();
        if (sb.length() > 0) log.line(sb.toString().trim());
        if (code != 0) throw new BuildException("aapt2 falhou (código " + code + ").");
    }

    private static final java.util.Set<String> ABIS = new java.util.HashSet<>(java.util.Arrays.asList(
            "arm64-v8a", "armeabi-v7a", "armeabi", "x86", "x86_64"));

    /** Junta pasta/<abi>/*.so em "lib/<abi>/nome.so". */
    static void collectNative(File dir, java.util.Map<String, File> out) {
        File[] abis = dir.listFiles(File::isDirectory);
        if (abis == null) return;
        for (File abi : abis) {
            if (!ABIS.contains(abi.getName())) continue;
            File[] sos = abi.listFiles((d, n) -> n.endsWith(".so"));
            if (sos == null) continue;
            for (File so : sos) out.put("lib/" + abi.getName() + "/" + so.getName(), so);
        }
    }

    /** Copia a árvore [from] para dentro de [to] (substitui arquivos iguais). */
    static void copyTree(File from, File to) throws IOException {
        File[] list = from.listFiles();
        if (list == null) return;
        to.mkdirs();
        for (File f : list) {
            File t = new File(to, f.getName());
            if (f.isDirectory()) copyTree(f, t);
            else java.nio.file.Files.copy(f.toPath(), t.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        }
    }

    private static void putEntry(ZipOutputStream zos, String name, byte[] data, boolean store) throws IOException {
        ZipEntry e = new ZipEntry(name);
        if (store) {
            CRC32 crc = new CRC32();
            crc.update(data);
            e.setMethod(ZipEntry.STORED);
            e.setSize(data.length);
            e.setCompressedSize(data.length);
            e.setCrc(crc.getValue());
        }
        zos.putNextEntry(e);
        zos.write(data);
        zos.closeEntry();
    }

    private static void collect(File dir, String ext, List<Path> out) {
        File[] fs = dir.listFiles();
        if (fs == null) return;
        for (File f : fs) {
            if (f.isDirectory()) collect(f, ext, out);
            else if (f.getName().endsWith(ext)) out.add(f.toPath());
        }
    }

    private static byte[] readAll(InputStream in, byte[] buf) throws IOException {
        ByteArrayOutputStream bo = new ByteArrayOutputStream();
        int n;
        while ((n = in.read(buf)) > 0) bo.write(buf, 0, n);
        return bo.toByteArray();
    }

    private static byte[] readFile(File f) throws IOException {
        try (InputStream in = new FileInputStream(f)) {
            return readAll(in, new byte[65536]);
        }
    }

    private static void writeFile(File f, byte[] data) throws IOException {
        try (OutputStream o = new FileOutputStream(f)) {
            o.write(data);
        }
    }

    public static void deleteRecursive(File f) {
        if (f == null || !f.exists()) return;
        File[] fs = f.listFiles();
        if (fs != null) for (File x : fs) deleteRecursive(x);
        f.delete();
    }

    // -------------------------------------------------------------------------
    // Chave de assinatura do usuário: RSA 2048 + certificado autoassinado (30 anos),
    // criada no próprio aparelho na primeira vez. Guarde um backup para atualizar seus apps.
    // -------------------------------------------------------------------------
    public static Object[] loadOrCreateKey(File dir, Log log) throws Exception {
        dir.mkdirs();
        File pk = new File(dir, "lvl_key.pk8");
        File crt = new File(dir, "lvl_cert.der");
        if (!pk.exists() || !crt.exists()) {
            if (log != null) log.line("Criando sua chave de assinatura (só na primeira vez)…");
            createKey(dir, "Criador de Apps IA User");
        }
        X509Certificate cert = (X509Certificate) CertificateFactory.getInstance("X.509")
                .generateCertificate(new java.io.ByteArrayInputStream(readFile(crt)));
        PrivateKey key = KeyFactory.getInstance(cert.getPublicKey().getAlgorithm())
                .generatePrivate(new PKCS8EncodedKeySpec(readFile(pk)));
        return new Object[] {key, cert};
    }

    /** Cria uma chave nova (RSA 2048, certificado de 30 anos) com o nome escolhido. */
    public static void createKey(File dir, String name) throws Exception {
        dir.mkdirs();
        KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
        g.initialize(2048);
        KeyPair kp = g.generateKeyPair();
        String cn = name == null || name.trim().isEmpty() ? "Criador de Apps IA User" : name.trim().replaceAll("[,=+<>#;\\\"]", " ").replaceAll("\\s+", " ").trim();
        byte[] cert = selfSignedCert(kp, "CN=" + cn + ", O=Criador de Apps IA");
        writeFile(new File(dir, "lvl_key.pk8"), kp.getPrivate().getEncoded());
        writeFile(new File(dir, "lvl_cert.der"), cert);
    }

    /** Usa a chave de um arquivo .p12/.pfx (ou .jks/.bks quando o aparelho suporta). */
    public static String importKey(File dir, byte[] store, char[] password, char[] keyPassword) throws Exception {
        java.security.KeyStore ks = null;
        Exception last = null;
        for (String type : new String[] {"PKCS12", "JKS", "BKS"}) {
            try {
                java.security.KeyStore k = java.security.KeyStore.getInstance(type);
                k.load(new java.io.ByteArrayInputStream(store), password);
                ks = k;
                break;
            } catch (Exception e) {
                last = e;
            }
        }
        if (ks == null) throw new BuildException("Não consegui abrir o arquivo (senha errada ou formato não suportado). " + last);
        for (java.util.Enumeration<String> en = ks.aliases(); en.hasMoreElements(); ) {
            String alias = en.nextElement();
            if (!ks.isKeyEntry(alias)) continue;
            java.security.Key key = ks.getKey(alias, keyPassword != null && keyPassword.length > 0 ? keyPassword : password);
            java.security.cert.Certificate cert = ks.getCertificate(alias);
            if (!(key instanceof PrivateKey) || cert == null) continue;
            dir.mkdirs();
            File pk = new File(dir, "lvl_key.pk8"), crt = new File(dir, "lvl_cert.der");
            long ts = System.currentTimeMillis();
            if (pk.exists()) pk.renameTo(new File(dir, "antiga_" + ts + ".pk8"));
            if (crt.exists()) crt.renameTo(new File(dir, "antiga_" + ts + ".der"));
            writeFile(pk, key.getEncoded());
            writeFile(crt, cert.getEncoded());
            return alias;
        }
        throw new BuildException("O arquivo não tem nenhuma chave privada.");
    }

    /** Backup da chave atual em PKCS12 (.p12), protegido por senha. */
    public static byte[] exportKey(File dir, char[] password) throws Exception {
        Object[] k = loadOrCreateKey(dir, null);
        java.security.KeyStore ks = java.security.KeyStore.getInstance("PKCS12");
        ks.load(null, null);
        ks.setKeyEntry("criadorapps", (PrivateKey) k[0], password, new java.security.cert.Certificate[] {(X509Certificate) k[1]});
        ByteArrayOutputStream bo = new ByteArrayOutputStream();
        ks.store(bo, password);
        return bo.toByteArray();
    }

    private static byte[] selfSignedCert(KeyPair kp, String dn) throws Exception {
        byte[] sha256Rsa = der(0x30, cat(oid(new int[] {1, 2, 840, 113549, 1, 1, 11}), new byte[] {0x05, 0x00}));
        byte[] name = name(dn);
        Date from = new Date(System.currentTimeMillis() - 86400000L);
        Date to = new Date(from.getTime() + 30L * 365 * 86400000L);
        byte[] validity = der(0x30, cat(time(from), time(to)));
        byte[] version = der(0xA0, der(0x02, new byte[] {2}));
        byte[] serial = der(0x02, new BigInteger(63, new java.security.SecureRandom()).add(BigInteger.ONE).toByteArray());
        byte[] tbs = der(0x30, cat(version, serial, sha256Rsa, name, validity, name, kp.getPublic().getEncoded()));
        Signature s = Signature.getInstance("SHA256withRSA");
        s.initSign(kp.getPrivate());
        s.update(tbs);
        byte[] sig = s.sign();
        byte[] bits = der(0x03, cat(new byte[] {0}, sig));
        return der(0x30, cat(tbs, sha256Rsa, bits));
    }

    private static byte[] name(String dn) {
        List<byte[]> rdns = new ArrayList<>();
        for (String part : dn.split(",")) {
            String[] kv = part.trim().split("=", 2);
            int[] o = kv[0].equals("CN") ? new int[] {2, 5, 4, 3} : new int[] {2, 5, 4, 10};
            byte[] atv = der(0x30, cat(oid(o), der(0x0C, kv[1].getBytes(StandardCharsets.UTF_8))));
            rdns.add(der(0x31, atv));
        }
        return der(0x30, cat(rdns.toArray(new byte[0][])));
    }

    private static byte[] time(Date d) {
        SimpleDateFormat f;
        int tag;
        java.util.Calendar cal = java.util.Calendar.getInstance(TimeZone.getTimeZone("UTC"));
        cal.setTime(d);
        if (cal.get(java.util.Calendar.YEAR) >= 2050) {
            f = new SimpleDateFormat("yyyyMMddHHmmss'Z'", Locale.US);
            tag = 0x18;
        } else {
            f = new SimpleDateFormat("yyMMddHHmmss'Z'", Locale.US);
            tag = 0x17;
        }
        f.setTimeZone(TimeZone.getTimeZone("UTC"));
        return der(tag, f.format(d).getBytes(StandardCharsets.US_ASCII));
    }

    private static byte[] oid(int[] parts) {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        b.write(parts[0] * 40 + parts[1]);
        for (int i = 2; i < parts.length; i++) {
            int v = parts[i];
            byte[] tmp = new byte[5];
            int n = 0;
            do {
                tmp[n++] = (byte) (v & 0x7F);
                v >>>= 7;
            } while (v != 0);
            for (int k = n - 1; k >= 0; k--) b.write(tmp[k] | (k > 0 ? 0x80 : 0));
        }
        return der(0x06, b.toByteArray());
    }

    private static byte[] der(int tag, byte[] content) {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        b.write(tag);
        int len = content.length;
        if (len < 0x80) {
            b.write(len);
        } else {
            byte[] l = BigInteger.valueOf(len).toByteArray();
            int start = l[0] == 0 ? 1 : 0;
            b.write(0x80 | (l.length - start));
            b.write(l, start, l.length - start);
        }
        b.write(content, 0, content.length);
        return b.toByteArray();
    }

    private static byte[] cat(byte[]... parts) {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        for (byte[] p : parts) b.write(p, 0, p.length);
        return b.toByteArray();
    }

    /** Gera classes.dex (e classes2.dex…) dos .jar de uma biblioteca local, na própria pasta. */
    public static void dexLibrary(File lib, File androidJar) throws Exception {
        File[] jars = lib.listFiles((d, n) -> n.endsWith(".jar"));
        if (jars == null || jars.length == 0) throw new BuildException("a biblioteca " + lib.getName() + " não tem .jar");
        File out = new File(lib, "dex.tmp");
        deleteRecursive(out);
        out.mkdirs();
        List<Path> files = new ArrayList<>();
        for (File f : jars) files.add(f.toPath());
        D8.run(D8Command.builder()
                .addProgramFiles(files)
                .addLibraryFiles(androidJar.toPath())
                .setMinApiLevel(21)
                .setMode(CompilationMode.RELEASE)
                .setOutput(out.toPath(), OutputMode.DexIndexed)
                .build());
        File[] old = lib.listFiles((d, n) -> n.matches("classes\\d*\\.dex"));
        if (old != null) for (File f : old) f.delete();
        File[] made = out.listFiles();
        if (made != null) for (File f : made) f.renameTo(new File(lib, f.getName()));
        deleteRecursive(out);
    }
}
