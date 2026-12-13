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

    public static int TOP = 1;
    public static int CENTER = 2;
    public static int BOTTOM = 3;

    // CustomToast do Sketchware Pro; no Android 11+ o Toast não deixa mudar o visual, aí mostra o texto simples
    public static void CustomToast(Context c, String msg, int textColor, double textSize, int bgColor, double radius, int gravity) {
        CustomToastWithIcon(c, msg, textColor, textSize, bgColor, radius, gravity, 0);
    }

    public static void CustomToastWithIcon(Context c, String msg, int textColor, double textSize, int bgColor, double radius, int gravity, int icon) {
        Toast t = Toast.makeText(c, msg, Toast.LENGTH_SHORT);
        View v = t.getView();
        android.widget.TextView tv = v == null ? null : (android.widget.TextView) v.findViewById(android.R.id.message);
        if (tv != null) {
            tv.setTextSize((float) textSize);
            tv.setTextColor(textColor);
            tv.setGravity(android.view.Gravity.CENTER);
            if (icon != 0) {
                tv.setCompoundDrawablesWithIntrinsicBounds(icon, 0, 0, 0);
                tv.setCompoundDrawablePadding(10);
            }
            android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
            g.setColor(bgColor);
            g.setCornerRadius((float) radius);
            v.setBackground(g);
            v.setPadding(15, 10, 15, 10);
            v.setElevation(10);
        }
        if (gravity == 1) t.setGravity(android.view.Gravity.TOP, 0, 150);
        else if (gravity == 2) t.setGravity(android.view.Gravity.CENTER, 0, 0);
        else if (gravity == 3) t.setGravity(android.view.Gravity.BOTTOM, 0, 150);
        t.show();
    }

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

import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.Context;
import android.database.Cursor;
import android.graphics.*;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.DocumentsContract;
import android.provider.MediaStore;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.FileWriter;
import java.net.URLDecoder;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;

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

    // ---- do FileUtil do Sketchware Pro (GPL-3.0): imagens, foto da câmera e caminho de Uri ----

    private static void saveBitmap(Bitmap bitmap, String destPath) {
        createNewFile(destPath);
        try (FileOutputStream out = new FileOutputStream(new File(destPath))) {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out);
        } catch (Exception e) {
            e.printStackTrace();
        }
    }


    public static int calculateInSampleSize(BitmapFactory.Options options, int reqWidth, int reqHeight) {
        final int width = options.outWidth;
        final int height = options.outHeight;
        int inSampleSize = 1;

        if (height > reqHeight || width > reqWidth) {
            final int halfHeight = height / 2;
            final int halfWidth = width / 2;

            while ((halfHeight / inSampleSize) >= reqHeight && (halfWidth / inSampleSize) >= reqWidth) {
                inSampleSize *= 2;
            }
        }

        return inSampleSize;
    }


    public static Bitmap decodeSampleBitmapFromPath(String path, int reqWidth, int reqHeight) {
        final BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(path, options);

        options.inSampleSize = calculateInSampleSize(options, reqWidth, reqHeight);

        options.inJustDecodeBounds = false;
        return BitmapFactory.decodeFile(path, options);
    }


    public static File createNewPictureFile(Context context) {
        SimpleDateFormat date = new SimpleDateFormat("yyyyMMdd_HHmmss");
        String fileName = date.format(new Date()) + ".jpg";
        return new File(context.getExternalFilesDir(Environment.DIRECTORY_DCIM).getAbsolutePath() + File.separator + fileName);
    }


    public static String convertUriToFilePath(final Context context, final Uri uri) {
        String path = null;
        if (DocumentsContract.isDocumentUri(context, uri)) {
            if (isExternalStorageDocument(uri)) {
                final String docId = DocumentsContract.getDocumentId(uri);
                final String[] split = docId.split(":");
                final String type = split[0];

                if ("primary".equalsIgnoreCase(type)) {
                    path = Environment.getExternalStorageDirectory() + "/" + split[1];
                }
            } else if (isDownloadsDocument(uri)) {
                final String docId = DocumentsContract.getDocumentId(uri);
                final String[] split = docId.split(":");
                final String type = split[0];

                if ("raw".equalsIgnoreCase(type)) {
                    return split[1];
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && "msf".equalsIgnoreCase(type)) {
                    final String selection = "_id=?";
                    final String[] selectionArgs = new String[]{
                            split[1]
                    };

                    path = getDataColumn(context, MediaStore.Downloads.EXTERNAL_CONTENT_URI, selection, selectionArgs);
                } else {

                    final Uri contentUri = ContentUris
                            .withAppendedId(Uri.parse("content://downloads/public_downloads"), Long.valueOf(docId));

                    path = getDataColumn(context, contentUri, null, null);
                }
            } else if (isMediaDocument(uri)) {
                final String docId = DocumentsContract.getDocumentId(uri);
                final String[] split = docId.split(":");
                final String type = split[0];

                Uri contentUri = null;
                if ("image".equals(type)) {
                    contentUri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI;
                } else if ("video".equals(type)) {
                    contentUri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI;
                } else if ("audio".equals(type)) {
                    contentUri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI;
                }

                final String selection = "_id=?";
                final String[] selectionArgs = new String[]{
                        split[1]
                };

                path = getDataColumn(context, contentUri, selection, selectionArgs);
            }
        } else if (ContentResolver.SCHEME_CONTENT.equalsIgnoreCase(uri.getScheme())) {
            path = getDataColumn(context, uri, null, null);
        } else if (ContentResolver.SCHEME_FILE.equalsIgnoreCase(uri.getScheme())) {
            path = uri.getPath();
        }

        if (path != null) {
            try {
                return URLDecoder.decode(path, "UTF-8");
            } catch(Exception e) {
                return null;
            }
        }
        return null;
    }


    private static String getDataColumn(Context context, Uri uri, String selection, String[] selectionArgs) {
        final String column = MediaStore.Images.Media.DATA;
        final String[] projection = {
                column
        };

        try (Cursor cursor = context.getContentResolver().query(uri, projection, selection, selectionArgs, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                final int column_index = cursor.getColumnIndexOrThrow(column);
                return cursor.getString(column_index);
            }
        } catch (Exception e) {

        }
        return null;
    }



    private static boolean isExternalStorageDocument(Uri uri) {
        return "com.android.externalstorage.documents".equals(uri.getAuthority());
    }


    private static boolean isDownloadsDocument(Uri uri) {
        return "com.android.providers.downloads.documents".equals(uri.getAuthority());
    }


    private static boolean isMediaDocument(Uri uri) {
        return "com.android.providers.media.documents".equals(uri.getAuthority());
    }


    public static void resizeBitmapFileRetainRatio(String fromPath, String destPath, int max) {
        if (!isExistFile(fromPath)) return;
        Bitmap bitmap = getScaledBitmap(fromPath, max);
        saveBitmap(bitmap, destPath);
    }


    public static void resizeBitmapFileToSquare(String fromPath, String destPath, int max) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Bitmap bitmap = Bitmap.createScaledBitmap(src, max, max, true);
        saveBitmap(bitmap, destPath);
    }


    public static void resizeBitmapFileToCircle(String fromPath, String destPath) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Bitmap bitmap = Bitmap.createBitmap(src.getWidth(),
                src.getHeight(), Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(bitmap);

        final int color = 0xff424242;
        final Paint paint = new Paint();
        final Rect rect = new Rect(0, 0, src.getWidth(), src.getHeight());

        paint.setAntiAlias(true);
        canvas.drawARGB(0, 0, 0, 0);
        paint.setColor(color);
        canvas.drawCircle(src.getWidth() / 2, src.getHeight() / 2,
                src.getWidth() / 2, paint);
        paint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.SRC_IN));
        canvas.drawBitmap(src, rect, rect, paint);

        saveBitmap(bitmap, destPath);
    }


    public static void resizeBitmapFileWithRoundedBorder(String fromPath, String destPath, int pixels) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Bitmap bitmap = Bitmap.createBitmap(src.getWidth(), src
                .getHeight(), Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(bitmap);

        final int color = 0xff424242;
        final Paint paint = new Paint();
        final Rect rect = new Rect(0, 0, src.getWidth(), src.getHeight());
        final RectF rectF = new RectF(rect);
        final float roundPx = pixels;

        paint.setAntiAlias(true);
        canvas.drawARGB(0, 0, 0, 0);
        paint.setColor(color);
        canvas.drawRoundRect(rectF, roundPx, roundPx, paint);

        paint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.SRC_IN));
        canvas.drawBitmap(src, rect, rect, paint);

        saveBitmap(bitmap, destPath);
    }


    public static void cropBitmapFileFromCenter(String fromPath, String destPath, int w, int h) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);

        int width = src.getWidth();
        int height = src.getHeight();

        if (width < w && height < h) return;

        int x = 0;
        int y = 0;

        if (width > w) x = (width - w) / 2;

        if (height > h) y = (height - h) / 2;

        int cw = w;
        int ch = h;

        if (w > width) cw = width;

        if (h > height) ch = height;

        Bitmap bitmap = Bitmap.createBitmap(src, x, y, cw, ch);
        saveBitmap(bitmap, destPath);
    }


    public static void rotateBitmapFile(String fromPath, String destPath, float angle) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Matrix matrix = new Matrix();
        matrix.postRotate(angle);
        Bitmap bitmap = Bitmap.createBitmap(src, 0, 0, src.getWidth(), src.getHeight(), matrix, true);
        saveBitmap(bitmap, destPath);
    }


    public static void scaleBitmapFile(String fromPath, String destPath, float x, float y) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Matrix matrix = new Matrix();
        matrix.postScale(x, y);

        int w = src.getWidth();
        int h = src.getHeight();

        Bitmap bitmap = Bitmap.createBitmap(src, 0, 0, w, h, matrix, true);
        saveBitmap(bitmap, destPath);
    }


    public static void skewBitmapFile(String fromPath, String destPath, float x, float y) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Matrix matrix = new Matrix();
        matrix.postSkew(x, y);

        int w = src.getWidth();
        int h = src.getHeight();

        Bitmap bitmap = Bitmap.createBitmap(src, 0, 0, w, h, matrix, true);
        saveBitmap(bitmap, destPath);
    }


    public static void setBitmapFileColorFilter(String fromPath, String destPath, int color) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        Bitmap bitmap = Bitmap.createBitmap(src, 0, 0,
                src.getWidth() - 1, src.getHeight() - 1).copy(Bitmap.Config.ARGB_8888, true);
        Paint p = new Paint();
        ColorFilter filter = new LightingColorFilter(color, 1);
        p.setColorFilter(filter);
        Canvas canvas = new Canvas(bitmap);
        canvas.drawBitmap(bitmap, 0, 0, p);
        saveBitmap(bitmap, destPath);
    }


    public static void setBitmapFileBrightness(String fromPath, String destPath, float brightness) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        ColorMatrix cm = new ColorMatrix(new float[]
                {
                        1, 0, 0, 0, brightness,
                        0, 1, 0, 0, brightness,
                        0, 0, 1, 0, brightness,
                        0, 0, 0, 1, 0
                });

        Bitmap bitmap = Bitmap.createBitmap(src.getWidth(), src.getHeight(), src.getConfig());
        Canvas canvas = new Canvas(bitmap);
        Paint paint = new Paint();
        paint.setColorFilter(new ColorMatrixColorFilter(cm));
        canvas.drawBitmap(src, 0, 0, paint);
        saveBitmap(bitmap, destPath);
    }


    public static void setBitmapFileContrast(String fromPath, String destPath, float contrast) {
        if (!isExistFile(fromPath)) return;
        Bitmap src = BitmapFactory.decodeFile(fromPath);
        ColorMatrix cm = new ColorMatrix(new float[]
                {
                        contrast, 0, 0, 0, 0,
                        0, contrast, 0, 0, 0,
                        0, 0, contrast, 0, 0,
                        0, 0, 0, 1, 0
                });

        Bitmap bitmap = Bitmap.createBitmap(src.getWidth(), src.getHeight(), src.getConfig());
        Canvas canvas = new Canvas(bitmap);
        Paint paint = new Paint();
        paint.setColorFilter(new ColorMatrixColorFilter(cm));
        canvas.drawBitmap(src, 0, 0, paint);

        saveBitmap(bitmap, destPath);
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
