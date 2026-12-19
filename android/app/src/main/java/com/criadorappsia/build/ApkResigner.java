package com.criadorappsia.build;

import com.android.apksig.ApkSigner;
import com.android.apksig.apk.MinSdkVersionException;

import java.io.File;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.util.Collections;

/**
 * Oficina de APK: assina de novo um APK editado com a chave do Criador (v1 + v2).
 * O apksig descarta a assinatura antiga e realinha os arquivos guardados sem compressão
 * (zipalign: 4 bytes, bibliotecas .so na página), então o APK sai pronto para instalar.
 */
public final class ApkResigner {
    private ApkResigner() {}

    public static void resign(File in, File out, File keyDir, LvlBuilder.Log log) throws Exception {
        Object[] key = LvlBuilder.loadOrCreateKey(keyDir, log);
        ApkSigner.SignerConfig signer = new ApkSigner.SignerConfig.Builder(
                "criadorapps", (PrivateKey) key[0], Collections.singletonList((X509Certificate) key[1])).build();
        if (out.getParentFile() != null) out.getParentFile().mkdirs();
        try {
            build(in, out, signer, -1);
        } catch (MinSdkVersionException e) {
            // manifesto sem minSdk legível: assina como Android 5 (minSdk 21, o mesmo dos apps do Criador)
            if (log != null) log.line("minSdk não encontrado no manifesto; usando 21.");
            build(in, out, signer, 21);
        }
        if (log != null) log.line("APK assinado: " + out.getName() + " (" + out.length() / 1024 + " KB)");
    }

    private static void build(File in, File out, ApkSigner.SignerConfig signer, int minSdk) throws Exception {
        ApkSigner.Builder b = new ApkSigner.Builder(Collections.singletonList(signer))
                .setInputApk(in)
                .setOutputApk(out)
                .setV1SigningEnabled(true)
                .setV2SigningEnabled(true);
        if (minSdk > 0) b.setMinSdkVersion(minSdk);
        b.build().sign();
    }
}
