import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;
import 'package:pointycastle/export.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/pro_view_props.dart';
import 'button_look_res.dart';
import 'codegen.dart';
import 'draw_pad_lite.dart';
import 'motion_java.dart';
import 'theme_palette.dart';
import 'block_java.dart';
import 'floating_menu_lite.dart';
import 'fragment_java.dart';
import 'logo.dart';

/// Resultado da exportação: arquivos do projeto no formato do Sketchware Pro.
class SwExport {
  SwExport(this.files, this.notes);

  /// Caminho dentro do .swb -> bytes (já criptografados quando o formato pede).
  final Map<String, Uint8List> files;
  final List<String> notes;

  Uint8List get swb {
    final a = Archive();
    for (final e in files.entries) {
      a.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    return Uint8List.fromList(ZipEncoder().encode(a));
  }
}

/// Gera um backup .swb que o Sketchware Pro restaura (só o formato dos dados).
class SketchwareExport {
  SketchwareExport._();

  static final _key = Uint8List.fromList(utf8.encode('sketchwaresecure'));

  static Uint8List encrypt(String text) {
    final data = utf8.encode(text);
    final pad = 16 - data.length % 16; // PKCS7 (sempre adiciona, até em texto vazio)
    final input = Uint8List.fromList([...data, ...List.filled(pad, pad)]);
    final c = CBCBlockCipher(AESEngine())..init(true, ParametersWithIV(KeyParameter(_key), _key));
    final out = Uint8List(input.length);
    for (var i = 0; i < input.length; i += 16) {
      c.processBlock(input, i, out, i);
    }
    return out;
  }

  static int _signed(int argb) {
    final v = argb & 0xFFFFFFFF;
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  static String fileName(AppProject p) =>
      '${AppProject.slug(p.name)}_v${p.versionName.replaceAll(RegExp(r'[^0-9A-Za-z.]'), '')}_${p.packageName}.swb';

  static SwExport export(AppProject original, {String scId = '601'}) {
    final p = AppProject.fromJson(original.toJson()); // cópia: o projeto do usuário não muda
    useProjectBlocks(p.customBlocks);
    final notes = <String>[];
    // a tela que abre um Fragment sozinho é do Criador: vai junto como classe Java do projeto
    if (CodeGen.usesFragmentHost(p)) p.javaFiles.putIfAbsent('${FragmentJava.hostClass}.java', () => FragmentJava.host(p.packageName));
    // estilo dos botões: desenho e animação viram recursos do projeto
    p.resFiles.addAll(ButtonLookRes.files(p));
    // animações do Estúdio: classes Java do projeto
    p.javaFiles.addAll(MotionJava.files(p));
    if (ThemePalette.hasExtras(p)) {
      p.resFiles[ThemePalette.swbFile] = ThemePalette.toSwb(p);
      notes.add('Tema: no Sketchware Pro o app usa só a cor principal${p.followSystemTheme ? ' e não troca para escuro com o celular' : ''}. '
          'As outras cores vão guardadas e voltam se você abrir o .swb no Criador.');
    }
    // Área de desenho: o Pro não tem; vai como LinearLayout e a classe do projeto desenha dentro dele
    if ([...p.screens, ...p.customViews].any((s) => s.all.any((c) => c.type == CompType.drawPad))) {
      p.javaFiles['DesenhoView.java'] = drawPadJava.replaceFirst('package PKG;', 'package ${p.packageName};');
    }
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final reg = '${now.year}${two(now.month)}${two(now.day)}${two(now.hour)}${two(now.minute)}${two(now.second)}';

    final project = {
      'custom_icon': p.icon.isNotEmpty,
      'sc_ver_code': '${p.versionCode}',
      'my_ws_name': p.name,
      'color_accent': _signed(p.color),
      'my_app_name': p.name,
      'sc_ver_name': p.versionName,
      'sc_id': scId,
      'color_primary': _signed(p.color),
      'color_control_highlight': _signed((p.color & 0x00FFFFFF) | 0x20000000),
      'color_control_normal': _signed(0xFF57BEEE),
      'my_sc_reg_dt': reg,
      'sketchware_ver': 150,
      'my_sc_pkg_name': p.packageName,
      'color_primary_dark': _signed(CodeGen.darken(p.color)),
    };

    final file = StringBuffer('@activity\n');
    final view = StringBuffer();
    final logic = StringBuffer();
    for (final s in p.screens) {
      file.writeln(jsonEncode({
        'fileName': s.name,
        'fileType': 0,
        'keyboardSetting': s.keyboard,
        // 1 = barra de título, 2 = tela cheia (sem barra de status), 4 = menu lateral (drawer), 8 = botão flutuante (FAB)
        'options': (s.toolbar && !s.isFragment ? 1 : 0) |
            (s.statusBar || s.isFragment ? 0 : 2) |
            (s.fab ? 8 : 0) |
            (CodeGen.hasDrawer(p, s) ? 4 : 0),
        'orientation': s.orientation,
        'theme': -1,
      }));
      final sx = _Screen(p, s, notes);
      sx.convertActions();
      view
        ..writeln('@${s.name}.xml')
        ..write(sx.views())
        ..writeln();
      if (s.fab) {
        view
          ..writeln('@${s.name}.xml_fab')
          ..writeln(sx.fabView())
          ..writeln();
      }
      logic.write(sx.logic());
    }
    file.writeln('@customview');
    // menu lateral: no Sketchware o layout se chama "_drawer_<tela>" (fileType 2)
    final drawerOf = <String, List<String>>{};
    for (final s in p.screens) {
      if (s.drawer.isNotEmpty) drawerOf.putIfAbsent(s.drawer, () => []).add(s.name);
    }
    for (final v in p.customViews) {
      final names = drawerOf[v.name] ?? [v.name];
      for (final n in names) {
        final fileName = drawerOf.containsKey(v.name) ? '_drawer_$n' : n;
        file.writeln(jsonEncode({'fileName': fileName, 'fileType': drawerOf.containsKey(v.name) ? 2 : 1, 'keyboardSetting': 0, 'options': 0, 'orientation': 0, 'theme': -1}));
        view
          ..writeln('@$fileName.xml')
          ..write(_Screen(p, v, notes).views())
          ..writeln();
      }
    }

    final ownOps = {for (final s in p.screens) for (final a in CodeGen.actionsOf(s)) if (MotionJava.blockOps.contains(a.block?.op)) a.block!.op};
    final all = jsonEncode([for (final s in [...p.screens, ...p.customViews]) s.toJson()]);
    ownOps.addAll(youtubeOwnOps.where((o) => all.contains('"op":"$o"')));
    final custom = [
      // blocos de animação e do YouTube que são do Criador: o Pro recebe com o mesmo nome e código
      for (final d in ownOps.map((o) => blockDefByOp[o]!))
        {
          'code': toFormat(CustomBlock(name: d.op, spec: d.spec, type: d.type, java: d.java)),
          'color': _signed(blockColor(d)),
          'name': d.op,
          'paletteColor': 0,
          'spec': _proSpec(d.spec),
          'spec2': '',
          'type': d.type,
          'typeName': '',
        },
      for (final c in p.customBlocks)
        if (c.problem == null)
          {
            'code': toFormat(c),
            'color': _signed(c.color),
            'name': c.name,
            'paletteColor': 0,
            'spec': c.spec,
            'spec2': '',
            'type': c.type,
            'typeName': '',
          },
    ];

    final icon = Logo.bytes(p.icon) ?? CodeGen.appIcon(p);
    final images = <String, Uint8List>{};
    final resource = StringBuffer('@images\n');
    for (final e in p.images.entries) {
      final name = CodeGen.drawableName(e.key);
      if (name.isEmpty) continue;
      final Uint8List bytes;
      try {
        bytes = base64Decode(e.value);
      } catch (_) {
        notes.add('Imagem "${e.key}" está corrompida e ficou de fora.');
        continue;
      }
      final ext = CodeGen.imageExt(bytes);
      images['resources/images/$name.$ext'] = bytes;
      resource.writeln(jsonEncode({'resFullName': '$name.$ext', 'resName': name, 'resType': 1}));
    }
    resource.writeln('@sounds');
    for (final e in p.sounds.entries) {
      final Uint8List bytes;
      try {
        bytes = base64Decode(e.value);
      } catch (_) {
        notes.add('Som "${e.key}" está corrompido e ficou de fora.');
        continue;
      }
      final ext = soundExt(bytes);
      images['resources/sounds/${e.key}.$ext'] = bytes;
      resource.writeln(jsonEncode({'resFullName': '${e.key}.$ext', 'resName': e.key, 'resType': 1}));
    }
    resource.write('@fonts\n');
    for (final e in p.fonts.entries) {
      try {
        images['resources/fonts/${e.key}.ttf'] = base64Decode(e.value);
        resource.writeln(jsonEncode({'resFullName': '${e.key}.ttf', 'resName': e.key, 'resType': 1}));
      } catch (_) {
        notes.add('Fonte "${e.key}" está corrompida e ficou de fora.');
      }
    }
    // menu flutuante: a classe vai junto como arquivo Java do projeto (o Sketchware Pro compila)
    if (!p.javaFiles.containsKey('FloatingMenu.java') && p.screens.any((s) => s.vars.any((v) => v.kind == VarKind.floatingMenu))) {
      images['data/files/java/FloatingMenu.java'] =
          Uint8List.fromList(utf8.encode(floatingMenuJava.replaceFirst('package PKG;', 'package ${p.packageName};')));
    }
    for (final e in p.javaFiles.entries) {
      images['data/files/java/${e.key}'] = Uint8List.fromList(utf8.encode(CodeGen.javaFile(p, e.key, e.value).$2));
    }
    for (final e in p.kotlinFiles.entries) {
      images['data/files/java/${e.key}'] = Uint8List.fromList(utf8.encode(CodeGen.kotlinFile(p, e.key, e.value).$2));
    }
    for (final e in p.jars.entries) {
      try {
        images['data/files/library/jar/${e.key}'] = base64Decode(e.value);
      } catch (_) {
        notes.add('Biblioteca "${e.key}" está corrompida e ficou de fora.');
      }
    }
    for (final e in p.resFiles.entries) {
      if (AppProject.validResFile.hasMatch(e.key)) images['data/files/resource/${e.key}'] = Uint8List.fromList(utf8.encode(e.value));
    }
    for (final e in p.assets.entries) {
      try {
        images['data/files/assets/${e.key}'] = base64Decode(e.value);
      } catch (_) {}
    }
    for (final e in p.nativeLibs.entries) {
      try {
        if (AppProject.validNativeLib.hasMatch(e.key)) images['data/files/native_libs/${e.key}'] = base64Decode(e.value);
      } catch (_) {}
    }
    // trechos do AndroidManifest Manager + Activities/serviços/receivers das classes Java (o Pro não acha sozinho)
    final comps = [p.manifestApp.trim(), CodeGen.manifestComponents(p)].where((x) => x.isNotEmpty).join('\n');
    if (comps.isNotEmpty) {
      images['data/Injection/androidmanifest/app_components.txt'] = Uint8List.fromList(utf8.encode(comps));
    }
    if (p.manifestAttrs.isNotEmpty) {
      images['data/Injection/androidmanifest/attributes.json'] = Uint8List.fromList(utf8.encode(jsonEncode(p.manifestAttrs)));
    }
    if (p.activityXml.isNotEmpty) {
      images['data/Injection/androidmanifest/activities_components.json'] =
          Uint8List.fromList(utf8.encode(jsonEncode([for (final e in p.activityXml.entries) {'name': e.key, 'value': e.value}])));
    }
    if (p.launcher.isNotEmpty) {
      images['data/Injection/androidmanifest/activity_launcher.txt'] = Uint8List.fromList(utf8.encode(p.launcher));
    }
    if (p.manifestTop.trim().isNotEmpty) {
      notes.add('O trecho do manifesto "dentro de <manifest>" não tem lugar no Sketchware Pro e ficou de fora.');
    }
    final files = <String, Uint8List>{
      'project': encrypt(jsonEncode(project)),
      'data/file': encrypt(file.toString()),
      'data/view': encrypt(view.toString()),
      'data/logic': encrypt(logic.toString()),
      'data/library': encrypt(_library(p)),
      'data/resource': encrypt(resource.toString()),
      'data/permission': Uint8List.fromList(utf8.encode(jsonEncode(CodeGen.permissionsOf(p)))),
      'data/custom_blocks': Uint8List.fromList(utf8.encode(jsonEncode(custom))),
      'data/stringfog': Uint8List.fromList(utf8.encode('{"enabled":"false"}')),
      'data/proguard': Uint8List.fromList(utf8.encode(jsonEncode({'debug': 'false', 'enabled': 'false', ...p.proguard}))),
      'data/proguard-rules.pro': Uint8List.fromList(utf8.encode(p.proguardRules)),
      'resources/icons/icon.png': icon,
      'resources/images/.nomedia': Uint8List(0),
      'resources/sounds/.nomedia': Uint8List(0),
      'resources/fonts/.nomedia': Uint8List(0),
      ...images,
    };
    return SwExport(files, notes);
  }

  /// Escolhas que só o Criador tem (efeito e curva) viram campo de código no Pro.
  static String _proSpec(String spec) => spec.replaceAll(RegExp(r'%m\.(efeitoAnim|curvaAnim)\b'), '%s.inputOnly');

  static String _library(AppProject p) => [
        for (final e in const {'firebaseDB': 0, 'compat': 1, 'admob': 2, 'googleMap': 3}.entries)
          if (e.key == 'firebaseDB' && p.firebaseUrl.isNotEmpty)
            '@${e.key}\n${jsonEncode({'adUnits': [], 'data': p.firebaseUrl, 'libType': e.value, 'reserved1': p.firebaseAppId, 'reserved2': p.firebaseApiKey, 'reserved3': p.firebaseBucket, 'testDevices': [], 'useYn': p.firebaseOff ? 'N' : 'Y'})}'
          else if (e.key == 'admob' && (p.admobOn || p.admobAppId.isNotEmpty))
            // AdMob do Library Manager do Pro: appId e os ids de banner/intersticial/premiado em reserved1..3
            '@${e.key}\n${jsonEncode({'adUnits': [], 'appId': p.admobAppId, 'data': '', 'libType': e.value, 'reserved1': p.admobBanner, 'reserved2': p.admobInterstitial, 'reserved3': p.admobRewarded, 'testDevices': [], 'useYn': p.admobOn ? 'Y' : 'N'})}'
          else if (e.key == 'googleMap' && (p.mapsOn || p.mapsApiKey.isNotEmpty))
            // Google Maps do Pro: a chave da API fica em data
            '@${e.key}\n${jsonEncode({'adUnits': [], 'data': p.mapsApiKey, 'libType': e.value, 'reserved1': '', 'reserved2': '', 'reserved3': '', 'testDevices': [], 'useYn': p.mapsOn ? 'Y' : 'N'})}'
          else
            // AppCompat e Design: o Sketchware precisa dela ligada para CardView, RecyclerView, ViewPager etc.
            // (sem ela, o aapt dá "attribute contentPadding not found").
            '@${e.key}\n${jsonEncode({
              'adUnits': [],
              'data': '',
              'libType': e.value,
              'reserved1': '',
              'reserved2': '',
              'reserved3': '',
              'testDevices': [],
              'useYn': e.key == 'compat' && _needsCompat(p) ? 'Y' : 'N',
              // Material 3 do Sketchware Pro fica nas configurações da AppCompat
              if (e.key == 'compat' && p.material3)
                'configurations': {'material3': true, 'dynamic_colors': p.dynamicColors, 'theme': p.darkTheme ? 'Dark' : 'Light'},
            })}',
      ].join('\n');

  /// No Sketchware, CardView (tipo 36) e os widgets do AndroidX só compilam com AppCompat e Design ligada.
  static bool _needsCompat(AppProject p) =>
      CodeGen.usesAndroidx(p) || [...p.screens, ...p.customViews].any((s) => s.all.any((c) => c.type == CompType.card));

  /// Código do bloco no formato do Sketchware (String.format): {0} -> %1$s, {s1} -> depois dos parâmetros.
  static String toFormat(CustomBlock c) {
    final n = c.def.params.length;
    final esc = c.java.replaceAll('%', '%%');
    final order = RegExp(r'\{(\d+|s1|s2|u)\}').allMatches(esc).map((m) => m.group(1)!).toList();
    final seq = [for (var i = 0; i < n; i++) '$i', if (c.type == 'c') 's1'];
    final simple = order.length == seq.length && List.generate(order.length, (i) => order[i] == seq[i]).every((x) => x);
    return esc.replaceAllMapped(RegExp(r'\{(\d+|s1|s2|u)\}'), (m) {
      final k = m.group(1)!;
      if (k == 'u') return '0';
      final idx = k == 's1' ? n : (k == 's2' ? n + 1 : int.parse(k));
      return simple ? '%s' : '%${idx + 1}\$s';
    });
  }

  /// Converte código do Sketchware (%s, %1$s) para o deste app ({0}, {s1}).
  static String fromFormat(String code, int params, String type) {
    var seq = 0;
    final out = code.replaceAllMapped(RegExp(r'%%|%(\d+)\$s|%s'), (m) {
      if (m.group(0) == '%%') return '%';
      final i = m.group(1) != null ? int.parse(m.group(1)!) - 1 : seq++;
      if (i < params) return '{$i}';
      return i == params && (type == 'c' || type == 'e') ? '{s1}' : (type == 'e' ? '{s2}' : '');
    });
    return out;
  }

  // ---------------------------------------------------------------------------
  // Salvar
  // ---------------------------------------------------------------------------
  /// Salva o .swb em [dir] e devolve o arquivo.
  static Future<File> saveSwb(AppProject p, Directory dir) async {
    await dir.create(recursive: true);
    final f = File(pth.join(dir.path, fileName(p)));
    await f.writeAsBytes(export(p).swb);
    return f;
  }

  /// Coloca o projeto direto nas pastas do Sketchware Pro (aparece na lista dele).
  /// Devolve o número (id) do projeto criado.
  static Future<String> installToSketchware(AppProject p, {String root = '/storage/emulated/0/.sketchware'}) async {
    final list = Directory('$root/mysc/list');
    var id = 601;
    if (await list.exists()) {
      await for (final d in list.list()) {
        final n = int.tryParse(pth.basename(d.path));
        if (n != null && n >= id) id = n + 1;
      }
    }
    final sid = '$id';
    final e = export(p, scId: sid);
    Future<void> put(String path, Uint8List b) async {
      final f = File(path);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(b);
    }

    await put('$root/mysc/list/$sid/project', e.files['project']!);
    for (final k in e.files.keys.where((k) => k.startsWith('data/'))) {
      await put('$root/${k.replaceFirst('data/', 'data/$sid/')}', e.files[k]!);
    }
    await put('$root/resources/icons/$sid/icon.png', e.files['resources/icons/icon.png']!);
    for (final r in ['images', 'sounds', 'fonts']) {
      await Directory('$root/resources/$r/$sid').create(recursive: true);
    }
    for (final k in e.files.keys.where((k) => (k.startsWith('resources/images/') || k.startsWith('resources/sounds/') || k.startsWith('resources/fonts/')) &&
            !k.endsWith('.nomedia'))) {
      await put('$root/resources/${k.split('/')[1]}/$sid/${pth.basename(k)}', e.files[k]!);
    }
    return sid;
  }
}

/// Uma tela convertida.
/// Tipo do componente no Sketchware (ComponentBean).
const _gravityBits = {'start': 3, 'end': 5, 'center': 17, 'top': 48, 'bottom': 80, 'center_horizontal': 1, 'center_vertical': 16};

const _compType = <VarKind, int>{
  VarKind.intent: 1, VarKind.file: 2, VarKind.calendar: 3, VarKind.vibrator: 4, VarKind.timer: 5, VarKind.dialog: 7,
  VarKind.mediaPlayer: 8, VarKind.soundPool: 9, VarKind.objectAnimator: 10, VarKind.filePicker: 16,
  VarKind.requestNetwork: 17, VarKind.textToSpeech: 18, VarKind.speechToText: 19, VarKind.firebase: 6, VarKind.firebaseAuth: 12, VarKind.firebaseStorage: 14,
  VarKind.gyroscope: 11, VarKind.bluetooth: 20, VarKind.locationManager: 21, VarKind.camera: 15,
  VarKind.progressDialog: 23, VarKind.datePickerDialog: 24, VarKind.timePickerDialog: 25, VarKind.fragmentAdapter: 27,
};

class _Screen {
  _Screen(this.p, this.s, this.notes);
  final AppProject p;
  final AppScreen s;
  final List<String> notes;

  String get act => '${s.activity}.java';

  static int viewType(CompType t) => switch (t) {
        CompType.button => 3,
        CompType.text => 4,
        CompType.input => 5,
        CompType.web => 7,
        CompType.list => 9,
        CompType.checkbox => 11,
        CompType.toggle => 13,
        CompType.divider || CompType.space || CompType.linearH || CompType.linearV => 0,
        CompType.scrollV => 12,
        CompType.scrollH => 2,
        CompType.image => 6,
        CompType.progress => 8,
        CompType.spinner => 10,
        CompType.seek => 14,
        CompType.radio => 19,
        CompType.radioGroup => 0,
        CompType.card => 36,
        CompType.rating => 20,
        CompType.grid => 25,
        CompType.relative => 1,
        CompType.autoComplete => 23,
        CompType.multiAutoComplete => 24,
        CompType.materialButton => 41,
        CompType.circleImage => 43,
        CompType.search => 22,
        CompType.video => 21,
        CompType.analogClock => 26,
        CompType.datePicker => 27,
        CompType.timePicker => 28,
        CompType.digitalClock => 29,
        CompType.calendarView => 15,
        CompType.textInput => 5,
        CompType.tabLayout => 30,
        CompType.bottomNav => 32,
        CompType.swipeRefresh => 39,
        CompType.recycler => 48,
        CompType.viewPager => 31,
        CompType.include => 0,
        CompType.cardView => 36,
        CompType.collapsingToolbar => 37,
        CompType.patternLock => 34,
        CompType.waveSideBar => 35,
        CompType.drawPad => 0,
        CompType.lottie => 44,
        CompType.youtube => 45,
        CompType.otp => 46,
        CompType.codeView => 47,
        CompType.signIn => 42,
        CompType.adView => 17,
        CompType.mapView => 18,
      };

  /// Id do layout principal: o do projeto importado (o código Java pode citá-lo) ou um nome do Criador.
  /// Id do ScrollView que faz a tela inteira rolar no Pro.
  static const scrollRoot = 'rolagem_raiz';

  String get _root {
    final r = s.rootId;
    return r.isEmpty || r == 'raiz' || !AppComponent.validId.hasMatch(r) || s.all.any((c) => c.id == r) ? 'linear_raiz' : r;
  }

  String _uniq(String base) {
    var n = base, i = 2;
    while (s.all.any((c) => c.id == n) || s.vars.any((v) => v.name == n)) {
      n = '$base$i';
      i++;
    }
    return n;
  }

  late final _listVar = <String, String>{}; // id da lista -> variável lista de textos

  ScreenVar _need(VarKind k, String name, {String extra = ''}) {
    final v = s.vars.where((v) => v.kind == k && v.name == name).firstOrNull;
    if (v != null) return v;
    final nv = ScreenVar(kind: k, name: s.vars.any((v) => v.name == name) ? _uniq(name) : name, extra: extra);
    s.vars.add(nv);
    return nv;
  }

  String _listOf(String id) => _listVar.putIfAbsent(id, () => _need(VarKind.listStr, _uniq('itens_$id')).name);

  // ---------------------------------------------------------------------------
  // Ações fáceis -> blocos
  // ---------------------------------------------------------------------------
  void convertActions() {
    final init = <AppAction>[];
    for (final c in s.all.where((c) => c.type == CompType.include)) {
      notes.add('${s.name}: o include "${c.id}" virou um LinearLayout vazio: o Sketchware Pro não tem include (os blocos dos widgets de dentro ficaram de fora).');
    }
    for (final c in s.all.where((c) => !c.isIncluded)) {
      if (c.type.isList) {
        final lv = _listOf(c.id);
        for (final it in c.items.split('\n').where((e) => e.trim().isNotEmpty)) {
          init.add(_b('addListStr', [it.trim(), lv]));
        }
        init.add(_b('listSetData', [c.id, lv]));
        if (c.saveItems) notes.add('${s.name}: "${c.id}" guarda itens no aparelho; no Sketchware isso precisa de blocos de Dados salvos.');
      } else if (c.type == CompType.web && c.text.trim().isNotEmpty) {
        init.add(_b('webViewLoadUrl', [c.id, c.text.trim()]));
      }
    }
    for (final c in s.all.where((c) => !c.isIncluded && MotionJava.uses(p, c))) {
      init.add(_b('addSourceDirectly', [MotionJava.apply(c.id, c.bgImage)]));
    }
    for (final c in s.all.where((c) => c.type == CompType.drawPad && !c.isIncluded)) {
      init.add(_b('addSourceDirectly', ['DesenhoView.of(${c.id});']));
    }
    s.onOpen = [...init, ..._acts(s.onOpen, false, null)];
    for (final c in s.all.where((c) => !c.isIncluded || c.includeOf == AppScreen.navViewId)) {
      for (final e in c.events.entries) {
        c.events[e.key] = _acts(e.value, e.key == EventType.itemClick || e.key == EventType.itemLongClick, c.id);
      }
    }
    for (final v in s.vars) {
      for (final e in v.events.entries) {
        v.events[e.key] = _acts(e.value, false, null);
      }
    }
    // eventos da tela (onResume, onBackPressed, onActivityResult...): ações simples também viram blocos
    for (final k in [...s.activityEvents.keys]) {
      s.activityEvents[k] = _acts(s.activityEvents[k]!, false, null);
    }
    s.onFab = _acts(s.onFab, false, null);
  }

  static AppAction _b(String op, List<Object?> params, {List<AppAction>? sub1, List<AppAction>? sub2}) =>
      AppAction.ofBlock(Block(op: op, params: params, sub1: sub1, sub2: sub2));
  static Block _r(String op, List<Object?> params) => Block(op: op, params: params);

  List<AppAction> _acts(List<AppAction> list, bool inItem, String? itemList) {
    final out = <AppAction>[];
    for (final a in list) {
      if (a.type == ActionType.block) {
        if (a.block != null) {
          _fixBlock(a.block!, inItem, itemList);
          final code = _fragmentCode(a.block!);
          out.add(code == null ? a : _b('addSourceDirectly', [code]));
        }
        continue;
      }
      final w = CodeGen.checkAction(p, s, a, args: inItem ? const ['position'] : const []);
      if (w != null) {
        notes.add('${s.name}: ação "${a.summary}" não foi exportada ($w).');
        continue;
      }
      out.addAll(_easy(a, inItem, itemList));
    }
    return out;
  }

  /// Blocos de Fragment que só o Criador tem viram o Java deles (o Sketchware Pro não conhece).
  String? _fragmentCode(Block b) {
    String cls(int i) => '${b.params.elementAtOrNull(i) ?? ''}';
    return switch (b.op) {
      'fragmentShow' => 'getSupportFragmentManager().beginTransaction().replace(${cls(0)}.getId(), new ${cls(1)}()).commitAllowingStateLoss();',
      'dialogFragmentShow' => 'new ${cls(0)}().show(getSupportFragmentManager(), "${cls(0)}");',
      'intentSetScreen' when BlockJava.screenOf(p, cls(1))?.isFragment ?? false =>
        '${cls(0)}.setClass(getApplicationContext(), ${FragmentJava.hostClass}.class);\n'
            '${cls(0)}.putExtra("${FragmentJava.hostExtra}", ${cls(1)}.class.getName());',
      final op when op.startsWith('drawPad') => CodeGen.actionsJava(p, s, [AppAction.ofBlock(b)]).trim(),
      _ => null,
    };
  }

  void _fixBlock(Block b, bool inItem, String? itemList) {
    MotionJava.toSketchware(b);
    // o Sketchware Pro guarda a classe da tela (HomeFragmentActivity), não o nome dela
    final toks = b.def?.params ?? const [];
    for (var i = 0; i < b.params.length && i < toks.length; i++) {
      final v = b.params[i];
      if (v is! String || !const {'m.activity', 'm.fragment', 'm.dialogFragment'}.contains(toks[i])) continue;
      b.params[i] = BlockJava.screenOf(p, v)?.activity ?? v;
    }
    b.sub1 = _acts(b.sub1, inItem, itemList);
    b.sub2 = _acts(b.sub2, inItem, itemList);
    for (var i = 0; i < b.params.length; i++) {
      final x = b.params[i];
      if (x is! Block) continue;
      _fixBlock(x, inItem, itemList);
      // "desenho vazio?" dentro de outro bloco: vira o código em losango do Pro
      if (x.op == 'drawPadEmpty') b.params[i] = _r('asdBoolean', ['DesenhoView.of(${x.params.first}).vazio()']);
    }
  }

  /// Texto com {marcadores} -> valor (texto ou bloco).
  Object _text(String text, bool inItem, String? itemList) {
    final parts = <Object>[];
    var last = 0;
    for (final m in RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*(?::[A-Za-z0-9_]+)?)\}').allMatches(text)) {
      if (m.start > last) parts.add(text.substring(last, m.start));
      parts.add(_token(m.group(1)!, inItem, itemList) ?? m.group(0)!);
      last = m.end;
    }
    if (last < text.length) parts.add(text.substring(last));
    if (parts.isEmpty) return '';
    // junta textos vizinhos
    final merged = <Object>[];
    for (final x in parts) {
      if (x is String && merged.isNotEmpty && merged.last is String) {
        merged[merged.length - 1] = '${merged.last}$x';
      } else {
        merged.add(x);
      }
    }
    var acc = merged.first;
    for (final x in merged.skip(1)) {
      acc = _r('stringJoin', [acc, x]);
    }
    return acc;
  }

  Object? _token(String t, bool inItem, String? itemList) {
    if (t.startsWith('num:')) {
      final v = _need(VarKind.number, CodeGen.numVar(t.substring(4)));
      return _r('toString', [Block.variable(v.name, 'd')]);
    }
    if (t.startsWith('salvo:')) return _r('fileGetData', [_prefs, t.substring(6)]);
    if (t == 'item') {
      if (!inItem || itemList == null) return '';
      return _r('getAtListStr', [Block(op: 'getArg', spec: 'position', type: 'd'), _listOf(itemList)]);
    }
    final c = s.all.where((c) => c.id == t).firstOrNull;
    if (c == null) return null;
    return switch (c.type) {
      CompType.text || CompType.button || CompType.input => _r('getText', [c.id]),
      CompType.checkbox || CompType.toggle => _r('getChecked', [c.id]),
      CompType.list || CompType.grid => _r('toString', [_r('lengthList', [_listOf(c.id)])]),
      _ => null,
    };
  }

  String get _prefs => _need(VarKind.file, 'dados', extra: 'dados').name;
  String get _intent => _need(VarKind.intent, 'intent').name;

  List<AppAction> _easy(AppAction a, bool inItem, String? itemList) {
    Object t(String x) => _text(x, inItem, itemList);
    final comp = s.all.where((c) => c.id == a.target).firstOrNull;
    switch (a.type) {
      case ActionType.toast:
        return [_b('doToast', [t(a.text)])];
      case ActionType.setText:
        return [_b('setText', [a.target, t(a.text)])];
      case ActionType.clearField:
        return [_b('setText', [a.target, ''])];
      case ActionType.show:
        return [_b('setVisible', [a.target, 'VISIBLE'])];
      case ActionType.hide:
        return [_b('setVisible', [a.target, 'GONE'])];
      case ActionType.goTo:
        final sc = p.screen(a.screen);
        if (sc == null) return [];
        if (sc.isFragment) {
          return [
            _b('addSourceDirectly', [
              sc.type.isDialog
                  ? 'new ${sc.activity}().show(getSupportFragmentManager(), "${sc.name}");'
                  : 'startActivity(new Intent(getApplicationContext(), ${FragmentJava.hostClass}.class).putExtra("${FragmentJava.hostExtra}", ${sc.activity}.class.getName()));',
            ]),
          ];
        }
        return [_b('intentSetScreen', [_intent, sc.activity]), _b('startActivity', [_intent])];
      case ActionType.back:
        return [_b('finishActivity', [])];
      case ActionType.dialog:
        final d = _need(VarKind.dialog, 'dialogo').name;
        return [
          _b('dialogSetTitle', [d, t(a.text)]),
          _b('dialogSetMessage', [d, t(a.text2)]),
          _b('dialogOkButton', [d, 'OK']),
          _b('dialogShow', [d]),
        ];
      case ActionType.openUrl:
        return [
          _b('intentSetAction', [_intent, 'ACTION_VIEW']),
          _b('intentSetData', [_intent, t(a.text)]),
          _b('startActivity', [_intent]),
        ];
      case ActionType.shareText:
        final v = _need(VarKind.string, 'texto_compartilhar').name;
        return [
          _b('setVarString', [v, t(a.text)]),
          _b('addSourceDirectly', [
            'Intent _envio = new Intent(Intent.ACTION_SEND);\n_envio.setType("text/plain");\n'
                '_envio.putExtra(Intent.EXTRA_TEXT, $v);\nstartActivity(Intent.createChooser(_envio, "Compartilhar"));',
          ]),
        ];
      case ActionType.vibrate:
        final v = _need(VarKind.vibrator, 'vibrador').name;
        return [_b('vibratorAction', [v, '${a.number <= 0 ? 200 : a.number.round()}'])];
      case ActionType.save:
        return [_b('fileSetData', [_prefs, a.key, t(a.text)])];
      case ActionType.numSet || ActionType.numAdd:
        final v = _need(VarKind.number, CodeGen.numVar(a.key)).name;
        final n = a.number == a.number.roundToDouble() ? '${a.number.toInt()}' : '${a.number}';
        return [
          _b('setVarInt', [v, a.type == ActionType.numSet ? n : _r('+', [Block.variable(v, 'd'), n])]),
        ];
      case ActionType.listAdd:
        if (!(comp?.type.isList ?? false)) return [];
        final lv = _listOf(a.target);
        return [_b('addListStr', [t(a.text), lv]), _b('listSetData', [a.target, lv])];
      case ActionType.listRemoveItem:
        if (!(comp?.type.isList ?? false)) return [];
        final lv = _listOf(a.target);
        final remove = inItem && itemList == a.target
            ? _b('deleteList', [Block(op: 'getArg', spec: 'position', type: 'd'), lv])
            : _b('if', [_r('>', [_r('lengthList', [lv]), '0'])],
                sub1: [_b('deleteList', [_r('-', [_r('lengthList', [lv]), '1']), lv])]);
        return [remove, _b('listSetData', [a.target, lv])];
      case ActionType.listClear:
        if (!(comp?.type.isList ?? false)) return [];
        final lv = _listOf(a.target);
        return [_b('clearList', [lv]), _b('listSetData', [a.target, lv])];
      case ActionType.webLoad:
        return [_b('webViewLoadUrl', [a.target, t(a.text)])];
      case ActionType.ifCond:
        final l = t(a.text), r = t(a.text2);
        final eq = _r('stringEquals', [_r('trim', [l]), r is String ? r.trim() : _r('trim', [r])]);
        final empty = _r('stringEquals', [_r('trim', [l]), '']);
        final Block cond = switch (a.cond) {
          'vazio' => empty,
          'nao_vazio' => _r('not', [empty]),
          'igual' => eq,
          'diferente' => _r('not', [eq]),
          'contem' => _r('stringContains', [_r('toLowerCase', [l]), _r('toLowerCase', [r])]),
          'maior' => _r('>', [_r('toNumber', [l]), _r('toNumber', [r])]),
          'menor' => _r('<', [_r('toNumber', [l]), _r('toNumber', [r])]),
          'marcado' => _r('getChecked', [a.text]),
          _ => _r('false', []),
        };
        final then = _acts(a.then, inItem, itemList), other = _acts(a.otherwise, inItem, itemList);
        return [
          other.isEmpty ? _b('if', [cond], sub1: then) : _b('ifElse', [cond], sub1: then, sub2: other),
        ];
      case ActionType.java:
        if (RegExp(r'\b_(num|fmt|prefs|url|sortear|dp)\b').hasMatch(a.code)) {
          notes.add('${s.name}: um bloco de código Java usa auxiliares deste app (_num, _fmt...). Revise no Sketchware.');
        }
        return [_b('addSourceDirectly', [a.code])];
      case ActionType.block:
        return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Views
  // ---------------------------------------------------------------------------
  String views() {
    final dark = p.darkTheme;
    final fg = dark ? 0xFFFFFFFF : 0xFF000000;
    final out = StringBuffer();
    final fills = s.components.any(CodeGen.fills);
    // no Criador a tela rola inteira; no Pro isso é um ScrollView com o layout principal dentro
    final scroll = CodeGen.rootScrolls(s, free: p.freeLayout) && !s.all.any((c) => c.id == scrollRoot);
    if (scroll) {
      out.writeln(jsonEncode(_view(
        id: scrollRoot,
        type: 12,
        convert: 'ScrollView',
        parent: 'root',
        index: 0,
        layout: _layout(width: -1, height: -1),
      )..['inject'] = 'android:fillViewport="true"'));
    }
    final main = _layout(width: -1, height: scroll ? -2 : -1, orientation: 1, padding: p.freeLayout ? 0 : 16, bg: dark ? 0xFF121212 : 0x00FFFFFF);
    if (p.freeLayout) {
      for (final (i, k) in const ['paddingLeft', 'paddingTop', 'paddingRight', 'paddingBottom'].indexed) {
        main[k] = s.rootPadding?[i] ?? 0;
      }
    }
    out.writeln(jsonEncode(_view(
      id: _root,
      type: 0,
      convert: 'LinearLayout',
      parent: scroll ? scrollRoot : 'root',
      parentType: scroll ? 12 : 0,
      index: 0,
      layout: main,
    )));
    void emit(List<AppComponent> list, String parent, {required bool horizontal, required bool top, required int parentType}) {
      for (var i = 0; i < list.length; i++) {
        final c = list[i];
        final t = c.type;
        final textColor = c.color == 0 ? (t == CompType.button ? 0xFFFFFFFF : fg) : c.color;
        final gravity = switch (c.align) {
          'center' => 17,
          'end' => 21,
          'start' || '' => 0,
          _ => c.gravityXml.split('|').fold<int>(0, (g, x) => g | (_gravityBits[x] ?? 0)),
        };
        final fill = top && fills && CodeGen.fills(c);
        final container = t.isContainer;
        final h = switch (t) {
          CompType.divider => horizontal ? -1 : 1,
          CompType.space => c.height <= 0 ? 16 : c.height.round(),
          CompType.image => c.height > 0 ? c.height.round() : -2,
          CompType.drawPad => c.height == -1 ? -1 : (c.height > 0 ? c.height.round() : 280),
          CompType.list || CompType.grid || CompType.web || CompType.recycler || CompType.viewPager => fill ? -1 : (c.height > 0 ? c.height.round() : (top ? -2 : 300)),
          CompType.linearH || CompType.linearV || CompType.scrollV || CompType.scrollH => fill || c.height == -1 ? -1 : (c.height > 0 ? c.height.round() : -2),
          _ => -2,
        };
        final w = horizontal ? (c.weight > 0 ? 0 : (t == CompType.divider ? 1 : -2)) : (p.freeLayout && CodeGen.freeWrap(t) ? -2 : -1);
        final bg = switch (t) {
          CompType.button => c.background == 0 ? p.color : c.background,
          CompType.drawPad => c.background == 0 ? 0xFFFFFFFF : c.background,
          CompType.divider => c.background == 0 ? (dark ? 0x1FFFFFFF : 0x1F000000) : c.background,
          _ => c.background == 0 ? 0x00FFFFFF : c.background,
        };
        final weight = horizontal ? c.weight.round() : (fill ? 1 : (c.weight > 0 ? c.weight.round() : 0));
        out.writeln(jsonEncode(_withProps(c, _view(
          id: c.id,
          type: viewType(t),
          convert: switch (t) {
            CompType.divider || CompType.space || CompType.drawPad => 'LinearLayout',
            CompType.card => '',
            CompType.textInput => 'com.google.android.material.textfield.TextInputEditText',
            _ => t.androidClass,
          },
          parent: parent,
          parentType: parentType,
          index: i,
          layout: _layout(
            width: w,
            height: horizontal && h == -1 && t != CompType.divider ? -2 : h,
            orientation: switch (t) {
              _ when c.rowLayout => 0,
              CompType.linearH || CompType.scrollH => 0,
              CompType.linearV || CompType.divider || CompType.space || CompType.radioGroup || CompType.card || CompType.drawPad => 1,
              _ => -1,
            },
            padding: container ? c.padding : (t == CompType.text && c.background != 0 ? 8 : (t == CompType.button ? 12 : 0)),
            marginTop: p.freeLayout || horizontal || t == CompType.divider || t == CompType.space ? 0 : 8,
            marginRight: !p.freeLayout && horizontal && i < list.length - 1 ? 8 : 0,
            bg: bg,
            gravity: container ? (t == CompType.linearH ? (gravity == 0 ? 16 : gravity) : gravity) : gravity,
            weight: weight,
          ),
          text: container || c.text.isEmpty || !t.hasText ? '' : _plain(c.text),
          image: t == CompType.image && c.text.isNotEmpty ? CodeGen.drawableName(c.text) : '',
          max: t.hasValue ? c.max : 100,
          progress: t.hasValue ? c.value : 0,
          horizontalBar: t == CompType.progress,
          customView: t.hasItemLayout ? c.itemLayout : '',
          hint: t == CompType.drawPad ? '' : c.hint,
          textSize: c.textSize.round(),
          textColor: textColor,
          bold: c.bold,
        ), horizontal: horizontal)));
        if (container) {
          emit(c.children, c.id, horizontal: c.rowLayout, top: false, parentType: viewType(t));
        }
      }
    }

    emit(s.components, _root, horizontal: false, top: true, parentType: 0);
    return out.toString();
  }

  /// O botão flutuante (_fab) no formato do Sketchware.
  String fabView() {
    final m = _view(id: '_fab', type: 16, convert: '', parent: 'root', index: 0, parentType: -1,
        layout: _layout(width: -2, height: -2));
    final l = m['layout'] as Map<String, dynamic>;
    l.addAll({'layoutGravity': 85, 'marginBottom': 16, 'marginLeft': 16, 'marginRight': 16, 'marginTop': 16});
    return jsonEncode(m);
  }

  /// No layout, {marcadores} viram texto simples.
  static String _plain(String t) => t.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (m) => m.group(1)!.startsWith('num:') ? '0' : '');

  /// Propriedades do painel Básico no formato do Sketchware (inject guarda o que ele não tem campo).
  Map<String, dynamic> _withProps(AppComponent c, Map<String, dynamic> v, {bool horizontal = false}) {
    final l = v['layout'] as Map<String, dynamic>;
    final tx = v['text'] as Map<String, dynamic>;
    if (c.alpha != 1) v['alpha'] = c.alpha;
    if (c.scaleX != 1) v['scaleX'] = c.scaleX;
    if (c.scaleY != 1) v['scaleY'] = c.scaleY;
    if (c.translationX != 0) v['translationX'] = c.translationX;
    if (c.translationY != 0) v['translationY'] = c.translationY;
    if (c.lines > 0) tx['line'] = c.lines;
    if (c.italic) tx['textType'] = (c.bold ? 1 : 0) | 2;
    var lg = 0;
    for (final part in c.layoutGravity.split('|')) {
      lg |= _gravityBits[part] ?? 0;
    }
    if (lg != 0) l['layoutGravity'] = lg;
    final ms = c.marginSides;
    if (ms != null) {
      const keys = ['marginLeft', 'marginTop', 'marginRight', 'marginBottom'];
      for (var i = 0; i < 4; i++) {
        l[keys[i]] = ms[i];
      }
    } else if (c.margin >= 0) {
      for (final k in const ['marginLeft', 'marginRight', 'marginTop', 'marginBottom']) {
        l[k] = c.margin;
      }
    }
    if (c.paddingSides != null || (!c.type.isContainer && c.padding != 8)) {
      const keys = ['paddingLeft', 'paddingTop', 'paddingRight', 'paddingBottom'];
      final ps = c.pads;
      for (var i = 0; i < 4; i++) {
        l[keys[i]] = ps[i];
      }
    }
    if (c.weight <= 0) {
      final w = switch (c.width) { 'match' => -1, 'wrap' => -2, _ => int.tryParse(c.width) };
      if (w != null) l['width'] = w;
    }
    final inBean = ProViewProps.toBean(c, v); // inputType, checked, scaleType... vão para o campo do Pro
    final look = ButtonLookRes.has(c) && c.bgImage.isEmpty;
    final inject = [
      if (look) ...ButtonLookRes.attrs(p, c, androidx: SketchwareExport._needsCompat(p)).where((x) => !c.customAttrs.keys.any((k) => x.startsWith('$k='))),
      if (c.type == CompType.drawPad) 'android:tag="${CodeGen.drawPadTag(c)}"',
      if (c.rotation != 0) 'android:rotation="${c.rotation}"',
      if (c.bgImage.isNotEmpty && !MotionJava.uses(p, c)) 'android:background="@drawable/${CodeGen.drawableName(c.bgImage)}"',
      for (final e in c.customAttrs.entries)
        if (AppComponent.validAttr.hasMatch(e.key) && e.key != 'android:id' && !inBean.contains(e.key)) '${e.key}="${CodeGen.attrValue(e.value)}"',
    ];
    if (inject.isNotEmpty) v['inject'] = inject.join('\n');
    return v;
  }

  Map<String, dynamic> _layout({
    required int width,
    required int height,
    int orientation = -1,
    int padding = 0,
    int marginTop = 0,
    int marginRight = 0,
    int bg = 0x00FFFFFF,
    int gravity = 0,
    int weight = 0,
  }) =>
      {
        'backgroundColor': SketchwareExport._signed(bg),
        'borderColor': SketchwareExport._signed(0xFF008DCD),
        'gravity': gravity,
        'height': height,
        'layoutGravity': 0,
        'marginBottom': 0,
        'marginLeft': 0,
        'marginRight': marginRight,
        'marginTop': marginTop,
        'orientation': orientation,
        'paddingBottom': padding,
        'paddingLeft': padding,
        'paddingRight': padding,
        'paddingTop': padding,
        'weight': weight,
        'weightSum': 0,
        'width': width,
      };

  Map<String, dynamic> _view({
    required String id,
    required int type,
    required String convert,
    required String parent,
    required int index,
    required Map<String, dynamic> layout,
    int parentType = 0,
    String text = '',
    String hint = '',
    int textSize = 14,
    int textColor = 0xFF000000,
    bool bold = false,
    String image = '',
    int max = 100,
    int progress = 0,
    bool horizontalBar = false,
    String customView = '',
  }) =>
      {
        'adSize': '',
        'adUnitId': '',
        'alpha': 1.0,
        'checked': 0,
        'choiceMode': 0,
        'clickable': 1,
        'convert': convert,
        'customView': customView,
        'dividerHeight': 1,
        'enabled': 1,
        'firstDayOfWeek': 1,
        'id': id,
        'image': {'resName': image.isEmpty ? 'default_image' : image, 'rotate': 0, 'scaleType': image.isEmpty ? 'CENTER' : 'FIT_CENTER'},
        'indeterminate': 'false',
        'index': index,
        'inject': '',
        'layout': layout,
        'max': max,
        'parent': parent,
        'parentType': parentType,
        'preId': id,
        'preIndex': index,
        'preParentType': parentType,
        'progress': progress,
        'progressStyle': horizontalBar ? '?android:progressBarStyleHorizontal' : '?android:progressBarStyle',
        'scaleX': 1.0,
        'scaleY': 1.0,
        'spinnerMode': 1,
        'text': {
          'hint': hint,
          'hintColor': SketchwareExport._signed(0xFF607D8B),
          'imeOption': 0,
          'inputType': 1,
          'line': 0,
          'singleLine': 0,
          'text': text,
          'textColor': SketchwareExport._signed(textColor),
          'textFont': 'default_font',
          'textSize': textSize,
          'textType': bold ? 1 : 0,
        },
        'translationX': 0.0,
        'translationY': 0.0,
        'type': type,
      };

  // ---------------------------------------------------------------------------
  // Lógica
  // ---------------------------------------------------------------------------
  String logic() {
    final out = StringBuffer();
    void section(String name, Iterable<String> lines) {
      final l = lines.toList();
      if (l.isEmpty) return;
      out
        ..writeln('@$act$name')
        ..writeln(l.join('\n'))
        ..writeln();
    }

    // blocos primeiro: podem criar variáveis
    final onCreate = _Chain(s).lines(s.onOpen);
    final events = <String, List<String>>{};
    final evLines = <String>[];
    for (final c in s.all.where((c) => !c.isIncluded || c.includeOf == AppScreen.navViewId)) {
      // widgets do menu lateral: eventType 4 com o id original
      final drawer = c.includeOf == AppScreen.navViewId;
      final id = drawer ? c.innerId : c.id;
      for (final e in c.events.entries) {
        if (e.value.isEmpty) continue;
        final name = switch (e.key) {
          EventType.click => 'onClick',
          EventType.longClick => 'onLongClick',
          EventType.textChange => 'onTextChanged',
          EventType.change => 'onCheckedChange',
          EventType.itemClick => 'onItemClicked',
          EventType.itemLongClick => 'onItemLongClicked',
          EventType.progress => c.type == CompType.rating ? 'onRatingChanged' : 'onProgressChanged',
          EventType.itemSelect => 'onItemSelected',
          EventType.bindItem => 'onBindCustomView',
          EventType.querySubmit => 'onQueryTextSubmit',
          EventType.queryChange => 'onQueryTextChanged',
          EventType.videoEnd => 'onCompletion',
          EventType.tabSelected => 'onTabSelected',
          EventType.navSelected => 'onNavigationItemSelected',
          EventType.refresh => 'onRefresh',
          EventType.pageSelected => 'onPageSelected',
          EventType.startTouch => 'onStartTrackingTouch',
          EventType.stopTouch => 'onStopTrackingTouch',
          EventType.videoPrepared => 'onPrepared',
          EventType.videoError => 'onError',
          EventType.dateChange => 'onDateChange',
          EventType.patternDone => 'onPatternLockComplete',
          EventType.patternStart => 'onPatternLockStarted',
          EventType.patternProgress => 'onPatternLockProgress',
          EventType.patternClear => 'onPatternLockCleared',
          EventType.letterSelected => 'onLetterSelected',
          EventType.timeChange => 'onTimeChanged',
        };
        evLines.add(jsonEncode({'eventName': name, 'eventType': drawer ? 4 : 1, 'targetId': id, 'targetType': viewType(c.type)}));
        events['_${id}_$name'] = _Chain(s).lines(e.value);
      }
    }
    for (final v in s.vars) {
      for (final e in v.events.entries) {
        if (e.value.isEmpty) continue;
        evLines.add(jsonEncode({'eventName': e.key, 'eventType': 2, 'targetId': v.name, 'targetType': _compType[v.kind] ?? 0}));
        events['_${v.name}_${e.key}'] = _Chain(s).lines(e.value);
      }
    }
    // imports da tela: evento "Import" do Sketchware Pro com um bloco customImport por linha
    final imps = CodeGen.extraImports(p, s);
    if (imps.isNotEmpty) {
      evLines.add(jsonEncode({'eventName': 'Import', 'eventType': 3, 'targetId': 'Import', 'targetType': 0}));
      events['_Import_Import'] = _Chain(s).lines([for (final i in imps) AppAction.ofBlock(Block(op: 'customImport', params: [i]))]);
    }
    for (final e in s.activityEvents.entries) {
      if (e.value.isEmpty || e.key == 'Import') continue;
      evLines.add(jsonEncode({'eventName': e.key, 'eventType': 3, 'targetId': e.key, 'targetType': 0}));
      events['_${e.key}_${e.key}'] = _Chain(s).lines(e.value);
    }
    if (s.fab && s.onFab.isNotEmpty) {
      evLines.add(jsonEncode({'eventName': 'onClick', 'eventType': 1, 'targetId': '_fab', 'targetType': 16}));
      events['__fab_onClick'] = _Chain(s).lines(s.onFab);
    }

    section('_var', [
      for (final v in s.vars)
        if (v.kind == VarKind.boolean) '0:${v.name}' else if (v.kind == VarKind.number) '1:${v.name}'
        else if (v.kind == VarKind.string) '2:${v.name}' else if (v.kind == VarKind.map) '3:${v.name}'
        else if (v.kind == VarKind.custom) '6:${v.extra.trim().replaceAll(RegExp(r';\s*$'), '')}'
        // BottomSheet e menu flutuante viram variável Java; a marca no comentário traz de volta ao importar
        else if (v.kind == VarKind.bottomSheet) '6:private android.app.Dialog ${v.name} /*criador:bottomSheet:${v.extra}*/'
        else if (v.kind == VarKind.floatingMenu) '6:private FloatingMenu ${v.name} /*criador:floatingMenu:${v.extra}*/',
    ]);
    section('_list', [
      for (final v in s.vars)
        if (v.kind == VarKind.listNum) '1:${v.name}' else if (v.kind == VarKind.listStr) '2:${v.name}'
        else if (v.kind == VarKind.listMap) '3:${v.name}',
    ]);
    section('_components', [
      for (final v in s.vars)
        if (_compType[v.kind] case final int t)
          jsonEncode({
            'componentId': v.name,
            'param1': switch (v.kind) {
              VarKind.file => v.extra.isEmpty ? v.name : v.extra,
              VarKind.filePicker => v.mime,
              VarKind.firebase => v.extra,
              _ => '',
            },
            'param2': '',
            'param3': '',
            'type': t,
          }),
    ]);
    section('_events', evLines);
    section('_onCreate_initializeLogic', onCreate);
    for (final e in events.entries) {
      section(e.key, e.value);
    }
    final funcs = [for (final f in s.funcs) if (f.problem == null) f];
    section('_func', [for (final f in funcs) '${f.name}:${f.spec}']);
    for (final f in funcs) {
      section('_${f.name}_moreBlock', _Chain(s).lines(f.actions));
    }
    return out.toString();
  }
}

/// Blocos -> linhas JSON encadeadas (id, nextBlock, subStack1/2, parâmetros "@id").
class _Chain {
  _Chain(this.s);
  final AppScreen s;
  int _next = 10;
  final _out = <Map<String, dynamic>>[];

  List<String> lines(List<AppAction> list) {
    _list(list);
    return _out.map(jsonEncode).toList();
  }

  int _list(List<AppAction> list) {
    Map<String, dynamic>? prev;
    var first = -1;
    for (final a in list) {
      if (a.type != ActionType.block || a.block == null) continue;
      final m = _block(a.block!);
      if (prev == null) {
        first = int.parse(m['id'] as String);
      } else {
        prev['nextBlock'] = int.parse(m['id'] as String);
      }
      prev = m;
    }
    return first;
  }

  Map<String, dynamic> _block(Block b) {
    final id = _next++;
    final m = <String, dynamic>{};
    _out.add(m);
    final d = b.def;
    final isVar = b.op == 'getVar' || b.op == 'getArg';
    final op = b.op == 'javaOff' || b.op.startsWith('asd') ? 'addSourceDirectly' : b.op;
    final params = <Object>[];
    if (!isVar) {
      final n = d?.params.length ?? b.params.length;
      for (var i = 0; i < n; i++) {
        final v = i < b.params.length ? b.params[i] : '';
        if (v is Block) {
          params.add('@${_block(v)['id']}');
        } else {
          params.add('${v ?? ''}');
        }
      }
      if (b.op == 'javaOff' && params.isEmpty && b.params.isNotEmpty) params.add('${b.params.first}');
      // bloco do usuário que não veio inteiro: o código tem lacunas ({s1}), então vai como comentário para não quebrar o app
      if (b.op == 'javaOff' && b.spec.startsWith('Meu bloco') && params.isNotEmpty) {
        params[0] = '/* ${'${params[0]}'.replaceAll('*/', '* /')} */';
      }
    }
    final type = isVar ? b.type : (b.op == 'javaOff' ? ' ' : (b.op == 'asdView' ? 'v' : (d?.type ?? b.type)));
    m.addAll({
      'color': SketchwareExport._signed(isVar ? 0xFFEE7D16 : blockColor(d)),
      'id': '$id',
      'nextBlock': -1,
      'opCode': op,
      'parameters': params,
      'spec': isVar || b.op == 'definedFunc' ? b.spec : (b.op == 'javaOff' ? 'código Java %s.inputOnly' : (d == null ? b.spec : SketchwareExport._proSpec(d.spec).replaceAll(RegExp(r'%m\.fragment\b'), '%m.activity'))),
      'subStack1': -1,
      'subStack2': -1,
      'type': type.isEmpty ? ' ' : type,
      'typeName': '',
    });
    // desativado pelo conserto: o original guardado dentro não vai para o Sketchware (lá é só um comentário)
    if (b.op != 'javaOff') {
      if (b.sub1.isNotEmpty) m['subStack1'] = _list(b.sub1);
      if (b.sub2.isNotEmpty) m['subStack2'] = _list(b.sub2);
    }
    return m;
  }
}
