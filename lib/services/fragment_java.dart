import '../models/app_project.dart';

/// Ajusta o Java de uma tela para as telas que são Fragment, DialogFragment ou BottomSheet (Sketchware Pro).
///
/// O gerador escreve o mesmo código das Activities (blocos, código colado, ajudantes); aqui o que só existe
/// na Activity passa a usar a tela que está por trás do Fragment (campo `_act`).
class FragmentJava {
  FragmentJava._();

  /// Classe que o Fragment gerado estende.
  static String superClass(ScreenType t) => switch (t) {
        ScreenType.fragment => 'androidx.fragment.app.Fragment',
        ScreenType.dialogFragment => 'androidx.fragment.app.DialogFragment',
        ScreenType.bottomSheet => 'com.google.android.material.bottomsheet.BottomSheetDialogFragment',
        ScreenType.activity => 'androidx.appcompat.app.AppCompatActivity',
      };

  /// Tela que abre um Fragment sozinho ("Ir para outra tela" e Intent apontando para um Fragment).
  static const hostClass = 'CriadorFragmentActivity';
  static const hostExtra = '_fragment';

  static String host(String pkg) => '''
package $pkg;

import android.os.Bundle;
import android.view.MenuItem;
import androidx.fragment.app.DialogFragment;
import androidx.fragment.app.Fragment;
import androidx.fragment.app.FragmentManager;

/** Abre um Fragment do app como se fosse uma tela inteira. */
public class $hostClass extends androidx.appcompat.app.AppCompatActivity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (getSupportActionBar() != null) getSupportActionBar().setDisplayHomeAsUpEnabled(true);
        getSupportFragmentManager().registerFragmentLifecycleCallbacks(new FragmentManager.FragmentLifecycleCallbacks() {
            @Override
            public void onFragmentDestroyed(FragmentManager _m, Fragment _f) {
                if (_f instanceof DialogFragment && !isChangingConfigurations()) finish();
            }
        }, false);
        if (savedInstanceState != null) return; // ao girar o aparelho o Fragment volta sozinho
        String _nome = getIntent().getStringExtra("$hostExtra");
        try {
            Fragment _f = (Fragment) Class.forName(_nome).getDeclaredConstructor().newInstance();
            _f.setArguments(getIntent().getExtras());
            if (_f instanceof DialogFragment) ((DialogFragment) _f).show(getSupportFragmentManager(), _nome);
            else getSupportFragmentManager().beginTransaction().replace(android.R.id.content, _f).commit();
        } catch (Exception e) {
            finish();
        }
    }

    @Override
    public boolean onOptionsItemSelected(MenuItem _item) {
        if (_item.getItemId() == android.R.id.home) {
            finish();
            return true;
        }
        return super.onOptionsItemSelected(_item);
    }
}
''';

  static const _services = {
    'ACCESSIBILITY_SERVICE', 'ACCOUNT_SERVICE', 'ACTIVITY_SERVICE', 'ALARM_SERVICE', 'AUDIO_SERVICE', 'BATTERY_SERVICE', //
    'BLUETOOTH_SERVICE', 'CAMERA_SERVICE', 'CLIPBOARD_SERVICE', 'CONNECTIVITY_SERVICE', 'DEVICE_POLICY_SERVICE', 'DISPLAY_SERVICE',
    'DOWNLOAD_SERVICE', 'INPUT_METHOD_SERVICE', 'INPUT_SERVICE', 'JOB_SCHEDULER_SERVICE', 'KEYGUARD_SERVICE', 'LAUNCHER_APPS_SERVICE',
    'LAYOUT_INFLATER_SERVICE', 'LOCATION_SERVICE', 'MEDIA_PROJECTION_SERVICE', 'NFC_SERVICE', 'NOTIFICATION_SERVICE', 'POWER_SERVICE',
    'PRINT_SERVICE', 'SEARCH_SERVICE', 'SENSOR_SERVICE', 'STORAGE_SERVICE', 'TELECOM_SERVICE', 'TELEPHONY_SERVICE', 'UI_MODE_SERVICE',
    'USB_SERVICE', 'VIBRATOR_SERVICE', 'WALLPAPER_SERVICE', 'WIFI_P2P_SERVICE', 'WIFI_SERVICE', 'WINDOW_SERVICE', 'USAGE_STATS_SERVICE',
    'MODE_PRIVATE', 'MODE_APPEND', 'MODE_MULTI_PROCESS', 'MODE_WORLD_READABLE', 'MODE_WORLD_WRITEABLE', 'BIND_AUTO_CREATE',
  };
  static const _results = {'RESULT_OK', 'RESULT_CANCELED', 'RESULT_FIRST_USER'};

  /// Métodos da Activity que um Fragment não tem: o código continua chamando pelo mesmo nome.
  static const _methods = <String, String>{
    'findViewById': '    private <T extends View> T findViewById(int _id) { return _view.findViewById(_id); }',
    'getApplicationContext': '    private Context getApplicationContext() { return _act.getApplicationContext(); }',
    'getBaseContext': '    private Context getBaseContext() { return _act.getBaseContext(); }',
    'getApplication': '    private Application getApplication() { return _act.getApplication(); }',
    'getApplicationInfo': '    private android.content.pm.ApplicationInfo getApplicationInfo() { return _act.getApplicationInfo(); }',
    'getPackageName': '    private String getPackageName() { return _act.getPackageName(); }',
    'getPackageManager': '    private android.content.pm.PackageManager getPackageManager() { return _act.getPackageManager(); }',
    'getContentResolver': '    private ContentResolver getContentResolver() { return _act.getContentResolver(); }',
    'getSharedPreferences': '    private SharedPreferences getSharedPreferences(String _n, int _m) { return _act.getSharedPreferences(_n, _m); }',
    'getSystemService': '    private Object getSystemService(String _n) { return _act.getSystemService(_n); }\n'
        '    private <T> T getSystemService(Class<T> _c) { return _act.getSystemService(_c); }',
    'getWindow': '    private Window getWindow() { return _act.getWindow(); }',
    'getWindowManager': '    private WindowManager getWindowManager() { return _act.getWindowManager(); }',
    'getCurrentFocus': '    private View getCurrentFocus() { return _act.getCurrentFocus(); }',
    'getIntent': '    private Intent getIntent() { return _act.getIntent(); }',
    'setIntent': '    private void setIntent(Intent _i) { _act.setIntent(_i); }',
    'getAssets': '    private android.content.res.AssetManager getAssets() { return _act.getAssets(); }',
    'getTheme': '    private android.content.res.Resources.Theme getTheme() { return _act.getTheme(); }',
    'getColor': '    private int getColor(int _r) { return androidx.core.content.ContextCompat.getColor(_act, _r); }',
    'getDrawable': '    private android.graphics.drawable.Drawable getDrawable(int _r) { return _act.getDrawable(_r); }',
    'getMainLooper': '    private Looper getMainLooper() { return _act.getMainLooper(); }',
    'getClassLoader': '    private ClassLoader getClassLoader() { return _act.getClassLoader(); }',
    'getComponentName': '    private ComponentName getComponentName() { return _act.getComponentName(); }',
    'getCacheDir': '    private java.io.File getCacheDir() { return _act.getCacheDir(); }',
    'getFilesDir': '    private java.io.File getFilesDir() { return _act.getFilesDir(); }',
    'getExternalCacheDir': '    private java.io.File getExternalCacheDir() { return _act.getExternalCacheDir(); }',
    'getExternalFilesDir': '    private java.io.File getExternalFilesDir(String _t) { return _act.getExternalFilesDir(_t); }',
    'getObbDir': '    private java.io.File getObbDir() { return _act.getObbDir(); }',
    'getDir': '    private java.io.File getDir(String _n, int _m) { return _act.getDir(_n, _m); }',
    'getDatabasePath': '    private java.io.File getDatabasePath(String _n) { return _act.getDatabasePath(_n); }',
    'getFileStreamPath': '    private java.io.File getFileStreamPath(String _n) { return _act.getFileStreamPath(_n); }',
    'openFileInput': '    private java.io.FileInputStream openFileInput(String _n) throws java.io.FileNotFoundException { return _act.openFileInput(_n); }',
    'openFileOutput': '    private java.io.FileOutputStream openFileOutput(String _n, int _m) throws java.io.FileNotFoundException { return _act.openFileOutput(_n, _m); }',
    'deleteFile': '    private boolean deleteFile(String _n) { return _act.deleteFile(_n); }',
    'fileList': '    private String[] fileList() { return _act.fileList(); }',
    'openOrCreateDatabase':
        '    private android.database.sqlite.SQLiteDatabase openOrCreateDatabase(String _n, int _m, android.database.sqlite.SQLiteDatabase.CursorFactory _f) { return _act.openOrCreateDatabase(_n, _m, _f); }',
    'deleteDatabase': '    private boolean deleteDatabase(String _n) { return _act.deleteDatabase(_n); }',
    'runOnUiThread': '    private void runOnUiThread(Runnable _r) { _act.runOnUiThread(_r); }',
    'finishAffinity': '    private void finishAffinity() { _act.finishAffinity(); }',
    'finishAndRemoveTask': '    private void finishAndRemoveTask() { _act.finishAndRemoveTask(); }',
    'recreate': '    private void recreate() { _act.recreate(); }',
    'isFinishing': '    private boolean isFinishing() { return _act.isFinishing(); }',
    'isDestroyed': '    private boolean isDestroyed() { return _act.isDestroyed(); }',
    'isTaskRoot': '    private boolean isTaskRoot() { return _act.isTaskRoot(); }',
    'getTaskId': '    private int getTaskId() { return _act.getTaskId(); }',
    'moveTaskToBack': '    private boolean moveTaskToBack(boolean _b) { return _act.moveTaskToBack(_b); }',
    'setResult': '    private void setResult(int _c) { _act.setResult(_c); }\n'
        '    private void setResult(int _c, Intent _d) { _act.setResult(_c, _d); }',
    'setTitle': '    private void setTitle(CharSequence _t) { _act.setTitle(_t); }\n'
        '    private void setTitle(int _t) { _act.setTitle(_t); }',
    'getTitle': '    private CharSequence getTitle() { return _act.getTitle(); }',
    'setRequestedOrientation': '    private void setRequestedOrientation(int _o) { _act.setRequestedOrientation(_o); }',
    'getRequestedOrientation': '    private int getRequestedOrientation() { return _act.getRequestedOrientation(); }',
    'setVolumeControlStream': '    private void setVolumeControlStream(int _s) { _act.setVolumeControlStream(_s); }',
    'overridePendingTransition': '    private void overridePendingTransition(int _a, int _b) { _act.overridePendingTransition(_a, _b); }',
    'sendBroadcast': '    private void sendBroadcast(Intent _i) { _act.sendBroadcast(_i); }',
    'registerReceiver': '    private Intent registerReceiver(BroadcastReceiver _r, IntentFilter _f) {\n'
        '        return androidx.core.content.ContextCompat.registerReceiver(_act, _r, _f, androidx.core.content.ContextCompat.RECEIVER_EXPORTED);\n'
        '    }',
    'unregisterReceiver': '    private void unregisterReceiver(BroadcastReceiver _r) { _act.unregisterReceiver(_r); }',
    'startService': '    private ComponentName startService(Intent _i) { return _act.startService(_i); }',
    'startForegroundService': '    private ComponentName startForegroundService(Intent _i) { return _act.startForegroundService(_i); }',
    'stopService': '    private boolean stopService(Intent _i) { return _act.stopService(_i); }',
    'bindService': '    private boolean bindService(Intent _i, ServiceConnection _c, int _f) { return _act.bindService(_i, _c, _f); }',
    'unbindService': '    private void unbindService(ServiceConnection _c) { _act.unbindService(_c); }',
    'checkSelfPermission': '    private int checkSelfPermission(String _p) { return androidx.core.content.ContextCompat.checkSelfPermission(_act, _p); }',
    'grantUriPermission': '    private void grantUriPermission(String _p, Uri _u, int _f) { _act.grantUriPermission(_p, _u, _f); }',
    'getMenuInflater': '    private MenuInflater getMenuInflater() { return _act.getMenuInflater(); }',
    'invalidateOptionsMenu': '    private void invalidateOptionsMenu() { _act.invalidateOptionsMenu(); }',
    'getSupportFragmentManager':
        '    private androidx.fragment.app.FragmentManager getSupportFragmentManager() { return _act.getSupportFragmentManager(); }',
    'getActionBar': '    private ActionBar getActionBar() { return _act.getActionBar(); }',
    'getSupportActionBar': '    private androidx.appcompat.app.ActionBar getSupportActionBar() {\n'
        '        return _act instanceof androidx.appcompat.app.AppCompatActivity ? ((androidx.appcompat.app.AppCompatActivity) _act).getSupportActionBar() : null;\n'
        '    }',
  };

  /// Métodos que mudam numa janela: fechar a "tela" fecha só a janela.
  static Map<String, String> _closing(ScreenType t) => t.isDialog
      ? const {
          'finish': '    private void finish() { dismissAllowingStateLoss(); }',
          'onBackPressed': '    private void onBackPressed() { dismissAllowingStateLoss(); }',
        }
      : const {
          'finish': '    private void finish() { _act.finish(); }',
          'onBackPressed': '    private void onBackPressed() { _act.onBackPressed(); }',
        };

  /// Termina a classe do Fragment [cls]: `this` como contexto, constantes do Context e métodos da Activity.
  static String finish(String code, String cls, ScreenType type) {
    code = _rewrite(code, cls);
    final add = StringBuffer();
    for (final e in {..._methods, ..._closing(type)}.entries) {
      if (type.isDialog && e.key == 'getTheme') continue; // o DialogFragment tem o dele
      final used = RegExp('(?:(?<![\\w.])|\\bthis\\.)${e.key}\\s*\\(').hasMatch(code);
      if (used && !_declares(code, e.key)) add.writeln('${e.value}\n');
    }
    if (add.isEmpty) return code;
    final end = code.lastIndexOf('}');
    return '${code.substring(0, end)}\n$add${code.substring(end)}';
  }

  static bool _declares(String code, String method) =>
      RegExp('(?:public|private|protected)\\s+[\\w<>.\\[\\], ]+\\s$method\\s*\\(').hasMatch(code);

  static final _ident = RegExp(r'[A-Za-z_$][\w$]*');
  static final _classHead = RegExp(r'\b(?:class|interface|enum)\s+\w+[^;{}()]*$');
  static final _anonymous = RegExp(r'\bnew\s+[\w.$<>?,\s\[\]]+$');

  /// Anda pelo código (pulando textos e comentários) sabendo em que classe está: `this` dentro de um
  /// listener é o listener; no corpo da tela é a tela.
  static String _rewrite(String code, String cls) {
    final out = StringBuffer();
    final braces = <bool>[]; // cada chave aberta: é o corpo de uma classe?
    final parens = <int>[];
    var depth = 0, lastOpen = -1, statement = 0;
    var prev = '';
    String next(int i) {
      while (i < code.length && code[i].trim().isEmpty) {
        i++;
      }
      return i < code.length ? code[i] : '';
    }

    var i = 0;
    while (i < code.length) {
      final ch = code[i];
      if (ch == '/' && i + 1 < code.length && (code[i + 1] == '/' || code[i + 1] == '*')) {
        final line = code[i + 1] == '/';
        var end = line ? code.indexOf('\n', i) : code.indexOf('*/', i + 2);
        end = end < 0 ? code.length : (line ? end : end + 2);
        out.write(code.substring(i, end));
        i = end;
        continue;
      }
      if (ch == '"' || ch == "'") {
        var j = i + 1;
        while (j < code.length && code[j] != ch && code[j] != '\n') {
          j += code[j] == r'\' ? 2 : 1;
        }
        j = j + 1 > code.length ? code.length : j + 1;
        out.write(code.substring(i, j));
        prev = ch;
        i = j;
        continue;
      }
      final m = _ident.matchAsPrefix(code, i);
      if (m != null) {
        final w = m.group(0)!;
        var end = m.end;
        var put = w;
        if (prev != '.') {
          if (w == cls) {
            final self = RegExp(r'\s*\.\s*this\b').matchAsPrefix(code, end);
            if (self != null && next(self.end) != '.') {
              put = '_act';
              end = self.end;
            }
          } else if (code.startsWith('/*self*/', end)) {
            end += '/*self*/'.length; // o próprio Fragment
          } else if (w == 'this' && depth == 1 && next(end) != '.' && next(end) != '(') {
            put = '_act';
          } else if (next(end) != '.' && next(end) != '(' && _services.contains(w)) {
            put = 'Context.$w';
          } else if (_results.contains(w)) {
            put = 'Activity.$w';
          }
        }
        out.write(put);
        prev = 'a';
        i = end;
        continue;
      }
      switch (ch) {
        case '(':
          parens.add(i);
        case ')':
          if (parens.isNotEmpty) lastOpen = parens.removeLast();
        case '{':
          final body = prev == ')' && lastOpen >= 0
              ? _anonymous.hasMatch(code.substring(lastOpen > 300 ? lastOpen - 300 : 0, lastOpen))
              : _classHead.hasMatch(code.substring(statement, i));
          braces.add(body);
          if (body) depth++;
          statement = i + 1;
        case '}':
          if (braces.isNotEmpty && braces.removeLast()) depth--;
          statement = i + 1;
        case ';':
          statement = i + 1;
      }
      out.write(ch);
      if (ch.trim().isNotEmpty) prev = ch;
      i++;
    }
    return out.toString();
  }
}
