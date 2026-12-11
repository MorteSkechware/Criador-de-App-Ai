/// Classes de apoio que os projetos do Sketchware usam no código Java (SketchwareUtil, FileUtil).
/// Mesmos nomes e parâmetros, código próprio deste app. Só entram no APK quando o código as cita.
const sketchwareUtilJava = r"""
package __PKG__;

import android.app.Activity;
import android.content.Context;
import android.net.ConnectivityManager;
import android.net.NetworkInfo;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.ListView;
import android.widget.Toast;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Map;
import java.util.Random;

/** Mesmos nomes do SketchwareUtil dos projetos do Sketchware (escrito pelo Criador de Apps IA). */
public class SketchwareUtil {

    public static void showMessage(Context c, String s) {
        Toast.makeText(c, s, Toast.LENGTH_SHORT).show();
    }

    public static void hideKeyboard(Context c) {
        InputMethodManager imm = (InputMethodManager) c.getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.toggleSoftInput(InputMethodManager.HIDE_IMPLICIT_ONLY, 0);
    }

    public static void showKeyboard(Context c) {
        InputMethodManager imm = (InputMethodManager) c.getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0);
    }

    public static boolean isConnected(Context c) {
        ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
        NetworkInfo n = cm == null ? null : cm.getActiveNetworkInfo();
        return n != null && n.isConnected();
    }

    public static String copyFromInputStream(InputStream in) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        try {
            int n;
            while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
            in.close();
        } catch (Exception e) {
        }
        return out.toString();
    }

    public static int getLocationX(View v) {
        int[] p = new int[2];
        v.getLocationInWindow(p);
        return p[0];
    }

    public static int getLocationY(View v) {
        int[] p = new int[2];
        v.getLocationInWindow(p);
        return p[1];
    }

    public static int getRandom(int min, int max) {
        return new Random().nextInt(max - min + 1) + min;
    }

    public static float getDip(Context c, int dp) {
        return dp * c.getResources().getDisplayMetrics().density;
    }

    public static int getDisplayWidthPixels(Context c) {
        return c.getResources().getDisplayMetrics().widthPixels;
    }

    public static int getDisplayHeightPixels(Context c) {
        return c.getResources().getDisplayMetrics().heightPixels;
    }

    public static ArrayList<Double> getCheckedItemPositionsToArray(ListView l) {
        ArrayList<Double> out = new ArrayList<Double>();
        android.util.SparseBooleanArray m = l.getCheckedItemPositions();
        if (m == null) return out;
        for (int i = 0; i < m.size(); i++) if (m.valueAt(i)) out.add((double) m.keyAt(i));
        return out;
    }

    public static void getAllKeysFromMap(Map<String, Object> map, ArrayList<String> out) {
        if (out == null) return;
        out.clear();
        if (map == null || map.size() <= 0) return;
        out.addAll(map.keySet());
    }

    public static void sortListMap(final ArrayList<HashMap<String, Object>> list, final String key, final boolean isNumber, final boolean ascending) {
        Collections.sort(list, new Comparator<HashMap<String, Object>>() {
            @Override public int compare(HashMap<String, Object> a, HashMap<String, Object> b) {
                int r;
                if (isNumber) {
                    double x = Double.parseDouble(String.valueOf(a.get(key)));
                    double y = Double.parseDouble(String.valueOf(b.get(key)));
                    r = Double.compare(x, y);
                } else {
                    r = String.valueOf(a.get(key)).compareTo(String.valueOf(b.get(key)));
                }
                return ascending ? r : -r;
            }
        });
    }

    public static void CropImage(Activity a, String path, int requestCode) {
        try {
            android.content.Intent i = new android.content.Intent("com.android.camera.action.CROP");
            i.setDataAndType(android.net.Uri.fromFile(new java.io.File(path)), "image/*");
            i.putExtra("crop", "true");
            i.putExtra("return-data", false);
            a.startActivityForResult(i, requestCode);
        } catch (Exception e) {
            showMessage(a, "Não deu para recortar a imagem");
        }
    }
}
""";

const fileUtilJava = r"""
package __PKG__;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Environment;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.FileWriter;
import java.util.ArrayList;

/** Mesmos nomes do FileUtil dos projetos do Sketchware (escrito pelo Criador de Apps IA). */
public class FileUtil {

    public static void createNewFile(String path) {
        int i = path.lastIndexOf(File.separator);
        if (i > 0) makeDir(path.substring(0, i));
        File f = new File(path);
        try {
            if (!f.exists()) f.createNewFile();
        } catch (Exception e) {
        }
    }

    public static String readFile(String path) {
        createNewFile(path);
        StringBuilder sb = new StringBuilder();
        FileReader r = null;
        try {
            r = new FileReader(new File(path));
            char[] buf = new char[1024];
            int n;
            while ((n = r.read(buf)) > 0) sb.append(buf, 0, n);
        } catch (Exception e) {
        } finally {
            try { if (r != null) r.close(); } catch (Exception e) { }
        }
        return sb.toString();
    }

    public static void writeFile(String path, String str) {
        createNewFile(path);
        FileWriter w = null;
        try {
            w = new FileWriter(new File(path), false);
            w.write(str);
            w.flush();
        } catch (Exception e) {
        } finally {
            try { if (w != null) w.close(); } catch (Exception e) { }
        }
    }

    public static void copyFile(String from, String to) {
        if (!isExistFile(from)) return;
        createNewFile(to);
        FileInputStream in = null;
        FileOutputStream out = null;
        try {
            in = new FileInputStream(from);
            out = new FileOutputStream(to, false);
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        } catch (Exception e) {
        } finally {
            try { if (in != null) in.close(); } catch (Exception e) { }
            try { if (out != null) out.close(); } catch (Exception e) { }
        }
    }

    public static void copyDir(String from, String to) {
        File[] list = new File(from).listFiles();
        if (list == null) return;
        makeDir(to);
        for (File f : list) {
            String dest = to + File.separator + f.getName();
            if (f.isDirectory()) copyDir(f.getPath(), dest);
            else copyFile(f.getPath(), dest);
        }
    }

    public static void moveFile(String from, String to) {
        copyFile(from, to);
        deleteFile(from);
    }

    public static void deleteFile(String path) {
        File f = new File(path);
        if (!f.exists()) return;
        if (f.isDirectory()) {
            File[] list = f.listFiles();
            if (list != null) for (File x : list) deleteFile(x.getPath());
        }
        f.delete();
    }

    public static boolean isExistFile(String path) {
        return new File(path).exists();
    }

    public static void makeDir(String path) {
        File f = new File(path);
        if (!f.exists()) f.mkdirs();
    }

    public static void listDir(String path, ArrayList<String> list) {
        File[] files = new File(path).listFiles();
        if (files == null || list == null) return;
        list.clear();
        for (File f : files) list.add(f.getAbsolutePath());
    }

    public static boolean isDirectory(String path) {
        return new File(path).isDirectory();
    }

    public static boolean isFile(String path) {
        return new File(path).isFile();
    }

    public static long getFileLength(String path) {
        return new File(path).length();
    }

    public static String getExternalStorageDir() {
        return Environment.getExternalStorageDirectory().getAbsolutePath();
    }

    public static String getPackageDataDir(Context c) {
        return c.getExternalFilesDir(null).getAbsolutePath();
    }

    public static String getPublicDir(String type) {
        return Environment.getExternalStoragePublicDirectory(type).getAbsolutePath();
    }

    public static Bitmap getScaledBitmap(String path, int max) {
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(path, o);
        int s = 1;
        while (o.outWidth / s > max || o.outHeight / s > max) s *= 2;
        o = new BitmapFactory.Options();
        o.inSampleSize = s;
        return BitmapFactory.decodeFile(path, o);
    }

    public static int getJpegRotate(String path) {
        try {
            int r = new android.media.ExifInterface(path).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1);
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_90) return 90;
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_180) return 180;
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_270) return 270;
        } catch (Exception e) {
        }
        return 0;
    }
}
""";

/// Arquivos extras (caminho -> código) para as classes citadas em [sources].
Map<String, String> sketchwareSupportFiles(String pkg, Map<String, Object> files) {
  final pkgPath = pkg.replaceAll('.', '/');
  final sources = files.entries.where((e) => e.key.endsWith('.java')).map((e) => '${e.value}').join('\n');
  final out = <String, String>{};
  for (final (name, code) in [('SketchwareUtil', sketchwareUtilJava), ('FileUtil', fileUtilJava)]) {
    final path = 'src/$pkgPath/$name.java';
    if (files.containsKey(path)) continue;
    if (!RegExp('\\b$name\\.').hasMatch(sources)) continue;
    out[path] = code.trimLeft().replaceFirst('package __PKG__;', 'package $pkg;');
  }
  return out;
}
