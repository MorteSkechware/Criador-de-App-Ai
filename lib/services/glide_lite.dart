/// Glide "leve" do Criador: o código colado de projetos do Sketchware Pro usa muito
/// `Glide.with(ctx).load(url).into(imageView)`, e o app gerado não leva a biblioteca do Glide.
/// Esta classe tem a mesma forma de uso (with/load/placeholder/error/circleCrop/into…) e carrega a imagem
/// num thread (http/https, content://, file://, caminho de arquivo, recurso, Bitmap ou Drawable),
/// com cache em memória. Só vai junto quando o código chama `Glide.with(`.
library;

/// O app usa Glide pelo nome curto e não tem classe Glide própria.
bool usesGlideLite(Map<String, Object> files) {
  if (files.keys.any((k) => k.startsWith('src/') && k.endsWith('/Glide.java'))) return false;
  return files.entries.any((e) =>
      e.key.startsWith('src/') && e.key.endsWith('.java') && e.value is String && RegExp(r'(?<![\w.])Glide\s*\.\s*with\s*\(').hasMatch(e.value as String));
}

const glideLiteJava = r'''package PKG;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Shader;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;
import android.view.View;
import android.widget.ImageView;
import java.io.File;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/** Glide leve do Criador de Apps IA (mesma forma de uso do Glide, sem a biblioteca). */
public final class Glide {
    private static final Handler UI = new Handler(Looper.getMainLooper());
    private static final LruCache<String, Bitmap> CACHE = new LruCache<String, Bitmap>((int) Math.min(Runtime.getRuntime().maxMemory() / 8, 32L * 1024 * 1024)) {
        @Override
        protected int sizeOf(String k, Bitmap b) {
            return b.getByteCount();
        }
    };

    private Glide() {}

    public static RequestManager with(Context c) { return new RequestManager(c); }
    public static RequestManager with(View v) { return new RequestManager(v.getContext()); }
    public static RequestManager with(Object o) {
        if (o instanceof Context) return new RequestManager((Context) o);
        if (o instanceof View) return new RequestManager(((View) o).getContext());
        return new RequestManager(null);
    }

    public static class RequestManager {
        final Context context;

        RequestManager(Context c) {
            context = c == null ? null : c.getApplicationContext();
        }

        public RequestManager asBitmap() { return this; }
        public RequestManager asDrawable() { return this; }
        public RequestManager asGif() { return this; }

        public Request load(String s) { return new Request(context, s); }
        public Request load(Uri u) { return new Request(context, u); }
        public Request load(File f) { return new Request(context, f); }
        public Request load(Integer res) { return new Request(context, res); }
        public Request load(Bitmap b) { return new Request(context, b); }
        public Request load(Drawable d) { return new Request(context, d); }
        public Request load(byte[] b) { return new Request(context, b); }
        public Request load(Object o) { return new Request(context, o); }

        public void clear(View v) {
            if (v instanceof ImageView) {
                v.setTag(0x7EFFFFF1, null);
                ((ImageView) v).setImageDrawable(null);
            }
        }
    }

    public static class Request {
        private final Context context;
        private final Object model;
        private int placeholderRes, errorRes, width, height;
        private Drawable placeholder, error;
        private boolean circle, skipCache;

        Request(Context c, Object m) {
            context = c;
            model = m;
        }

        public Request placeholder(int res) { placeholderRes = res; return this; }
        public Request placeholder(Drawable d) { placeholder = d; return this; }
        public Request error(int res) { errorRes = res; return this; }
        public Request error(Drawable d) { error = d; return this; }
        public Request fallback(int res) { return error(res); }
        public Request circleCrop() { circle = true; return this; }
        public Request centerCrop() { return this; }
        public Request fitCenter() { return this; }
        public Request centerInside() { return this; }
        public Request dontAnimate() { return this; }
        public Request dontTransform() { return this; }
        public Request override(int w, int h) { width = w; height = h; return this; }
        public Request override(int size) { return override(size, size); }
        public Request skipMemoryCache(boolean skip) { skipCache = skip; return this; }
        public Request diskCacheStrategy(Object o) { return this; }
        public Request thumbnail(float f) { return this; }
        public Request timeout(int ms) { return this; }
        public Request transition(Object o) { return this; }
        public Request apply(Object o) { return this; }
        public Request transform(Object... o) { return this; }

        public void into(final ImageView v) {
            if (v == null) return;
            final String key = String.valueOf(model) + (circle ? "#c" : "") + (width > 0 ? "#" + width + "x" + height : "");
            final int tag = 0x7EFFFFF1;
            v.setTag(tag, key);
            if (model instanceof Integer) {
                v.setImageResource((Integer) model);
                return;
            }
            if (model instanceof Drawable) {
                v.setImageDrawable((Drawable) model);
                return;
            }
            Bitmap hit = skipCache ? null : CACHE.get(key);
            if (hit != null) {
                v.setImageBitmap(hit);
                return;
            }
            if (placeholder != null) v.setImageDrawable(placeholder);
            else if (placeholderRes != 0) v.setImageResource(placeholderRes);
            new Thread(new Runnable() {
                @Override
                public void run() {
                    Bitmap b = null;
                    try {
                        b = decode();
                        if (b != null && width > 0 && height > 0) b = Bitmap.createScaledBitmap(b, width, height, true);
                        if (b != null && circle) b = round(b);
                    } catch (Throwable ignored) {
                    }
                    final Bitmap img = b;
                    if (img != null && !skipCache) CACHE.put(key, img);
                    UI.post(new Runnable() {
                        @Override
                        public void run() {
                            if (!key.equals(v.getTag(tag))) return; // a view já mostra outra imagem (lista reciclada)
                            if (img != null) v.setImageBitmap(img);
                            else if (error != null) v.setImageDrawable(error);
                            else if (errorRes != 0) v.setImageResource(errorRes);
                        }
                    });
                }
            }).start();
        }

        private Bitmap decode() throws Exception {
            if (model instanceof Bitmap) return (Bitmap) model;
            if (model instanceof byte[]) return BitmapFactory.decodeByteArray((byte[]) model, 0, ((byte[]) model).length);
            if (model instanceof File) return BitmapFactory.decodeFile(((File) model).getAbsolutePath());
            String s = model == null ? "" : String.valueOf(model).trim();
            if (s.isEmpty() || s.equals("null")) return null;
            if (s.startsWith("http://") || s.startsWith("https://")) {
                HttpURLConnection c = (HttpURLConnection) new URL(s).openConnection();
                c.setConnectTimeout(15000);
                c.setReadTimeout(30000);
                c.setInstanceFollowRedirects(true);
                InputStream in = c.getInputStream();
                try {
                    return BitmapFactory.decodeStream(in);
                } finally {
                    in.close();
                    c.disconnect();
                }
            }
            if (s.startsWith("content://") || s.startsWith("file://") || s.startsWith("android.resource://")) {
                if (context == null) return null;
                InputStream in = context.getContentResolver().openInputStream(Uri.parse(s));
                if (in == null) return null;
                try {
                    return BitmapFactory.decodeStream(in);
                } finally {
                    in.close();
                }
            }
            return BitmapFactory.decodeFile(s);
        }

        private static Bitmap round(Bitmap src) {
            int size = Math.min(src.getWidth(), src.getHeight());
            Bitmap out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(out);
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            BitmapShader sh = new BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
            android.graphics.Matrix m = new android.graphics.Matrix();
            m.setTranslate(-(src.getWidth() - size) / 2f, -(src.getHeight() - size) / 2f);
            sh.setLocalMatrix(m);
            p.setShader(sh);
            c.drawCircle(size / 2f, size / 2f, size / 2f, p);
            return out;
        }
    }

    /** Glide.get(ctx).clearMemory() */
    public static Glide get(Context c) { return new Glide(); }
    public void clearMemory() { CACHE.evictAll(); }
}
''';
