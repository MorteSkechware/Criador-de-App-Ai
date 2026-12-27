import 'androidx_attrs.dart';
import 'bluetooth_lite.dart';
import 'button_look_res.dart';
import 'draw_pad_lite.dart';
import 'motion_java.dart';
import 'floating_menu_lite.dart';
import 'fragment_java.dart';
import 'glide_lite.dart';
import 'pattern_lock_lite.dart';
import 'theme_palette.dart';
import 'firebase_lite.dart';
import 'gson_lite.dart';
import 'java_draft.dart';
import 'dart:convert';
import 'dart:math' show max, min, sqrt;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img show arial48;
import 'package:xml/xml.dart';

import '../models/app_project.dart';
import 'sketchware_support.dart';
import 'crash_screen.dart';
import '../models/blocks.dart';
import 'block_java.dart';

/// Extensão de um som pelo conteúdo (o Android descobre o formato sozinho; serve para o nome em res/raw).
String soundExt(Uint8List b) {
  bool at(int i, String sig) {
    if (b.length < i + sig.length) return false;
    for (var k = 0; k < sig.length; k++) {
      if (b[i + k] != sig.codeUnitAt(k)) return false;
    }
    return true;
  }

  if (at(0, 'OggS')) return 'ogg';
  if (at(0, 'RIFF')) return 'wav';
  if (at(4, 'ftyp')) return 'm4a';
  if (at(0, 'fLaC')) return 'flac';
  if (at(0, 'MThd')) return 'mid';
  return 'mp3';
}

/// Gera o projeto Android nativo (Java + XML) de um AppProject.
/// Só usa o android.jar (sem bibliotecas extras), para compilar rápido no celular.
class CodeGen {
  /// Ids de teste do Google (AdMob), usados até você pôr os seus no Gerenciador de bibliotecas.
  static const testAdmobAppId = 'ca-app-pub-3940256099942544~3347511713';
  static const testAdmobBanner = 'ca-app-pub-3940256099942544/6300978111';

  CodeGen._();

  static const minSdk = 21;
  static const targetSdk = 28;

  // ---------------------------------------------------------------------------
  // Projeto
  // ---------------------------------------------------------------------------
  /// O app usa Firebase (gera o FirebaseLite.java junto).
  static bool usesFirebase(AppProject p) => _JavaScreen.usesFirebase(p);

  static Map<String, Object> generate(AppProject p) {
    p.link();
    final files = <String, Object>{
      'AndroidManifest.xml': manifest(p),
      'res/values/strings.xml':
          '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <string name="app_name">${xmlText(p.name)}</string>\n</resources>\n',
      'res/values/styles.xml': styles(p),
      if (p.followSystemTheme) 'res/values-night/styles.xml': styles(p, night: true),
      // cores do papel de parede: só do Android 12 (API 31) em diante; antes vale a paleta do app
      if (p.dynamicOn) 'res/values-v31/styles.xml': styles(p, dynamic: true),
      if (p.dynamicOn && p.followSystemTheme) 'res/values-night-v31/styles.xml': styles(p, night: true, dynamic: true),
      for (final e in ButtonLookRes.files(p).entries) 'res/${e.key}': e.value,
      'res/mipmap-xxhdpi/ic_launcher.png': appIcon(p),
    };
    for (final e in p.images.entries) {
      try {
        final bytes = base64Decode(e.value);
        final ext = imageExt(bytes);
        if (bytes.length > 8 && drawableName(e.key).isNotEmpty) files['res/${ext == 'xml' ? 'drawable' : 'drawable-nodpi'}/${e.key}.$ext'] = bytes;
      } catch (_) {}
    }
    for (final e in p.sounds.entries) {
      try {
        final bytes = base64Decode(e.value);
        if (bytes.length > 8 && AppProject.validImage.hasMatch(e.key)) files['res/raw/${e.key}.${soundExt(bytes)}'] = bytes;
      } catch (_) {}
    }
    final pkgPath = p.packageName.replaceAll('.', '/');
    for (final s in p.screens) {
      files['res/layout/${s.name}.xml'] = layout(p, s);
      var java = activity(p, s);
      // Gson dos projetos do Sketchware: entra a versão simplificada do Criador
      if (usesGson(java) && !java.contains('import com.google.gson.Gson;')) {
        java = java.replaceFirstMapped(RegExp(r'^package [\w.]+;\n', multiLine: true), (m) => '${m[0]}\n$gsonImports');
      }
      files['src/$pkgPath/${s.activity}.java'] = java;
      if (usesGson(java)) files.addAll(gsonLiteFiles);
    }
    if (_JavaScreen.usesFirebase(p)) {
      files['src/$pkgPath/FirebaseLite.java'] = firebaseLiteJava.replaceFirst('package PKG;', 'package ${p.packageName};');
    }
    if (p.screens.any((s) => s.vars.any((v) => v.kind == VarKind.floatingMenu))) {
      files['src/$pkgPath/FloatingMenu.java'] = floatingMenuJava.replaceFirst('package PKG;', 'package ${p.packageName};');
    }
    if (p.screens.any((s) => s.vars.any((v) => v.kind == VarKind.bluetooth))) {
      files['src/$pkgPath/BluetoothConnect.java'] = bluetoothConnectJava.replaceFirst('package PKG;', 'package ${p.packageName};');
    }
    if (usesFragmentHost(p)) files['src/$pkgPath/${FragmentJava.hostClass}.java'] = FragmentJava.host(p.packageName);
    for (final v in p.customViews) {
      if (p.screen(v.name) == null) files['res/layout/${v.name}.xml'] = layout(p, v, item: true);
    }
    // PatternLockView e WaveSideBar do Pro: classes escritas pelo Criador (sem biblioteca)
    final usedTypes = {for (final s in [...p.screens, ...p.customViews]) for (final c in s.all) c.type};
    if (usedTypes.contains(CompType.patternLock)) {
      files['src/criador/widget/PatternLockView.java'] = patternLockJava;
      files['src/criador/widget/PatternLockViewListener.java'] = patternLockListenerJava;
      files['src/criador/widget/PatternLockUtils.java'] = patternLockUtilsJava;
    }
    if (usedTypes.contains(CompType.drawPad)) files['src/$pkgPath/DesenhoView.java'] = drawPadSource(p.packageName, javaTexts(p));
    if (usedTypes.contains(CompType.waveSideBar)) files['src/criador/widget/WaveSideBar.java'] = waveSideBarJava;
    for (final e in p.fonts.entries) {
      try {
        final bytes = base64Decode(e.value);
        if (bytes.length > 8 && AppProject.validFont.hasMatch(e.key)) files['assets/fonts/${e.key}.ttf'] = bytes;
      } catch (_) {}
    }
    for (final e in p.assets.entries) {
      try {
        if (AppProject.validAsset.hasMatch(e.key) && !e.key.contains('..')) files['assets/${e.key}'] = base64Decode(e.value);
      } catch (_) {}
    }
    // bibliotecas nativas (.so): o compilador do aparelho põe em lib/<abi>/ no APK
    for (final e in p.nativeLibs.entries) {
      try {
        if (AppProject.validNativeLib.hasMatch(e.key)) files['jniLibs/${e.key}'] = base64Decode(e.value);
      } catch (_) {}
    }
    for (final e in {...p.javaFiles, ...MotionJava.files(p)}.entries) {
      if (!AppProject.validJavaFile.hasMatch(e.key)) continue;
      final (path, code) = javaFile(p, e.key, e.value);
      files[path] = code;
    }
    for (final e in p.kotlinFiles.entries) {
      if (!AppProject.validKotlinFile.hasMatch(e.key)) continue;
      final (path, code) = kotlinFile(p, e.key, e.value);
      files[path] = code;
    }
    if (usesGlideLite(files)) files['src/$pkgPath/Glide.java'] = glideLiteJava.replaceFirst('package PKG;', 'package ${p.packageName};');
    files.addAll(sketchwareSupportFiles(p.packageName, files));
    files.addAll(crashScreenFiles(p));
    // valores que o projeto já define em res/values (ex.: AppTheme, colorPrimary) valem no lugar dos gerados,
    // como no Sketchware Pro; o resto das cores padrão do Sketchware é gerado para os estilos do projeto acharem
    final own = projectValueNames(p);
    if (own.contains('AppTheme')) {
      files
        ..remove('res/values/styles.xml')
        ..remove('res/values-night/styles.xml')
        ..remove('res/values-v31/styles.xml')
        ..remove('res/values-night-v31/styles.xml');
    }
    if (own.contains('app_name')) files['res/values/strings.xml'] = '<?xml version="1.0" encoding="utf-8"?>\n<resources/>\n';
    if (p.resFiles.isNotEmpty) {
      final std = {
        'colorPrimary': p.color,
        'colorPrimaryDark': darken(p.color),
        'colorAccent': p.color,
        'colorControlHighlight': 0x40000000 | (p.color & 0xFFFFFF),
        'colorControlNormal': p.color,
      }..removeWhere((k, _) => own.contains(k));
      files['res/values/colors.xml'] = '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
          '${std.entries.map((e) => '    <color name="${e.key}">${hex(e.value)}</color>\n').join()}</resources>\n';
      // fontes citadas como @font/nome nos recursos também vão para res/font
      final xmls = p.resFiles.values.join('\n');
      for (final e in p.fonts.entries) {
        if (!AppProject.validFont.hasMatch(e.key) || !xmls.contains('@font/${e.key}')) continue;
        try {
          files['res/font/${e.key}.ttf'] = base64Decode(e.value);
        } catch (_) {}
      }
    }
    for (final e in p.resFiles.entries) {
      if (!AppProject.validResFile.hasMatch(e.key)) continue;
      var path = 'res/${e.key}';
      // ícone adaptativo só existe a partir do Android 8 (API 26): vai para a pasta -v26
      if (e.value.contains('<adaptive-icon') && !RegExp(r'^[a-z]+(-[a-z0-9]+)*-v(2[6-9]|[3-9][0-9])/').hasMatch(e.key)) {
        final slash = e.key.indexOf('/');
        path = 'res/${e.key.substring(0, slash)}-v26${e.key.substring(slash)}';
      }
      // o que o app já gera não é trocado (a tela é dona do layout; strings/styles são do app)
      if (files.containsKey(path)) {
        if (e.key.startsWith('layout')) continue;
        path = path.replaceFirst(RegExp(r'\.xml$'), '_projeto.xml');
      }
      files[path] = _mipmapRefs(e.value, files);
    }
    return files;
  }

  /// "@mipmap/x" de um recurso do projeto quando as imagens mipmap do Sketchware viraram imagens do projeto
  /// (res/drawable…): aponta para "@drawable/x", senão o aapt2 para com "resource mipmap/x not found".
  static String _mipmapRefs(String xml, Map<String, Object> files) {
    if (!xml.contains('@mipmap/')) return xml;
    bool has(String dir, String n) => files.keys.any((k) => k.startsWith('res/$dir') && k.substring(k.lastIndexOf('/') + 1).split('.').first == n);
    return xml.replaceAllMapped(RegExp(r'@mipmap/([a-z0-9_]+)'), (m) => !has('mipmap', m[1]!) && has('drawable', m[1]!) ? '@drawable/${m[1]}' : m[0]!);
  }

  /// Nomes definidos nos arquivos res/values/*.xml do projeto (sem qualificador).
  static Set<String> projectValueNames(AppProject p) => {
        for (final e in p.resFiles.entries)
          if (e.key.startsWith('values/'))
            for (final m in RegExp(r'<(?:style|color|string|dimen|bool|integer|declare-styleable|array|string-array|integer-array)\s+name="([^"]+)"').allMatches(e.value))
              m.group(1)!,
      };

  /// Imports extras válidos da tela (sem androidx/Material quando o app não leva essas bibliotecas).
  static List<String> extraImports(AppProject p, AppScreen s) => [
        for (final i in s.imports.toSet())
          if (AppScreen.validImport.hasMatch(i) && (usesAndroidx(p) || !RegExp(r'^(androidx|com\.google\.android\.material)\.').hasMatch(i))) i,
      ];

  /// Classe Kotlin extra: caminho pelo "package" (sem ele, o pacote do app).
  static (String, String) kotlinFile(AppProject p, String name, String code) {
    final m = RegExp(r'^\s*package\s+([A-Za-z_][\w.]*)', multiLine: true).firstMatch(code);
    return ('src/${(m?[1] ?? p.packageName).replaceAll('.', '/')}/$name', m == null ? 'package ${p.packageName}\n\n$code' : code);
  }

  static final _pkgDecl = RegExp(r'^\s*package\s+([A-Za-z_][\w.]*)\s*;', multiLine: true);

  /// Classe Java extra: caminho em src/ pelo "package" declarado (sem ele, o pacote do app).
  static (String, String) javaFile(AppProject p, String name, String code) {
    final m = _pkgDecl.firstMatch(code);
    final pkg = m?.group(1) ?? p.packageName;
    final body = m == null ? 'package ${p.packageName};\n\n$code' : code;
    return ('src/${pkg.replaceAll('.', '/')}/$name', body);
  }

  static bool _usesOps(Block b, Set<String> ops) =>
      ops.contains(b.op) ||
      b.params.any((x) => x is Block && _usesOps(x, ops)) ||
      [...b.sub1, ...b.sub2].any((a) => a.block != null && _usesOps(a.block!, ops));

  static Iterable<AppAction> _all(List<AppAction> l) sync* {
    for (final a in l) {
      yield a;
      yield* _all(a.then);
      yield* _all(a.otherwise);
      // bloco desativado no conserto: o original guardado dentro não conta (nem gera código)
      if (a.block != null && a.block!.op != 'javaOff') yield* _allBlock(a.block!);
    }
  }

  static Iterable<AppAction> _allBlock(Block b) sync* {
    yield* _all(b.sub1);
    yield* _all(b.sub2);
  }

  static Iterable<AppAction> actionsOf(AppScreen s) sync* {
    yield* _all(s.onOpen);
    yield* _all(s.onFab);
    for (final c in s.all) {
      for (final l in c.events.values) {
        yield* _all(l);
      }
    }
    for (final v in s.vars) {
      for (final l in v.events.values) {
        yield* _all(l);
      }
    }
    for (final f in s.funcs) {
      yield* _all(f.actions);
    }
  }

  /// Argumentos de um More Block: nome -> variável Java, e tipos.
  /// Nomes dos parâmetros de um evento de componente (position, charSeq…).
  /// Argumentos do evento e como cada um se chama no Java gerado (ex.: position → _pos).
  static Map<String, String> eventJavaArgs(EventType e) => _JavaScreen.argsOf(e);

  static Set<String> eventArgs(EventType e) => {for (final n in _JavaScreen.argsOf(e).keys) if (!n.startsWith('@')) n};

  static (Map<String, String>, Map<String, String>) funcArgs(ScreenFunc f) => (
        {for (final (_, n) in f.params) n: '_$n'},
        {for (final (k, n) in f.params) n: ScreenFunc.argType(k)},
      );

  static String manifest(AppProject p) {
    final perms = <String>{};
    if (p.customBlocks.any((c) => c.java.contains('java.net.') || c.java.contains('_internet('))) perms.add('android.permission.INTERNET');
    for (final s in p.screens) {
      if (s.all.any((c) => c.type == CompType.web) || actionsOf(s).any((a) => a.type == ActionType.webLoad)) {
        perms.add('android.permission.INTERNET');
      }
      if (actionsOf(s).any((a) => a.type == ActionType.vibrate)) perms.add('android.permission.VIBRATE');
      if (s.vars.any((v) => v.kind == VarKind.vibrator)) perms.add('android.permission.VIBRATE');
      if (s.vars.any((v) => v.kind == VarKind.requestNetwork || v.kind.isFirebase)) {
        perms.add('android.permission.INTERNET');
      }
      if (s.vars.any((v) => v.kind == VarKind.speechToText)) perms.add('android.permission.RECORD_AUDIO');
      if (s.vars.any((v) => v.kind == VarKind.floatingMenu && v.overApps)) perms.add('android.permission.SYSTEM_ALERT_WINDOW');
      if (s.vars.any((v) => v.kind == VarKind.bluetooth)) {
        perms.addAll(const ['android.permission.BLUETOOTH', 'android.permission.BLUETOOTH_ADMIN', 'android.permission.BLUETOOTH_CONNECT', 'android.permission.BLUETOOTH_SCAN']);
      }
      if (s.vars.any((v) => v.kind == VarKind.locationManager)) {
        perms.addAll(const ['android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION']);
      }
      if (actionsOf(s).any((a) => (a.type == ActionType.java && a.code.contains('http')) || const {'httpRequest', 'setImageUrl'}.contains(a.block?.op))) {
        perms.add('android.permission.INTERNET');
      }
    }
    // blocos "Permission Command Block" do Sketchware Pro
    for (final s in p.screens) {
      for (final b in actionsOf(s).map((a) => a.block).whereType<Block>()) {
        if (b.op == 'addPermission') perms.add(BlockJava.fullPermission(b.params.firstOrNull) ?? '');
      }
    }
    for (final s in p.screens) {
      for (final b in actionsOf(s).map((a) => a.block).whereType<Block>()) {
        if (b.op == 'removePermission') perms.remove(BlockJava.fullPermission(b.params.firstOrNull));
      }
    }
    perms.addAll(permissionsFromCode(p));
    // componentes da paleta Library/Google que usam a internet
    if ([...p.screens, ...p.customViews].any((s) => s.all.any((c) => const {CompType.adView, CompType.mapView, CompType.signIn, CompType.youtube}.contains(c.type) ||
        (c.type == CompType.lottie && c.text.trim().startsWith('http'))))) {
      perms.add('android.permission.INTERNET');
    }
    if (p.screens.any((s) => s.all.any((c) => c.type == CompType.adView))) perms.add('android.permission.ACCESS_NETWORK_STATE');
    perms.remove('');
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="utf-8"?>')
      ..writeln('<manifest xmlns:android="http://schemas.android.com/apk/res/android"')
      ..writeln('    package="${p.packageName}">');
    perms.addAll(p.permissions.where(AppProject.validPermission.hasMatch));
    // AndroidManifest Manager do Pro: "_application_permissions" traz o atributo pronto (android:name="...")
    for (final a in attrsFor(p, '_application_permissions')) {
      final m = RegExp(r'android:name\s*=\s*"([^"]+)"').firstMatch(a);
      if (m != null) perms.add(m.group(1)!);
    }
    for (final perm in perms.toList()..sort()) {
      b.writeln('    <uses-permission android:name="$perm" />');
    }
    if (p.manifestTop.trim().isNotEmpty) b.writeln(_indent(p.manifestTop, '    '));
    final appAttrs = attrsFor(p, '_application_attrs');
    final appHas = appAttrs.join(' ');
    final appLines = [
      if (usesCrashScreen(p) && !appHas.contains('android:name=')) 'android:name=".CriadorApplication"',
      if (!appHas.contains('android:label=')) 'android:label="@string/app_name"',
      if (!appHas.contains('android:icon=')) 'android:icon="@mipmap/ic_launcher"',
      if (!appHas.contains('android:allowBackup=')) 'android:allowBackup="true"',
      if (!appHas.contains('android:theme=')) 'android:theme="@style/AppTheme"',
      ...appAttrs.map((x) => x.trim()).where((x) => x.isNotEmpty),
    ];
    b
      ..writeln('    <application')
      ..writeln('${appLines.map((x) => '        $x').join('\n')}>');
    final start = launcherScreen(p);
    // Fragment, DialogFragment e BottomSheet não são Activity: não entram no manifesto (como no Pro)
    for (final s in p.screens.where((s) => !s.isFragment)) {
      // atributos da tela no AndroidManifest Manager (classe ou "todas as telas") trocam os padrões, como no Pro
      final own = [...attrsFor(p, s.activity), ...attrsFor(p, '_apply_for_all_activities')].map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      final has = own.join(' ');
      final label = s.title.trim().isEmpty ? '@string/app_name' : xmlText(s.title);
      final extra = '${has.contains('android:screenOrientation') ? '' : const ['', ' android:screenOrientation="portrait"', ' android:screenOrientation="landscape"', ''][s.orientation == 2 ? 3 : s.orientation + 1]}'
          '${has.contains('android:windowSoftInputMode') ? '' : const ['', ' android:windowSoftInputMode="stateVisible"', ' android:windowSoftInputMode="stateHidden"'][s.keyboard]}'
          '${own.map((x) => ' $x').join()}';
      final labelAttr = has.contains('android:label=') ? '' : ' android:label="$label"';
      final inner = (p.activityXml[s.activity] ?? '').trim();
      final main = identical(s, start);
      final exported = has.contains('android:exported') ? '' : ' android:exported="${main ? 'true' : 'false'}"';
      if (main || inner.isNotEmpty) {
        b.writeln('        <activity android:name=".${s.activity}"$labelAttr$extra$exported>');
        if (main) {
          b
            ..writeln('            <intent-filter>')
            ..writeln('                <action android:name="android.intent.action.MAIN" />')
            ..writeln('                <category android:name="android.intent.category.LAUNCHER" />')
            ..writeln('            </intent-filter>');
        }
        if (inner.isNotEmpty) b.writeln(_indent(inner, '            '));
        b.writeln('        </activity>');
      } else {
        b.writeln('        <activity android:name=".${s.activity}"$labelAttr$extra$exported />');
      }
    }
    if (usesFragmentHost(p) && !p.javaFiles.containsKey('${FragmentJava.hostClass}.java')) b.writeln('        <activity android:name=".${FragmentJava.hostClass}" android:exported="false" />');
    if (usesCrashScreen(p)) b.writeln('        <activity android:name=".CriadorDebugActivity" android:label="Erro" android:exported="false" />');
    // AdView/MapView do Pro: o Google pede a identificação no manifesto (anúncio de teste até trocar)
    final used = {for (final s in [...p.screens, ...p.customViews]) for (final c in s.all) c.type};
    if (used.contains(CompType.adView) && !p.manifestApp.contains('com.google.android.gms.ads.APPLICATION_ID')) {
      b.writeln('        <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="${xmlText(p.admobAppId.isEmpty ? CodeGen.testAdmobAppId : p.admobAppId)}" />');
    }
    if (used.contains(CompType.mapView) && !p.manifestApp.contains('com.google.android.geo.API_KEY')) {
      b.writeln('        <meta-data android:name="com.google.android.geo.API_KEY" android:value="${xmlText(p.mapsApiKey.isEmpty ? 'COLOQUE_A_CHAVE_DO_GOOGLE_MAPS' : p.mapsApiKey)}" />');
    }
    if (usesAndroidx(p)) {
      // o que o Gradle juntaria dos manifestos das bibliotecas (inicialização do AndroidX)
      b
        ..writeln('        <provider android:name="androidx.startup.InitializationProvider"')
        ..writeln('            android:authorities="${p.packageName}.androidx-startup" android:exported="false">')
        ..writeln('            <meta-data android:name="androidx.emoji2.text.EmojiCompatInitializer" android:value="androidx.startup" />')
        ..writeln('            <meta-data android:name="androidx.lifecycle.ProcessLifecycleInitializer" android:value="androidx.startup" />')
        ..writeln('        </provider>');
    }
    if (p.manifestApp.trim().isNotEmpty) b.writeln(_indent(p.manifestApp, '        '));
    final extra = manifestComponents(p);
    if (extra.isNotEmpty) b.writeln(_indent(extra, '        '));
    b
      ..writeln('    </application>')
      ..writeln('</manifest>');
    return b.toString();
  }

  /// Todo o código Java escrito à mão no projeto (ações Java, código direto, blocos novos e classes Java).
  static Iterable<String> javaTexts(AppProject p) sync* {
    for (final c in p.customBlocks) {
      yield c.java;
    }
    yield* p.javaFiles.values;
    for (final s in [...p.screens, ...p.customViews]) {
      for (final a in actionsOf(s)) {
        if (a.type == ActionType.java) yield a.code;
        final b = a.block;
        if (b != null) {
          for (final x in b.params) {
            if (x is String && x.contains('(')) yield x;
          }
        }
      }
    }
  }

  static const _codePermissions = <String, List<String>>{
    r'MediaStore\.ACTION_IMAGE_CAPTURE|MediaStore\.ACTION_VIDEO_CAPTURE|android\.hardware\.Camera\b|CameraManager|CameraDevice': ['android.permission.CAMERA'],
    r'\bVibrator\b|VIBRATOR_SERVICE|VibratorManager': ['android.permission.VIBRATE'],
    r'ConnectivityManager|NetworkInfo|NetworkCapabilities': ['android.permission.ACCESS_NETWORK_STATE'],
    r'HttpURLConnection|HttpsURLConnection|new\s+(java\.net\.)?URL\s*\(|java\.net\.Socket|\bWebView\b': ['android.permission.INTERNET'],
    r'WifiManager': ['android.permission.ACCESS_WIFI_STATE'],
    r'LocationManager|FusedLocation': ['android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION'],
    r'MediaRecorder|AudioRecord\b|SpeechRecognizer': ['android.permission.RECORD_AUDIO'],
    r'Environment\.getExternalStorage(Directory|PublicDirectory)|getExternalStoragePublicDirectory': [
      'android.permission.READ_EXTERNAL_STORAGE',
      'android.permission.WRITE_EXTERNAL_STORAGE',
    ],
    r'NotificationManager|NotificationCompat|Notification\.Builder': ['android.permission.POST_NOTIFICATIONS'],
    r'BluetoothAdapter|BluetoothManager': ['android.permission.BLUETOOTH', 'android.permission.BLUETOOTH_CONNECT'],
    r'TYPE_APPLICATION_OVERLAY|Settings\.canDrawOverlays': ['android.permission.SYSTEM_ALERT_WINDOW'],
    r'FLASH_MODE_TORCH|setTorchMode': ['android.permission.FLASHLIGHT'],
    r'TelephonyManager': ['android.permission.READ_PHONE_STATE'],
    r'Intent\.ACTION_CALL\b': ['android.permission.CALL_PHONE'],
    r'SmsManager': ['android.permission.SEND_SMS'],
    r'WakeLock|PowerManager\.(PARTIAL|FULL|SCREEN)_': ['android.permission.WAKE_LOCK'],
    r'startForeground\s*\(': ['android.permission.FOREGROUND_SERVICE'],
    // Android 11+: sem ela, a lista de apps instalados vem quase vazia
    r'\.getInstalled(Packages|Applications)\s*\(': ['android.permission.QUERY_ALL_PACKAGES'],
    r'ACTION_BOOT_COMPLETED': ['android.permission.RECEIVE_BOOT_COMPLETED'],
    r'REQUEST_INSTALL_PACKAGES|ACTION_INSTALL_PACKAGE|application/vnd\.android\.package-archive': ['android.permission.REQUEST_INSTALL_PACKAGES'],
  };

  /// Permissões que o código Java do projeto precisa (o app não trava por falta delas):
  /// as escritas no código ("android.permission.X" / Manifest.permission.X) e as das classes usadas.
  static Set<String> permissionsFromCode(AppProject p) {
    final out = <String>{};
    final all = javaTexts(p).join('\n');
    if (all.isEmpty) return out;
    for (final m in RegExp(r'(?:android\.)?Manifest\.permission\.([A-Z][A-Z0-9_]+)').allMatches(all)) {
      out.add('android.permission.${m[1]}');
    }
    for (final m in RegExp(r'"(android\.permission\.[A-Z][A-Z0-9_]+)"').allMatches(all)) {
      out.add(m[1]!);
    }
    for (final e in _codePermissions.entries) {
      if (RegExp(e.key).hasMatch(all)) out.addAll(e.value);
    }
    return out;
  }

  static final _classDecl = RegExp(r'\bclass\s+([A-Z]\w*)\s+extends\s+([\w.]+)');

  static final _kotlinClass = RegExp(r'\bclass\s+([A-Z]\w*)\s*(?:\([^)]*\))?\s*:\s*([\w.]+)\s*\(');

  /// Activities, serviços e receivers das classes Java e Kotlin do projeto que ainda não estão no manifesto
  /// (sem a linha no manifesto, abrir uma delas trava o app).
  static String manifestComponents(AppProject p) {
    final b = StringBuffer();
    final have = '${p.manifestApp}\n${p.screens.map((s) => s.activity).join('\n')}';
    for (final e in [...p.javaFiles.entries, ...p.kotlinFiles.entries]) {
      final kotlin = e.key.endsWith('.kt');
      final m = (kotlin ? _kotlinClass : _classDecl).firstMatch(e.value);
      if (m == null || (!kotlin && !e.value.contains(RegExp(r'public\s+(final\s+)?class\s+' + m[1]! + r'\b')))) continue;
      final name = m[1]!;
      final base = m[2]!.split('.').last;
      if (RegExp(r'[".]' + name + r'"').hasMatch(have) || RegExp(r'^' + name + r'$', multiLine: true).hasMatch(have)) continue;
      final pkg = RegExp(r'^\s*package\s+([\w.]+)', multiLine: true).firstMatch(e.value)?.group(1);
      final full = pkg == null || pkg == p.packageName ? '.$name' : '$pkg.$name';
      switch (base) {
        case 'Activity' || 'AppCompatActivity' || 'FragmentActivity' || 'ComponentActivity':
          if (base != 'Activity' && !usesAndroidx(p)) continue;
          b.writeln('<activity android:name="$full" android:exported="false" />');
        case 'Service' || 'IntentService' || 'JobIntentService':
          b.writeln('<service android:name="$full" android:exported="false" />');
        case 'BroadcastReceiver':
          final boot = e.value.contains('BOOT_COMPLETED');
          if (boot) {
            b
              ..writeln('<receiver android:name="$full" android:exported="true">')
              ..writeln('    <intent-filter><action android:name="android.intent.action.BOOT_COMPLETED" /></intent-filter>')
              ..writeln('</receiver>');
          } else {
            b.writeln('<receiver android:name="$full" android:exported="false" />');
          }
      }
    }
    return b.toString().trim();
  }

  /// Todas as permissões do app (automáticas + escolhidas), em ordem.
  static List<String> permissionsOf(AppProject p) =>
      [for (final x in RegExp(r'uses-permission android:name="([^"]+)"').allMatches(manifest(p))) x.group(1)!];

  /// Confere se o trecho do manifesto é XML válido (null = ok).
  static String? manifestXmlProblem(String x) {
    if (x.trim().isEmpty) return null;
    try {
      XmlDocument.parse('<r xmlns:android="http://schemas.android.com/apk/res/android" '
          'xmlns:tools="http://schemas.android.com/tools">$x</r>');
      return null;
    } on XmlException catch (e) {
      return 'XML inválido: ${e.message}';
    }
  }

  /// Valores do AndroidManifest Manager do Pro com esse nome (classe da Activity ou _application_*).
  static List<String> attrsFor(AppProject p, String name) => [
        for (final a in p.manifestAttrs)
          if (a['name'] == name && (a['value'] ?? '').trim().isNotEmpty) a['value']!,
      ];

  /// Tela que abre o app (activity_launcher.txt do Pro); sem ela, a main (ou a primeira).
  static AppScreen launcherScreen(AppProject p) =>
      p.screens.where((s) => p.launcher.isNotEmpty && s.name == p.launcher && !s.isFragment).firstOrNull ??
      p.screens.where((s) => s.name == 'main').firstOrNull ??
      p.screens.where((s) => !s.isFragment).firstOrNull ??
      p.screens.first;

  /// Alguma ação abre um Fragment como tela ("Ir para outra tela" ou Intent): vai junto a tela que mostra ele.
  static bool usesFragmentHost(AppProject p) {
    bool opens(Block b) =>
        (b.op == 'intentSetScreen' && b.params.length > 1 && (BlockJava.screenOf(p, '${b.params[1]}')?.isFragment ?? false)) ||
        [...b.sub1, ...b.sub2].any((a) => a.block != null && opens(a.block!));
    return p.screens.any((s) => actionsOf(s).any((a) =>
        (a.type == ActionType.goTo && p.screen(a.screen)?.type == ScreenType.fragment) || (a.block != null && opens(a.block!))));
  }

  static String _indent(String xml, String pad) =>
      xml.trim().split('\n').map((l) => l.trim().isEmpty ? '' : '$pad${l.trimRight()}').join('\n');

  /// O app gerado leva AppCompat/Material (AndroidX)?
  static bool usesAndroidx(AppProject p) =>
      p.useAndroidx ||
      p.material3 ||
      p.screens.any((s) => s.isFragment || s.drawer.isNotEmpty || s.vars.any((v) => v.kind == VarKind.fragmentAdapter)) ||
      [...p.screens, ...p.customViews].any((s) => s.all.any((c) => c.type.needsAndroidx));

  /// Componentes que escrevem atributos app:… (xmlns:app no layout).
  static const appNs = {CompType.cardView, CompType.collapsingToolbar, CompType.lottie, CompType.adView, CompType.youtube};

  /// Bibliotecas do catálogo que os componentes do projeto pedem (Lottie, YouTube, Maps, AdMob, login Google).
  /// Só compilam na nuvem (Gradle); no celular o Criador não tem essas bibliotecas.
  static Set<String> libModules(AppProject p) => {
        for (final s in [...p.screens, ...p.customViews])
          for (final c in s.all)
            if (c.type.libModule != null) c.type.libModule!,
      };

  /// A tela tem menu lateral (Drawer) com a Custom View existente.
  static bool hasDrawer(AppProject p, AppScreen s) => !s.isFragment && s.drawer.isNotEmpty && p.customView(s.drawer) != null;

  /// Estilos do tema. [night] = versão do modo escuro do celular (res/values-night, com [AppProject.followSystemTheme]).
  /// [dynamic] = versão do Android 12+ com as cores do papel de parede.
  static String styles(AppProject p, {bool? night, bool dynamic = false}) {
    final dark = night ?? (p.followSystemTheme ? false : p.darkTheme);
    final color = night == true ? p.colorAtNight : p.color;
    if (p.material3) {
      // Material 3 (como o Library Manager do Sketchware Pro): cores do tema a partir da cor do app
      final parent = dark ? 'Theme.Material3.Dark' : 'Theme.Material3.Light';
      if (dynamic) {
        return '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            '    <style name="AppTheme" parent="Theme.Material3.DynamicColors.${dark ? 'Dark' : 'Light'}">\n'
            '        <item name="android:statusBarColor">?attr/colorSurface</item>\n'
            '        <item name="android:windowLightStatusBar">${!dark}</item>\n'
            '    </style>\n</resources>\n';
      }
      if (p.themePalette) {
        final roles = ThemePalette.roles(p, dark: dark, night: night == true);
        return '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            '    <style name="AppTheme" parent="$parent">\n'
            '${roles.entries.map((e) => '        <item name="${e.key}">${hex(e.value)}</item>\n').join()}'
            '        <item name="colorPrimaryDark">${hex(darken(color))}</item>\n'
            '        <item name="colorAccent">${hex(color)}</item>\n'
            '        <item name="android:statusBarColor">${hex(darken(color))}</item>\n'
            '    </style>\n</resources>\n';
      }
      final on = _onColor(color);
      return '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
          '    <style name="AppTheme" parent="$parent">\n'
          '        <item name="colorPrimary">${hex(color)}</item>\n'
          '        <item name="colorOnPrimary">$on</item>\n'
          '        <item name="colorPrimaryContainer">${hex(dark ? darken(color) : lighten(color))}</item>\n'
          '        <item name="colorPrimaryDark">${hex(darken(color))}</item>\n'
          '        <item name="colorSecondary">${hex(color)}</item>\n'
          '        <item name="colorAccent">${hex(color)}</item>\n'
          '        <item name="android:statusBarColor">${hex(darken(color))}</item>\n'
          '    </style>\n</resources>\n';
    }
    if (usesAndroidx(p)) {
      final parent = dark ? 'Theme.MaterialComponents' : 'Theme.MaterialComponents.Light.DarkActionBar';
      return '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
          '    <style name="AppTheme" parent="$parent">\n'
          '        <item name="colorPrimary">${hex(color)}</item>\n'
          '        <item name="colorPrimaryVariant">${hex(darken(color))}</item>\n'
          '        <item name="colorPrimaryDark">${hex(darken(color))}</item>\n'
          '        <item name="colorSecondary">${hex(color)}</item>\n'
          '        <item name="colorAccent">${hex(color)}</item>\n'
          '    </style>\n</resources>\n';
    }
    final parent = dark ? 'android:style/Theme.Material' : 'android:style/Theme.Material.Light.DarkActionBar';
    return '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <style name="AppTheme" parent="@$parent">\n'
        '        <item name="android:colorPrimary">${hex(color)}</item>\n'
        '        <item name="android:colorPrimaryDark">${hex(darken(color))}</item>\n'
        '        <item name="android:colorAccent">${hex(color)}</item>\n'
        // botão sem cor de fundo: a cor do app, como na prévia (sem isto o Android põe cinza)
        '        <item name="android:colorButtonNormal">${hex(color)}</item>\n'
        '    </style>\n</resources>\n';
  }

  // ---------------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------------
  static String numVar(String k) => _JavaScreen.numVar(k);

  /// Nome do recurso de imagem (sem extensão).
  static String drawableName(String name) {
    final n = name.trim().toLowerCase();
    return AppProject.validImage.hasMatch(n) ? n : '';
  }

  /// Extensão pelo conteúdo (PNG, JPG, WEBP, GIF).
  static String imageExt(Uint8List b) {
    if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8) return 'jpg';
    if (b.length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57) return 'webp';
    if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'gif';
    var i = 0;
    while (i < b.length && i < 8 && (b[i] == 0xEF || b[i] == 0xBB || b[i] == 0xBF || b[i] <= 0x20)) {
      i++;
    }
    if (i < b.length && b[i] == 0x3C) return 'xml'; // '<': drawable vetorial
    return 'png';
  }

  static bool fills(AppComponent c) => ((c.type.hasItemLayout && c.type != CompType.spinner) || c.type == CompType.web) && c.height <= 0;

  /// Linear (V) ou Cartão com altura "match": a "página" que ocupa a tela inteira (como o linear1 do Sketchware).
  static bool fullPage(AppComponent c) => c.height == -1 && (c.type == CompType.linearV || c.type == CompType.card);

  /// Dentro de uma página cheia, estes ocupam o espaço que sobra (lista, web, rolagem automática ou com peso),
  /// e o que vem depois (ex.: o campo de mensagem do chat) fica colado no fim da tela.
  static bool growsInPage(AppComponent c) => fills(c) || (c.type == CompType.scrollV && c.height <= 0) || c.weight > 0;

  /// Tem lista, página web ou rolagem lá dentro?
  static bool _scrollsInside(AppComponent c) =>
      c.children.any((x) => fills(x) || x.type == CompType.scrollV || x.type == CompType.swipeRefresh || _scrollsInside(x));

  /// Layout de altura "match" (ou com peso) com lista/rolagem dentro: a tela não pode rolar inteira
  /// (lista dentro de rolagem quebra). É o jeito dos projetos do Sketchware (linear do meio com peso 1).
  static bool pageWithFill(AppComponent c) =>
      c.type.isContainer && c.type != CompType.scrollH && (c.height == -1 || c.weight > 0) && _scrollsInside(c);

  /// A tela inteira vira um ScrollView?
  static bool rootScrolls(AppScreen s, {bool free = false, bool item = false}) =>
      !item &&
      (s.rootScroll ||
          (!free &&
              !s.components.any((c) => fills(c) || c.type == CompType.scrollV || c.type == CompType.swipeRefresh || pageWithFill(c))));

  static String layout(AppProject p, AppScreen s, {bool item = false}) {
    final body = layoutBody(p, s, item: item);
    if (item || !hasDrawer(p, s)) return body;
    // Menu lateral (como o Sketchware Pro): DrawerLayout com a tela e o _nav_view com a Custom View do menu
    final m = RegExp(r'^<([A-Za-z.]+) (xmlns:android="[^"]*"(?: xmlns:app="[^"]*")?)').firstMatch(body.replaceFirst('<?xml version="1.0" encoding="utf-8"?>\n', ''));
    final inner = body.replaceFirst('<?xml version="1.0" encoding="utf-8"?>\n', '').replaceFirst(' ${m?.group(2) ?? ''}', '');
    final ns = m?.group(2) ?? 'xmlns:android="http://schemas.android.com/apk/res/android"';
    final bg = p.followSystemTheme ? '?android:attr/colorBackground' : (p.darkTheme ? '#FF1B1C1E' : '#FFFFFFFF');
    return '<?xml version="1.0" encoding="utf-8"?>\n'
        '<androidx.drawerlayout.widget.DrawerLayout $ns\n'
        '    android:id="@+id/_drawer"\n'
        '    android:layout_width="match_parent"\n'
        '    android:layout_height="match_parent">\n'
        '$inner'
        '<LinearLayout\n'
        '    android:id="@+id/${AppScreen.navViewId}"\n'
        '    android:layout_width="320dp"\n'
        '    android:layout_height="match_parent"\n'
        '    android:layout_gravity="start"\n'
        '    android:background="$bg"\n'
        '    android:orientation="vertical">\n'
        '    <include\n'
        '        android:layout_width="match_parent"\n'
        '        android:layout_height="match_parent"\n'
        '        layout="@layout/${s.drawer}" />\n'
        '</LinearLayout>\n'
        '</androidx.drawerlayout.widget.DrawerLayout>\n';
  }

  /// Layout da tela sem o menu lateral (é o que o editor XML mostra e lê de volta).
  static String layoutBody(AppProject p, AppScreen s, {bool item = false}) {
    p.link();
    _banner = p.admobBanner;
    _proj = p;
    final free = p.freeLayout;
    final scroll = rootScrolls(s, free: free, item: item);
    final bgAttr = !item && s.background != 0 ? '\n    android:background="${hex(s.background)}"' : '';
    final b = StringBuffer('<?xml version="1.0" encoding="utf-8"?>\n');
    // atributos app:… (Material/AndroidX) precisam do namespace res-auto
    final ns = 'xmlns:android="http://schemas.android.com/apk/res/android"'
        '${s.all.any((c) => appNs.contains(c.type) || (ButtonLookRes.has(c) && usesAndroidx(p)) || c.customAttrs.keys.any((k) => k.startsWith('app:'))) ? ' xmlns:app="http://schemas.android.com/apk/res-auto"' : ''}';
    if (scroll) {
      b
        ..writeln('<ScrollView $ns')
        ..writeln('    android:layout_width="match_parent"')
        ..writeln('    android:layout_height="match_parent"$bgAttr')
        ..writeln('    android:fillViewport="true">');
    }
    b
      ..writeln('<LinearLayout ${scroll ? '' : ns}')
      ..writeln('    android:id="@+id/raiz"')
      ..writeln('    android:layout_width="match_parent"')
      ..writeln('    android:layout_height="${scroll || item ? 'wrap_content' : 'match_parent'}"${scroll ? '' : bgAttr}')
      ..writeln('    android:orientation="vertical"${free && s.rootPadding == null ? '>' : ''}');
    if (!free) {
      b.writeln('    android:padding="${item ? 8 : 16}dp">');
    } else if (s.rootPadding case final r?) {
      b.writeln('    android:paddingLeft="${r[0]}dp"\n    android:paddingTop="${r[1]}dp"\n    android:paddingRight="${r[2]}dp"\n    android:paddingBottom="${r[3]}dp">');
    }
    for (final c in s.components) {
      // página cheia numa tela que rola: peso 1 (com o fillViewport ocupa a tela toda e ainda rola se crescer)
      b.write(_view(c, top: !free && !scroll && !item, images: drawables(p), free: free, pageInScroll: scroll && !free && fullPage(c)));
    }
    b.writeln('</LinearLayout>');
    if (scroll) b.writeln('</ScrollView>');
    if (item || !s.fab) return b.toString();
    // FAB: a tela vai dentro de um FrameLayout com o botão redondo por cima
    final inner = b.toString().replaceFirst('<?xml version="1.0" encoding="utf-8"?>\n', '').replaceFirst(' $ns', '');
    return '<?xml version="1.0" encoding="utf-8"?>\n'
        '<FrameLayout $ns\n'
        '    android:layout_width="match_parent"\n'
        '    android:layout_height="match_parent">\n'
        '$inner'
        '<ImageButton\n'
        '    android:id="@+id/_fab"\n'
        '    android:layout_width="56dp"\n'
        '    android:layout_height="56dp"\n'
        '    android:layout_gravity="bottom|end"\n'
        '    android:layout_margin="16dp"\n'
        '    android:elevation="6dp"\n'
        '    android:contentDescription="+"\n'
        '    android:src="@android:drawable/ic_input_add" />\n'
        '</FrameLayout>\n';
  }

  /// [horizontal] = está dentro de um Linear (H). [top] = direto na tela que não rola (pode ocupar o resto).
  /// No layout livre, estes ficam do tamanho do conteúdo (wrap_content), como no Sketchware.
  static bool freeWrap(CompType t) => const {
        CompType.text,
        CompType.button,
        CompType.materialButton,
        CompType.input,
        CompType.autoComplete,
        CompType.multiAutoComplete,
        CompType.checkbox,
        CompType.radio,
        CompType.toggle,
        CompType.image,
        CompType.spinner,
      }.contains(t);

  /// Opções da Área de desenho como vão no android:tag.
  static String drawPadTag(AppComponent c) =>
      '${DrawPadOptions.of(c.hint).encode()}; cor=${hex(c.color == 0 ? 0xFF000000 : c.color)}';

  /// Id do banner do Gerenciador de bibliotecas do projeto que está sendo gerado.
  static String _banner = '';

  /// Projeto que está sendo gerado (o estilo do botão depende da cor do app; a Área de desenho, do pacote).
  static AppProject? _proj;

  static String _view(AppComponent c,
      {bool horizontal = false, bool top = false, int depth = 1, Set<String> images = const {}, bool free = false, bool pageInScroll = false}) {
    final pad = '    ' * depth;
    final a = <String>['android:id="@+id/${c.id}"'];
    final gravity = c.gravityXml;
    // largura
    if (horizontal) {
      a.add(c.weight > 0 ? 'android:layout_width="0dp"' : 'android:layout_width="wrap_content"');
      if (c.weight > 0) a.add('android:layout_weight="${c.weight}"');
    } else {
      a.add('android:layout_width="match_parent"');
    }
    String height(String auto) {
      if (pageInScroll) {
        a.add('android:layout_weight="1"');
        return '0dp';
      }
      if (!horizontal && c.weight > 0) {
        a.add('android:layout_weight="${c.weight}"');
        return '0dp';
      }
      return c.height > 0 ? '${c.height.round()}dp' : (c.height == -1 ? 'match_parent' : auto);
    }

    final margin = horizontal ? 'android:layout_marginEnd="8dp"' : 'android:layout_marginTop="8dp"';
    switch (c.type) {
      case CompType.list || CompType.grid || CompType.web || CompType.recycler || CompType.viewPager:
        if (c.type == CompType.grid) {
          a
            ..add('android:numColumns="${c.columns.clamp(1, 12)}"')
            ..add('android:verticalSpacing="8dp"')
            ..add('android:horizontalSpacing="8dp"')
            ..add('android:stretchMode="columnWidth"');
        }
        if (fills(c) && top) {
          a
            ..add('android:layout_height="0dp"')
            ..add('android:layout_weight="1"');
        } else {
          a.add('android:layout_height="${height(free ? (c.type == CompType.web ? 'match_parent' : 'wrap_content') : '300dp')}"');
        }
        a.add(margin);
      case CompType.divider:
        a
          ..add(horizontal ? 'android:layout_height="match_parent"' : 'android:layout_height="1dp"')
          ..add(horizontal ? 'android:layout_marginStart="4dp"' : 'android:layout_marginTop="12dp"')
          ..add(horizontal ? 'android:layout_marginEnd="12dp"' : 'android:layout_marginBottom="4dp"')
          ..add('android:background="${c.background == 0 ? '#1F000000' : hex(c.background)}"');
        if (horizontal) a[1] = 'android:layout_width="1dp"';
      case CompType.space:
        final sz = c.height <= 0 ? 16 : c.height.round();
        a.add(horizontal ? 'android:layout_height="1dp"' : 'android:layout_height="${sz}dp"');
        if (horizontal) a[1] = 'android:layout_width="${sz}dp"';
      case CompType.circleImage:
        final sz = c.height > 0 ? c.height.round() : 80;
        a
          ..[1] = 'android:layout_width="${sz}dp"'
          ..add('android:layout_height="${sz}dp"')
          ..add(margin)
          ..add('android:scaleType="centerCrop"');
        if (!horizontal) a.add('android:layout_gravity="${switch (c.alignH) { 'center' => 'center_horizontal', 'end' => 'end', _ => 'start' }}"');
        final cimg = drawableName(c.text);
        if (cimg.isNotEmpty && images.contains(c.text.trim())) a.add('android:src="@drawable/$cimg"');
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.search:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:iconifiedByDefault="false"');
        if (c.hint.isNotEmpty) a.add('android:queryHint="${xmlText(c.hint)}"');
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.video:
        a
          ..add('android:layout_height="${height('240dp')}"')
          ..add(margin);
      case CompType.lottie || CompType.youtube || CompType.mapView || CompType.patternLock || CompType.waveSideBar:
        a
          ..add('android:layout_height="${height(switch (c.type) { CompType.youtube => 'wrap_content', CompType.patternLock => '280dp', CompType.waveSideBar => '360dp', _ => '200dp' })}"')
          ..add(margin);
        if (c.type == CompType.lottie) {
          final src = c.text.trim();
          a
            ..add('app:lottie_autoPlay="true"')
            ..add('app:lottie_loop="true"');
          if (src.startsWith('http')) {
            a.add('app:lottie_url="${xmlText(src)}"');
          } else if (src.isNotEmpty) {
            a.add('app:lottie_fileName="${xmlText(src)}"');
          }
        }
        if (c.type == CompType.youtube) {
          final id = youtubeId(c.text);
          a.add('app:autoPlay="false"');
          if (id.isNotEmpty) a.add('app:videoId="$id"');
        }
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.drawPad:
        a
          ..add('android:layout_height="${height('280dp')}"')
          ..add(margin)
          ..add('android:background="${hex(c.background == 0 ? 0xFFFFFFFF : c.background)}"')
          ..add('android:tag="${drawPadTag(c)}"');
      case CompType.adView:
        a
          ..[1] = c.width.isEmpty ? 'android:layout_width="wrap_content"' : a[1]
          ..add('android:layout_height="wrap_content"')
          ..add(margin)
          ..add('android:layout_gravity="center_horizontal"')
          ..add('app:adSize="${c.hint.trim().isEmpty ? 'BANNER' : xmlText(c.hint.trim())}"')
          // anúncio de teste do Google até você pôr o seu (como o Pro)
          ..add('app:adUnitId="${xmlText(c.text.trim().isNotEmpty ? c.text.trim() : (_banner.isNotEmpty ? _banner : testAdmobBanner))}"');
      case CompType.signIn:
        a
          ..[1] = c.width.isEmpty ? 'android:layout_width="wrap_content"' : a[1]
          ..add('android:layout_height="wrap_content"')
          ..add(margin);
      case CompType.codeView:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:text="${xmlText(c.text)}"')
          ..add('android:textSize="${c.textSize.round()}sp"')
          ..add('android:typeface="monospace"')
          ..add('android:textIsSelectable="true"')
          ..add('android:padding="12dp"')
          ..add('android:textColor="${c.color == 0 ? '#FFE6E6E6' : hex(c.color)}"')
          ..add('android:background="${c.background == 0 ? '#FF263238' : hex(c.background)}"');
      case CompType.otp:
        final n = c.max <= 0 || c.max > 12 ? 4 : c.max;
        a
          ..[1] = c.width.isEmpty ? 'android:layout_width="wrap_content"' : a[1]
          ..add('android:layout_height="wrap_content"')
          ..add(margin)
          ..add('android:minEms="${n + 2}"')
          ..add('android:maxLength="$n"')
          ..add('android:inputType="number"')
          ..add('android:gravity="center"')
          ..add('android:letterSpacing="0.6"')
          ..add('android:textSize="${c.textSize <= 16 ? 24 : c.textSize.round()}sp"')
          ..add('android:hint="${'•' * n}"');
        if (c.color != 0) a.add('android:textColor="${hex(c.color)}"');
      case CompType.analogClock || CompType.digitalClock || CompType.timePicker || CompType.datePicker || CompType.calendarView:
        // Date & Time do Sketchware Pro: do tamanho do conteúdo
        a
          ..[1] = c.width.isEmpty ? 'android:layout_width="wrap_content"' : a[1]
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin);
      case CompType.image:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:adjustViewBounds="true"')
          ..add('android:scaleType="fitCenter"');
        final img = drawableName(c.text);
        if (img.isNotEmpty && images.contains(c.text.trim())) a.add('android:src="@drawable/$img"');
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.progress || CompType.seek:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:max="${c.max <= 0 ? 100 : c.max}"')
          ..add('android:progress="${c.value.clamp(0, c.max <= 0 ? 100 : c.max)}"');
        if (c.type == CompType.progress) a.add('style="?android:attr/progressBarStyleHorizontal"');
        if (horizontal && c.weight <= 0) a[1] = 'android:layout_width="120dp"';
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.rating:
        final stars = c.max <= 0 || c.max > 10 ? 5 : c.max;
        a
          ..[1] = 'android:layout_width="wrap_content"'
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:numStars="$stars"')
          ..add('android:stepSize="1"')
          ..add('android:rating="${c.value.clamp(0, stars)}"');
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.spinner:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin);
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.tabLayout || CompType.bottomNav:
        a.add('android:layout_height="wrap_content"');
        if (c.type == CompType.tabLayout) a.add(margin);
        if (c.background != 0) a.add('android:background="${hex(c.background)}"');
      case CompType.cardView || CompType.collapsingToolbar:
        // CardView/CollapsingToolbarLayout são FrameLayout: os componentes vão numa coluna dentro (como no Linear)
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin);
        if (c.type == CompType.cardView) {
          a
            ..add('app:cardCornerRadius="8dp"')
            ..add('app:cardElevation="4dp"')
            ..add('app:cardUseCompatPadding="true"')
            ..add('app:cardBackgroundColor="${hex(c.background == 0 ? 0xFFFFFFFF : c.background)}"');
        } else {
          a.add('app:contentScrim="?attr/colorPrimary"');
          if (c.background != 0) a.add('android:background="${hex(c.background)}"');
        }
      case CompType.linearH || CompType.linearV || CompType.scrollV || CompType.scrollH || CompType.radioGroup || CompType.card || CompType.relative || CompType.swipeRefresh:
        final scrollFill = c.type == CompType.scrollV && top && c.height <= 0 && c.weight <= 0;
        a
          ..add('android:layout_height="${scrollFill ? '0dp' : height('wrap_content')}"')
          ..add(margin)
          ..addAll(_padAttrs(c, c.padding));
        if (scrollFill) a.add('android:layout_weight="1"');
        if (c.type == CompType.card) {
          a
            ..add('android:background="${hex(c.background == 0 ? 0xFFFFFFFF : c.background)}"')
            ..add('android:elevation="4dp"');
        } else if (c.background != 0) {
          a.add('android:background="${hex(c.background)}"');
        }
        if (c.type == CompType.relative) {
          a.add('android:gravity="$gravity"');
        } else if (c.type != CompType.scrollV && c.type != CompType.scrollH && c.type != CompType.swipeRefresh) {
          a.add('android:orientation="${c.rowLayout ? 'horizontal' : 'vertical'}"');
          a.add('android:gravity="${c.rowLayout && !c.alignHasVertical ? 'center_vertical|$gravity' : gravity}"');
        }
      default:
        a
          ..add('android:layout_height="${height('wrap_content')}"')
          ..add(margin)
          ..add('android:text="${xmlText(c.text)}"')
          ..add('android:textSize="${c.textSize.round()}sp"');
        // botão sem gravidade escolhida: o Android centraliza, como na prévia e no Sketchware Pro
        if (!c.type.isButton) {
          a.add('android:gravity="$gravity"');
        } else if (gravity != 'start') {
          a.add('android:gravity="${c.alignHasVertical || gravity == 'center' ? gravity : '$gravity|center_vertical'}"');
        }
        // botão nas cores do papel de parede: o branco padrão sumiria num tema claro, então vale o texto do tema
        final themed = (_proj?.dynamicOn ?? false) && c.type.isButton && c.background == 0 && (c.buttonLook?.gradient ?? 0) == 0;
        if (themed && c.buttonLook != null) {
          a.add('android:textColor="?attr/colorOnPrimary"');
        } else if (c.color != 0 && !(themed && c.color == 0xFFFFFFFF)) {
          a.add('android:textColor="${hex(c.color)}"');
        } else if (_proj != null && !usesAndroidx(_proj!) && c.type == CompType.button && c.background == 0 && c.buttonLook == null && c.bgImage.isEmpty &&
            !c.customAttrs.containsKey('android:background')) {
          // o botão sai na cor do app: letra branca, como na prévia (o tema puro do Android usaria preto)
          a.add('android:textColor="#FFFFFFFF"');
        }
        if (c.bold) a.add('android:textStyle="bold"');
        if (c.type.isInput) {
          a
            ..add('android:hint="${xmlText(c.hint)}"')
            ..add('android:inputType="text"');
          if (c.type.hasSuggestions) a.add('android:completionThreshold="1"');
        }
        if (c.type == CompType.materialButton) {
          a
            ..add('android:paddingStart="24dp"')
            ..add('android:paddingEnd="24dp"')
            ..add('android:textAllCaps="false"');
        }
        if (c.type == CompType.button && c.background != 0) a.add('android:backgroundTint="${hex(c.background)}"');
        if (c.type != CompType.button && c.type != CompType.materialButton && c.background != 0) {
          a
            ..add('android:background="${hex(c.background)}"')
            ..add('android:padding="8dp"');
        }
    }
    if (free) {
      // nada automático: sem margens e widgets do tamanho do conteúdo
      a.removeWhere((x) => x.startsWith('android:layout_margin'));
      if (freeWrap(c.type) && a[1] == 'android:layout_width="match_parent"') a[1] = 'android:layout_width="wrap_content"';
    }
    if (ButtonLookRes.has(c) && _proj != null) {
      a
        ..removeWhere((x) => x.startsWith('android:background'))
        ..addAll(ButtonLookRes.attrs(_proj!, c, androidx: images.contains('?attr')));
      if (c.type == CompType.button) a.addAll(const ['android:paddingStart="24dp"', 'android:paddingEnd="24dp"']);
    }
    _extraAttrs(c, a, images);
    final tag = switch (c.type) {
      CompType.text => 'TextView',
      CompType.button => 'Button',
      CompType.input => 'EditText',
      CompType.checkbox => 'CheckBox',
      CompType.toggle => 'Switch',
      CompType.list => 'ListView',
      CompType.web => 'WebView',
      CompType.divider || CompType.space => 'View',
      CompType.linearH || CompType.linearV => 'LinearLayout',
      CompType.scrollV => 'ScrollView',
      CompType.scrollH => 'HorizontalScrollView',
      CompType.image => 'ImageView',
      CompType.progress => 'ProgressBar',
      CompType.seek => 'SeekBar',
      CompType.spinner => 'Spinner',
      CompType.radio => 'RadioButton',
      CompType.radioGroup => 'RadioGroup',
      CompType.card => 'LinearLayout',
      CompType.grid => 'GridView',
      CompType.rating => 'RatingBar',
      CompType.relative => 'RelativeLayout',
      CompType.autoComplete => 'AutoCompleteTextView',
      CompType.multiAutoComplete => 'MultiAutoCompleteTextView',
      CompType.materialButton => 'Button',
      CompType.circleImage => 'ImageView',
      CompType.search => 'SearchView',
      CompType.video => 'VideoView',
      CompType.analogClock => 'AnalogClock',
      CompType.digitalClock => 'DigitalClock',
      CompType.timePicker => 'TimePicker',
      CompType.datePicker => 'DatePicker',
      CompType.calendarView => 'CalendarView',
      CompType.textInput => 'com.google.android.material.textfield.TextInputEditText',
      CompType.tabLayout => 'com.google.android.material.tabs.TabLayout',
      CompType.bottomNav => 'com.google.android.material.bottomnavigation.BottomNavigationView',
      CompType.swipeRefresh => 'androidx.swiperefreshlayout.widget.SwipeRefreshLayout',
      CompType.recycler => 'androidx.recyclerview.widget.RecyclerView',
      CompType.viewPager => 'androidx.viewpager.widget.ViewPager',
      CompType.include => 'include',
      CompType.cardView => 'androidx.cardview.widget.CardView',
      CompType.collapsingToolbar => 'com.google.android.material.appbar.CollapsingToolbarLayout',
      CompType.lottie => 'com.airbnb.lottie.LottieAnimationView',
      CompType.patternLock => 'criador.widget.PatternLockView',
      CompType.waveSideBar => 'criador.widget.WaveSideBar',
      CompType.drawPad => '${_proj?.packageName ?? 'app'}.DesenhoView',
      CompType.codeView => 'TextView',
      CompType.otp => 'EditText',
      CompType.adView => 'com.google.android.gms.ads.AdView',
      CompType.mapView => 'com.google.android.gms.maps.MapView',
      CompType.signIn => 'com.google.android.gms.common.SignInButton',
      CompType.youtube => 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.views.YouTubePlayerView',
    };
    if (c.type == CompType.textInput) {
      // TextInputLayout por fora (posição, margens, dica) e o campo por dentro com o id do componente
      bool outer(String x) => x.startsWith('android:layout_') || x.startsWith('android:rotation') ||
          x.startsWith('android:alpha') || x.startsWith('android:translation') || x.startsWith('android:scale');
      final out = [
        'android:id="@+id/${c.id}_layout"',
        ...a.where((x) => outer(x)),
        'android:hint="${xmlText(c.hint)}"',
      ];
      final inner = [
        'android:id="@+id/${c.id}"',
        'android:layout_width="match_parent"',
        'android:layout_height="wrap_content"',
        ...a.skip(1).where((x) => !outer(x) && !x.startsWith('android:hint=')),
      ];
      return '$pad<com.google.android.material.textfield.TextInputLayout\n${out.map((x) => '$pad    $x').join('\n')}>\n'
          '$pad    <$tag\n${inner.map((x) => '$pad        $x').join('\n')} />\n'
          '$pad</com.google.android.material.textfield.TextInputLayout>\n';
    }
    if (c.type == CompType.include) {
      // <include> só aceita id, layout_* e visibility; o resto fica na Custom View incluída
      final inc = [
        'layout="@layout/${c.itemLayout}"',
        ...a.where((x) => x.startsWith('android:id=') || x.startsWith('android:layout_') || x.startsWith('android:visibility')),
      ];
      return '$pad<include\n${inc.map((x) => '$pad    $x').join('\n')} />\n';
    }
    final attrs = a.map((x) => '$pad    $x').join('\n');
    if (!c.type.isContainer) return '$pad<$tag\n$attrs />\n';
    final out = StringBuffer('$pad<$tag\n$attrs>\n');
    if (c.type == CompType.scrollV || c.type == CompType.scrollH || c.type == CompType.swipeRefresh) {
      // ScrollView/SwipeRefreshLayout aceitam um filho só: uma coluna (ou linha) com os componentes
      final row = c.type == CompType.scrollH;
      out
        ..writeln('$pad    <LinearLayout')
        ..writeln('$pad        android:layout_width="${row ? 'wrap_content' : 'match_parent'}"')
        ..writeln('$pad        android:layout_height="wrap_content"')
        ..writeln('$pad        android:orientation="${row ? 'horizontal' : 'vertical'}"${row ? '\n$pad        android:gravity="center_vertical"' : ''}>');
      for (final ch in c.children) {
        out.write(_view(ch, horizontal: row, depth: depth + 2, images: images, free: free));
      }
      out.writeln('$pad    </LinearLayout>');
    } else if (c.type == CompType.cardView || c.type == CompType.collapsingToolbar) {
      out
        ..writeln('$pad    <LinearLayout')
        ..writeln('$pad        android:layout_width="match_parent"')
        ..writeln('$pad        android:layout_height="wrap_content"')
        ..writeln(_padAttrs(c, c.padding).map((x) => '$pad        $x').join('\n'))
        ..writeln('$pad        android:orientation="vertical"')
        ..writeln('$pad        android:gravity="$gravity">');
      for (final ch in c.children) {
        out.write(_view(ch, depth: depth + 2, images: images, free: free));
      }
      out.writeln('$pad    </LinearLayout>');
    } else {
      // página cheia presa na tela: a lista/rolagem de dentro ocupa o resto (peso 1), igual à tela
      final page = top && fullPage(c);
      for (final ch in c.children) {
        out.write(_view(ch, horizontal: c.rowLayout, top: page, depth: depth + 1, images: images, free: free));
      }
    }
    out.writeln('$pad</$tag>');
    return out.toString();
  }

  /// layout_width que o gerador usaria sem a propriedade "Largura" (para o editor XML).
  static String defaultWidth(AppComponent c, {bool horizontal = false, bool free = false}) {
    final x = AppComponent.fromJson(c.toJson())
      ..width = ''
      ..children = [];
    final m = RegExp(r'android:layout_width="([^"]*)"').firstMatch(_view(x, horizontal: horizontal, free: free));
    return m?.group(1) ?? 'match_parent';
  }

  /// android:padding (igual nos lados) ou paddingLeft/Top/Right/Bottom.
  static List<String> _padAttrs(AppComponent c, int all) {
    final ps = c.paddingSides;
    if (ps == null) return ['android:padding="${all}dp"'];
    return [for (var i = 0; i < 4; i++) 'android:padding${const ['Left', 'Top', 'Right', 'Bottom'][i]}="${ps[i].clamp(0, 500)}dp"'];
  }

  static String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  /// Propriedades do painel "Básico" (largura, margem, rotação…) e atributos personalizados.
  static void _extraAttrs(AppComponent c, List<String> a, Set<String> images) {
    void put(String name, String value) {
      final i = a.indexWhere((x) => x.startsWith('$name='));
      final v = '$name="$value"';
      if (i >= 0) {
        a[i] = v;
      } else {
        a.add(v);
      }
    }

    final w = c.width.trim();
    if (w.isNotEmpty && c.weight <= 0) {
      final n = int.tryParse(w);
      put('android:layout_width', switch (w) { 'match' => 'match_parent', 'wrap' => 'wrap_content', _ => n != null ? '${n.clamp(0, 2000)}dp' : 'wrap_content' });
    }
    final ms = c.marginSides;
    if (ms != null) {
      a.removeWhere((x) => x.startsWith('android:layout_margin'));
      for (var i = 0; i < 4; i++) {
        a.add('android:layout_margin${const ['Left', 'Top', 'Right', 'Bottom'][i]}="${ms[i].clamp(0, 500)}dp"');
      }
    } else if (c.margin >= 0) {
      a.removeWhere((x) => x.startsWith('android:layout_margin'));
      a.add('android:layout_margin="${c.margin.clamp(0, 500)}dp"');
    }
    if (!c.type.isContainer && (c.padding != 8 || c.paddingSides != null)) {
      a.removeWhere((x) => x.startsWith('android:padding'));
      a.addAll(_padAttrs(c, c.padding.clamp(0, 500)));
    }
    const lg = {'start', 'center', 'end', 'top', 'bottom', 'center_horizontal', 'center_vertical'};
    if (c.layoutGravity.isNotEmpty && c.layoutGravity.split('|').every(lg.contains)) put('android:layout_gravity', c.layoutGravity);
    if (c.type.hasText) {
      if (c.lines > 0) put('android:lines', '${c.lines.clamp(1, 100)}');
      if (c.italic) put('android:textStyle', c.bold ? 'bold|italic' : 'italic');
    }
    final bg = drawableName(c.bgImage);
    if (bg.isNotEmpty && images.contains(c.bgImage.trim())) {
      a.removeWhere((x) => x.startsWith('android:backgroundTint='));
      put('android:background', '@drawable/$bg');
    }
    if (c.rotation != 0) put('android:rotation', _num(c.rotation));
    if (c.alpha != 1) put('android:alpha', _num(c.alpha.clamp(0, 1).toDouble()));
    if (c.translationX != 0) put('android:translationX', '${_num(c.translationX)}dp');
    if (c.translationY != 0) put('android:translationY', '${_num(c.translationY)}dp');
    if (c.scaleX != 1) put('android:scaleX', _num(c.scaleX));
    if (c.scaleY != 1) put('android:scaleY', _num(c.scaleY));
    for (final e in c.customAttrs.entries) {
      // o id não pode ser trocado por aqui (os blocos dependem dele)
      if (!AppComponent.validAttr.hasMatch(e.key) || e.key == 'android:id') continue;
      if (e.key.startsWith('app:') && !appAttrOk(e.key.substring(4), images)) continue; // sem AndroidX não existem
      if (!resourceOk(e.value, images)) continue; // avisado em problems()
      put(e.key, attrValue(e.value));
    }
  }

  // ---------------------------------------------------------------------------
  // Java
  // ---------------------------------------------------------------------------
  static String activity(AppProject p, AppScreen s) {
    p.link();
    return _JavaScreen(p, s).build();
  }

  /// Java dos blocos encaixados num evento (para o botão <> do editor de blocos).
  static String actionsJava(AppProject p, AppScreen s, List<AppAction> list, {List<String> args = const [], bool inItem = false}) {
    final j = _JavaScreen(p, s);
    final names = {for (final a in realArgs(args)) a.split(':').first: a.split(':').first};
    j._event(names, inItem: inItem, returns: funcReturnOf(args));
    final b = StringBuffer();
    try {
      j.actions(b, list, 0, inItem: inItem);
    } catch (e) {
      b.writeln('// não deu para gerar: $e');
    }
    return b.toString();
  }

  /// Motivo de uma ação não funcionar nesta tela (null = ok).
  static String? checkAction(AppProject p, AppScreen s, AppAction a, {List<String> args = const []}) {
    // "nome:tipo" (More Blocks) ou só "nome"
    final names = <String, String>{}, types = <String, String>{};
    for (final x in realArgs(args)) {
      final i = x.indexOf(':');
      final n = i < 0 ? x : x.substring(0, i);
      names[n] = n;
      if (i >= 0) types[n] = x.substring(i + 1);
    }
    return (_JavaScreen(p, s).._event(names, types: types, returns: funcReturnOf(args))).check(a);
  }

  /// Problemas que impedem ou atrapalham o build (mostrados antes de compilar).
  /// Onde está a ação na tela (para mensagens): "Ao abrir a tela", "botao1: Ao tocar"...
  static String _whereIs(AppScreen s, AppAction a) {
    bool has(List<AppAction> l) => _all(l).any((x) => identical(x, a));
    if (has(s.onOpen)) return 'Ao abrir a tela';
    if (has(s.onFab)) return 'Ao tocar no FAB';
    for (final c in s.all) {
      for (final e in c.events.entries) {
        if (has(e.value)) return '${c.id}: ${e.key.label}';
      }
    }
    for (final f in s.funcs) {
      if (has(f.actions)) return 'More Block ${f.name}';
    }
    return '';
  }

  static List<String> problems(AppProject p) {
    p.link();
    final out = <String>[];
    if (!AppProject.validPackage.hasMatch(p.packageName)) out.add('Pacote inválido: ${p.packageName}');
    for (final (label, x) in [('dentro de <manifest>', p.manifestTop), ('dentro de <application>', p.manifestApp)]) {
      final w = manifestXmlProblem(x);
      if (w != null) out.add('Manifesto ($label): $w');
    }
    if (_JavaScreen.usesFirebase(p) && !p.firebaseOn) {
      out.add('Firebase: coloque a URL do Realtime Database em Configurações do app > Firebase');
    }
    for (final s in p.screens) {
      if (s.drawer.isNotEmpty && p.customView(s.drawer) == null) {
        out.add('${s.name}: o menu lateral usa a Custom View "${s.drawer}", que não existe');
      }
      if (s.isFragment && identical(s, launcherScreen(p))) {
        out.add('${s.name}: o app precisa de uma tela Activity para abrir (um ${s.type.label} só aparece dentro de outra tela)');
      }
      if (!hasDrawer(p, s) &&
          actionsOf(s).any((a) => a.block != null && _usesOps(a.block!, const {'openDrawer', 'closeDrawer', 'isDrawerOpen'}))) {
        out.add('${s.name}: os blocos do menu lateral precisam do menu lateral ligado na tela (Opções da tela > Menu lateral)');
      }
      for (final v in s.vars.where((v) => v.kind == VarKind.bottomSheet || v.kind == VarKind.floatingMenu)) {
        final panel = s.find(v.panelId);
        if (panel == null || panel.isIncluded) {
          out.add('${s.name}: o ${v.kind == VarKind.bottomSheet ? 'BottomSheet' : 'menu flutuante'} "${v.name}" precisa do id de um layout da tela em "extra" (ex.: linear_painel)');
        }
      }
    }
    for (final e in p.javaFiles.entries) {
      final cls = e.key.replaceAll('.java', '');
      if (!RegExp('(class|interface|enum)\\s+$cls\\b').hasMatch(e.value)) {
        out.add('Java ${e.key}: precisa declarar "class $cls" (o nome do arquivo e da classe devem ser iguais).');
      }
      final w = JavaDraft.problem(e.value);
      if (w != null) out.add('Java ${e.key}: $w');
    }
    for (final c in p.customBlocks) {
      final w = c.problem;
      if (w != null) out.add('Meu bloco "${c.name}": $w');
    }
    final names = <String>{};
    for (final s in p.screens) {
      if (!AppScreen.validName.hasMatch(s.name)) out.add('Nome de tela inválido: "${s.name}"');
      if (!names.add(s.name)) out.add('Tela repetida: ${s.name}');
      final ids = <String>{};
      for (final c in s.all) {
        if (c.isIncluded) {
          if (!ids.add(c.id)) out.add('${s.name}: o widget "${c.innerId}" do include "${c.includeOf}" vira "${c.id}", que já existe na tela');
          continue;
        }
        if (c.type == CompType.include && p.customView(c.itemLayout) == null) {
          out.add('${s.name}: o include "${c.id}" não tem Custom View escolhida (ou ela não existe)');
        }
        if (!AppComponent.validId.hasMatch(c.id)) out.add('${s.name}: id inválido "${c.id}"');
        if (_reserved.contains(c.id)) out.add('${s.name}: o id "${c.id}" é reservado');
        if (!ids.add(c.id)) out.add('${s.name}: id repetido "${c.id}"');
        for (final e in c.customAttrs.entries) {
          if (!resourceOk(e.value, drawables(p))) {
            out.add('${s.name}: ${c.id}: atributo ${e.key}="${e.value}" ignorado (o recurso não existe no projeto).');
          }
        }
      }
      for (final v in s.vars) {
        if (v.kind != VarKind.custom && !ScreenVar.validName.hasMatch(v.name)) out.add('${s.name}: variável com nome inválido "${v.name}"');
        if (ids.contains(v.name)) out.add('${s.name}: a variável "${v.name}" tem o mesmo nome de um componente');
      }
      final j = _JavaScreen(p, s);
      void scan(List<AppAction> l) {
        for (final a in _all(l)) {
          final w = j.check(a);
          if (w != null) out.add('${s.name}: ${a.type.label}: $w');
        }
      }

      // Java que usa componentes do Sketchware que não existem aqui (ex.: RequestNetwork)
      for (final a in actionsOf(s)) {
        final code = a.type == ActionType.java ? a.code : (a.block == null ? '' : a.block!.params.whereType<String>().join(' '));
        final rn = {
          for (final v in s.vars) if (v.kind == VarKind.requestNetwork) '_${v.name}_request_listener',
          for (final v in s.vars) if (v.kind == VarKind.firebase) '_${v.name}_child_listener',
          if (_JavaScreen.usesFirebase(p)) 'FirebaseDatabase',
        };
        final m = RegExp(r'\b(_\w+_request_listener|RequestNetwork\w*|_\w+_child_listener|FirebaseDatabase|_\w+_(?:onCompleteListener|upload_progress_listener))\b')
            .allMatches(code)
            .where((m) => !(rn.contains(m.group(1)) || (rn.isNotEmpty && m.group(1)!.startsWith('RequestNetwork'))))
            .firstOrNull;
        if (m != null) {
          final line = code.split('\n').firstWhere((l) => l.contains(m.group(1)!), orElse: () => '').trim();
          final at = _whereIs(s, a);
          out.add('${s.name}${at.isEmpty ? '' : ' → $at'}: o código Java "${line.length > 60 ? '${line.substring(0, 60)}…' : line}" usa "${m.group(1)}", que é de um componente do Sketchware que este criador não tem. '
              '${m.group(1)!.contains('equest') ? 'Crie um componente RequestNetwork com esse nome (aba Componentes) ou troque pelo bloco "internet método … ao responder" (categoria Internet).' : 'Apague esse código ou troque por blocos.'}');
        }
      }
      j._event(const {});
      scan(s.onOpen);
      scan(s.onFab);
      for (final e in s.activityEvents.entries) {
        j._event(AppScreen.activityEventArgs(e.key), types: const {'title': 's'});
        scan(e.value);
      }
      j._event(const {});
      for (final c in s.all) {
        for (final e in c.events.entries) {
          if (e.key == EventType.bindItem) {
            if (e.value.isEmpty) continue;
            final v = p.customView(c.itemLayout);
            if (v == null) {
              out.add('${s.name}: a lista "${c.id}" tem blocos "ao montar cada item" mas não tem Custom View de item escolhida');
              continue;
            }
            final jb = _JavaScreen(p, p.bindScreen(s, c)).._event(_JavaScreen.argsOf(e.key));
            for (final a in _all(e.value)) {
              final w = jb.check(a);
              if (w != null) out.add('${s.name}: ${a.type.label}: $w');
            }
            continue;
          }
          j._event(_JavaScreen.argsOf(e.key));
          scan(e.value);
        }
      }
      for (final v in s.vars) {
        for (final e in v.kind.events) {
          final l = v.events[e.name];
          if (l == null || l.isEmpty) continue;
          j._event({for (final a in e.args.entries) a.key: a.value.$1}, types: {for (final a in e.args.entries) a.key: a.value.$2});
          scan(l);
        }
      }
      for (final v in p.customViews.where((v) => v.name == s.name)) {
        out.add('Custom View "${v.name}" tem o mesmo nome de uma tela');
      }
      final fnames = <String>{};
      for (final f in s.funcs) {
        final w = f.problem;
        if (w != null) out.add('${s.name}: More Block "${f.name}": $w');
        if (!fnames.add(f.name)) out.add('${s.name}: More Block repetido "${f.name}"');
        final (a, ty) = funcArgs(f);
        j._event(a, types: ty, returns: f.returns);
        scan(f.actions);
        j._event(const {});
      }
    }
    return out;
  }

  /// Conserta sozinho (sem IA) o que o diagnóstico acha e tem conserto certo, como no projeto de terceiros
  /// que a IA não dava conta: tela de destino errada vai para a parecida, nome de chave inválido é limpo,
  /// fonte que não veio volta à padrão, Java com nome de arquivo diferente da classe é renomeado e
  /// ação/bloco que usa componente, variável ou More Block que não existem (ou com campo vazio) fica DESATIVADO,
  /// com o original guardado dentro (nada se perde; a IA e você trocam por um bloco certo depois).
  /// Devolve o que fez, uma linha por conserto (vazio = nada a consertar).
  static List<String> autoFix(AppProject p) {
    p.link();
    final done = <String>[];
    // Java: o arquivo tem de ter o nome da classe
    for (final e in p.javaFiles.entries.toList()) {
      final cls = e.key.replaceAll('.java', '');
      if (RegExp('(class|interface|enum)\\s+$cls\\b').hasMatch(e.value)) continue;
      final m = RegExp(r'(?:public\s+)?(?:final\s+|abstract\s+)?(?:class|interface|enum)\s+([A-Z][A-Za-z0-9_]*)').firstMatch(e.value);
      final to = m == null ? null : '${m.group(1)}.java';
      if (to != null && AppProject.validJavaFile.hasMatch(to) && !p.javaFiles.containsKey(to)) {
        p.javaFiles
          ..remove(e.key)
          ..[to] = e.value;
        done.add('Java: ${e.key} virou $to (nome igual ao da classe).');
      }
    }
    String norm(String x) {
      const from = 'áàâãäéèêëíìîïóòôõöúùûüç', to = 'aaaaaeeeeiiiiooooouuuuc';
      final b = StringBuffer();
      for (final ch in x.toLowerCase().split('')) {
        final i = from.indexOf(ch);
        b.write(i >= 0 ? to[i] : ch);
      }
      return b.toString().replaceAll(RegExp(r'[^a-z0-9]'), '');
    }

    const groups = [
      {'config', 'configuracao', 'configuracoes', 'ajuste', 'ajustes', 'settings', 'setting', 'opcoes', 'preferencias'},
      {'perfil', 'profile', 'conta', 'account', 'usuario'},
      {'inicio', 'home', 'main', 'principal'},
      {'sobre', 'about', 'info', 'informacoes'},
      {'login', 'entrar', 'signin', 'acesso'},
      {'cadastro', 'registro', 'register', 'signup', 'criarconta'},
      {'chat', 'conversa', 'mensagens', 'messages'},
      {'historico', 'history', 'historychat'},
      {'detalhe', 'detalhes', 'detail', 'details'},
      {'busca', 'pesquisa', 'search', 'procurar'},
    ];
    AppScreen? similar(String want, AppScreen from) {
      final w = norm(want);
      if (w.isEmpty) return null;
      final others = p.screens.where((x) => !identical(x, from)).toList();
      for (final x in others) {
        final n = norm(x.name), t = norm(x.title);
        if (n == w || t == w) return x;
        if (w.length >= 4 && (n.contains(w) || w.contains(n) && n.length >= 4 || t.contains(w))) return x;
      }
      for (final g in groups.where((g) => g.contains(w))) {
        for (final x in others) {
          if (g.contains(norm(x.name)) || g.contains(norm(x.title))) return x;
        }
      }
      return null;
    }

    final removable = RegExp(r'não existe|falta escolher|não tem texto|não é uma|não é caixa|bloco vazio');
    for (final s in p.screens) {
      String where = '';
      void fixList(List<AppAction> l, _JavaScreen j) {
        for (var i = l.length - 1; i >= 0; i--) {
          final a = l[i];
          fixList(a.then, j);
          fixList(a.otherwise, j);
          if (a.block?.op == 'javaOff') continue; // já desativado: o original guardado fica como está
          if (a.block != null) {
            fixList(a.block!.sub1, j);
            fixList(a.block!.sub2, j);
          }
          var w = j.check(a);
          if (w == null) continue;
          final label = a.block != null ? 'bloco "${a.block!.render().split('\n').first}"' : '"${a.type.label}"';
          if (a.type == ActionType.goTo) {
            final to = similar(a.screen, s);
            if (to != null) {
              done.add('${s.name}$where: "Ir para outra tela" ia para "${a.screen}", que não existe; agora vai para "${to.name}".');
              a.screen = to.name;
              continue;
            }
          }
          if (const {ActionType.save, ActionType.numSet, ActionType.numAdd}.contains(a.type) && w.startsWith('nome')) {
            var k = a.key.trim().replaceAll(RegExp(r'[^A-Za-z0-9_]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
            if (k.isEmpty) k = 'dados';
            done.add('${s.name}$where: ${a.type.label} com nome "${a.key}" inválido; agora usa "$k".');
            a.key = k;
            continue;
          }
          final b = a.block;
          if (b != null) {
            final font = RegExp(r'fonte "([^"]+)" não está').firstMatch(w);
            if (font != null) {
              final f = font.group(1)!;
              for (var k = 0; k < b.params.length; k++) {
                if (b.params[k] == f) b.params[k] = 'default_font';
              }
              w = j.check(a);
              done.add('${s.name}$where: a fonte "$f" não está no projeto; o bloco usa a fonte padrão (adicione a fonte em Fontes para voltar).');
              if (w == null) continue;
            }
            if (b.op == 'javaOff') continue; // código desativado na importação: fica para você decidir
          }
          if (removable.hasMatch(w) || (b != null && RegExp(r'drawable "[^"]+" não está').hasMatch(w))) {
            l[i] = AppAction.ofBlock(Block(
              op: 'javaOff',
              spec: 'Desativado no conserto ($w): ${label.replaceAll('"', '')}',
              type: ' ',
              params: ['// desativado no conserto: $w'],
              sub1: [a],
            ));
            done.add('${s.name}$where: $label desativado, com o original guardado ($w).');
          }
        }
      }

      final j = _JavaScreen(p, s);
      j._event(const {});
      where = ' (ao abrir)';
      fixList(s.onOpen, j);
      where = ' (botão flutuante)';
      fixList(s.onFab, j);
      for (final e in s.activityEvents.entries) {
        where = ' (${e.key})';
        j._event(AppScreen.activityEventArgs(e.key), types: const {'title': 's'});
        fixList(e.value, j);
      }
      j._event(const {});
      for (final c in s.all) {
        for (final e in c.events.entries) {
          where = ' → ${c.id}';
          if (e.key == EventType.bindItem) {
            if (p.customView(c.itemLayout) == null) continue;
            fixList(e.value, _JavaScreen(p, p.bindScreen(s, c)).._event(_JavaScreen.argsOf(e.key)));
            continue;
          }
          j._event(_JavaScreen.argsOf(e.key));
          fixList(e.value, j);
        }
      }
      for (final f in s.funcs) {
        where = ' (More Block ${f.name})';
        final (a, ty) = funcArgs(f);
        j._event(a, types: ty, returns: f.returns);
        fixList(f.actions, j);
        j._event(const {});
      }
    }
    return done;
  }

  static const _reserved = {'raiz', 'intent', 'class', 'new', 'int', 'double', 'string', 'public', 'private', 'return', 'if', 'else', 'for', 'while', 'this', 'super', 'final', 'static', 'void', 'null', 'true', 'false'};

  // ---------------------------------------------------------------------------
  // util
  // ---------------------------------------------------------------------------
  static String hex(int argb) => '#${(argb & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

  static int darken(int argb) {
    int ch(int shift) => (((argb >> shift) & 0xFF) * 0.8).round() << shift;
    return (argb & 0xFF000000) | ch(16) | ch(8) | ch(0);
  }

  /// Cor clara da mesma família (fundo de "container" do Material 3).
  static int lighten(int argb) {
    int ch(int shift) {
      final v = (argb >> shift) & 0xFF;
      return (v + ((255 - v) * 0.75)).round() << shift;
    }

    return 0xFF000000 | ch(16) | ch(8) | ch(0);
  }

  /// Branco ou preto, o que ler melhor por cima de [argb].
  static String _onColor(int argb) {
    final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
    return (0.299 * r + 0.587 * g + 0.114 * b) > 160 ? '#FF000000' : '#FFFFFFFF';
  }

  /// Imagens + drawables XML do projeto (nomes que valem em @drawable/…), e "@tipo/nome" dos outros recursos XML.
  static Set<String> drawables(AppProject p) => {
        ...p.images.keys,
        ...p.xmlDrawables,
        for (final k in p.resFiles.keys)
          if (AppProject.validResFile.hasMatch(k) && !k.startsWith('values'))
            '@${k.substring(0, k.indexOf('/')).split('-').first}/${k.substring(k.indexOf('/') + 1, k.length - 4)}',
        for (final n in _valueNames(p)) n,
        if (usesAndroidx(p)) '?attr',
      };

  static final _valueItem = RegExp(r'<(color|string|dimen|style|integer|bool)\s+name="([A-Za-z0-9_.]+)"');

  /// "@color/x", "@string/y", "@dimen/z"… declarados nos values/*.xml do projeto.
  static Iterable<String> _valueNames(AppProject p) sync* {
    for (final e in p.resFiles.entries) {
      if (!e.key.startsWith('values')) continue;
      for (final m in _valueItem.allMatches(e.value)) {
        yield '@${m[1]}/${m[2]}';
      }
    }
  }

  /// `app:<nome>` existe no app gerado: só com AndroidX/Material e só se a biblioteca declara o atributo
  /// (civ_*, ticker_*… de bibliotecas que o Criador não tem quebram o aapt2; a view já virou um widget comum).
  static bool appAttrOk(String name, Set<String> images) => images.contains('?attr') && AndroidxAttrs.has(name);

  /// Referência de recurso num atributo personalizado que o app gerado tem.
  static bool resourceOk(String v, Set<String> images) {
    final t = v.trim();
    if (!t.startsWith('@') && !t.startsWith('?')) return true;
    if (t.startsWith('@android:') || t.startsWith('?android:') || t.startsWith('@+id/') || t.startsWith('@id/')) return true;
    // atributos do tema (?attr/colorOnPrimary, ?attr/materialButtonOutlinedStyle) só com AppCompat/Material
    if (t.startsWith('?')) return images.contains('?attr');
    if (t.startsWith('@drawable/')) return images.map(drawableName).contains(t.substring(10));
    if (t == '@string/app_name') return true;
    return images.contains(t);
  }

  /// Valor cru de atributo XML (aceita @drawable/…, ?attr/…): só escapa o que quebraria o XML.
  static String attrValue(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll('\n', ' ');

  static String xmlText(String s) {
    var t = s
        .replaceAll('\\', '\\\\')
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '\\&quot;')
        .replaceAll("'", "\\'")
        .replaceAll('\n', '\\n');
    if (t.startsWith('@') || t.startsWith('?')) t = '\\$t';
    return t;
  }

  static String javaStr(String s) =>
      '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n').replaceAll('\r', '').replaceAll('\t', '\\t')}"';

  // ---------------------------------------------------------------------------
  // Ícone 192x192: cor do app + inicial.
  // ---------------------------------------------------------------------------
  /// Logo escolhida (PNG) ou ícone gerado com a inicial.
  static Uint8List appIcon(AppProject p) {
    if (p.icon.isNotEmpty) {
      try {
        final b = base64Decode(p.icon);
        if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50) return b;
      } catch (_) {}
    }
    return iconPng(p.color, p.name);
  }

  static Uint8List iconPng(int color, String name, {int size = 192}) {
    final r = (color >> 16) & 0xFF, g = (color >> 8) & 0xFF, bl = color & 0xFF;
    final px = Uint8List(size * size * 4);
    final rad = size * 0.22;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        // cantos arredondados
        final cx = max(0.0, max(rad - x - 0.5, x + 0.5 - (size - rad)));
        final cy = max(0.0, max(rad - y - 0.5, y + 0.5 - (size - rad)));
        // a borda da curva fica meio transparente, para não sair em degraus
        final cover = (rad - sqrt(cx * cx + cy * cy) + 0.5).clamp(0.0, 1.0);
        if (cover == 0) continue;
        final i = (y * size + x) * 4;
        px[i] = r;
        px[i + 1] = g;
        px[i + 2] = bl;
        px[i + 3] = cx == 0 || cy == 0 ? 255 : (cover * 255).round();
      }
    }
    _iconLetter(px, size, name);
    final raw = BytesBuilder();
    for (var y = 0; y < size; y++) {
      raw.addByte(0);
      raw.add(px.sublist(y * size * 4, (y + 1) * size * 4));
    }
    final out = BytesBuilder()..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    void chunk(String type, List<int> data) {
      out.add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List());
      final td = [...ascii.encode(type), ...data];
      out.add(td);
      out.add((ByteData(4)..setUint32(0, getCrc32(td))).buffer.asUint8List());
    }

    chunk('IHDR', (ByteData(13)
          ..setUint32(0, size)
          ..setUint32(4, size)
          ..setUint8(8, 8)
          ..setUint8(9, 6))
        .buffer
        .asUint8List());
    chunk('IDAT', const ZLibEncoder().encode(raw.toBytes()));
    chunk('IEND', const []);
    return out.toBytes();
  }

  /// Inicial do app no meio do ícone, em branco. A letra vem da fonte de 48 px do pacote image: ampliada e com
  /// a borda refeita (transição de cerca de 1 px), sai lisa e um pouco mais grossa que a original.
  static void _iconLetter(Uint8List px, int size, String name) {
    final t = name.trim();
    final font = img.arial48.characters;
    // a fonte só tem letras sem acento: "Éden" usa o E
    var ch = t.isEmpty ? 'A' : String.fromCharCode(t.runes.first).toUpperCase();
    const plain = {'A': 'ÀÁÂÃÄÅ', 'C': 'Ç', 'E': 'ÈÉÊË', 'I': 'ÌÍÎÏ', 'N': 'Ñ', 'O': 'ÒÓÔÕÖ', 'U': 'ÙÚÛÜ', 'Y': 'Ý'};
    ch = plain.entries.where((e) => e.value.contains(ch)).firstOrNull?.key ?? ch;
    final g = font[ch.runes.first] ?? font[0x41]!;
    final src = g.image;
    double at(int x, int y) => x < 0 || y < 0 || x >= src.width || y >= src.height ? 0 : src.getPixel(x, y).a / 255;
    // desfoque leve: é ele que tira os degraus ao ampliar
    const k = [1, 2, 1];
    final soft = [
      for (var y = -2; y < src.height + 2; y++)
        [
          for (var x = -2; x < src.width + 2; x++)
            [for (var j = 0; j < 3; j++) for (var i = 0; i < 3; i++) at(x + i - 1, y + j - 1) * k[i] * k[j]].reduce((a, b) => a + b) / 16,
        ],
    ];
    double softAt(int x, int y) => y < 0 || y >= soft.length || x < 0 || x >= soft[0].length ? 0 : soft[y][x];
    // área pintada da letra, para centralizar pelo desenho e não pela caixa da fonte
    var x0 = src.width, x1 = 0, y0 = src.height, y1 = 0;
    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        if (at(x, y) < 0.5) continue;
        if (x < x0) x0 = x;
        if (x + 1 > x1) x1 = x + 1;
        if (y < y0) y0 = y;
        if (y + 1 > y1) y1 = y + 1;
      }
    }
    if (x1 <= x0 || y1 <= y0) return;
    final scale = min(size * 0.56 / (y1 - y0), size * 0.66 / (x1 - x0));
    final mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        // ponto da letra (a grade "soft" tem 2 px de folga em volta)
        final sx = (x + 0.5 - size / 2) / scale + mx - 0.5 + 2, sy = (y + 0.5 - size / 2) / scale + my - 0.5 + 2;
        final ix = sx.floor(), iy = sy.floor();
        final fx = sx - ix, fy = sy - iy;
        final v = (softAt(ix, iy) * (1 - fx) + softAt(ix + 1, iy) * fx) * (1 - fy) +
            (softAt(ix, iy + 1) * (1 - fx) + softAt(ix + 1, iy + 1) * fx) * fy;
        final a = ((v - 0.36) * scale / 0.5 + 0.5).clamp(0.0, 1.0);
        if (a == 0) continue;
        final i = (y * size + x) * 4;
        for (var c = 0; c < 3; c++) {
          px[i + c] = (px[i + c] + (255 - px[i + c]) * a).round();
        }
      }
    }
  }
}

/// Gera a Activity de uma tela.
class _JavaScreen {
  _JavaScreen(this.p, this.s) {
    useProjectBlocks(p.customBlocks);
  }
  final AppProject p;
  final AppScreen s;

  AppComponent? comp(String id) => s.all.where((c) => c.id == id).firstOrNull;

  bool _ctxInItem = false;
  String? _ctxItemList;
  late final BlockJava bj =
      BlockJava(p, s, (b, l, i) => actions(b, l, i, inItem: _ctxInItem, itemList: _ctxItemList));

  static Map<String, String> argsOf(EventType e) => switch (e) {
        EventType.click => const {},
        EventType.change => const {'isChecked': '_marcado'},
        EventType.itemClick || EventType.itemLongClick => const {'position': '_pos'},
        EventType.progress => const {'progressValue': '_progresso'},
        EventType.itemSelect => const {'position': '_pos'},
        EventType.bindItem => const {'position': '_position', '@view': '_view'},
        EventType.querySubmit || EventType.queryChange => const {'charSeq': '_charSeq'},
        EventType.videoEnd || EventType.refresh => const {},
        EventType.tabSelected => const {'position': '_position'},
        EventType.navSelected => const {'itemId': '_itemId'},
        EventType.longClick => const {},
        EventType.textChange => const {'charSeq': '_charSeq'},
        EventType.pageSelected => const {'position': '_position'},
        EventType.startTouch || EventType.stopTouch || EventType.videoPrepared => const {},
        EventType.videoError => const {'what': '_what', 'extra': '_extra'},
        EventType.dateChange => const {'year': '_year', 'month': '_month', 'day': '_day'},
        EventType.timeChange => const {'hour': '_hour', 'minute': '_minute'},
        EventType.patternDone || EventType.patternProgress => const {'pattern': '_pattern', '@pontos': '_pontos'},
        EventType.patternStart || EventType.patternClear => const {},
        EventType.letterSelected => const {'letter': '_letter'},
      };

  void _event(Map<String, String> args,
      {bool inItem = false, String? itemList, Map<String, String> types = const {}, String? returns}) {
    bj.args = args;
    bj.argTypes = types;
    bj.funcReturn = returns;
    _ctxInItem = inItem;
    _ctxItemList = itemList;
  }

  static String numVar(String k) => 'num_${k.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}';

  /// Texto com {marcadores} -> expressão Java String.
  String expr(String text, {bool inItem = false}) {
    if (text.isEmpty) return '""';
    final parts = <String>[];
    var last = 0;
    for (final m in RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*(?::[A-Za-z0-9_]+)?)\}').allMatches(text)) {
      if (m.start > last) parts.add(CodeGen.javaStr(text.substring(last, m.start)));
      parts.add(_token(m.group(1)!, inItem) ?? CodeGen.javaStr(m.group(0)!));
      last = m.end;
    }
    if (last < text.length) parts.add(CodeGen.javaStr(text.substring(last)));
    if (parts.length == 1 && parts.first.startsWith('"')) return parts.first;
    return '("" + ${parts.join(' + ')})';
  }

  String? _token(String t, bool inItem) {
    if (t.startsWith('num:')) return '_fmt(${numVar(t.substring(4))})';
    if (t.startsWith('salvo:')) return '_prefs.getString(${CodeGen.javaStr(t.substring(6))}, "")';
    if (t == 'item') return inItem ? '_item' : '""';
    final c = comp(t);
    if (c == null) return null;
    return switch (c.type) {
      CompType.text ||
      CompType.button ||
      CompType.input ||
      CompType.materialButton ||
      CompType.autoComplete ||
      CompType.multiAutoComplete ||
      CompType.textInput =>
        '${c.id}.getText().toString()',
      CompType.search => '${c.id}.getQuery().toString()',
      CompType.checkbox || CompType.toggle || CompType.radio => '(${c.id}.isChecked() ? "sim" : "não")',
      CompType.list || CompType.grid => 'String.valueOf(${c.id}_itens.size())',
      CompType.seek || CompType.progress => 'String.valueOf(${c.id}.getProgress())',
      CompType.rating => 'String.valueOf((int) ${c.id}.getRating())',
      CompType.spinner => 'String.valueOf(${c.id}.getSelectedItem())',
      _ => null,
    };
  }

  /// Variáveis numéricas usadas na tela.
  Set<String> numVars() {
    final out = <String>{};
    for (final a in CodeGen.actionsOf(s)) {
      if (a.type == ActionType.numSet || a.type == ActionType.numAdd) out.add(a.key);
      for (final t in [a.text, a.text2]) {
        for (final m in RegExp(r'\{num:([A-Za-z0-9_]+)\}').allMatches(t)) {
          out.add(m.group(1)!);
        }
      }
    }
    out.removeWhere((k) => k.isEmpty);
    return out;
  }

  /// Motivo para uma ação não gerar código (null = ok).
  String? check(AppAction a) {
    if (a.type == ActionType.block) return a.block == null ? 'bloco vazio' : bj.check(a.block!);
    bool isText(AppComponent? c) => c != null && c.type.hasText;
    switch (a.type) {
      case ActionType.setText || ActionType.clearField:
        if (!isText(comp(a.target))) return 'componente "${a.target}" não existe ou não tem texto';
      case ActionType.show || ActionType.hide:
        if (comp(a.target) == null) return 'componente "${a.target}" não existe';
      case ActionType.goTo:
        if (p.screen(a.screen) == null) return 'tela "${a.screen}" não existe';
      case ActionType.listAdd || ActionType.listClear || ActionType.listRemoveItem:
        if (!(comp(a.target)?.type.isList ?? false)) return '"${a.target}" não é uma Lista';
      case ActionType.webLoad:
        if (comp(a.target)?.type != CompType.web) return '"${a.target}" não é uma Página web';
      case ActionType.save || ActionType.numSet || ActionType.numAdd:
        if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(a.key)) return 'nome "${a.key}" inválido (use letras, números e _)';
      case ActionType.ifCond:
        if (a.cond == 'marcado' && !const {CompType.checkbox, CompType.toggle}.contains(comp(a.text)?.type)) {
          return '"${a.text}" não é caixa de seleção/interruptor';
        }
      case ActionType.java:
        return JavaDraft.problem(a.code);
      default:
    }
    return null;
  }

  void actions(StringBuffer b, List<AppAction> list, int ind, {bool inItem = false, String? itemList}) {
    final pad = ' ' * ind;
    for (final a in list) {
      if (a.type == ActionType.block) {
        if (a.block != null) bj.statement(b, a.block!, ind);
        continue;
      }
      final w = check(a);
      if (w != null) {
        b.writeln('$pad// ignorado (${a.type.label}): $w');
        continue;
      }
      String e(String t) => expr(t, inItem: inItem);
      switch (a.type) {
        case ActionType.toast:
          b.writeln('${pad}Toast.makeText(getApplicationContext(), ${e(a.text)}, Toast.LENGTH_SHORT).show();');
        case ActionType.setText:
          b.writeln('$pad${a.target}.setText(${e(a.text)});');
        case ActionType.clearField:
          b.writeln('$pad${a.target}.setText("");');
        case ActionType.show:
          b.writeln('$pad${a.target}.setVisibility(View.VISIBLE);');
        case ActionType.hide:
          b.writeln('$pad${a.target}.setVisibility(View.GONE);');
        case ActionType.goTo:
          final to = p.screen(a.screen)!;
          b.writeln(switch (to.type) {
            ScreenType.activity => '${pad}startActivity(new Intent(getApplicationContext(), ${to.activity}.class));',
            ScreenType.fragment =>
              '${pad}startActivity(new Intent(getApplicationContext(), ${FragmentJava.hostClass}.class).putExtra("${FragmentJava.hostExtra}", ${to.activity}.class.getName()));',
            _ => '${pad}new ${to.activity}().show(getSupportFragmentManager(), "${to.name}");',
          });
        case ActionType.back:
          b.writeln('${pad}finish();');
        case ActionType.dialog:
          b
            ..writeln('${pad}new AlertDialog.Builder(${s.activity}.this)')
            ..writeln('$pad        .setTitle(${e(a.text)})')
            ..writeln('$pad        .setMessage(${e(a.text2)})')
            ..writeln('$pad        .setPositiveButton("OK", null)')
            ..writeln('$pad        .show();');
        case ActionType.openUrl:
          b.writeln('${pad}_abrirLink(${e(a.text)});');
        case ActionType.shareText:
          b.writeln('${pad}_compartilhar(${e(a.text)});');
        case ActionType.vibrate:
          b.writeln('${pad}_vibrar(${a.number <= 0 ? 200 : a.number.round()});');
        case ActionType.save:
          b.writeln('${pad}_prefs.edit().putString(${CodeGen.javaStr(a.key)}, ${e(a.text)}).apply();');
        case ActionType.numSet:
          b.writeln('$pad${numVar(a.key)} = ${a.number};');
        case ActionType.numAdd:
          b.writeln('$pad${numVar(a.key)} += ${a.number};');
        case ActionType.listAdd:
          b
            ..writeln('$pad${a.target}_itens.add(${e(a.text)});')
            ..writeln('$pad${a.target}_adapter.notifyDataSetChanged();')
            ..writeln('${pad}_salvarLista_${a.target}();');
        case ActionType.listRemoveItem:
          if (inItem && itemList == a.target) {
            b.writeln('$pad${a.target}_itens.remove(_pos);');
          } else {
            b.writeln('${pad}if (!${a.target}_itens.isEmpty()) ${a.target}_itens.remove(${a.target}_itens.size() - 1);');
          }
          b
            ..writeln('$pad${a.target}_adapter.notifyDataSetChanged();')
            ..writeln('${pad}_salvarLista_${a.target}();');
        case ActionType.listClear:
          b
            ..writeln('$pad${a.target}_itens.clear();')
            ..writeln('$pad${a.target}_adapter.notifyDataSetChanged();')
            ..writeln('${pad}_salvarLista_${a.target}();');
        case ActionType.webLoad:
          b.writeln('$pad${a.target}.loadUrl(_url(${e(a.text)}));');
        case ActionType.ifCond:
          final l = e(a.text), r = e(a.text2);
          final cond = switch (a.cond) {
            'vazio' => '$l.trim().isEmpty()',
            'nao_vazio' => '!$l.trim().isEmpty()',
            'igual' => '$l.trim().equalsIgnoreCase($r.trim())',
            'diferente' => '!$l.trim().equalsIgnoreCase($r.trim())',
            'contem' => '$l.toLowerCase().contains($r.toLowerCase())',
            'maior' => '_num($l) > _num($r)',
            'menor' => '_num($l) < _num($r)',
            'marcado' => '${a.text}.isChecked()',
            _ => 'false',
          };
          b.writeln('${pad}if ($cond) {');
          actions(b, a.then, ind + 4, inItem: inItem, itemList: itemList);
          if (a.otherwise.isNotEmpty) {
            b.writeln('$pad} else {');
            actions(b, a.otherwise, ind + 4, inItem: inItem, itemList: itemList);
          }
          b.writeln('$pad}');
        case ActionType.java:
          b.writeln('$pad{');
          for (final l in a.code.split('\n')) {
            b.writeln(l.trim().isEmpty ? '' : '$pad    $l');
          }
          b.writeln('$pad}');
        case ActionType.block:
          break; // tratado acima
      }
    }
  }

  /// Adaptador da lista com Custom View (como a ListView personalizada do Sketchware).
  void _customAdapter(StringBuffer b, AppComponent c) {
    final v = p.customView(c.itemLayout);
    final bind = c.events[EventType.bindItem] ?? const <AppAction>[];
    b
      ..writeln('        ${c.id}_custom = new BaseAdapter() {')
      ..writeln('            @Override public int getCount() { return ${c.id}_dados.size(); }')
      ..writeln('            @Override public Object getItem(int _i) { return ${c.id}_dados.get(_i); }')
      ..writeln('            @Override public long getItemId(int _i) { return _i; }')
      ..writeln('            @Override public View getView(final int _position, View _v, ViewGroup _parent) {');
    if (v == null) {
      b
        ..writeln('                if (_v == null) _v = getLayoutInflater().inflate(android.R.layout.simple_list_item_1, _parent, false);')
        ..writeln('                ((TextView) _v).setText(String.valueOf(${c.id}_dados.get(_position)));');
    } else {
      b
        ..writeln('                if (_v == null) _v = getLayoutInflater().inflate(R.layout.${v.name}, _parent, false);')
        ..writeln('                final View _view = _v;')
        ..writeln('                final ArrayList<HashMap<String, Object>> _data = ${c.id}_dados;');
      for (final x in v.all) {
        b.writeln('                final ${x.type.javaClass} ${x.id} = (${x.type.javaClass}) _v.findViewById(R.id.${x.id});');
      }
      if (bind.isNotEmpty) {
        final j = _JavaScreen(p, p.bindScreen(s, c)).._event(argsOf(EventType.bindItem));
        j.actions(b, bind, 16);
      }
    }
    b
      ..writeln('                return _v;')
      ..writeln('            }')
      ..writeln('        };');
  }

  /// Views da Custom View do item e os blocos "ao montar cada item" (onBindCustomView).
  void _bindItem(StringBuffer b, AppComponent c, AppScreen v, int ind) {
    final pad = ' ' * ind;
    b.writeln('${pad}final ArrayList<HashMap<String, Object>> _data = ${c.id}_dados;');
    for (final x in v.all) {
      b.writeln('${pad}final ${x.type.javaClass} ${x.id} = (${x.type.javaClass}) _view.findViewById(R.id.${x.id});');
    }
    final bind = c.events[EventType.bindItem] ?? const <AppAction>[];
    if (bind.isNotEmpty) {
      final j = _JavaScreen(p, p.bindScreen(s, c)).._event(argsOf(EventType.bindItem));
      j.actions(b, bind, ind);
    }
  }

  /// Adaptador do RecyclerView com Custom View (como o do Sketchware Pro).
  void _recyclerAdapter(StringBuffer b, AppComponent c) {
    const rv = 'androidx.recyclerview.widget.RecyclerView';
    final v = p.customView(c.itemLayout);
    b
      ..writeln('        ${c.id}_custom = new $rv.Adapter<$rv.ViewHolder>() {')
      ..writeln('            @Override public int getItemCount() { return ${c.id}_dados.size(); }')
      ..writeln('            @Override public $rv.ViewHolder onCreateViewHolder(ViewGroup _parent, int _tipo) {');
    if (v == null) {
      b.writeln('                View _v = getLayoutInflater().inflate(android.R.layout.simple_list_item_1, _parent, false);');
    } else {
      b
        ..writeln('                View _v = getLayoutInflater().inflate(R.layout.${v.name}, _parent, false);')
        ..writeln('                _v.setLayoutParams(new $rv.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));');
    }
    b
      ..writeln('                return new $rv.ViewHolder(_v) {};')
      ..writeln('            }')
      ..writeln('            @Override public void onBindViewHolder($rv.ViewHolder _holder, final int _position) {')
      ..writeln('                final View _view = _holder.itemView;');
    if (v == null) {
      b.writeln('                ((TextView) _view).setText(String.valueOf(${c.id}_dados.get(_position)));');
    } else {
      _bindItem(b, c, v, 16);
    }
    b
      ..writeln('            }')
      ..writeln('        };');
  }

  /// Adaptador do ViewPager: cada página é a Custom View, montada com os dados da lista.
  void _pagerAdapter(StringBuffer b, AppComponent c) {
    final v = p.customView(c.itemLayout);
    b
      ..writeln('        ${c.id}_custom = new androidx.viewpager.widget.PagerAdapter() {')
      ..writeln('            @Override public int getCount() { return ${c.id}_dados.size(); }')
      ..writeln('            @Override public boolean isViewFromObject(View _v, Object _o) { return _v == _o; }')
      ..writeln('            @Override public void destroyItem(ViewGroup _parent, int _position, Object _o) { _parent.removeView((View) _o); }')
      ..writeln('            @Override public int getItemPosition(Object _o) { return POSITION_NONE; }')
      ..writeln('            @Override public Object instantiateItem(ViewGroup _parent, final int _position) {');
    if (v == null) {
      b
        ..writeln('                final View _view = getLayoutInflater().inflate(android.R.layout.simple_list_item_1, _parent, false);')
        ..writeln('                ((TextView) _view).setText(String.valueOf(${c.id}_dados.get(_position)));');
    } else {
      b.writeln('                final View _view = getLayoutInflater().inflate(R.layout.${v.name}, _parent, false);');
      _bindItem(b, c, v, 16);
    }
    b
      ..writeln('                _parent.addView(_view);')
      ..writeln('                return _view;')
      ..writeln('            }')
      ..writeln('        };');
  }

  /// Eventos dos componentes não-visuais (ObjectAnimator, SpeechToText, RequestNetwork).
  /// BottomSheet e menu flutuante: o layout da tela (já achado pelo findViewById) vira o painel.
  void _panels(StringBuffer b) {
    void body(VarEvent e, List<AppAction> l, int ind) {
      _event(const {});
      actions(b, l, ind);
    }

    for (final v in s.vars) {
      final n = v.name;
      final id = v.panelId;
      final panel = s.find(id);
      if (!const {VarKind.bottomSheet, VarKind.floatingMenu}.contains(v.kind)) continue;
      if (panel == null) continue; // CodeGen.problems avisa
      if (v.kind == VarKind.bottomSheet) {
        b
          ..writeln('        $n = new android.app.Dialog(this);')
          ..writeln('        $n.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);')
          ..writeln('        if ($id.getParent() != null) ((android.view.ViewGroup) $id.getParent()).removeView($id);')
          ..writeln('        $id.setVisibility(View.VISIBLE);');
        if (panel.background == 0 && panel.bgImage.isEmpty) {
          b
            ..writeln('        { android.graphics.drawable.GradientDrawable _g = new android.graphics.drawable.GradientDrawable();')
            ..writeln('          _g.setColor(Color.WHITE);')
            ..writeln('          float _r = 20 * getResources().getDisplayMetrics().density;')
            ..writeln('          _g.setCornerRadii(new float[] {_r, _r, _r, _r, 0, 0, 0, 0});')
            ..writeln('          $id.setBackground(_g); }');
        }
        b
          ..writeln('        $n.setContentView($id);')
          ..writeln('        if ($n.getWindow() != null) {')
          ..writeln('            $n.getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(Color.TRANSPARENT));')
          ..writeln('            $n.getWindow().setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT, android.view.ViewGroup.LayoutParams.WRAP_CONTENT);')
          ..writeln('            $n.getWindow().setGravity(android.view.Gravity.BOTTOM);')
          ..writeln('            $n.getWindow().getAttributes().windowAnimations = android.R.style.Animation_InputMethod;')
          ..writeln('        }');
        final l = v.events['onDismiss'] ?? const [];
        if (l.isNotEmpty) {
          b
            ..writeln('        $n.setOnDismissListener(new android.content.DialogInterface.OnDismissListener() {')
            ..writeln('            @Override public void onDismiss(android.content.DialogInterface _d) {');
          body(v.kind.events.first, l, 16);
          b
            ..writeln('            }')
            ..writeln('        });');
        }
      } else {
        b.writeln('        $n = new FloatingMenu(this, $id, ${v.overApps});');
        final o = v.events['onOpen'] ?? const [], c = v.events['onClose'] ?? const [];
        if (o.isNotEmpty || c.isNotEmpty) {
          b
            ..writeln('        $n.setListener(new FloatingMenu.Listener() {')
            ..writeln('            @Override public void onOpen() {');
          body(v.kind.events.first, o, 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onClose() {');
          body(v.kind.events.last, c, 16);
          b
            ..writeln('            }')
            ..writeln('        });');
        }
      }
    }
  }

  void _varEvents(StringBuffer b) {
    void body(VarEvent e, List<AppAction> l, int ind) {
      _event({for (final a in e.args.entries) a.key: a.value.$1}, types: {for (final a in e.args.entries) a.key: a.value.$2});
      actions(b, l, ind);
    }

    List<AppAction> ev(ScreenVar v, String n) => v.events[n] ?? const [];
    VarEvent def(ScreenVar v, String n) => v.kind.events.firstWhere((e) => e.name == n);
    for (final v in s.vars) {
      final n = v.name;
      switch (v.kind) {
        case VarKind.objectAnimator:
          if (!v.events.values.any((l) => l.isNotEmpty)) continue;
          b
            ..writeln('        $n.addListener(new Animator.AnimatorListener() {')
            ..writeln('            @Override public void onAnimationStart(Animator _param1) {');
          body(def(v, 'onAnimationStart'), ev(v, 'onAnimationStart'), 16);
          b.writeln('            }');
          b.writeln('            @Override public void onAnimationEnd(Animator _param1) {');
          body(def(v, 'onAnimationEnd'), ev(v, 'onAnimationEnd'), 16);
          b.writeln('            }');
          b.writeln('            @Override public void onAnimationCancel(Animator _param1) {');
          body(def(v, 'onAnimationCancel'), ev(v, 'onAnimationCancel'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onAnimationRepeat(Animator _param1) {}')
            ..writeln('        });');
        case VarKind.speechToText:
          b
            ..writeln('        $n.setRecognitionListener(new RecognitionListener() {')
            ..writeln('            @Override public void onReadyForSpeech(Bundle _p) {}')
            ..writeln('            @Override public void onBeginningOfSpeech() {}')
            ..writeln('            @Override public void onRmsChanged(float _p) {}')
            ..writeln('            @Override public void onBufferReceived(byte[] _p) {}')
            ..writeln('            @Override public void onEndOfSpeech() {}')
            ..writeln('            @Override public void onPartialResults(Bundle _p) {}')
            ..writeln('            @Override public void onEvent(int _p1, Bundle _p2) {}')
            ..writeln('            @Override public void onResults(Bundle _param1) {')
            ..writeln('                final ArrayList<String> _results = _param1.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);')
            ..writeln('                final String _result = _results == null || _results.isEmpty() ? "" : _results.get(0);');
          body(def(v, 'onSpeechResult'), ev(v, 'onSpeechResult'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onError(int _param1) {')
            ..writeln('                final String _errorMessage = _erroDeFala(_param1);');
          body(def(v, 'onSpeechError'), ev(v, 'onSpeechError'), 16);
          b
            ..writeln('            }')
            ..writeln('        });');
        case VarKind.requestNetwork:
          b
            ..writeln('        _${n}_request_listener = new RequestNetwork.RequestListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onResponse(String _param1, String _param2, HashMap<String, Object> _param3) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final String _response = _param2;')
            ..writeln('                final HashMap<String, Object> _responseHeaders = _param3;');
          body(def(v, 'onResponse'), ev(v, 'onResponse'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override')
            ..writeln('            public void onErrorResponse(String _param1, String _param2) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final String _message = _param2;');
          body(def(v, 'onErrorResponse'), ev(v, 'onErrorResponse'), 16);
          b
            ..writeln('            }')
            ..writeln('        };');
        case VarKind.firebase:
          // como o Sketchware: o listener é ligado ao abrir a tela (só se algum evento tiver blocos)
          b.writeln('        _${n}_child_listener = new ChildEventListener() {');
          for (final e in const ['onChildAdded', 'onChildChanged', 'onChildRemoved']) {
            b
              ..writeln('            @Override')
              ..writeln(e == 'onChildRemoved'
                  ? '            public void $e(DataSnapshot _param1) {'
                  : '            public void $e(DataSnapshot _param1, String _param2) {')
              ..writeln('                GenericTypeIndicator<HashMap<String, Object>> _ind = new GenericTypeIndicator<HashMap<String, Object>>() {};')
              ..writeln('                final String _childKey = _param1.getKey();')
              ..writeln('                final HashMap<String, Object> _childValue = _param1.getValue(_ind);');
            body(def(v, e), ev(v, e), 16);
            b.writeln('            }');
          }
          b
            ..writeln('            @Override public void onChildMoved(DataSnapshot _param1, String _param2) {}')
            ..writeln('            @Override')
            ..writeln('            public void onCancelled(DatabaseError _param1) {')
            ..writeln('                final double _errorCode = _param1.getCode();')
            ..writeln('                final String _errorMessage = _param1.getMessage();');
          body(def(v, 'onCancelled'), ev(v, 'onCancelled'), 16);
          b
            ..writeln('            }')
            ..writeln('        };');
          if (v.events.values.any((l) => l.isNotEmpty)) b.writeln('        $n.addChildEventListener(_${n}_child_listener);');
        case VarKind.firebaseAuth:
          for (final (e, field, type) in const [
            ('onCreateUserComplete', 'create_user', 'AuthResult'),
            ('onSignInUserComplete', 'sign_in', 'AuthResult'),
            ('onResetPasswordEmailSent', 'reset_password', 'Void'),
            ('onEmailVerificationSent', 'email_verification', 'Void'),
            ('onUpdateEmailComplete', 'update_email', 'Void'),
            ('onUpdatePasswordComplete', 'update_password', 'Void'),
            ('onUpdateProfileComplete', 'update_profile', 'Void'),
            ('onDeleteUserComplete', 'delete_user', 'Void'),
          ]) {
            b
              ..writeln('        _${n}_${field}_listener = new OnCompleteListener<$type>() {')
              ..writeln('            @Override')
              ..writeln('            public void onComplete(Task<$type> _param1) {')
              ..writeln('                final boolean _success = _param1.isSuccessful();')
              ..writeln('                final String _errorMessage = _param1.getException() != null ? _param1.getException().getMessage() : "";');
            body(def(v, e), ev(v, e), 16);
            b
              ..writeln('            }')
              ..writeln('        };');
          }
        case VarKind.gyroscope:
          // como o Sketchware Pro: orientação em graus (x, y, z) a partir do vetor de rotação
          b
            ..writeln('        _${n}_sensor_listener = new android.hardware.SensorEventListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onSensorChanged(android.hardware.SensorEvent _param1) {')
            ..writeln('                float[] _rotationMatrix = new float[16];')
            ..writeln('                android.hardware.SensorManager.getRotationMatrixFromVector(_rotationMatrix, _param1.values);')
            ..writeln('                float[] _remapped = new float[16];')
            ..writeln('                android.hardware.SensorManager.remapCoordinateSystem(_rotationMatrix, android.hardware.SensorManager.AXIS_X, android.hardware.SensorManager.AXIS_Z, _remapped);')
            ..writeln('                float[] _orientations = new float[3];')
            ..writeln('                android.hardware.SensorManager.getOrientation(_remapped, _orientations);')
            ..writeln('                final double _x = Math.toDegrees(_orientations[0]);')
            ..writeln('                final double _y = Math.toDegrees(_orientations[1]);')
            ..writeln('                final double _z = Math.toDegrees(_orientations[2]);');
          body(def(v, 'onSensorChanged'), ev(v, 'onSensorChanged'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onAccuracyChanged(android.hardware.Sensor _param1, int _param2) {}')
            ..writeln('        };');
        case VarKind.bluetooth:
          b
            ..writeln('        _${n}_bluetooth_connection_listener = new BluetoothConnect.BluetoothConnectionListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onConnected(String _param1, HashMap<String, Object> _param2) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final HashMap<String, Object> _deviceData = _param2;');
          body(def(v, 'onConnected'), ev(v, 'onConnected'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override')
            ..writeln('            public void onDataReceived(String _param1, byte[] _param2, int _param3) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final String _data = new String(_param2, 0, _param3);');
          body(def(v, 'onDataReceived'), ev(v, 'onDataReceived'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override')
            ..writeln('            public void onDataSent(String _param1, byte[] _param2) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final String _data = new String(_param2);');
          body(def(v, 'onDataSent'), ev(v, 'onDataSent'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override')
            ..writeln('            public void onConnectionError(String _param1, String _param2, String _param3) {')
            ..writeln('                final String _tag = _param1;')
            ..writeln('                final String _connectionState = _param2;')
            ..writeln('                final String _errorMessage = _param3;');
          body(def(v, 'onConnectionError'), ev(v, 'onConnectionError'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override')
            ..writeln('            public void onConnectionStopped(String _param1) {')
            ..writeln('                final String _tag = _param1;');
          body(def(v, 'onConnectionStopped'), ev(v, 'onConnectionStopped'), 16);
          b
            ..writeln('            }')
            ..writeln('        };');
        case VarKind.locationManager:
          b
            ..writeln('        _${n}_location_listener = new android.location.LocationListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onLocationChanged(android.location.Location _param1) {')
            ..writeln('                final double _lat = _param1.getLatitude();')
            ..writeln('                final double _lng = _param1.getLongitude();')
            ..writeln('                final double _acc = _param1.getAccuracy();');
          body(def(v, 'onLocationChanged'), ev(v, 'onLocationChanged'), 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onStatusChanged(String _p1, int _p2, Bundle _p3) {}')
            ..writeln('            @Override public void onProviderEnabled(String _p1) {}')
            ..writeln('            @Override public void onProviderDisabled(String _p1) {}')
            ..writeln('        };');
        case VarKind.fragmentAdapter:
          b.writeln('        $n = new ${v.adapterClass}(getApplicationContext(), _fragmentos());');
        case VarKind.datePickerDialog:
          // como o Sketchware Pro (DatePickerFragment), mas sem precisar de AndroidX: o bloco
          // "DatePickerDialog show" abre a janela com a data de hoje e chama este listener
          b
            ..writeln('        _${n}_listener = new DatePickerDialog.OnDateSetListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onDateSet(DatePicker _datePicker, int _year, int _month, int _day) {');
          body(def(v, 'onDateSet'), ev(v, 'onDateSet'), 16);
          b
            ..writeln('            }')
            ..writeln('        };');
        case VarKind.timePickerDialog:
          b
            ..writeln('        _${n}_listener = new TimePickerDialog.OnTimeSetListener() {')
            ..writeln('            @Override')
            ..writeln('            public void onTimeSet(TimePicker _timePicker, int _hour, int _minute) {');
          body(def(v, 'onTimeSet'), ev(v, 'onTimeSet'), 16);
          b
            ..writeln('            }')
            ..writeln('        };')
            ..writeln('        { Calendar _agora = Calendar.getInstance();')
            ..writeln('          $n = new TimePickerDialog(this, _${n}_listener, _agora.get(Calendar.HOUR_OF_DAY), _agora.get(Calendar.MINUTE), android.text.format.DateFormat.is24HourFormat(this)); }');
        case VarKind.firebaseStorage:
          if (!v.events.values.any((l) => l.isNotEmpty)) continue;
          b.writeln('        $n.setListener(new StorageReference.Listener() {');
          for (final (e, sig, decl) in const [
            ('onUploadProgress', 'double _param1', 'final double _progressValue = _param1;'),
            ('onDownloadProgress', 'double _param1', 'final double _progressValue = _param1;'),
            ('onUploadSuccess', 'String _param1', 'final String _downloadUrl = _param1;'),
            ('onDownloadSuccess', 'double _param1', 'final double _totalByteCount = _param1;'),
            ('onDeleteSuccess', '', ''),
            ('onFailure', 'String _param1', 'final String _message = _param1;'),
          ]) {
            b
              ..writeln('            @Override')
              ..writeln('            public void $e($sig) {');
            if (decl.isNotEmpty) b.writeln('                $decl');
            body(def(v, e), ev(v, e), 16);
            b.writeln('            }');
          }
          b.writeln('        });');
        default:
      }
    }
  }

  /// Alguma tela usa Firebase (vai junto o FirebaseLite.java).
  static bool usesFirebase(AppProject p) => p.screens.any((s) => s.vars.any((v) => v.kind.isFirebase)) ||
      p.screens.any((s) => CodeGen.actionsOf(s).any((a) => a.block != null && a.block!.op.startsWith('firebase')));

  /// Resultado do FilePicker (onFilesPicked / onFilesPickedCancel).
  void _activityResult(StringBuffer b) {
    final pickers = s.vars.where((v) => v.kind == VarKind.filePicker).toList();
    final cameras = s.vars.where((v) => v.kind == VarKind.camera).toList();
    // evento "onActivityResult" da tela (Sketchware Pro): blocos com _requestCode, _resultCode e _data
    final own = s.activityEvents['onActivityResult'] ?? const <AppAction>[];
    if (pickers.isEmpty && cameras.isEmpty && own.isEmpty) return;
    b
      ..writeln('    @Override')
      ..writeln('    ${s.isFragment ? 'public' : 'protected'} void onActivityResult(int _requestCode, int _resultCode, Intent _data) {')
      ..writeln('        super.onActivityResult(_requestCode, _resultCode, _data);');
    for (final v in pickers) {
      final ok = v.kind.events.firstWhere((e) => e.name == 'onFilesPicked');
      final cancel = v.kind.events.firstWhere((e) => e.name == 'onFilesPickedCancel');
      b
        ..writeln('        if (_requestCode == _REQ_${v.name}) {')
        ..writeln('            if (_resultCode == Activity.RESULT_OK && _data != null) {')
        ..writeln('                final ArrayList<String> _filePath = _arquivosEscolhidos(_data);');
      _event({for (final a in ok.args.entries) a.key: a.value.$1}, types: {for (final a in ok.args.entries) a.key: a.value.$2});
      actions(b, v.events['onFilesPicked'] ?? const [], 16);
      b.writeln('            } else {');
      _event(const {});
      actions(b, v.events['onFilesPickedCancel'] ?? const [], 16);
      b
        ..writeln('            }')
        ..writeln('        }');
      if (cancel.args.isNotEmpty) {} // sem parâmetros
    }
    // Camera: a foto volta pequena no Intent (sem FileProvider) e é salva num arquivo para dar o caminho
    for (final v in cameras) {
      final ok = v.kind.events.firstWhere((e) => e.name == 'onPictureTaken');
      b
        ..writeln('        if (_requestCode == _REQ_${v.name}) {')
        ..writeln('            Bitmap _foto = _resultCode == Activity.RESULT_OK && _data != null && _data.getExtras() != null ? (Bitmap) _data.getExtras().get("data") : null;')
        ..writeln('            String _caminho = "";')
        ..writeln('            if (_foto != null) {')
        ..writeln('                try {')
        ..writeln('                    File _arq = new File(getExternalCacheDir() != null ? getExternalCacheDir() : getCacheDir(), "foto_" + System.currentTimeMillis() + ".jpg");')
        ..writeln('                    FileOutputStream _out = new FileOutputStream(_arq);')
        ..writeln('                    _foto.compress(Bitmap.CompressFormat.JPEG, 95, _out);')
        ..writeln('                    _out.close();')
        ..writeln('                    _caminho = _arq.getAbsolutePath();')
        ..writeln('                } catch (Exception _e) {')
        ..writeln('                }')
        ..writeln('            }')
        ..writeln('            if (!_caminho.isEmpty()) {')
        ..writeln('                final String _filePath = _caminho;');
      _event({for (final a in ok.args.entries) a.key: a.value.$1}, types: {for (final a in ok.args.entries) a.key: a.value.$2});
      actions(b, v.events['onPictureTaken'] ?? const [], 16);
      b.writeln('            } else {');
      _event(const {});
      actions(b, v.events['onPictureTakenCancel'] ?? const [], 16);
      b
        ..writeln('            }')
        ..writeln('        }');
    }
    if (own.isNotEmpty) {
      _event(const {});
      actions(b, own, 8);
    }
    b
      ..writeln('    }')
      ..writeln();
  }

  /// Ajudantes dos blocos de Views, arquivos, voz e FilePicker.
  static const _moreHelpers = r"""
    private GradientDrawable _fundo(int cantos, int borda, int corDaBorda, int cor) {
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(cantos);
        if (borda > 0) g.setStroke(borda, corDaBorda);
        g.setColor(cor);
        return g;
    }

    private void _corDoFundo(View v, int cor) {
        android.graphics.drawable.Drawable d = v.getBackground();
        if (d instanceof GradientDrawable) ((GradientDrawable) d.mutate()).setColor(cor);
        else v.setBackground(_fundo(0, 0, 0, cor));
        v.setBackgroundTintList(null);
    }

    private void _cantosDoFundo(View v, int cantos) {
        android.graphics.drawable.Drawable d = v.getBackground();
        if (d instanceof GradientDrawable) {
            ((GradientDrawable) d.mutate()).setCornerRadius(cantos);
        } else {
            int cor = d instanceof android.graphics.drawable.ColorDrawable ? ((android.graphics.drawable.ColorDrawable) d).getColor() : 0xFFFFFFFF;
            v.setBackground(_fundo(cantos, 0, 0, cor));
            v.setBackgroundTintList(null);
        }
    }

    private void _teclado(boolean mostrar) {
        android.view.inputmethod.InputMethodManager imm = (android.view.inputmethod.InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        if (imm == null) return;
        View v = getCurrentFocus();
        if (mostrar) {
            if (v != null) imm.showSoftInput(v, 0);
            else imm.toggleSoftInput(android.view.inputmethod.InputMethodManager.SHOW_FORCED, 0);
        } else {
            if (v == null) v = getWindow().getDecorView();
            imm.hideSoftInputFromWindow(v.getWindowToken(), 0);
        }
    }

    private static final android.util.LruCache<String, Bitmap> _imagensDaUrl = new android.util.LruCache<String, Bitmap>(8 * 1024 * 1024) {
        @Override protected int sizeOf(String k, Bitmap b) {
            return b.getByteCount();
        }
    };
    private static final java.util.WeakHashMap<ImageView, String> _urlDaImagem = new java.util.WeakHashMap<ImageView, String>();

    private void _imagemDaUrl(final ImageView v, final String url) {
        // a lista reaproveita a mesma ImageView em outro item: só a última URL pedida vale
        String antes = _urlDaImagem.put(v, url);
        Bitmap pronta = _imagensDaUrl.get(url);
        if (pronta != null) {
            v.setImageBitmap(pronta);
            return;
        }
        if (antes != null && !antes.equals(url)) v.setImageDrawable(null);
        if (url.isEmpty()) return;
        new Thread(new Runnable() {
            @Override public void run() {
                try {
                    java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
                    c.setInstanceFollowRedirects(true);
                    c.setConnectTimeout(15000);
                    c.setReadTimeout(20000);
                    final Bitmap bmp = BitmapFactory.decodeStream(c.getInputStream());
                    c.disconnect();
                    if (bmp == null) return;
                    runOnUiThread(new Runnable() {
                        @Override public void run() {
                            _imagensDaUrl.put(url, bmp);
                            if (url.equals(_urlDaImagem.get(v))) v.setImageBitmap(bmp);
                        }
                    });
                } catch (Exception e) {
                }
            }
        }).start();
    }

    private Typeface _fonte(String nome) {
        if (nome == null || nome.equals("default_font")) return Typeface.DEFAULT;
        try {
            return Typeface.createFromAsset(getAssets(), "fonts/" + nome + ".ttf");
        } catch (Exception e) {
            return Typeface.DEFAULT;
        }
    }
    private double _posNaTela(View v, int eixo) {
        int[] p = new int[2];
        v.getLocationInWindow(p);
        return p[eixo];
    }

    private void _posicoesMarcadas(AbsListView l, ArrayList<Double> saida) {
        android.util.SparseBooleanArray m = l.getCheckedItemPositions();
        if (m == null) return;
        for (int i = 0; i < m.size(); i++) if (m.valueAt(i)) saida.add((double) m.keyAt(i));
    }

    private Bitmap _fotoDoArquivo(String caminho) {
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(caminho, o);
        int amostra = 1;
        while (o.outWidth / amostra > 1024 || o.outHeight / amostra > 1024) amostra *= 2;
        o = new BitmapFactory.Options();
        o.inSampleSize = amostra;
        return BitmapFactory.decodeFile(caminho, o);
    }

    private double _rotacaoJpeg(String caminho) {
        try {
            int r = new android.media.ExifInterface(caminho).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1);
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_90) return 90;
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_180) return 180;
            if (r == android.media.ExifInterface.ORIENTATION_ROTATE_270) return 270;
        } catch (Exception e) {
        }
        return 0;
    }

    private boolean _podeOuvir() {
        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {android.Manifest.permission.RECORD_AUDIO}, 7001);
            return false;
        }
        return true;
    }

    private String _erroDeFala(int c) {
        switch (c) {
            case SpeechRecognizer.ERROR_AUDIO: return "erro de áudio";
            case SpeechRecognizer.ERROR_CLIENT: return "erro no app";
            case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS: return "sem permissão de microfone";
            case SpeechRecognizer.ERROR_NETWORK: return "erro de internet";
            case SpeechRecognizer.ERROR_NETWORK_TIMEOUT: return "internet demorou demais";
            case SpeechRecognizer.ERROR_NO_MATCH: return "não entendi";
            case SpeechRecognizer.ERROR_RECOGNIZER_BUSY: return "reconhecimento ocupado";
            case SpeechRecognizer.ERROR_SERVER: return "erro no servidor";
            case SpeechRecognizer.ERROR_SPEECH_TIMEOUT: return "ninguém falou";
            default: return "erro " + c;
        }
    }

    // FilePicker: copia cada arquivo escolhido para a pasta do app e devolve os caminhos
    private ArrayList<String> _arquivosEscolhidos(Intent d) {
        ArrayList<String> out = new ArrayList<String>();
        ArrayList<Uri> uris = new ArrayList<Uri>();
        if (d.getClipData() != null) {
            for (int i = 0; i < d.getClipData().getItemCount(); i++) uris.add(d.getClipData().getItemAt(i).getUri());
        } else if (d.getData() != null) {
            uris.add(d.getData());
        }
        java.io.File pasta = new java.io.File(getCacheDir(), "escolhidos");
        pasta.mkdirs();
        for (Uri u : uris) {
            if ("file".equals(u.getScheme())) {
                out.add(u.getPath());
                continue;
            }
            String nome = "arquivo";
            android.database.Cursor c = null;
            try {
                c = getContentResolver().query(u, new String[] {android.provider.OpenableColumns.DISPLAY_NAME}, null, null, null);
                if (c != null && c.moveToFirst() && c.getString(0) != null) nome = c.getString(0);
            } catch (Exception e) {
            } finally {
                if (c != null) c.close();
            }
            nome = nome.replaceAll("[\\\\/:*?\"<>|]", "_");
            java.io.File f = new java.io.File(pasta, nome);
            try {
                java.io.InputStream in = getContentResolver().openInputStream(u);
                java.io.OutputStream o = new java.io.FileOutputStream(f);
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) o.write(buf, 0, n);
                o.close();
                in.close();
                out.add(f.getAbsolutePath());
            } catch (Exception e) {
            }
        }
        return out;
    }
""";

  /// RequestNetwork com a mesma forma de uso do Sketchware (escrito do zero, sem biblioteca).
  static const _requestNetwork = r"""
    public static class RequestNetworkController {
        public static final String GET = "GET";
        public static final String POST = "POST";
        public static final String PUT = "PUT";
        public static final String DELETE = "DELETE";
        public static final String PATCH = "PATCH";
        public static final int REQUEST_PARAM = 0;
        public static final int REQUEST_BODY = 1;
    }

    public static class RequestNetwork {
        public interface RequestListener {
            void onResponse(String tag, String response, HashMap<String, Object> responseHeaders);
            void onErrorResponse(String tag, String message);
        }

        private final Activity tela;
        private HashMap<String, Object> params = new HashMap<String, Object>();
        private HashMap<String, Object> headers = new HashMap<String, Object>();
        private int tipo = RequestNetworkController.REQUEST_PARAM;

        public RequestNetwork(Activity tela) {
            this.tela = tela;
        }

        public void setHeaders(HashMap<String, Object> h) {
            headers = h == null ? new HashMap<String, Object>() : h;
        }

        public void setParams(HashMap<String, Object> p, int t) {
            params = p == null ? new HashMap<String, Object>() : p;
            tipo = t;
        }

        public HashMap<String, Object> getParams() {
            return params;
        }

        public int getRequestType() {
            return tipo;
        }

        private static String cod(String s) {
            try {
                return java.net.URLEncoder.encode(s, "UTF-8");
            } catch (Exception e) {
                return s;
            }
        }

        public void startRequestNetwork(final String metodo, final String url, final String tag, final RequestListener l) {
            final HashMap<String, Object> ps = new HashMap<String, Object>(params);
            final HashMap<String, Object> hs = new HashMap<String, Object>(headers);
            final int t = tipo;
            new Thread(new Runnable() {
                @Override
                public void run() {
                    java.net.HttpURLConnection c = null;
                    try {
                        String m = metodo == null || metodo.isEmpty() ? "GET" : metodo.toUpperCase(java.util.Locale.ROOT);
                        String endereco = url;
                        String corpo = null;
                        String tipoCorpo = null;
                        if (!ps.isEmpty()) {
                            if (t == RequestNetworkController.REQUEST_BODY) {
                                corpo = new org.json.JSONObject(ps).toString();
                                tipoCorpo = "application/json; charset=utf-8";
                            } else {
                                StringBuilder q = new StringBuilder();
                                for (Map.Entry<String, Object> e : ps.entrySet()) {
                                    if (q.length() > 0) q.append('&');
                                    q.append(cod(e.getKey())).append('=').append(cod(String.valueOf(e.getValue())));
                                }
                                if (m.equals("GET") || m.equals("DELETE")) {
                                    endereco += (endereco.contains("?") ? "&" : "?") + q;
                                } else {
                                    corpo = q.toString();
                                    tipoCorpo = "application/x-www-form-urlencoded; charset=utf-8";
                                }
                            }
                        }
                        c = (java.net.HttpURLConnection) new java.net.URL(endereco).openConnection();
                        if (m.equals("PATCH")) {
                            c.setRequestMethod("POST");
                            c.setRequestProperty("X-HTTP-Method-Override", "PATCH");
                        } else {
                            c.setRequestMethod(m);
                        }
                        c.setConnectTimeout(20000);
                        c.setReadTimeout(60000);
                        for (Map.Entry<String, Object> e : hs.entrySet()) c.setRequestProperty(e.getKey(), String.valueOf(e.getValue()));
                        if (corpo != null) {
                            c.setDoOutput(true);
                            if (c.getRequestProperty("Content-Type") == null) c.setRequestProperty("Content-Type", tipoCorpo);
                            java.io.OutputStream o = c.getOutputStream();
                            o.write(corpo.getBytes("UTF-8"));
                            o.close();
                        }
                        int cod = c.getResponseCode();
                        java.io.InputStream in = cod >= 400 ? c.getErrorStream() : c.getInputStream();
                        java.io.ByteArrayOutputStream b = new java.io.ByteArrayOutputStream();
                        if (in != null) {
                            byte[] buf = new byte[8192];
                            int n;
                            while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
                            in.close();
                        }
                        final String resposta = b.toString("UTF-8");
                        final HashMap<String, Object> cab = new HashMap<String, Object>();
                        for (Map.Entry<String, List<String>> e : c.getHeaderFields().entrySet()) {
                            if (e.getKey() != null) cab.put(e.getKey(), e.getValue() == null || e.getValue().isEmpty() ? "" : e.getValue().get(0));
                        }
                        tela.runOnUiThread(new Runnable() {
                            @Override
                            public void run() {
                                if (l != null) l.onResponse(tag, resposta, cab);
                            }
                        });
                    } catch (final Exception e) {
                        tela.runOnUiThread(new Runnable() {
                            @Override
                            public void run() {
                                if (l != null) l.onErrorResponse(tag, String.valueOf(e.getMessage()));
                            }
                        });
                    } finally {
                        if (c != null) c.disconnect();
                    }
                }
            }).start();
        }
    }
""";

  String build() {
    final act = s.activity;
    final frag = s.isFragment;
    final lists = s.all.where((c) => c.type.isList || c.type == CompType.spinner).toList();
    final b = StringBuffer()
      ..writeln('package ${p.packageName};')
      ..writeln()
      ..writeln('import android.app.*;')
      ..writeln('import android.content.*;')
      ..writeln('import android.graphics.*;')
      ..writeln('import android.net.*;')
      ..writeln('import android.os.*;')
      ..writeln('import android.text.*;')
      ..writeln('import android.view.*;')
      ..writeln('import android.webkit.*;')
      ..writeln('import android.widget.*;')
      ..writeln('import android.animation.*;')
      ..writeln('import android.animation.Animator;')
      ..writeln('import android.animation.ObjectAnimator;')
      ..writeln('import android.animation.ValueAnimator;')
      ..writeln('import android.media.AudioManager;')
      ..writeln('import android.media.MediaPlayer;')
      ..writeln('import android.media.SoundPool;')
      ..writeln('import android.speech.RecognitionListener;')
      ..writeln('import android.speech.RecognizerIntent;')
      ..writeln('import android.speech.SpeechRecognizer;')
      ..writeln('import android.speech.tts.TextToSpeech;')
      ..writeln('import java.util.*;')
      // imports padrão de uma Activity do Sketchware (código Java colado costuma depender deles)
      ..writeln('import java.io.*;')
      ..writeln('import java.text.*;')
      ..writeln('import java.util.regex.*;')
      ..writeln('import org.json.*;')
      ..writeln('import android.util.*;')
      ..writeln('import android.util.Base64;')
      ..writeln('import android.graphics.drawable.*;')
      ..writeln('import android.view.animation.*;')
      ..writeln('import android.content.res.*;');
    for (final i in CodeGen.extraImports(p, s)) {
      b.writeln('import $i;');
    }
    if (_JavaScreen.usesFirebase(p)) b.writeln('import ${p.packageName}.FirebaseLite.*;');
    b
      ..writeln()
      ..writeln('// Gerado pelo Criador de Apps IA. Este app pertence ao seu criador.')
      ..writeln('public class $act extends ${CodeGen.usesAndroidx(p) ? FragmentJava.superClass(s.type) : 'Activity'} {')
      ..writeln()
      ..write(frag ? '    private androidx.fragment.app.FragmentActivity _act; // tela que mostra este ${s.type.label}\n    private View _view;\n' : '')
      ..writeln('    private SharedPreferences _prefs;')
      ..writeln('    private ImageButton _fab;');
    if (CodeGen.hasDrawer(p, s)) {
      b
        ..writeln('    private androidx.drawerlayout.widget.DrawerLayout _drawer;')
        ..writeln('    private androidx.appcompat.app.ActionBarDrawerToggle _toggle;');
    }
    for (final c in s.all) {
      b.writeln('    private ${c.type.javaClass} ${c.id};');
    }
    for (final c in lists) {
      b
        ..writeln('    private ArrayList<String> ${c.id}_itens = new ArrayList<String>();')
        ..writeln('    private ArrayAdapter<String> ${c.id}_adapter;');
    }
    for (final c in lists.where((c) => c.type.hasItemLayout)) {
      b
        ..writeln('    private ArrayList<HashMap<String, Object>> ${c.id}_dados = new ArrayList<HashMap<String, Object>>();')
        ..writeln('    private BaseAdapter ${c.id}_custom;');
    }
    for (final c in s.all.where((c) => c.type == CompType.recycler || c.type == CompType.viewPager)) {
      b
        ..writeln('    private ArrayList<HashMap<String, Object>> ${c.id}_dados = new ArrayList<HashMap<String, Object>>();')
        ..writeln(c.type == CompType.recycler
            ? '    private androidx.recyclerview.widget.RecyclerView.Adapter<androidx.recyclerview.widget.RecyclerView.ViewHolder> ${c.id}_custom;'
            : '    private androidx.viewpager.widget.PagerAdapter ${c.id}_custom;');
    }
    for (final v in numVars()) {
      b.writeln('    private double ${numVar(v)} = 0;');
    }
    b.writeln('    private Timer _timer = new Timer();');
    for (final v in s.vars) {
      b.writeln('    ${v.declaration}');
    }
    // "Custom Variable Block" do Sketchware Pro: vira um campo da tela
    for (final x in CodeGen.actionsOf(s).map((a) => a.block).whereType<Block>().where((x) => x.op == 'addCustomVariable')) {
      final d = '${x.params.firstOrNull ?? ''}'.trim();
      if (d.isNotEmpty) b.writeln('    ${d.endsWith(';') ? d : '$d;'}');
    }
    b
      ..writeln()
      ..writeln('    @Override')
      ..write(frag
          ? '    public View onCreateView(LayoutInflater _inflater, ViewGroup _container, Bundle savedInstanceState) {\n        _act = getActivity();\n'
          : '    protected void onCreate(Bundle savedInstanceState) {\n        super.onCreate(savedInstanceState);\n')
      ..writeln('        _prefs = getSharedPreferences("dados", MODE_PRIVATE);')
      ..write(_JavaScreen.usesFirebase(p) ? '        FirebaseLite.init(this, ${CodeGen.javaStr(p.firebaseOn ? p.firebaseUrl : '')}, ${CodeGen.javaStr(p.firebaseOn ? p.firebaseApiKey : '')}, ${CodeGen.javaStr(p.firebaseOn ? p.firebaseBucket : '')});\n' : '')
      ..write(s.statusBar || frag ? '' : '        getWindow().setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN, WindowManager.LayoutParams.FLAG_FULLSCREEN);\n')
      ..writeln(_layoutLine)
      ..write(s.toolbar || frag
          ? ''
          : CodeGen.usesAndroidx(p)
              ? '        if (getSupportActionBar() != null) getSupportActionBar().hide();\n'
              : '        if (getActionBar() != null) getActionBar().hide();\n')
      ..writeln('        _ligar();')
      ..writeln('        _aoAbrir();')
      ..write(frag && _menuEvents.any((n) => s.activityEvents[n]?.isNotEmpty ?? false) ? '        setHasOptionsMenu(true);\n' : '')
      ..write(frag ? '        return _view;\n' : '')
      ..writeln('    }')
      ..writeln()
      ..writeln('    private void _ligar() {');
    if (frag) {
      // o Fragment cria a view de novo ao voltar (ex.: ViewPager): os itens iniciais não podem dobrar
      for (final c in lists) {
        b.writeln('        ${c.id}_itens.clear();');
      }
    }
    for (final v in s.vars) {
      final i = v.init;
      if (i != null) b.writeln(i.split('\n').map((l) => '        $l').join('\n'));
    }
    _varEvents(b);
    // "Initializer Block" do Sketchware Pro: o código vai para o começo da tela
    for (final x in CodeGen.actionsOf(s).map((a) => a.block).whereType<Block>().where((x) => x.op == 'addInitializer')) {
      final code = '${x.params.firstOrNull ?? ''}'.trim();
      if (code.isNotEmpty) b.writeln(code.split('\n').map((l) => '        $l').join('\n'));
    }
    // "Permission Command Block": pede as permissões perigosas ao abrir (Android 6+)
    final asked = {
      for (final x in CodeGen.actionsOf(s).map((a) => a.block).whereType<Block>().where((x) => x.op == 'addPermission'))
        ?BlockJava.fullPermission(x.params.firstOrNull),
    };
    if (asked.isNotEmpty) {
      b
        ..writeln('        if (Build.VERSION.SDK_INT >= 23) {')
        ..writeln('            java.util.ArrayList<String> _faltam = new java.util.ArrayList<String>();');
      for (final perm in asked) {
        b.writeln('            if (checkSelfPermission(${CodeGen.javaStr(perm)}) != android.content.pm.PackageManager.PERMISSION_GRANTED) _faltam.add(${CodeGen.javaStr(perm)});');
      }
      b
        ..writeln('            if (!_faltam.isEmpty()) requestPermissions(_faltam.toArray(new String[0]), 1000);')
        ..writeln('        }');
    }
    for (final c in s.all) {
      // widget de dentro de um include: procura dentro da cópia certa (cada include tem os seus)
      final from = c.isIncluded ? 'findViewById(R.id.${c.includeOf}).' : '';
      b.writeln('        ${c.id} = (${c.type.javaClass}) ${from}findViewById(R.id.${c.isIncluded ? c.innerId : c.id});');
    }
    _panels(b);
    if (CodeGen.hasDrawer(p, s)) {
      b
        ..writeln('        _drawer = (androidx.drawerlayout.widget.DrawerLayout) findViewById(R.id._drawer);')
        ..writeln('        _toggle = new androidx.appcompat.app.ActionBarDrawerToggle(this, _drawer, R.string.app_name, R.string.app_name);')
        ..writeln('        _drawer.addDrawerListener(_toggle);')
        ..writeln('        _toggle.syncState();')
        ..writeln('        if (getSupportActionBar() != null) getSupportActionBar().setDisplayHomeAsUpEnabled(true);');
    }
    if (s.fab) {
      _event(const {});
      b
        ..writeln('        _fab = (ImageButton) findViewById(R.id._fab);')
        ..writeln('        { android.graphics.drawable.GradientDrawable _g = new android.graphics.drawable.GradientDrawable();')
        ..writeln('          _g.setShape(android.graphics.drawable.GradientDrawable.OVAL);')
        ..writeln('          _g.setColor(${_themeColor('_fab')}); _fab.setBackground(_g); _fab.setColorFilter(Color.WHITE); }')
        ..writeln('        _fab.setOnClickListener(new View.OnClickListener() {')
        ..writeln('            @Override public void onClick(View _v) {');
      actions(b, s.onFab, 16);
      b
        ..writeln('            }')
        ..writeln('        });');
    }
    final seekDone = <String>{}, patternsOn = <String>{};
    for (final c in s.all) {
      switch (c.type) {
        case CompType.list || CompType.grid || CompType.spinner:
          final initial = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
          b.writeln(c.type == CompType.spinner
              ? '        ${c.id}_adapter = new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, ${c.id}_itens);'
              : '        ${c.id}_adapter = new ArrayAdapter<String>(this, android.R.layout.simple_list_item_1, ${c.id}_itens);');
          b.writeln('        ${c.id}.setAdapter(${c.id}_adapter);');
          if (c.saveItems) {
            b
              ..writeln('        String _salvos_${c.id} = _prefs.getString("lista_${c.id}", null);')
              ..writeln('        if (_salvos_${c.id} != null) {')
              ..writeln('            for (String _l : _salvos_${c.id}.split("\\n")) if (!_l.isEmpty()) ${c.id}_itens.add(_l);')
              ..writeln('        } else {');
            for (final i in initial) {
              b.writeln('            ${c.id}_itens.add(${CodeGen.javaStr(i)});');
            }
            b.writeln('        }');
          } else {
            for (final i in initial) {
              b.writeln('        ${c.id}_itens.add(${CodeGen.javaStr(i)});');
            }
          }
          b.writeln('        ${c.id}_adapter.notifyDataSetChanged();');
          if (c.type.isList || c.type == CompType.spinner) _customAdapter(b, c);
        case CompType.recycler:
          b.writeln('        ${c.id}.setLayoutManager(new androidx.recyclerview.widget.LinearLayoutManager(this));');
          _recyclerAdapter(b, c);
          b.writeln('        ${c.id}.setAdapter(${c.id}_custom);');
        case CompType.viewPager:
          _pagerAdapter(b, c);
          b.writeln('        ${c.id}.setAdapter(${c.id}_custom);');
          final sel = c.events[EventType.pageSelected] ?? const <AppAction>[];
          if (sel.isNotEmpty) {
            _event(argsOf(EventType.pageSelected));
            b
              ..writeln('        ${c.id}.addOnPageChangeListener(new androidx.viewpager.widget.ViewPager.SimpleOnPageChangeListener() {')
              ..writeln('            @Override public void onPageSelected(final int _position) {');
            actions(b, sel, 16);
            b
              ..writeln('            }')
              ..writeln('        });');
          }
        case CompType.adView:
          b.writeln('        com.google.android.gms.ads.MobileAds.initialize(this);');
          b.writeln('        ${c.id}.loadAd(new com.google.android.gms.ads.AdRequest.Builder().build());');
        case CompType.waveSideBar when c.color != 0:
          b.writeln('        ${c.id}.setTextColor(0x${c.color.toRadixString(16).padLeft(8, '0').toUpperCase()});');
        case CompType.mapView:
          b.writeln('        ${c.id}.onCreate(null);');
          b.writeln('        ${c.id}.onResume();');
        case CompType.card:
          b.writeln('        { android.graphics.drawable.GradientDrawable _g = new android.graphics.drawable.GradientDrawable();'
              ' _g.setColor(0x${(c.background == 0 ? 0xFFFFFFFF : c.background).toRadixString(16).padLeft(8, '0').toUpperCase()});'
              ' _g.setCornerRadius(12 * getResources().getDisplayMetrics().density); ${c.id}.setBackground(_g); }');
        case CompType.autoComplete || CompType.multiAutoComplete:
          final sug = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).map(CodeGen.javaStr).join(', ');
          b.writeln('        ${c.id}.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_dropdown_item_1line, new String[] {$sug}));');
          if (c.type == CompType.multiAutoComplete) b.writeln('        ${c.id}.setTokenizer(new MultiAutoCompleteTextView.CommaTokenizer());');
        // sem cor própria e com as cores do papel de parede: fica o botão do tema
        case CompType.materialButton when c.buttonLook == null && !(p.dynamicOn && c.background == 0):
          final col = (c.background == 0 ? p.color : c.background).toRadixString(16).padLeft(8, '0').toUpperCase();
          b.writeln('        { android.graphics.drawable.GradientDrawable _g = new android.graphics.drawable.GradientDrawable();'
              ' _g.setColor(0x$col); _g.setCornerRadius(20 * getResources().getDisplayMetrics().density);'
              ' ${c.id}.setBackground(_g); ${c.id}.setStateListAnimator(null); }');
        case CompType.circleImage:
          b
            ..writeln('        ${c.id}.setOutlineProvider(new ViewOutlineProvider() {')
            ..writeln('            @Override public void getOutline(View _v, Outline _o) { _o.setOval(0, 0, _v.getWidth(), _v.getHeight()); }')
            ..writeln('        });')
            ..writeln('        ${c.id}.setClipToOutline(true);');
        case CompType.video:
          b.writeln('        { MediaController _mc = new MediaController(this); _mc.setAnchorView(${c.id}); ${c.id}.setMediaController(_mc); }');
          if (c.text.trim().isNotEmpty) b.writeln('        ${c.id}.setVideoURI(Uri.parse(${CodeGen.javaStr(c.text.trim())}));');
        case CompType.web:
          b
            ..writeln('        ${c.id}.getSettings().setJavaScriptEnabled(true);')
            ..writeln('        ${c.id}.getSettings().setDomStorageEnabled(true);')
            ..writeln('        ${c.id}.setWebViewClient(new WebViewClient());');
          if (c.text.trim().isNotEmpty) b.writeln('        ${c.id}.loadUrl(_url(${CodeGen.javaStr(c.text.trim())}));');
        default:
      }
      // no tema Material o botão pinta a imagem de fundo com a cor do app
      if (c.type.isButton && c.bgImage.isNotEmpty && p.images.containsKey(c.bgImage)) b.writeln('        ${c.id}.setBackgroundTintList(null);');
      // animação do Estúdio como fundo (depois do fundo que o cartão e o botão põem)
      if (MotionJava.uses(p, c)) b.writeln('        ${MotionJava.apply(c.id, c.bgImage)}');
      if (c.type == CompType.tabLayout) {
        final tabs = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        for (final t in tabs) {
          b.writeln('        ${c.id}.addTab(${c.id}.newTab().setText(${CodeGen.javaStr(t)}));');
        }
        if (tabs.length > 4) b.writeln('        ${c.id}.setTabMode(com.google.android.material.tabs.TabLayout.MODE_SCROLLABLE);');
        final ev = c.events[EventType.tabSelected] ?? const [];
        if (ev.isNotEmpty) {
          _event(const {'position': '_position'});
          b
            ..writeln('        ${c.id}.addOnTabSelectedListener(new com.google.android.material.tabs.TabLayout.OnTabSelectedListener() {')
            ..writeln('            @Override public void onTabSelected(com.google.android.material.tabs.TabLayout.Tab _tab) {')
            ..writeln('                final int _position = _tab.getPosition();');
          actions(b, ev, 16);
          b
            ..writeln('            }')
            ..writeln('            @Override public void onTabUnselected(com.google.android.material.tabs.TabLayout.Tab _tab) {}')
            ..writeln('            @Override public void onTabReselected(com.google.android.material.tabs.TabLayout.Tab _tab) {}')
            ..writeln('        });');
        }
      }
      if (c.type == CompType.bottomNav) {
        const icons = ['ic_menu_view', 'ic_menu_search', 'ic_menu_myplaces', 'ic_menu_preferences', 'ic_menu_info_details'];
        final its = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).take(5).toList();
        for (var i = 0; i < its.length; i++) {
          b.writeln('        ${c.id}.getMenu().add(0, $i, $i, ${CodeGen.javaStr(its[i])}).setIcon(android.R.drawable.${icons[i]});');
        }
        final ev = c.events[EventType.navSelected] ?? const [];
        if (ev.isNotEmpty) {
          _event(const {'itemId': '_itemId'});
          b
            ..writeln('        ${c.id}.setOnItemSelectedListener(new com.google.android.material.navigation.NavigationBarView.OnItemSelectedListener() {')
            ..writeln('            @Override public boolean onNavigationItemSelected(MenuItem _menuItem) {')
            ..writeln('                final int _itemId = _menuItem.getItemId();');
          actions(b, ev, 16);
          b
            ..writeln('                return true;')
            ..writeln('            }')
            ..writeln('        });');
        }
      }
      if (c.type == CompType.swipeRefresh) {
        final ev = c.events[EventType.refresh] ?? const [];
        _event(const {});
        b
          ..writeln('        ${c.id}.setColorSchemeColors(0x${(p.color | 0xFF000000).toRadixString(16).toUpperCase()});')
          ..writeln('        ${c.id}.setOnRefreshListener(new androidx.swiperefreshlayout.widget.SwipeRefreshLayout.OnRefreshListener() {')
          ..writeln('            @Override public void onRefresh() {');
        if (ev.isEmpty) b.writeln('                ${c.id}.setRefreshing(false);');
        actions(b, ev, 16);
        b
          ..writeln('            }')
          ..writeln('        });');
      }
      if (c.type == CompType.search &&
          ((c.events[EventType.querySubmit]?.isNotEmpty ?? false) || (c.events[EventType.queryChange]?.isNotEmpty ?? false))) {
        b.writeln('        ${c.id}.setOnQueryTextListener(new SearchView.OnQueryTextListener() {');
        b.writeln('            @Override public boolean onQueryTextSubmit(String _charSeq) {');
        _event(const {'charSeq': '_charSeq'});
        actions(b, c.events[EventType.querySubmit] ?? const [], 16);
        b.writeln('                return false;');
        b.writeln('            }');
        b.writeln('            @Override public boolean onQueryTextChange(String _charSeq) {');
        _event(const {'charSeq': '_charSeq'});
        actions(b, c.events[EventType.queryChange] ?? const [], 16);
        b.writeln('                return false;');
        b.writeln('            }');
        b.writeln('        });');
      }
      for (final e in c.events.entries) {
        if (e.value.isEmpty || !c.type.events.contains(e.key)) continue;
        if (seekDone.contains(c.id) && const {EventType.progress, EventType.startTouch, EventType.stopTouch}.contains(e.key)) continue;
        // estes já foram ligados acima, junto com a inicialização
        switch (e.key) {
          case EventType.tabSelected || EventType.navSelected || EventType.refresh || EventType.pageSelected:
            break; // já foram ligados acima, junto com a inicialização
          case EventType.click:
            _event(const {});
            b.writeln('        ${c.id}.setOnClickListener(new View.OnClickListener() {');
            b.writeln('            @Override public void onClick(View _v) {');
            b.writeln('                final View _view = _v;');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.longClick:
            _event(const {});
            b.writeln('        ${c.id}.setOnLongClickListener(new View.OnLongClickListener() {');
            b.writeln('            @Override public boolean onLongClick(View _v) {');
            b.writeln('                final View _view = _v;');
            actions(b, e.value, 16);
            b.writeln('                return true;');
            b.writeln('            }');
            b.writeln('        });');
          case EventType.textChange:
            _event(const {'charSeq': '_charSeq'});
            b.writeln('        ${c.id}.addTextChangedListener(new TextWatcher() {');
            b.writeln('            @Override public void onTextChanged(CharSequence _cs, int _a, int _b, int _c) {');
            b.writeln('                final String _charSeq = _cs.toString();');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('            @Override public void beforeTextChanged(CharSequence _cs, int _a, int _b, int _c) {}');
            b.writeln('            @Override public void afterTextChanged(Editable _e) {}');
            b.writeln('        });');
          case EventType.change:
            _event(const {'isChecked': '_marcado'});
            b.writeln('        ${c.id}.setOnCheckedChangeListener(new CompoundButton.OnCheckedChangeListener() {');
            b.writeln('            @Override public void onCheckedChanged(CompoundButton _b, boolean _marcado) {');
            b.writeln('                final boolean _isChecked = _marcado;');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.itemClick:
            _event(const {'position': '_pos'}, inItem: true, itemList: c.id);
            b.writeln('        ${c.id}.setOnItemClickListener(new AdapterView.OnItemClickListener() {');
            b.writeln('            @Override public void onItemClick(AdapterView<?> _p, View _v, int _pos, long _id) {');
            b.writeln('                final int _position = _pos;');
            b.writeln('                final View _view = _v;');
            b.writeln('                String _item = _pos < ${c.id}_itens.size() ? ${c.id}_itens.get(_pos) : "";');
            actions(b, e.value, 16, inItem: true, itemList: c.id);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.itemLongClick:
            _event(const {'position': '_pos'}, inItem: true, itemList: c.id);
            b.writeln('        ${c.id}.setOnItemLongClickListener(new AdapterView.OnItemLongClickListener() {');
            b.writeln('            @Override public boolean onItemLongClick(AdapterView<?> _p, View _v, int _pos, long _id) {');
            b.writeln('                final int _position = _pos;');
            b.writeln('                final View _view = _v;');
            b.writeln('                String _item = _pos < ${c.id}_itens.size() ? ${c.id}_itens.get(_pos) : "";');
            actions(b, e.value, 16, inItem: true, itemList: c.id);
            b.writeln('                return true;');
            b.writeln('            }');
            b.writeln('        });');
          case EventType.progress when c.type == CompType.rating:
            _event(const {'progressValue': '_progresso'});
            b.writeln('        ${c.id}.setOnRatingBarChangeListener(new RatingBar.OnRatingBarChangeListener() {');
            b.writeln('            @Override public void onRatingChanged(RatingBar _rb, float _progresso, boolean _doUsuario) {');
            b.writeln('                final float _value = _progresso;');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.progress || EventType.startTouch || EventType.stopTouch:
            // um listener só para os três eventos da SeekBar (como no Sketchware Pro)
            if (!seekDone.add(c.id)) break;
            List<AppAction> ev(EventType t) => c.events[t] ?? const [];
            b.writeln('        ${c.id}.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {');
            b.writeln('            @Override public void onProgressChanged(SeekBar _s, int _progresso, boolean _doUsuario) {');
            b.writeln('                final int _progressValue = _progresso;');
            _event(const {'progressValue': '_progresso'});
            actions(b, ev(EventType.progress), 16);
            b.writeln('            }');
            b.writeln('            @Override public void onStartTrackingTouch(SeekBar _s) {');
            _event(const {});
            actions(b, ev(EventType.startTouch), 16);
            b.writeln('            }');
            b.writeln('            @Override public void onStopTrackingTouch(SeekBar _s) {');
            _event(const {});
            actions(b, ev(EventType.stopTouch), 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.videoPrepared:
            _event(const {});
            b.writeln('        ${c.id}.setOnPreparedListener(new android.media.MediaPlayer.OnPreparedListener() {');
            b.writeln('            @Override public void onPrepared(android.media.MediaPlayer _mediaPlayer) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.videoError:
            _event(argsOf(EventType.videoError));
            b.writeln('        ${c.id}.setOnErrorListener(new android.media.MediaPlayer.OnErrorListener() {');
            b.writeln('            @Override public boolean onError(android.media.MediaPlayer _mediaPlayer, int _what, int _extra) {');
            actions(b, e.value, 16);
            b.writeln('                return true;');
            b.writeln('            }');
            b.writeln('        });');
          case EventType.dateChange when c.type == CompType.calendarView:
            _event(argsOf(EventType.dateChange));
            b.writeln('        ${c.id}.setOnDateChangeListener(new CalendarView.OnDateChangeListener() {');
            b.writeln('            @Override public void onSelectedDayChange(CalendarView _calendarView, int _year, int _month, int _day) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.dateChange:
            // DatePicker: setOnDateChangedListener (Android 8+)
            _event(argsOf(EventType.dateChange));
            b.writeln('        if (Build.VERSION.SDK_INT >= 26) ${c.id}.setOnDateChangedListener(new DatePicker.OnDateChangedListener() {');
            b.writeln('            @Override public void onDateChanged(DatePicker _datePicker, int _year, int _month, int _day) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.patternDone || EventType.patternStart || EventType.patternProgress || EventType.patternClear:
            if (!patternsOn.add(c.id)) break; // um listener só para os quatro eventos
            b.writeln('        ${c.id}.addPatternLockListener(new criador.widget.PatternLockViewListener() {');
            for (final (ev, method, dots) in const [
              (EventType.patternStart, 'onStarted', false),
              (EventType.patternProgress, 'onProgress', true),
              (EventType.patternDone, 'onComplete', true),
              (EventType.patternClear, 'onCleared', false),
            ]) {
              b.writeln('            @Override public void $method(${dots ? 'final List<criador.widget.PatternLockView.Dot> _pontos' : ''}) {');
              final acts = c.events[ev] ?? const <AppAction>[];
              if (acts.isNotEmpty) {
                if (dots) b.writeln('                final String _pattern = criador.widget.PatternLockUtils.patternToString(${c.id}, _pontos);');
                _event(argsOf(ev));
                actions(b, acts, 16);
              }
              b.writeln('            }');
            }
            b.writeln('        });');
          case EventType.letterSelected:
            _event(argsOf(EventType.letterSelected));
            b.writeln('        ${c.id}.setOnSelectIndexItemListener(new criador.widget.WaveSideBar.OnSelectIndexItemListener() {');
            b.writeln('            @Override public void onSelectIndexItem(final String _letter) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.timeChange:
            _event(argsOf(EventType.timeChange));
            b.writeln('        ${c.id}.setOnTimeChangedListener(new TimePicker.OnTimeChangedListener() {');
            b.writeln('            @Override public void onTimeChanged(TimePicker _timePicker, int _hour, int _minute) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.bindItem:
            break; // fica no adaptador (_customAdapter)
          case EventType.querySubmit || EventType.queryChange:
            break; // juntos abaixo (um listener só)
          case EventType.videoEnd:
            _event(const {});
            b.writeln('        ${c.id}.setOnCompletionListener(new android.media.MediaPlayer.OnCompletionListener() {');
            b.writeln('            @Override public void onCompletion(android.media.MediaPlayer _mp) {');
            actions(b, e.value, 16);
            b.writeln('            }');
            b.writeln('        });');
          case EventType.itemSelect:
            _event(const {'position': '_pos'}, inItem: true, itemList: c.id);
            b.writeln('        ${c.id}.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {');
            b.writeln('            @Override public void onItemSelected(AdapterView<?> _p, View _v, int _pos, long _id) {');
            b.writeln('                final int _position = _pos;');
            b.writeln('                String _item = _pos < ${c.id}_itens.size() ? ${c.id}_itens.get(_pos) : "";');
            actions(b, e.value, 16, inItem: true, itemList: c.id);
            b.writeln('            }');
            b.writeln('            @Override public void onNothingSelected(AdapterView<?> _p) {}');
            b.writeln('        });');
        }
      }
    }
    b
      ..writeln('    }')
      ..writeln()
      ..writeln('    private void _aoAbrir() {');
    _event(const {});
    actions(b, s.onOpen, 8);
    b
      ..writeln('    }')
      ..writeln();
    _activityResult(b);
    _event(const {});
    final drawer = CodeGen.hasDrawer(p, s);
    for (final n in _menuEvents) {
      final acts = s.activityEvents[n] ?? const <AppAction>[];
      if (acts.isEmpty && !(drawer && n == 'onOptionsItemSelected')) continue;
      _event(AppScreen.activityEventArgs(n), types: const {'title': 's'});
      b.writeln('    @Override');
      if (n == 'onCreateOptionsMenu') {
        b.writeln(frag ? '    public void onCreateOptionsMenu(Menu menu, MenuInflater _inflater) {' : '    public boolean onCreateOptionsMenu(Menu menu) {');
        actions(b, acts, 8);
        if (!frag) b.writeln('        return true;');
      } else {
        b
          ..writeln('    public boolean onOptionsItemSelected(MenuItem _item) {')
          ..write(drawer ? '        if (_toggle != null && _toggle.onOptionsItemSelected(_item)) return true;\n' : '')
          ..writeln('        final double _id = _item.getItemId();')
          ..writeln('        final String _title = String.valueOf(_item.getTitle());');
        actions(b, acts, 8);
        b.writeln('        return super.onOptionsItemSelected(_item);');
      }
      b
        ..writeln('    }')
        ..writeln();
    }
    _event(const {});
    for (final n in AppScreen.activityEventNames.keys) {
      if (n == 'onCreateOptionsMenu' || n == 'onOptionsItemSelected' || n == 'onActivityResult') continue;
      final acts = s.activityEvents[n] ?? const <AppAction>[];
      final always = n == 'onBackPressed' || n == 'onDestroy';
      if (frag && _fragmentEvent(b, n, acts)) continue;
      if (acts.isEmpty && !always) continue;
      b
        ..writeln('    @Override')
        ..writeln('    ${n == 'onBackPressed' || frag ? 'public' : 'protected'} void $n(${n == 'onPostCreate' ? 'Bundle _savedInstanceState' : ''}) {');
      if (n == 'onDestroy') b.writeln('        _timer.cancel();');
      if (n == 'onBackPressed') {
        if (drawer) {
          b
            ..writeln('        if (_drawer.isDrawerOpen(androidx.core.view.GravityCompat.START)) {')
            ..writeln('            _drawer.closeDrawer(androidx.core.view.GravityCompat.START);')
            ..writeln('            return;')
            ..writeln('        }');
        }
        if (acts.isEmpty) b.writeln('        super.onBackPressed();');
      } else {
        b.writeln('        super.$n(${n == 'onPostCreate' ? '_savedInstanceState' : ''});');
      }
      actions(b, acts, 8);
      b
        ..writeln('    }')
        ..writeln();
    }
    // mesma ordem do Sketchware Pro: initializeLogic, onActivityResult, eventos da tela e só depois os More Blocks
    // (código colado que fecha um método e abre um comentário /* … */ entre eles conta com essa ordem)
    for (final f in s.funcs) {
      if (f.problem != null) continue;
      final (a, ty) = CodeGen.funcArgs(f);
      _event(a, types: ty, returns: f.returns);
      final params = [for (final (k, n) in f.params) 'final ${ScreenFunc.javaParamType(k)} _$n'];
      b.writeln('    // More Block: ${f.spec.replaceAll('\n', ' ')}');
      b.writeln('    public ${f.javaReturn} _${f.name}(${params.join(', ')}) {');
      actions(b, f.actions, 8);
      if (f.returns.isNotEmpty) b.writeln('        return ${f.defaultReturn};');
      b
        ..writeln('    }')
        ..writeln();
      _event(const {});
    }
    for (final c in lists) {
      b
        ..writeln('    private void _salvarLista_${c.id}() {')
        ..writeln(c.saveItems
            ? '        _prefs.edit().putString("lista_${c.id}", TextUtils.join("\\n", ${c.id}_itens)).apply();'
            : '        // lista não é guardada no aparelho')
        ..writeln('    }')
        ..writeln();
    }
    b.write(_helpers);
    b.write(_netHelpers);
    b.write(_moreHelpers);
    if (s.vars.any((v) => v.kind == VarKind.requestNetwork)) b.write(_requestNetwork);
    // classe "<Id>Adapter" que o Sketchware Pro gera para listas com Custom View (código direto como
    // "listview1.setAdapter(new Listview1Adapter(lista))" usa ela): aqui ela usa o adaptador do Criador
    final soFar = b.toString();
    for (final c in s.all.where((c) => const {CompType.list, CompType.grid, CompType.spinner}.contains(c.type) && c.type.hasItemLayout)) {
      final cls = '${c.id[0].toUpperCase()}${c.id.substring(1)}Adapter';
      if (!soFar.contains('new $cls(') || RegExp('class\\s+$cls\\b').hasMatch(soFar)) continue;
      b
        ..writeln('    public class $cls extends BaseAdapter {')
        ..writeln('        ArrayList<HashMap<String, Object>> _data;')
        ..writeln('        public $cls(ArrayList<HashMap<String, Object>> _arr) { _data = _arr; }')
        ..writeln('        @Override public int getCount() { return _data.size(); }')
        ..writeln('        @Override public HashMap<String, Object> getItem(int _index) { return _data.get(_index); }')
        ..writeln('        @Override public long getItemId(int _index) { return _index; }')
        ..writeln('        @Override public View getView(final int _position, View _v, ViewGroup _container) {')
        ..writeln('            ${c.id}_dados = _data;')
        ..writeln('            return ${c.id}_custom.getView(_position, _v, _container);')
        ..writeln('        }')
        ..writeln('    }');
    }
    // componente FragmentAdapter do Pro: as páginas do ViewPager são os Fragments do app
    for (final v in s.vars.where((v) => v.kind == VarKind.fragmentAdapter)) {
      void body(String event) {
        final e = v.kind.events.firstWhere((x) => x.name == event);
        _event({for (final a in e.args.entries) a.key: a.value.$1}, types: {for (final a in e.args.entries) a.key: a.value.$2});
        actions(b, v.events[event] ?? const [], 12);
        _event(const {});
      }

      b
        ..writeln('    public class ${v.adapterClass} extends androidx.fragment.app.FragmentStatePagerAdapter {')
        ..writeln('        Context context;')
        ..writeln('        int tabCount;')
        ..writeln('        public ${v.adapterClass}(Context _context, androidx.fragment.app.FragmentManager _manager) {')
        ..writeln('            super(_manager);')
        ..writeln('            context = _context;')
        ..writeln('        }')
        ..writeln('        public void setTabCount(int _count) {')
        ..writeln('            tabCount = _count;')
        ..writeln('            notifyDataSetChanged();')
        ..writeln('        }')
        ..writeln('        @Override public int getCount() { return tabCount; }')
        ..writeln('        @Override public CharSequence getPageTitle(int _position) {');
      body('onTabAdded');
      b
        ..writeln('            return "";')
        ..writeln('        }')
        ..writeln('        @Override public androidx.fragment.app.Fragment getItem(int _position) {');
      body('onFragmentAdded');
      b
        ..writeln('            return new androidx.fragment.app.Fragment();')
        ..writeln('        }')
        ..writeln('    }')
        ..writeln();
    }
    final datePicker = s.vars.where((v) => v.kind == VarKind.datePickerDialog).firstOrNull;
    if (datePicker != null) {
      // bloco "DatePickerDialog show" do Sketchware Pro (no Pro é o DatePickerFragment)
      b
        ..writeln('    private void _datePickerDialogShow() {')
        ..writeln('        Calendar _c = Calendar.getInstance();')
        ..writeln('        new DatePickerDialog(this, _${datePicker.name}_listener, _c.get(Calendar.YEAR), _c.get(Calendar.MONTH), _c.get(Calendar.DAY_OF_MONTH)).show();')
        ..writeln('    }');
    }
    if (b.toString().contains('_fragmentos()')) {
      b
        ..writeln('    private androidx.fragment.app.FragmentManager _fragmentos() {')
        ..writeln('        return ${frag ? 'getChildFragmentManager' : 'getSupportFragmentManager'}();')
        ..writeln('    }');
    }
    b.writeln('}');
    var out = _sketchwareHelpers(_rootField(_firebaseFields(_proRootFields(_toolbar(b.toString())))));
    if (frag) out = FragmentJava.finish(out, act, s.type);
    return _androidxImports(out);
  }

  static const _menuEvents = ['onCreateOptionsMenu', 'onOptionsItemSelected'];

  /// Linha que põe o layout na tela (os campos das telas do Pro entram logo depois dela).
  String get _layoutLine => s.isFragment
      ? '        _view = _inflater.inflate(R.layout.${s.name}, _container, false);'
      : '        setContentView(R.layout.${s.name});';

  /// Eventos da tela que num Fragment têm outro nome. false = escreve igual ao da Activity.
  bool _fragmentEvent(StringBuffer b, String n, List<AppAction> acts) {
    final dialog = s.type.isDialog;
    if (n == 'onStart' && s.type == ScreenType.dialogFragment) {
      // sem isto a janela fica estreita: o Android ignora a largura do layout em diálogos
      b
        ..writeln('    @Override')
        ..writeln('    public void onStart() {')
        ..writeln('        super.onStart();')
        ..writeln('        if (getDialog() != null && getDialog().getWindow() != null) {')
        ..writeln('            getDialog().getWindow().setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);')
        ..writeln('        }');
    } else if (n == 'onPostCreate') {
      if (acts.isEmpty) return true;
      b
        ..writeln('    @Override')
        ..writeln('    public void onViewCreated(View _v, Bundle _savedInstanceState) {')
        ..writeln('        super.onViewCreated(_v, _savedInstanceState);');
    } else if (n == 'onBackPressed') {
      if (acts.isEmpty) return true;
      if (dialog) {
        b
          ..writeln('    @Override')
          ..writeln('    public void onCancel(DialogInterface _dialog) {')
          ..writeln('        super.onCancel(_dialog);');
      } else {
        b
          ..writeln('    private final androidx.activity.OnBackPressedCallback _voltar = new androidx.activity.OnBackPressedCallback(true) {')
          ..writeln('        @Override public void handleOnBackPressed() {')
          ..writeln('            if (isVisible() && getUserVisibleHint()) {')
          ..writeln('                _aoVoltar();')
          ..writeln('                return;')
          ..writeln('            }')
          ..writeln('            setEnabled(false);')
          ..writeln('            _act.getOnBackPressedDispatcher().onBackPressed();')
          ..writeln('            setEnabled(true);')
          ..writeln('        }')
          ..writeln('    };')
          ..writeln()
          ..writeln('    @Override')
          ..writeln('    public void onCreate(Bundle _savedInstanceState) {')
          ..writeln('        super.onCreate(_savedInstanceState);')
          ..writeln('        requireActivity().getOnBackPressedDispatcher().addCallback(this/*self*/, _voltar);')
          ..writeln('    }')
          ..writeln()
          ..writeln('    private void _aoVoltar() {');
      }
    } else {
      return false;
    }
    actions(b, acts, 8);
    b
      ..writeln('    }')
      ..writeln();
    return true;
  }

  /// Métodos auxiliares que toda Activity do Sketchware tem; o código Java colado costuma usá-los.
  static const _swHelpers = {
    '_videoId': r'''
    /** Id do vídeo do YouTube a partir do link (youtu.be, watch?v=, shorts, embed) ou do próprio id. */
    private String _videoId(String _s) {
        Matcher _m = Pattern.compile("(?:youtu[.]be/|[?&]v=|/shorts/|/embed/|/live/)([A-Za-z0-9_-]{11})").matcher(_s);
        return _m.find() ? _m.group(1) : _s.trim();
    }
''',
    'showMessage': '''
    public void showMessage(String _s) {
        Toast.makeText(getApplicationContext(), _s, Toast.LENGTH_SHORT).show();
    }
''',
    'getDip': '''
    public float getDip(int _input) {
        return TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, _input, getResources().getDisplayMetrics());
    }
''',
    'getLocationX': '''
    public int getLocationX(View _v) {
        int[] _xy = new int[2];
        _v.getLocationInWindow(_xy);
        return _xy[0];
    }
''',
    'getLocationY': '''
    public int getLocationY(View _v) {
        int[] _xy = new int[2];
        _v.getLocationInWindow(_xy);
        return _xy[1];
    }
''',
    'getRandom': '''
    public int getRandom(int _min, int _max) {
        return _min + new Random().nextInt(_max - _min + 1);
    }
''',
    'getDisplayWidthPixels': '''
    public int getDisplayWidthPixels() {
        return getResources().getDisplayMetrics().widthPixels;
    }
''',
    'getDisplayHeightPixels': '''
    public int getDisplayHeightPixels() {
        return getResources().getDisplayMetrics().heightPixels;
    }
''',
    'getCheckedItemPositionsToArray': '''
    public ArrayList<Double> getCheckedItemPositionsToArray(ListView _list) {
        ArrayList<Double> _r = new ArrayList<Double>();
        SparseBooleanArray _a = _list.getCheckedItemPositions();
        for (int _i = 0; _a != null && _i < _a.size(); _i++) {
            if (_a.valueAt(_i)) _r.add((double) _a.keyAt(_i));
        }
        return _r;
    }
''',
  };

  String _sketchwareHelpers(String code) {
    final add = StringBuffer();
    for (final e in _swHelpers.entries) {
      final used = RegExp('(?<![\\w.])${e.key}\\s*\\(').hasMatch(code);
      final declared = RegExp('\\b\\w+(?:<[^>]*>)?\\s+${e.key}\\s*\\([^)]*\\)\\s*\\{').hasMatch(code);
      if (used && !declared) add.write('\n${e.value}');
    }
    if (add.isEmpty) return code;
    final end = code.lastIndexOf('}');
    return '${code.substring(0, end)}$add${code.substring(end)}';
  }

  /// O layout principal importado (ex.: linear1) vira um campo que aponta para a raiz da tela.
  /// Classes do AndroidX/Material que o código do Sketchware usa pelo nome curto (sem import).
  static const _axSimple = {
    'LinearLayoutManager': 'androidx.recyclerview.widget.LinearLayoutManager',
    'GridLayoutManager': 'androidx.recyclerview.widget.GridLayoutManager',
    'StaggeredGridLayoutManager': 'androidx.recyclerview.widget.StaggeredGridLayoutManager',
    'RecyclerView': 'androidx.recyclerview.widget.RecyclerView',
    'BottomSheetDialogFragment': 'com.google.android.material.bottomsheet.BottomSheetDialogFragment',
    'FragmentStatePagerAdapter': 'androidx.fragment.app.FragmentStatePagerAdapter',
    'FragmentPagerAdapter': 'androidx.fragment.app.FragmentPagerAdapter',
    'BottomSheetDialog': 'com.google.android.material.bottomsheet.BottomSheetDialog',
    'BottomSheetBehavior': 'com.google.android.material.bottomsheet.BottomSheetBehavior',
    'MaterialButton': 'com.google.android.material.button.MaterialButton',
    'Snackbar': 'com.google.android.material.snackbar.Snackbar',
    'CardView': 'androidx.cardview.widget.CardView',
    'ContextCompat': 'androidx.core.content.ContextCompat',
  };

  /// Classes do Android/Java que o código colado do Sketchware Pro usa pelo nome curto e que não estão
  /// nos imports fixos da tela (android.media.MediaRecorder, android.telephony.TelephonyManager…).
  static const _androidSimple = {
    'MediaRecorder': 'android.media.MediaRecorder',
    'AudioRecord': 'android.media.AudioRecord',
    'MediaMetadataRetriever': 'android.media.MediaMetadataRetriever',
    'ThumbnailUtils': 'android.media.ThumbnailUtils',
    'MediaScannerConnection': 'android.media.MediaScannerConnection',
    'RingtoneManager': 'android.media.RingtoneManager',
    'Ringtone': 'android.media.Ringtone',
    'AudioAttributes': 'android.media.AudioAttributes',
    'TelephonyManager': 'android.telephony.TelephonyManager',
    'SmsManager': 'android.telephony.SmsManager',
    'InputMethodManager': 'android.view.inputmethod.InputMethodManager',
    'EditorInfo': 'android.view.inputmethod.EditorInfo',
    'GradientDrawable': 'android.graphics.drawable.GradientDrawable',
    'RippleDrawable': 'android.graphics.drawable.RippleDrawable',
    'ColorDrawable': 'android.graphics.drawable.ColorDrawable',
    'BitmapDrawable': 'android.graphics.drawable.BitmapDrawable',
    'Drawable': 'android.graphics.drawable.Drawable',
    'LayerDrawable': 'android.graphics.drawable.LayerDrawable',
    'StateListDrawable': 'android.graphics.drawable.StateListDrawable',
    'ColorStateList': 'android.content.res.ColorStateList',
    'Configuration': 'android.content.res.Configuration',
    'Settings': 'android.provider.Settings',
    'MediaStore': 'android.provider.MediaStore',
    'OpenableColumns': 'android.provider.OpenableColumns',
    'DocumentsContract': 'android.provider.DocumentsContract',
    'Animation': 'android.view.animation.Animation',
    'AnimationUtils': 'android.view.animation.AnimationUtils',
    'TranslateAnimation': 'android.view.animation.TranslateAnimation',
    'AlphaAnimation': 'android.view.animation.AlphaAnimation',
    'ScaleAnimation': 'android.view.animation.ScaleAnimation',
    'RotateAnimation': 'android.view.animation.RotateAnimation',
    'AnimationSet': 'android.view.animation.AnimationSet',
    'LinearInterpolator': 'android.view.animation.LinearInterpolator',
    'DecelerateInterpolator': 'android.view.animation.DecelerateInterpolator',
    'AccelerateInterpolator': 'android.view.animation.AccelerateInterpolator',
    'AccelerateDecelerateInterpolator': 'android.view.animation.AccelerateDecelerateInterpolator',
    'OvershootInterpolator': 'android.view.animation.OvershootInterpolator',
    'BounceInterpolator': 'android.view.animation.BounceInterpolator',
    'ForegroundColorSpan': 'android.text.style.ForegroundColorSpan',
    'BackgroundColorSpan': 'android.text.style.BackgroundColorSpan',
    'StyleSpan': 'android.text.style.StyleSpan',
    'ClickableSpan': 'android.text.style.ClickableSpan',
    'URLSpan': 'android.text.style.URLSpan',
    'RelativeSizeSpan': 'android.text.style.RelativeSizeSpan',
    'UnderlineSpan': 'android.text.style.UnderlineSpan',
    'StrikethroughSpan': 'android.text.style.StrikethroughSpan',
    'TypefaceSpan': 'android.text.style.TypefaceSpan',
    'LinkMovementMethod': 'android.text.method.LinkMovementMethod',
    'ScrollingMovementMethod': 'android.text.method.ScrollingMovementMethod',
    'PasswordTransformationMethod': 'android.text.method.PasswordTransformationMethod',
    'HideReturnsTransformationMethod': 'android.text.method.HideReturnsTransformationMethod',
    'Cipher': 'javax.crypto.Cipher',
    'SecretKeySpec': 'javax.crypto.spec.SecretKeySpec',
    'IvParameterSpec': 'javax.crypto.spec.IvParameterSpec',
    'MessageDigest': 'java.security.MessageDigest',
    'WifiManager': 'android.net.wifi.WifiManager',
    'BluetoothAdapter': 'android.bluetooth.BluetoothAdapter',
    'BluetoothDevice': 'android.bluetooth.BluetoothDevice',
    'LocationManager': 'android.location.LocationManager',
    'Geocoder': 'android.location.Geocoder',
    'SensorManager': 'android.hardware.SensorManager',
    'SensorEvent': 'android.hardware.SensorEvent',
    'SensorEventListener': 'android.hardware.SensorEventListener',
    'PackageManager': 'android.content.pm.PackageManager',
    'PackageInfo': 'android.content.pm.PackageInfo',
    'ApplicationInfo': 'android.content.pm.ApplicationInfo',
    'ResolveInfo': 'android.content.pm.ResolveInfo',
    'HttpURLConnection': 'java.net.HttpURLConnection',
    'URLEncoder': 'java.net.URLEncoder',
    'URLDecoder': 'java.net.URLDecoder',
    'StandardCharsets': 'java.nio.charset.StandardCharsets',
    'ExecutorService': 'java.util.concurrent.ExecutorService',
    'Executors': 'java.util.concurrent.Executors',
    'TimeUnit': 'java.util.concurrent.TimeUnit',
    'AtomicInteger': 'java.util.concurrent.atomic.AtomicInteger',
    'BigDecimal': 'java.math.BigDecimal',
    'BigInteger': 'java.math.BigInteger',
    'PreferenceManager': 'android.preference.PreferenceManager',
    'ClipboardManager': 'android.content.ClipboardManager', // android.text.* também tem um (fica ambíguo)
    'OnClickListener': 'android.view.View.OnClickListener',
    'GLES20': 'android.opengl.GLES20',
    'WifiInfo': 'android.net.wifi.WifiInfo',
    'Files': 'java.nio.file.Files',
    'Paths': 'java.nio.file.Paths',
  };

  /// Imports das classes do AndroidX citadas pelo nome curto, nos projetos que levam AndroidX.
  /// Fragment do AndroidX no lugar do android.app (antigo), nas telas que usam os Fragments do Pro.
  static const _axFragment = {
    'Fragment': 'androidx.fragment.app.Fragment',
    'DialogFragment': 'androidx.fragment.app.DialogFragment',
    'FragmentManager': 'androidx.fragment.app.FragmentManager',
    'FragmentTransaction': 'androidx.fragment.app.FragmentTransaction',
  };
  static const _patternClasses = {
    'PatternLockView': 'criador.widget.PatternLockView',
    'PatternLockUtils': 'criador.widget.PatternLockUtils',
    'PatternLockViewListener': 'criador.widget.PatternLockViewListener',
  };
  static const _youtubeClasses = {
    'YouTubePlayer': 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer',
    'YouTubePlayerView': 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.views.YouTubePlayerView',
    'YouTubePlayerUtils': 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.utils.YouTubePlayerUtils',
    'AbstractYouTubePlayerListener': 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.AbstractYouTubePlayerListener',
  };

  static const _axSimpleExtra = {
    'NonNull': 'androidx.annotation.NonNull',
    'Nullable': 'androidx.annotation.Nullable',
    'NotificationCompat': 'androidx.core.app.NotificationCompat',
    'ActivityCompat': 'androidx.core.app.ActivityCompat',
    'FileProvider': 'androidx.core.content.FileProvider',
    'SwipeRefreshLayout': 'androidx.swiperefreshlayout.widget.SwipeRefreshLayout',
    'ViewPager': 'androidx.viewpager.widget.ViewPager',
    'TabLayout': 'com.google.android.material.tabs.TabLayout',
    'TextInputLayout': 'com.google.android.material.textfield.TextInputLayout',
    'TextInputEditText': 'com.google.android.material.textfield.TextInputEditText',
    'FloatingActionButton': 'com.google.android.material.floatingactionbutton.FloatingActionButton',
    'MaterialAlertDialogBuilder': 'com.google.android.material.dialog.MaterialAlertDialogBuilder',
    'MaterialCardView': 'com.google.android.material.card.MaterialCardView',
    'BottomNavigationView': 'com.google.android.material.bottomnavigation.BottomNavigationView',
    'Chip': 'com.google.android.material.chip.Chip',
    'ActionBarDrawerToggle': 'androidx.appcompat.app.ActionBarDrawerToggle',
    'AppBarLayout': 'com.google.android.material.appbar.AppBarLayout',
    'CoordinatorLayout': 'androidx.coordinatorlayout.widget.CoordinatorLayout',
    'ChipGroup': 'com.google.android.material.chip.ChipGroup',
  };

  /// Põe o import das classes citadas pelo nome curto: Android/Java sempre; AndroidX só quando o app leva AndroidX.
  String _androidxImports(String code) {
    final ax = CodeGen.usesAndroidx(p);
    final axFragment = ax && (s.isFragment || code.contains('getSupportFragmentManager') || code.contains('_fragmentos()'));
    final own = {for (final f in p.javaFiles.keys) f.replaceAll(RegExp(r'\.java$'), '')};
    final add = <String>[];
    // nomes dentro de textos ("Settings") e comentários não contam
    final bare = code.replaceAll(RegExp(r'"(?:[^"\\\n]|\\.)*"'), '""').replaceAll(RegExp(r'//[^\n]*'), '');
    for (final e in [..._androidSimple.entries, if (ax) ..._axSimple.entries, if (ax) ..._axSimpleExtra.entries, if (axFragment) ..._axFragment.entries,
      if (s.all.any((c) => c.type == CompType.patternLock)) ..._patternClasses.entries, if (s.all.any((c) => c.type == CompType.youtube)) ..._youtubeClasses.entries]) {
      final n = e.key;
      if (own.contains(n)) continue; // classe do projeto com o mesmo nome
      if (!RegExp('(?<![\\w.])$n\\b').hasMatch(bare)) continue;
      if (RegExp('import\\s+[\\w.]+\\.$n\\s*;').hasMatch(code)) continue; // já importado (talvez de outro pacote)
      if (RegExp('\\b(class|interface)\\s+$n\\b').hasMatch(code)) continue; // classe com o mesmo nome no código
      add.add('import ${e.value};');
    }
    if (add.isEmpty) return code;
    final last = RegExp(r'^import [^\n]+;\n', multiLine: true).allMatches(code).lastOrNull;
    if (last == null) return code;
    return '${code.substring(0, last.end)}${add.join('\n')}\n${code.substring(last.end)}';
  }

  /// Cor principal do app em Java; com as cores do papel de parede, a do tema que o celular escolheu.
  String _themeColor(String view) => p.dynamicOn
      ? 'com.google.android.material.color.MaterialColors.getColor($view.getContext(), '
          'getResources().getIdentifier("colorPrimary", "attr", $view.getContext().getPackageName()), 0x${(p.color | 0xFF000000).toRadixString(16).toUpperCase()})'
      : '0x${(p.color | 0xFF000000).toRadixString(16).toUpperCase()}';

  String _rootField(String code) {
    final r = s.rootId;
    if (r.isNotEmpty && r != 'raiz' && !s.all.any((c) => c.id == r)) {
      // no XML gerado a raiz se chama "raiz": o código do Sketchware que procura R.id.<raiz original> acha a mesma view
      code = code.replaceAll(RegExp('\\bR\\.id\\.$r\\b'), 'R.id.raiz');
    }
    if (r.isEmpty || r == 'raiz' || s.all.any((c) => c.id == r) || !RegExp('\\b$r\\b').hasMatch(code) || RegExp('\\s$r\\s*;').hasMatch(code)) {
      return code;
    }
    return code
        .replaceFirst('    private SharedPreferences _prefs;', '    private SharedPreferences _prefs;\n    private LinearLayout $r;')
        .replaceFirst(_layoutLine, '$_layoutLine\n        $r = (LinearLayout) findViewById(R.id.raiz);');
  }

  /// Campos que o Sketchware Pro declara em toda tela com Firebase e que o código colado usa direto.
  String _firebaseFields(String code) {
    if (!usesFirebase(p)) return code;
    for (final (n, decl) in const [
      ('_firebase', 'private FirebaseDatabase _firebase = FirebaseDatabase.getInstance();'),
      ('_firebase_storage', 'private FirebaseStorage _firebase_storage = FirebaseStorage.getInstance();'),
    ]) {
      if (!RegExp('\\b$n\\b').hasMatch(code) || RegExp('\\s$n\\s*[;=]').hasMatch(code)) continue;
      code = code.replaceFirst('    private SharedPreferences _prefs;', '    private SharedPreferences _prefs;\n    $decl');
    }
    return code;
  }

  /// Campos `_coordinator` e `_app_bar` das telas do Sketchware Pro: aqui são a área de conteúdo da tela e a barra do app.
  String _proRootFields(String code) {
    final pkg = CodeGen.usesAndroidx(p) ? 'getPackageName()' : '"android"';
    for (final (n, decl, init) in [
      ('_coordinator', 'private ViewGroup _coordinator;', '_coordinator = (ViewGroup) ${s.isFragment ? '_act.' : ''}findViewById(android.R.id.content);'),
      ('_app_bar', 'private View _app_bar;',
          '{ View _ab = getWindow().getDecorView().findViewById(getResources().getIdentifier("action_bar_container", "id", $pkg));\n'
              '          _app_bar = _ab != null ? _ab : new View(this); }'),
    ]) {
      if (!RegExp('\\b$n\\b').hasMatch(code) || RegExp('\\s$n\\s*;').hasMatch(code)) continue;
      code = code
          .replaceFirst('    private SharedPreferences _prefs;', '    private SharedPreferences _prefs;\n    $decl')
          .replaceFirst(_layoutLine, '$_layoutLine\n        $init');
    }
    return code;
  }

  /// O Sketchware tem um campo `_toolbar` (a barra do app) que o código Java colado costuma usar.
  String _toolbar(String code) {
    if (!RegExp(r'\b_toolbar\b').hasMatch(code) || RegExp(r'\s_toolbar\s*;').hasMatch(code)) return code;
    final ax = CodeGen.usesAndroidx(p);
    final t = ax ? 'androidx.appcompat.widget.Toolbar' : 'android.widget.Toolbar';
    final pkg = ax ? 'getPackageName()' : '"android"';
    return code
        .replaceFirst('    private SharedPreferences _prefs;', '    private SharedPreferences _prefs;\n    private $t _toolbar;')
        .replaceFirst(_layoutLine,
            '$_layoutLine\n'
            '        { View _tb = getWindow().getDecorView().findViewById(getResources().getIdentifier("action_bar", "id", $pkg));\n'
            '          _toolbar = _tb instanceof $t ? ($t) _tb : new $t(this); }');
  }

  /// Internet (bloco "internet … ao responder") e JSON.
  static const _netHelpers = r'''
    // última resposta (os blocos de resposta fora do "ao responder" leem estes)
    private String _resposta = "";
    private double _codigo = -1;
    private String _erro = "";

    private interface _Resposta {
        void ok(String resposta, double codigo, String erro);
    }

    private void _internet(final String metodo, final String url, final String corpo, final String cabecalhos, final _Resposta r) {
        new Thread(new Runnable() {
            @Override
            public void run() {
                String res = "";
                int cod = -1;
                String err = "";
                java.net.HttpURLConnection c = null;
                try {
                    c = (java.net.HttpURLConnection) new java.net.URL(_url(url)).openConnection();
                    String m = metodo.trim().toUpperCase(java.util.Locale.ROOT);
                    if (m.isEmpty()) m = "GET";
                    c.setRequestMethod(m);
                    c.setConnectTimeout(20000);
                    c.setReadTimeout(60000);
                    for (String l : cabecalhos.split("[\\n|]")) {
                        int i = l.indexOf(':');
                        if (i > 0) c.setRequestProperty(l.substring(0, i).trim(), l.substring(i + 1).trim());
                    }
                    if (!corpo.isEmpty() && !m.equals("GET")) {
                        c.setDoOutput(true);
                        if (c.getRequestProperty("Content-Type") == null) c.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                        java.io.OutputStream o = c.getOutputStream();
                        o.write(corpo.getBytes("UTF-8"));
                        o.close();
                    }
                    cod = c.getResponseCode();
                    java.io.InputStream in = cod >= 400 ? c.getErrorStream() : c.getInputStream();
                    if (in != null) {
                        java.io.ByteArrayOutputStream b = new java.io.ByteArrayOutputStream();
                        byte[] buf = new byte[8192];
                        int n;
                        while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
                        in.close();
                        res = b.toString("UTF-8");
                    }
                    if (cod >= 400) err = "HTTP " + cod;
                } catch (Exception e) {
                    err = e.toString();
                } finally {
                    if (c != null) c.disconnect();
                }
                final String fr = res;
                final double fc = cod;
                final String fe = err;
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        _resposta = fr;
                        _codigo = fc;
                        _erro = fe;
                        r.ok(fr, fc, fe);
                    }
                });
            }
        }).start();
    }

    private String _jsonValor(String json, String caminho) {
        try {
            Object o = new org.json.JSONTokener(json).nextValue();
            for (String k : caminho.split("\\.")) {
                if (k.isEmpty()) continue;
                if (o instanceof org.json.JSONArray) o = ((org.json.JSONArray) o).get(Integer.parseInt(k.trim()));
                else if (o instanceof org.json.JSONObject) o = ((org.json.JSONObject) o).get(k);
                else return "";
            }
            return o == null || o == org.json.JSONObject.NULL ? "" : String.valueOf(o);
        } catch (Exception e) {
            return "";
        }
    }

    private String _urlCod(String s) {
        try {
            return java.net.URLEncoder.encode(s, "UTF-8");
        } catch (Exception e) {
            return s;
        }
    }

''';

  static const _helpers = '''
    private String _fmt(double v) {
        if (v == Math.rint(v) && !Double.isInfinite(v)) return String.valueOf((long) v);
        return String.valueOf(v);
    }

    private double _num(String s) {
        try {
            return Double.parseDouble(s.trim().replace(',', '.'));
        } catch (Exception e) {
            return 0;
        }
    }

    private String _url(String u) {
        u = u.trim();
        if (!u.startsWith("http://") && !u.startsWith("https://") && !u.startsWith("file:")) u = "https://" + u;
        return u;
    }

    private void _abrirLink(String u) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(_url(u))));
        } catch (Exception e) {
            Toast.makeText(getApplicationContext(), "Não foi possível abrir o link", Toast.LENGTH_SHORT).show();
        }
    }

    private void _compartilhar(String t) {
        Intent i = new Intent(Intent.ACTION_SEND);
        i.setType("text/plain");
        i.putExtra(Intent.EXTRA_TEXT, t);
        startActivity(Intent.createChooser(i, "Compartilhar"));
    }

    @SuppressWarnings("deprecation")
    private void _vibrar(long ms) {
        try {
            Vibrator v = (Vibrator) getSystemService(VIBRATOR_SERVICE);
            if (v != null) v.vibrate(ms);
        } catch (Exception e) {
        }
    }


    private double _sortear(double a, double b) {
        int min = (int) Math.min(a, b), max = (int) Math.max(a, b);
        return min + new Random().nextInt(max - min + 1);
    }

    private double _dp(double v) {
        return v * getResources().getDisplayMetrics().density;
    }

    private String _extra(String k) {
        String v = getIntent().getStringExtra(k);
        return v == null ? "" : v;
    }

    private HashMap<String, Object> _jsonMap(String s) {
        HashMap<String, Object> m = new HashMap<String, Object>();
        try {
            org.json.JSONObject o = new org.json.JSONObject(s);
            Iterator<String> it = o.keys();
            while (it.hasNext()) {
                String k = it.next();
                m.put(k, o.get(k));
            }
        } catch (Exception e) {
        }
        return m;
    }

    private ArrayList<HashMap<String, Object>> _jsonListMap(String s) {
        ArrayList<HashMap<String, Object>> l = new ArrayList<HashMap<String, Object>>();
        try {
            org.json.JSONArray a = new org.json.JSONArray(s);
            for (int i = 0; i < a.length(); i++) l.add(_jsonMap(a.getJSONObject(i).toString()));
        } catch (Exception e) {
        }
        return l;
    }

    private String _listMapJson(ArrayList<HashMap<String, Object>> l) {
        org.json.JSONArray a = new org.json.JSONArray();
        for (HashMap<String, Object> m : l) a.put(new org.json.JSONObject(m));
        return a.toString();
    }

    private String _lerArquivo(String path) {
        StringBuilder sb = new StringBuilder();
        try {
            java.io.BufferedReader r = new java.io.BufferedReader(new java.io.FileReader(path));
            String line;
            boolean first = true;
            while ((line = r.readLine()) != null) {
                if (!first) sb.append((char) 10);
                sb.append(line);
                first = false;
            }
            r.close();
        } catch (Exception e) {
        }
        return sb.toString();
    }

    private void _escreverArquivo(String path, String text) {
        try {
            java.io.File f = new java.io.File(path);
            if (f.getParentFile() != null) f.getParentFile().mkdirs();
            java.io.FileWriter w = new java.io.FileWriter(f, false);
            w.write(text);
            w.close();
        } catch (Exception e) {
        }
    }

    private void _apagar(java.io.File f) {
        java.io.File[] fs = f.listFiles();
        if (fs != null) for (java.io.File x : fs) _apagar(x);
        f.delete();
    }

    private void _listarPasta(String path, ArrayList<String> out) {
        java.io.File[] fs = new java.io.File(path).listFiles();
        if (fs != null) for (java.io.File x : fs) out.add(x.getAbsolutePath());
    }
''';
}

/// Id do vídeo do YouTube a partir do link (youtu.be/…, watch?v=…, shorts/…) ou do próprio id.
String youtubeId(String v) {
  final t = v.trim();
  final m = RegExp(r'(?:youtu\.be/|[?&]v=|/shorts/|/embed/)([A-Za-z0-9_-]{11})').firstMatch(t);
  if (m != null) return m.group(1)!;
  return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(t) ? t : '';
}

/// WaveSideBar do Sketchware Pro reescrito pelo Criador: letras A–Z na lateral direita;
/// ao tocar mostra a letra numa bolha e avisa qual foi escolhida.
const waveSideBarJava = r"""
package criador.widget;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;

public class WaveSideBar extends View {
    public interface OnSelectIndexItemListener {
        void onSelectIndexItem(String letter);
    }

    private String[] letters = "A B C D E F G H I J K L M N O P Q R S T U V W X Y Z #".split(" ");
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint bubble = new Paint(Paint.ANTI_ALIAS_FLAG);
    private OnSelectIndexItemListener listener;
    private int current = -1;
    private float touchY = -1;
    private int textColor = 0xFF757575, selectedColor = 0xFF3F51B5;
    private final float d;

    public WaveSideBar(Context c) {
        this(c, null);
    }

    public WaveSideBar(Context c, AttributeSet a) {
        super(c, a);
        d = getResources().getDisplayMetrics().density;
        text.setTextAlign(Paint.Align.CENTER);
    }

    public void setOnSelectIndexItemListener(OnSelectIndexItemListener l) { listener = l; }
    public void setIndexItems(String... items) { letters = items; invalidate(); }
    public void setTextColor(int c) { textColor = c; invalidate(); }
    public void setSelectedColor(int c) { selectedColor = c; invalidate(); }

    private float bar() { return 28 * d; }

    @Override
    protected void onDraw(Canvas c) {
        if (letters.length == 0) return;
        float slot = getHeight() / (float) letters.length;
        float x = getWidth() - bar() / 2;
        text.setTextSize(Math.min(12 * d, slot * 0.8f));
        for (int i = 0; i < letters.length; i++) {
            text.setColor(i == current ? selectedColor : textColor);
            text.setFakeBoldText(i == current);
            c.drawText(letters[i], x, slot * i + slot / 2 + text.getTextSize() / 3, text);
        }
        if (current >= 0 && touchY >= 0) {
            float bx = getWidth() - bar() - 40 * d;
            bubble.setColor(selectedColor);
            c.drawCircle(bx, touchY, 24 * d, bubble);
            text.setColor(0xFFFFFFFF);
            text.setTextSize(22 * d);
            c.drawText(letters[current], bx, touchY + 8 * d, text);
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        if (e.getAction() == MotionEvent.ACTION_DOWN && e.getX() < getWidth() - bar()) return false;
        switch (e.getAction()) {
            case MotionEvent.ACTION_DOWN:
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
            case MotionEvent.ACTION_MOVE:
                touchY = Math.max(0, Math.min(getHeight() - 1, e.getY()));
                int i = (int) (touchY / (getHeight() / (float) letters.length));
                i = Math.max(0, Math.min(letters.length - 1, i));
                if (i != current) {
                    current = i;
                    if (listener != null) listener.onSelectIndexItem(letters[i]);
                }
                invalidate();
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                touchY = -1;
                invalidate();
                return true;
        }
        return super.onTouchEvent(e);
    }
}
""";
