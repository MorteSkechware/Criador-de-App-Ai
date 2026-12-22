import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;
import 'package:pointycastle/export.dart';

import 'ai_app_builder.dart';
import 'button_look_res.dart';
import 'codegen.dart';
import 'draw_pad_lite.dart';
import 'motion_java.dart';
import 'theme_palette.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/pro_view_props.dart';
import 'logo.dart';
import 'sketchware_export.dart';

/// Um projeto do Sketchware encontrado (backup .swb ou pasta do app).
class SwSource {
  SwSource({
    required this.name,
    required this.origin,
    required this.texts,
    this.icon,
    Map<String, Uint8List>? images,
    Map<String, Uint8List>? sounds,
    Map<String, Uint8List>? fonts,
    Map<String, Uint8List>? dataFiles,
    Map<String, Map<String, Uint8List>>? localLibs,
  })  : images = images ?? {},
        sounds = sounds ?? {},
        fonts = fonts ?? {},
        dataFiles = dataFiles ?? {},
        localLibs = localLibs ?? {};

  /// Fontes (resources/fonts): nome do arquivo -> bytes.
  final Map<String, Uint8List> fonts;

  /// Arquivos extras da pasta data do Sketchware Pro (permission, files/java, files/assets,
  /// Injection/androidmanifest): caminho relativo a data/ -> bytes.
  final Map<String, Uint8List> dataFiles;

  /// Bibliotecas locais guardadas no backup (local_libs/nome/…): nome -> arquivo -> bytes.
  final Map<String, Map<String, Uint8List>> localLibs;

  /// Arquivos de data/ que o Criador entende.
  static bool wantedData(String rel) =>
      rel == 'permission' ||
      rel == 'Injection/androidmanifest/app_components.txt' ||
      rel == 'Injection/androidmanifest/attributes.json' ||
      rel == 'Injection/androidmanifest/activities_components.json' ||
      rel == 'Injection/androidmanifest/activity_launcher.txt' ||
      rel == 'proguard' ||
      rel == 'proguard-rules.pro' ||
      rel == 'java' ||
      rel == 'service' ||
      rel == 'broadcast' ||
      (RegExp(r'^files/(java|service|broadcast)/').hasMatch(rel) && RegExp(r'\.(java|kt)$').hasMatch(rel)) ||
      (rel.startsWith('files/library/jar/') && rel.endsWith('.jar')) ||
      (rel.startsWith('files/library/res/') && wantedData(rel.replaceFirst('files/library/res/', 'files/resource/'))) ||
      rel.startsWith('files/assets/') ||
      (rel.startsWith('files/native_libs/') && rel.endsWith('.so')) ||
      rel == 'view_root' ||
      rel == 'library' ||
      rel == 'local_library' ||
      (rel.startsWith('files/resource/') && (rel.endsWith('.xml') || RegExp(r'\.(png|jpe?g|webp|ttf|otf)$').hasMatch(rel))) ||
      RegExp(r'^files/resource/raw/[^/]+\.(mp3|wav|ogg|m4a|aac)$').hasMatch(rel.toLowerCase());
  final String name;
  /// Sons do projeto (resources/sounds): nome do arquivo -> bytes.
  final Map<String, Uint8List> sounds;
  /// Imagens do projeto (resources/images): nome do arquivo -> bytes.
  final Map<String, Uint8List> images;
  final String origin; // caminho do .swb ou da pasta
  final Map<String, String> texts; // project, file, view, logic
  final Uint8List? icon;

  String get appName {
    try {
      final j = jsonDecode(texts['project'] ?? '{}') as Map;
      return '${j['my_app_name'] ?? j['my_ws_name'] ?? name}';
    } catch (_) {
      return name;
    }
  }
}

class SwFound {
  SwFound(this.title, this.path, this.isBackup);
  final String title;
  final String path;
  final bool isBackup;
}

class SwImportResult {
  SwImportResult(this.project, this.notes);
  final AppProject project;
  final List<String> notes;
}

/// Lê projetos do Sketchware / Sketchware Pro (só o formato dos dados).
class SketchwareImport {
  SketchwareImport._();

  static final _key = Uint8List.fromList(utf8.encode('sketchwaresecure'));

  static String decrypt(Uint8List data) {
    final c = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
      ..init(false, PaddedBlockCipherParameters<CipherParameters, CipherParameters>(ParametersWithIV(KeyParameter(_key), _key), null));
    return utf8.decode(c.process(data), allowMalformed: true);
  }

  /// Texto de um arquivo do Sketchware (descriptografa se precisar).
  static String decodeText(Uint8List b) => _decode(b);

  static String _decode(Uint8List b) {
    if (b.isEmpty) return '';
    if (b.length % 16 == 0) {
      try {
        return decrypt(b);
      } catch (_) {}
    }
    return utf8.decode(b, allowMalformed: true);
  }

  // ---------------------------------------------------------------------------
  // Fontes
  // ---------------------------------------------------------------------------
  static SwSource fromSwb(Uint8List bytes, String path) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('Não é um arquivo .swb/.backup válido.');
    }
    // .backup (Sketchware Pro novo): mesmo conteúdo do .swb dentro de "temp/" (às vezes com "//"):
    // temp/list/project, temp/data/*, temp/fonts|icons|images|sounds/* -> nomes do .swb
    final byName = <String, ArchiveFile>{};
    for (final f in zip.files) {
      if (!f.isFile) continue;
      byName[backupEntryName(f.name)] = f;
    }
    Uint8List? get(String n) {
      final f = byName[n];
      return f == null ? null : Uint8List.fromList(f.content as List<int>);
    }

    Iterable<(String, ArchiveFile)> under(String prefix) sync* {
      for (final e in byName.entries) {
        if (e.key.startsWith(prefix)) yield (e.key, e.value);
      }
    }

    final project = get('project'), logic = get('data/logic');
    if (project == null || logic == null) {
      throw const FormatException('Faltam "project" ou "data/logic": não parece um backup do Sketchware.');
    }
    final libs = <String, Map<String, Uint8List>>{};
    for (final (n, f) in under('local_libs/')) {
      final parts = n.split('/');
      if (parts.length < 3 || parts.contains('..') || f.size > _maxOf('.jar')) continue;
      libs.putIfAbsent(parts[1], () => {})[parts.skip(2).join('/')] = Uint8List.fromList(f.content as List<int>);
    }
    return SwSource(
      name: pth.basenameWithoutExtension(path),
      origin: path,
      texts: {
        'project': _decode(project),
        'file': _decode(get('data/file') ?? Uint8List(0)),
        'view': _decode(get('data/view') ?? Uint8List(0)),
        'logic': _decode(logic),
        'custom_blocks': _decode(get('data/custom_blocks') ?? Uint8List(0)),
      },
      icon: (get('resources/icons/icon.png')?.isEmpty ?? true) ? null : get('resources/icons/icon.png'),
      images: {
        for (final (n, f) in under('resources/images/'))
          if (!n.endsWith('.nomedia') && f.size <= _maxImage && f.size > 0) pth.basename(n): Uint8List.fromList(f.content as List<int>),
      },
      sounds: {
        for (final (n, f) in under('resources/sounds/'))
          if (!n.endsWith('.nomedia') && f.size <= _maxSound && f.size > 0) pth.basename(n): Uint8List.fromList(f.content as List<int>),
      },
      fonts: {
        for (final (n, f) in under('resources/fonts/'))
          if (!n.endsWith('.nomedia') && f.size <= _maxSound && f.size > 0) pth.basename(n): Uint8List.fromList(f.content as List<int>),
      },
      localLibs: libs,
      dataFiles: {
        for (final (n, f) in under('data/'))
          if (SwSource.wantedData(n.substring(5)) && f.size <= _maxOf(n)) n.substring(5): Uint8List.fromList(f.content as List<int>),
      },
    );
  }

  /// Nome de um arquivo de .backup (pasta temp/) no formato do .swb. Nomes do .swb ficam iguais.
  static String backupEntryName(String raw) {
    var n = raw.replaceAll('\\', '/').replaceAll(RegExp('/+'), '/');
    if (!n.startsWith('temp/')) return n;
    n = n.substring(5);
    if (n == 'list/project') return 'project';
    for (final d in const ['fonts', 'icons', 'images', 'sounds']) {
      if (n.startsWith('$d/')) return 'resources/$n';
    }
    return n;
  }

  /// Ids que vêm dos recursos do Material (o app gerado junta os recursos das bibliotecas no R do app).
  static const materialLibraryIds = {'design_bottom_sheet', 'touch_outside', 'coordinator', 'container', 'snackbar_text', 'snackbar_action'};

  static const _maxImage = 3 * 1024 * 1024;
  static const _maxSound = 8 * 1024 * 1024;
  static int _maxOf(String path) => path.endsWith('.jar') ? 32 * 1024 * 1024 : _maxSound;

  /// Pastas onde o Sketchware guarda os projetos e backups.
  static List<String> roots() {
    const st = '/storage/emulated/0';
    return ['$st/.sketchware', '$st/sketchware', '$st/Sketchware', '$st/SketchwarePro', '$st/Sketchware Pro'];
  }

  /// Procura projetos (pastas do app) e backups .swb. Precisa da permissão de arquivos.
  /// [onFound] é chamado a cada achado (a tela mostra enquanto procura). A busca para em [limit]
  /// e não desce mais que 4 pastas, para não travar em celulares com muitos arquivos.
  static Future<List<SwFound>> scan({List<String>? extraDirs, void Function(SwFound)? onFound, Duration limit = const Duration(seconds: 25)}) async {
    final out = <SwFound>[];
    final seen = <String>{};
    final watch = Stopwatch()..start();
    bool late() => watch.elapsed > limit;
    void add(SwFound f) {
      out.add(f);
      onFound?.call(f);
    }

    for (final r in roots()) {
      final list = Directory('$r/mysc/list');
      try {
        if (!await list.exists()) continue;
        await for (final d in list.list().handleError((_) {})) {
          if (late()) break;
          if (d is! Directory) continue;
          final id = pth.basename(d.path);
          final pf = File('${d.path}/project');
          if (!await pf.exists() || !await Directory('$r/data/$id').exists()) continue;
          var title = 'Projeto $id';
          try {
            final j = jsonDecode(_decode(await pf.readAsBytes())) as Map;
            title = '${j['my_app_name'] ?? j['my_ws_name'] ?? title}';
          } catch (_) {}
          if (seen.add(d.path)) add(SwFound(title, d.path, false));
        }
      } catch (_) {}
    }
    const st = '/storage/emulated/0';
    final dirs = [
      for (final r in roots()) ...['$r/backups', '$r/backup', '$r/export'],
      '$st/Download',
      '$st/Documents',
      ...?extraDirs,
    ];
    Future<void> walk(Directory d, int depth) async {
      if (late()) return;
      final subs = <Directory>[];
      try {
        await for (final f in d.list(followLinks: false).handleError((_) {})) {
          if (late()) return;
          final name = pth.basename(f.path);
          if (f is File) {
            if (RegExp(r'\.(swb|backup)$').hasMatch(name.toLowerCase()) && seen.add(f.path)) add(SwFound(pth.basenameWithoutExtension(f.path), f.path, true));
          } else if (f is Directory && depth < 4 && !name.startsWith('.') && name != 'Android') {
            subs.add(f);
          }
        }
      } catch (_) {}
      for (final x in subs) {
        await walk(x, depth + 1);
      }
    }

    for (final dpath in dirs) {
      final d = Directory(dpath);
      try {
        if (await d.exists()) await walk(d, 0);
      } catch (_) {}
    }
    return out;
  }

  /// Lê um projeto direto das pastas do Sketchware (`…/mysc/list/ID`).
  static Future<SwSource> fromFolder(String listDir) async {
    final id = pth.basename(listDir);
    final root = pth.dirname(pth.dirname(pth.dirname(listDir))); // .../.sketchware
    Future<String> read(String p) async {
      final f = File(p);
      return await f.exists() ? _decode(await f.readAsBytes()) : '';
    }

    final icon = File('$root/resources/icons/$id/icon.png');
    final images = <String, Uint8List>{};
    final imgDir = Directory('$root/resources/images/$id');
    if (await imgDir.exists()) {
      await for (final f in imgDir.list().handleError((_) {})) {
        if (f is File && !f.path.endsWith('.nomedia') && await f.length() <= _maxImage) images[pth.basename(f.path)] = await f.readAsBytes();
      }
    }
    final sounds = <String, Uint8List>{};
    final sndDir = Directory('$root/resources/sounds/$id');
    if (await sndDir.exists()) {
      await for (final f in sndDir.list().handleError((_) {})) {
        if (f is File && !f.path.endsWith('.nomedia') && await f.length() <= _maxSound) sounds[pth.basename(f.path)] = await f.readAsBytes();
      }
    }
    final fonts = <String, Uint8List>{};
    final fontDir = Directory('$root/resources/fonts/$id');
    if (await fontDir.exists()) {
      await for (final f in fontDir.list().handleError((_) {})) {
        if (f is File && !f.path.endsWith('.nomedia') && await f.length() <= _maxSound) fonts[pth.basename(f.path)] = await f.readAsBytes();
      }
    }
    final dataFiles = <String, Uint8List>{};
    final dataDir = Directory('$root/data/$id');
    if (await dataDir.exists()) {
      await for (final f in dataDir.list(recursive: true, followLinks: false).handleError((_) {})) {
        if (f is! File) continue;
        final rel = pth.relative(f.path, from: dataDir.path).replaceAll('\\', '/');
        if (SwSource.wantedData(rel) && await f.length() <= _maxOf(rel)) dataFiles[rel] = await f.readAsBytes();
      }
    }
    return SwSource(
      images: images,
      sounds: sounds,
      fonts: fonts,
      dataFiles: dataFiles,
      name: id,
      origin: listDir,
      texts: {
        'project': await read('$listDir/project'),
        'file': await read('$root/data/$id/file'),
        'view': await read('$root/data/$id/view'),
        'logic': await read('$root/data/$id/logic'),
        'custom_blocks': await read('$root/data/$id/custom_blocks'),
      },
      icon: await icon.exists() ? await icon.readAsBytes() : null,
    );
  }

  static Future<SwSource> open(SwFound f) async =>
      f.isBackup ? fromSwb(await File(f.path).readAsBytes(), f.path) : fromFolder(f.path);

  // ---------------------------------------------------------------------------
  // Conversão
  // ---------------------------------------------------------------------------
  static const _secretNames = ['.jks', '.keystore', '.p12', '.pfx', '.pk8', '.pem', '.env', 'google-services', 'credential', 'secret'];

  /// Fontes, permissões, classes Java, assets e trecho do manifesto (Sketchware Pro).
  static void _extras(AppProject p, SwSource src, List<String> notes) {
    for (final e in src.fonts.entries) {
      final n = AppProject.slug(pth.basenameWithoutExtension(e.key)).toLowerCase();
      final name = AppProject.validFont.hasMatch(pth.basenameWithoutExtension(e.key))
          ? pth.basenameWithoutExtension(e.key)
          : n;
      if (e.value.length > 8 && AppProject.validFont.hasMatch(name)) p.fonts[name] = base64Encode(e.value);
    }
    if (p.fonts.isNotEmpty) notes.add('${p.fonts.length} fonte(s) importada(s).');
    final perm = src.dataFiles['permission'];
    if (perm != null && perm.isNotEmpty) {
      try {
        final l = jsonDecode(_decode(perm));
        if (l is List) {
          for (final x in l) {
            if (AppProject.validPermission.hasMatch('$x') && !p.permissions.contains('$x')) p.permissions.add('$x');
          }
        }
      } catch (_) {}
      if (p.permissions.isNotEmpty) notes.add('${p.permissions.length} permissão(ões) importada(s).');
    }
    var secrets = 0;
    final drawableFonts = <String>{}, skipped = <String>{};
    for (final e in src.dataFiles.entries) {
      final k = e.key.replaceFirst('files/library/res/', 'files/resource/');
      if (RegExp(r'^files/(java|service|broadcast)/').hasMatch(k)) {
        // Java/Kotlin Manager, Service e Broadcast do Pro: tudo são classes do projeto
        final file = pth.basename(k), code = utf8.decode(e.value, allowMalformed: true);
        if (AppProject.validJavaFile.hasMatch(file)) {
          p.javaFiles[file] = code;
        } else if (AppProject.validKotlinFile.hasMatch(file)) {
          p.kotlinFiles[file] = code;
        } else {
          skipped.add(file);
        }
      } else if (k.startsWith('files/library/jar/')) {
        final file = pth.basename(k).replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '_');
        final zip = e.value.length > 22 && e.value[0] == 0x50 && e.value[1] == 0x4B;
        if (zip && AppProject.validJar.hasMatch(file)) {
          p.jars[file] = base64Encode(e.value);
        } else {
          skipped.add(file);
        }
      } else if (k == 'proguard-rules.pro') {
        p.proguardRules = utf8.decode(e.value, allowMalformed: true).trim();
      } else if (k == 'proguard') {
        try {
          final m = jsonDecode(utf8.decode(e.value, allowMalformed: true));
          if (m is Map) p.proguard = {for (final x in m.entries) '${x.key}': '${x.value}'};
        } catch (_) {
          notes.add('Não deu para ler as opções do ProGuard.');
        }
      } else if (k.startsWith('files/assets/')) {
        final rel = k.substring('files/assets/'.length);
        if (_secretNames.any(rel.toLowerCase().contains)) {
          secrets++;
        } else if (AppProject.validAsset.hasMatch(rel) && !rel.contains('..')) {
          p.assets[rel] = base64Encode(e.value);
        }
      } else if (k.startsWith('files/native_libs/')) {
        // Native Library Manager do Pro: files/native_libs/<abi>/libnome.so
        final rel = k.substring('files/native_libs/'.length);
        if (AppProject.validNativeLib.hasMatch(rel)) p.nativeLibs[rel] = base64Encode(e.value);
      } else if (k.startsWith('files/resource/')) {
        final rel = k.substring('files/resource/'.length);
        final base = pth.basenameWithoutExtension(rel).toLowerCase();
        final binary = RegExp(r'\.(png|jpe?g|webp|ttf|otf)$').firstMatch(rel.toLowerCase());
        if (rel.startsWith('raw/') && RegExp(r'\.(mp3|wav|ogg|m4a|aac)$').hasMatch(rel.toLowerCase())) {
          // sons em res/raw do Pro (Resource Manager) viram sons do projeto
          if (AppProject.validImage.hasMatch(base) && e.value.length > 8) p.sounds.putIfAbsent(base, () => base64Encode(e.value));
        } else if (binary != null) {
          // imagens de drawable*/mipmap* viram imagens do projeto; .ttf/.otf de font/ viram fontes (@font/nome)
          if (e.value.length > 8 && e.value.length < 3 * 1024 * 1024) {
            if (binary.group(1)!.startsWith('t') || binary.group(1) == 'otf') {
              if (rel.startsWith('font/') && AppProject.validFont.hasMatch(base)) p.fonts.putIfAbsent(base, () => base64Encode(e.value));
              // fonte guardada em drawable/ (alguns projetos do Pro): vira fonte e "@drawable/nome" vira "@font/nome"
              if (rel.startsWith('drawable') && AppProject.validFont.hasMatch(base)) {
                p.fonts.putIfAbsent(base, () => base64Encode(e.value));
                drawableFonts.add(base);
              }
            } else if ((rel.startsWith('drawable') || rel.startsWith('mipmap')) && AppProject.validImage.hasMatch(base)) {
              p.images.putIfAbsent(base, () => base64Encode(e.value));
            }
          }
        } else if (AppProject.validResFile.hasMatch(rel) && e.value.length < 512 * 1024) {
          final xml = utf8.decode(e.value, allowMalformed: true);
          if (xml.trimLeft().startsWith('<')) p.resFiles[rel] = xml;
        }
      } else if (k == 'Injection/androidmanifest/app_components.txt') {
        p.manifestApp = utf8.decode(e.value, allowMalformed: true).trim();
        if (p.manifestApp.isNotEmpty) notes.add('Trecho do AndroidManifest (dentro de <application>) importado.');
      } else if (k == 'Injection/androidmanifest/attributes.json' || k == 'Injection/androidmanifest/activities_components.json') {
        // AndroidManifest Manager do Pro: atributos das telas/do app e XML dentro de cada <activity>
        try {
          final l = jsonDecode(utf8.decode(e.value, allowMalformed: true));
          if (l is List) {
            final attrs = k.endsWith('attributes.json');
            var n = 0;
            for (final x in l) {
              if (x is! Map || x['name'] is! String || x['value'] is! String) continue;
              final name = '${x['name']}'.trim(), value = '${x['value']}';
              if (name.isEmpty || value.trim().isEmpty) continue;
              if (attrs) {
                p.manifestAttrs.add({'name': name, 'value': value});
              } else {
                p.activityXml[name] = value;
              }
              n++;
            }
            if (n > 0) {
              notes.add(attrs
                  ? '$n atributo(s) do AndroidManifest Manager importado(s) (telas e app).'
                  : '$n trecho(s) de XML dentro das telas no manifesto importado(s).');
            }
          }
        } catch (_) {
          notes.add('Não deu para ler ${k.split('/').last} do AndroidManifest Manager.');
        }
      } else if (k == 'Injection/androidmanifest/activity_launcher.txt') {
        final l = utf8.decode(e.value, allowMalformed: true).trim();
        if (l.isNotEmpty && !l.contains(' ') && !l.contains('.')) {
          p.launcher = l;
          if (l != 'main') notes.add('A tela que abre o app é "$l" (como no Sketchware Pro).');
        }
      }
    }
    for (final f in drawableFonts) {
      if (p.images.containsKey(f)) continue;
      final ref = RegExp('@drawable/$f\\b');
      for (final k in p.resFiles.keys.toList()) {
        p.resFiles[k] = p.resFiles[k]!.replaceAll(ref, '@font/$f');
      }
    }
    if (p.javaFiles.isNotEmpty) notes.add('${p.javaFiles.length} arquivo(s) Java importado(s).');
    if (p.kotlinFiles.isNotEmpty) notes.add('${p.kotlinFiles.length} arquivo(s) Kotlin importado(s) (compilam em "Compilar na nuvem").');
    if (p.jars.isNotEmpty) notes.add('${p.jars.length} biblioteca(s) .jar do projeto importada(s): ${p.jars.keys.join(', ')}.');
    if (p.proguardRules.isNotEmpty || p.proguardOn) {
      notes.add('ProGuard importado (${p.proguardOn ? 'ligado' : 'desligado'}); vale ao compilar na nuvem.');
    }
    if (skipped.isNotEmpty) notes.add('Arquivo(s) com nome ou formato que o Criador não aceita: ${skipped.join(', ')}.');
    _manifestLists(p, src, notes);
    if (p.resFiles.isNotEmpty) notes.add('${p.resFiles.length} recurso(s) XML importado(s) (drawables, cores…).');
    // AppCompat/Material ligado no Library Manager do Sketchware
    final lib = src.dataFiles['library'];
    if (lib != null && lib.isNotEmpty) {
      final t = _decode(lib);
      final i = t.indexOf('@compat');
      if (i >= 0 && RegExp(r'"useYn"\s*:\s*"Y"').hasMatch(t.substring(i, (t.indexOf('@', i + 1) < 0 ? t.length : t.indexOf('@', i + 1))))) {
        p.useAndroidx = true;
        notes.add('AppCompat e Material (AndroidX) ligados, como no projeto original.');
        final part = t.substring(i, (t.indexOf('\n@', i + 1) < 0 ? t.length : t.indexOf('\n@', i + 1)));
        if (RegExp(r'"material3"\s*:\s*true').hasMatch(part)) {
          p.material3 = true;
          p.dynamicColors = RegExp(r'"dynamic_colors"\s*:\s*true').hasMatch(part);
          notes.add('Material 3 ligado, como no projeto original.');
        }
      }
      // Firebase do Library Manager: URL do banco (data) e chave da web (reserved2)
      final f = t.indexOf('@firebaseDB');
      if (f >= 0) {
        final end = t.indexOf('\n@', f + 1);
        try {
          final m = jsonDecode(t.substring(t.indexOf('{', f), end < 0 ? t.length : end).trim()) as Map;
          if ('${m['useYn']}' == 'Y' && '${m['data'] ?? ''}'.trim().isNotEmpty) {
            p.firebaseUrl = '${m['data']}'.trim();
            p.firebaseApiKey = '${m['reserved2'] ?? ''}'.trim();
            p.firebaseBucket = '${m['reserved3'] ?? ''}'.trim();
            p.firebaseAppId = '${m['reserved1'] ?? ''}'.trim();
            notes.add('Firebase importado (URL do banco e chave da web), funcionando sem biblioteca extra.');
          }
        } catch (_) {}
      }
    }
    // AdMob e Google Maps do Library Manager do Pro
    if (lib != null && lib.isNotEmpty) {
      final t = _decode(lib);
      Map? part(String key) {
        final i = t.indexOf('@$key');
        if (i < 0) return null;
        final end = t.indexOf('\n@', i + 1);
        try {
          return jsonDecode(t.substring(t.indexOf('{', i), end < 0 ? t.length : end).trim()) as Map;
        } catch (_) {
          return null;
        }
      }
      final ad = part('admob');
      if (ad != null && '${ad['useYn']}' == 'Y') {
        p
          ..admobOn = true
          ..admobAppId = '${ad['appId'] ?? ''}'.trim()
          ..admobBanner = '${ad['reserved1'] ?? ''}'.trim()
          ..admobInterstitial = '${ad['reserved2'] ?? ''}'.trim()
          ..admobRewarded = '${ad['reserved3'] ?? ''}'.trim();
        notes.add('AdMob ligado, como no projeto original (Gerenciador de bibliotecas).');
      }
      final map = part('googleMap');
      if (map != null && '${map['useYn']}' == 'Y') {
        p
          ..mapsOn = true
          ..mapsApiKey = '${map['data'] ?? ''}'.trim();
        notes.add('Google Maps ligado, como no projeto original (Gerenciador de bibliotecas).');
      }
    }
    // bibliotecas locais do Sketchware Pro (local_library): ficam ligadas no projeto pelo nome da pasta
    final ll = src.dataFiles['local_library'];
    if (ll != null && ll.isNotEmpty) {
      try {
        final l = jsonDecode(_decode(ll).trim().isEmpty ? '[]' : _decode(ll));
        if (l is List) {
          for (final x in l.whereType<Map>()) {
            final n = '${x['name'] ?? ''}'.trim();
            if (n.isNotEmpty && !p.localLibs.contains(n)) p.localLibs.add(n);
          }
        }
      } catch (_) {}
      if (p.localLibs.isNotEmpty) {
        final outside = p.localLibs.where((n) => !src.localLibs.containsKey(n));
        notes.add('Bibliotecas locais ligadas: ${p.localLibs.join(', ')}'
            '${outside.isEmpty ? ' (vieram no backup).' : ' (copie em ⋮ → Bibliotecas locais → Copiar do Sketchware Pro).'}');
      }
    }
    if (p.assets.isNotEmpty) notes.add('${p.assets.length} arquivo(s) de assets importado(s).');
    if (secrets > 0) notes.add('$secrets arquivo(s) de chave/credencial ficaram de fora por segurança.');
  }

  /// Listas "service", "broadcast" e "java" do Pro: classes que o AndroidManifest dele registra pelo nome.
  static void _manifestLists(AppProject p, SwSource src, List<String> notes) {
    final add = StringBuffer();
    final classes = {for (final f in [...p.javaFiles.keys, ...p.kotlinFiles.keys]) f.split('.').first};
    final missing = <String>[];
    for (final (file, tag) in const [('java', 'activity'), ('service', 'service'), ('broadcast', 'receiver')]) {
      final raw = src.dataFiles[file];
      if (raw == null || raw.isEmpty) continue;
      Object? list;
      try {
        list = jsonDecode(utf8.decode(raw, allowMalformed: true));
      } catch (_) {
        notes.add('Não deu para ler a lista "$file" do manifesto.');
      }
      if (list is! List) continue;
      for (final x in list) {
        final name = '$x'.trim();
        if (!RegExp(r'^\.?[A-Za-z_][\w.]*$').hasMatch(name)) continue;
        final simple = name.split('.').last;
        if (!classes.contains(simple)) {
          missing.add(simple); // registrar uma classe que não existe só atrapalha
          continue;
        }
        final own = p.javaFiles['$simple.java'] ?? p.kotlinFiles['$simple.kt'] ?? '';
        final pkg = RegExp(r'^\s*package\s+([\w.]+)', multiLine: true).firstMatch(own)?.group(1);
        final full = pkg == null || pkg == p.packageName ? '.$simple' : '$pkg.$simple';
        if ('${p.manifestApp}\n$add'.contains(RegExp('[".]$simple"'))) continue;
        add.writeln(switch (tag) {
          'activity' => '<activity android:name="$full" android:exported="false" />',
          'service' => '<service android:name="$full" android:enabled="true" android:exported="false" />',
          _ => '<receiver android:name="$full" android:exported="true">\n'
              '    <intent-filter><action android:name="$name" /></intent-filter>\n</receiver>',
        });
      }
    }
    if (add.isNotEmpty) {
      p.manifestApp = [p.manifestApp.trim(), add.toString().trim()].where((x) => x.isNotEmpty).join('\n');
      notes.add('Activities, services e broadcasts do Pro registrados no manifesto.');
    }
    if (missing.isNotEmpty) notes.add('O manifesto do Pro cita classes que não vieram no backup: ${missing.toSet().join(', ')}.');
  }

  static SwImportResult convert(SwSource src) {
    final notes = <String>[];
    Map<String, dynamic> proj = {};
    try {
      proj = jsonDecode(src.texts['project'] ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final name = '${proj['my_app_name'] ?? proj['my_ws_name'] ?? src.name}'.trim();
    final p = AppProject(
      id: AppProject.newId(),
      name: name.isEmpty ? 'Projeto importado' : name,
      packageName: '${proj['my_sc_pkg_name'] ?? ''}',
      versionName: '${proj['sc_ver_name'] ?? '1.0'}',
      versionCode: int.tryParse('${proj['sc_ver_code']}') ?? 1,
      color: proj['color_primary'] is num ? (proj['color_primary'] as num).toInt() & 0xFFFFFFFF : 0xFF3F51B5,
      freeLayout: true, // o Sketchware não arruma a tela sozinho
      screens: [],
    );
    if (!AppProject.validPackage.hasMatch(p.packageName)) p.packageName = AppProject.defaultPackage(p.name);
    if (src.icon != null) p.icon = Logo.fromBytes(src.icon!) ?? '';
    var badImages = 0;
    for (final e in src.images.entries) {
      final n = pth.basenameWithoutExtension(e.key).toLowerCase();
      if (!AppProject.validImage.hasMatch(n) || e.value.length < 8 || p.images.containsKey(n)) {
        badImages++;
        continue;
      }
      p.images[n] = base64Encode(e.value);
    }
    if (p.images.isNotEmpty) notes.add('${p.images.length} imagem(ns) importada(s) para "Imagens do projeto".');
    if (badImages > 0) notes.add('$badImages imagem(ns) com nome inválido ficaram de fora.');
    for (final e in src.sounds.entries) {
      final n = pth.basenameWithoutExtension(e.key).toLowerCase();
      if (!AppProject.validImage.hasMatch(n) || e.value.length < 8 || p.sounds.containsKey(n)) continue;
      p.sounds[n] = base64Encode(e.value);
    }
    if (p.sounds.isNotEmpty) notes.add('${p.sounds.length} som(ns) importado(s) para "Sons do projeto".');
    _extras(p, src, notes);
    // BottomSheetDialog do Material (ex.: AI.Senix): os ids do Material (R.id.design_bottom_sheet) só existem com o AndroidX ligado
    if (!p.useAndroidx && RegExp('BottomSheetDialog|R\\.id\\.(${materialLibraryIds.join('|')})\\b').hasMatch('${src.texts['logic']}')) {
      p.useAndroidx = true;
      notes.add('AppCompat e Material (AndroidX) ligados: o projeto usa o menu de baixo (BottomSheet) do Material.');
    }
    _androidxOn = p.useAndroidx;
    _firebaseOn = _hasFirebase(src.texts['logic'] ?? '');
    _customBlocks(p, src, notes);
    _deviceCustomBlocks(p, src, notes);
    useProjectBlocks(p.customBlocks);

    // telas
    final activities = <String>[], customs = <String>[];
    final options = <String, int>{};
    final orient = <String, int>{}, keyb = <String, int>{};
    String? group;
    for (final l in (src.texts['file'] ?? '').split('\n')) {
      final t = l.trim();
      if (t.startsWith('@')) {
        group = t.substring(1);
      } else if (t.startsWith('{') && group == 'activity') {
        try {
          final m = jsonDecode(t) as Map;
          activities.add('${m['fileName']}');
          options['${m['fileName']}'] = (m['options'] as num?)?.toInt() ?? 0;
          orient['${m['fileName']}'] = ((m['orientation'] as num?)?.toInt() ?? 0).clamp(0, 2);
          keyb['${m['fileName']}'] = ((m['keyboardSetting'] as num?)?.toInt() ?? 0).clamp(0, 2);
        } catch (_) {}
      } else if (t.startsWith('{') && group == 'customview') {
        try {
          customs.add('${(jsonDecode(t) as Map)['fileName']}');
        } catch (_) {}
      }
    }
    if (activities.isEmpty) activities.add('main');

    // views por tela
    final views = <String, List<Map<String, dynamic>>>{};
    String? sec;
    for (final l in (src.texts['view'] ?? '').split('\n')) {
      final t = l.trim();
      if (t.startsWith('@')) {
        sec = t.substring(1);
      } else if (t.startsWith('{') && sec != null) {
        try {
          views.putIfAbsent(sec, () => []).add(jsonDecode(t) as Map<String, dynamic>);
        } catch (_) {}
      }
    }

    // lógica por seção
    final logic = <String, List<String>>{};
    String? cur;
    for (final l in (src.texts['logic'] ?? '').split('\n')) {
      if (l.startsWith('@')) {
        cur = l.substring(1).trim();
        logic[cur] = [];
      } else if (l.trim().isNotEmpty && cur != null) {
        logic[cur]!.add(l);
      }
    }

    final usedNames = <String>{};
    final allLogic = logic.values.expand((l) => l).join('\n');
    // nomes das telas primeiro (as telas têm prioridade sobre as Custom Views)
    final screenNames = <String, String>{};
    for (final fileName in activities) {
      var sn = fileName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
      if (!RegExp(r'^[a-z]').hasMatch(sn)) sn = 'tela_$sn';
      if (sn.length > 60) sn = sn.substring(0, 60);
      while (!usedNames.add(sn)) {
        sn = '${sn}_2';
      }
      screenNames[fileName] = sn;
    }
    // menu lateral (opção 4): layout "_drawer_<tela>" vira Custom View, mesmo se não estiver na lista
    for (final fileName in activities) {
      final d = '_drawer_$fileName';
      if (((options[fileName] ?? 0) & 4) != 0 && views.containsKey('$d.xml') && !customs.contains(d)) customs.add(d);
    }
    // Custom Views (layouts de item e menus laterais): só o desenho; os eventos do menu lateral ficam na tela
    final cvIds = <String, Map<String, String>>{};
    for (final fileName in customs) {
      var sn = fileName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
      if (sn.startsWith('_drawer_')) sn = sn.substring(1); // "_drawer_main" -> "drawer_main"
      if (!RegExp(r'^[a-z]').hasMatch(sn)) sn = 'item_$sn';
      if (sn.length > 60) sn = sn.substring(0, 60);
      while (!usedNames.add(sn)) {
        sn = '${sn}_2';
      }
      final v = AppScreen(name: sn, title: fileName);
      final ids = <String, String>{};
      _views(v, views['$fileName.xml'] ?? const [], ids, notes, <String>{});
      cvIds[fileName] = ids;
      p.customViews.add(v);
    }
    p.link();
    final cvNames = {for (var i = 0; i < customs.length && i < p.customViews.length; i++) customs[i]: p.customViews[i].name};
    var drawers = 0;
    for (final fileName in activities) {
      final sn = screenNames[fileName]!;
      final screen = AppScreen(name: sn, title: fileName == 'main' ? p.name : fileName)..owner = p;
      final ids = <String, String>{};
      final missing = <String>{};
      _views(screen, views['$fileName.xml'] ?? const [], ids, notes, missing, code: allLogic);
      // opção 8 = tela com botão flutuante (FAB)
      screen.fab = ((options[fileName] ?? 0) & 8) != 0;
      screen.toolbar = ((options[fileName] ?? 1) & 1) != 0;
      screen.statusBar = ((options[fileName] ?? 0) & 2) == 0;
      screen.orientation = orient[fileName] ?? 2;
      screen.keyboard = keyb[fileName] ?? 0;
      if (!screen.fab) missing.add('_fab');
      // opção 4 = menu lateral (drawer) com o layout _drawer_<tela>
      final dv = cvNames['_drawer_$fileName'];
      if (((options[fileName] ?? 0) & 4) != 0 && dv != null) {
        screen.drawer = dv;
        drawers++;
        for (final e in (cvIds['_drawer_$fileName'] ?? const <String, String>{}).entries) {
          ids['${AppScreen.drawerPrefix}${e.key}'] = '${AppScreen.drawerPrefix}${e.value}';
        }
      } else {
        missing.addAll(const ['_nav_view', '_drawer']);
      }
      final act = _sectionPrefix(fileName, logic.keys);
      if (act != null) _logic(p, screen, act, logic, ids, notes, missing);
      _inferReturns(screen);
      p.screens.add(screen);
    }
    if (drawers > 0) notes.add('$drawers menu(s) lateral(is) (Drawer) importado(s).');
    if (!p.screens.any((s) => s.name == 'main')) p.screens.first.name = 'main';
    // raiz da tela (Sketchware Pro novo): ScrollView com fundo
    final root = src.dataFiles['view_root'];
    if (root != null && root.isNotEmpty) {
      try {
        final m = jsonDecode(_decode(root));
        if (m is Map) {
          for (final s in p.screens) {
            final r = m['${s.name}.xml'] ?? m['main.xml'];
            if (r is! Map || s.name != 'main' && m['${s.name}.xml'] == null) continue;
            if ('${r['class_name']}'.contains('ScrollView') && !'${r['class_name']}'.contains('Horizontal')) s.rootScroll = true;
            final attrs = r['attributes'] is Map ? r['attributes'] as Map : const {};
            final bg = '${attrs['android:background'] ?? ''}';
            final mm = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').firstMatch(bg);
            if (mm != null) {
              final h = mm[1]!;
              s.background = int.parse(h.length == 6 ? 'FF$h' : h, radix: 16);
            }
          }
        }
      } catch (_) {}
    }
    for (final sc in p.screens) {
      for (final c in sc.all.where((c) => c.itemLayout.isNotEmpty && c.includeOf != AppScreen.navViewId)) {
        c.itemLayout = cvNames[c.itemLayout] ?? '';
      }
    }
    if (p.customViews.isNotEmpty) notes.add('${p.customViews.length} Custom View(s) importada(s) (layouts extras).');
    p.link();
    _ownPieces(p);
    notes.addAll(AiAppBuilder.repairBlocks(p));
    return SwImportResult(p, notes);
  }

  /// Peças do Criador que viajaram no .swb como recursos e código comuns: voltam a ser estilo de botão e Área de desenho.
  static void _ownPieces(AppProject p) {
    ButtonLookRes.restore(p);
    MotionJava.restore(p);
    ThemePalette.fromSwb(p);
    var pads = false;
    for (final s in [...p.screens, ...p.customViews]) {
      for (final c in s.all.where((c) => c.type == CompType.drawPad)) {
        pads = true;
        if (c.background == 0xFFFFFFFF) c.background = 0;
        if (c.color == 0xFF000000) c.color = 0;
        // a chamada que punha a área dentro do LinearLayout no Pro
        s.onOpen.removeWhere((a) => a.block?.op == 'addSourceDirectly' && '${a.block!.params.firstOrNull}'.trim() == 'DesenhoView.of(${c.id});');
      }
    }
    if (pads) p.javaFiles.remove('DesenhoView.java');
  }

  /// Blocos do Gerenciador de blocos do Sketchware Pro no aparelho (resources/block/My Block/block.json).
  /// Carregados por SketchwareBlocks.loadForImport antes de importar.
  static List<CustomBlock> deviceBlocks = const [];

  /// Blocos que o projeto usa mas não trouxe no custom_blocks: pega do Sketchware Pro do aparelho.
  static void _deviceCustomBlocks(AppProject p, SwSource src, List<String> notes) {
    if (deviceBlocks.isEmpty) return;
    final logic = src.texts['logic'] ?? '';
    final used = {for (final m in RegExp(r'"opCode":"((?:[^"\\]|\\.)*)"').allMatches(logic)) m.group(1)!};
    var n = 0;
    for (final b in deviceBlocks) {
      if (!used.contains(b.name) || blockDefByOp.containsKey(b.name) || p.customBlocks.any((c) => c.name == b.name)) continue;
      p.customBlocks.add(CustomBlock(name: b.name, spec: b.spec, type: b.type, java: b.java, color: b.color));
      n++;
    }
    if (n > 0) notes.add('$n bloco(s) personalizado(s) que o projeto usa vieram do Sketchware Pro deste aparelho (Gerenciador de blocos).');
  }

  /// Blocos personalizados do projeto (data/custom_blocks) viram "Meus blocos".
  static void _customBlocks(AppProject p, SwSource src, List<String> notes) {
    final raw = (src.texts['custom_blocks'] ?? '').trim();
    if (raw.isEmpty) return;
    List list;
    try {
      list = jsonDecode(raw) as List;
    } catch (_) {
      notes.add('Blocos personalizados: arquivo ilegível.');
      return;
    }
    final logic = src.texts['logic'] ?? '';
    final empty = <String>[];
    for (final m in list.whereType<Map>()) {
      final name = '${m['name'] ?? ''}';
      if (name.isEmpty || blockDefByOp.containsKey(name) || p.customBlocks.any((c) => c.name == name)) continue;
      var type = '${m['type'] ?? ''}';
      if (type.isEmpty) {
        final hit = RegExp('"opCode":${RegExp.escape(jsonEncode(name))}[^\n]*?"type":"(.)"').firstMatch(logic);
        type = hit?.group(1) ?? ' ';
      }
      if (type == 'h') continue;
      if (type == 'f') type = ' ';
      if (const {'v', 'p', 'l', 'a'}.contains(type)) type = 's'; // view/objeto/lista/mapa: valor com o código como está
      if (!CustomBlock.types.containsKey(type) && type != 'e') type = ' ';
      var spec = '${m['spec'] ?? ''}';
      // sem spec no custom_blocks: usa o que o bloco mostra na lógica (com os %s/%m dos parâmetros)
      if (spec.trim().isEmpty) {
        spec = RegExp('"opCode":${RegExp.escape(jsonEncode(name))}[^\n]*?"spec":"((?:[^"\\\\]|\\\\.)*)"').firstMatch(logic)?.group(1) ?? name;
        if (spec.trim().isEmpty) spec = name;
      }
      final n = BlockDef.specToken.allMatches(spec).length;
      final color = m['color'] is num ? (m['color'] as num).toInt() & 0xFFFFFFFF : myBlocksColor;
      var java = SketchwareExport.fromFormat('${m['code'] ?? ''}', n, type);
      if (java.trim().isEmpty) {
        // o .swb às vezes traz o bloco sem código (o código fica no Gerenciador de blocos do aparelho)
        final dev = deviceBlocks.where((b) => b.name == name && b.java.trim().isNotEmpty).firstOrNull;
        if (dev != null) {
          java = dev.java;
        } else if (const {'s', 'd', 'b'}.contains(type)) {
          final used = spec;
          // "push Key" (%m.firebase push getKey) é a chave nova do Firebase; o resto vira um valor neutro
          java = used.contains('%m.firebase') && RegExp('push', caseSensitive: false).hasMatch('$name $used') && RegExp('key', caseSensitive: false).hasMatch('$name $used')
              ? '{0}.push().getKey()'
              : const {'s': '""', 'd': '0', 'b': 'false'}[type]!;
          empty.add(name);
        } else {
          empty.add(name);
        }
      }
      p.customBlocks.add(CustomBlock(name: name, spec: spec, type: type == 'e' ? 'c' : type, java: java, color: color == 0 ? myBlocksColor : color));
    }
    final usedEmpty = empty.where((n) => logic.contains('"opCode":${jsonEncode(n)}')).toList();
    if (usedEmpty.isNotEmpty) {
      notes.add('${usedEmpty.length} bloco(s) personalizado(s) vieram sem código no backup (o Sketchware guarda no aparelho): '
          '${usedEmpty.take(6).join(', ')}. Ficaram vazios (valor neutro) para o app compilar; complete em "Meus blocos".');
    }
    if (p.customBlocks.isNotEmpty) notes.add('${p.customBlocks.length} bloco(s) personalizado(s) importado(s) em "Meus blocos".');
  }

  /// Acha o prefixo "XxxActivity.java" das seções desta tela.
  /// Gravidade do Sketchware (bits do Android) → align do Criador ("center", "end" ou combinação "top|end").
  static String alignOf(int g) {
    final h = g & 7, v = g & 0x70;
    if (g == 17) return 'center';
    if (g == 21) return 'end'; // o que o próprio Criador exportava para "fim"
    if (v == 0) return h == 1 ? 'center' : (h == 5 ? 'end' : 'start');
    return [
      switch (v) { 16 => 'center_vertical', 48 => 'top', 80 => 'bottom', _ => '' },
      switch (h) { 1 => 'center_horizontal', 3 => 'start', 5 => 'end', _ => '' },
    ].where((x) => x.isNotEmpty).join('|');
  }

  static String? _sectionPrefix(String fileName, Iterable<String> keys) {
    String norm(String s) => s.toLowerCase().replaceAll('_', '');
    final want = '${norm(fileName)}activity.java';
    for (final k in keys) {
      final i = k.indexOf('.java');
      if (i > 0 && norm(k.substring(0, i + 5)) == want) return k.substring(0, i + 5);
    }
    return null;
  }

  static const _containers = {0, 1, 2, 12, 36, 37, 38, 39, 40};

  static CompType? _typeOf(Map<String, dynamic> v) {
    final conv = '${v['convert'] ?? ''}';
    final t = v['type'] is num ? (v['type'] as num).toInt() : -1;
    bool has(String s) => conv.contains(s);
    // ids próprios do Sketchware Pro valem antes do nome da classe (ex.: MaterialButton é tipo 41)
    if (t == 30 || has('TabLayout')) return CompType.tabLayout;
    if (t == 32 || has('BottomNavigationView')) return CompType.bottomNav;
    if (t == 34 || has('PatternLockView')) return CompType.patternLock;
    if (has('DesenhoView') || (t == 0 && RegExp(r'android:tag="espessura=').hasMatch('${v['inject'] ?? ''}'))) return CompType.drawPad;
    if (t == 35 || has('WaveSideBar')) return CompType.waveSideBar;
    if (t == 44 || has('LottieAnimationView')) return CompType.lottie;
    if (t == 45 || has('YouTubePlayerView')) return CompType.youtube;
    if (t == 46 || has('OTPView')) return CompType.otp;
    if (t == 47 || has('CodeView')) return CompType.codeView;
    if (t == 42 || has('SignInButton')) return CompType.signIn;
    if (t == 17 || has('AdView')) return CompType.adView;
    if (t == 18 || has('MapView')) return CompType.mapView;
    if (t == 41) return CompType.materialButton;
    if (t == 43) return CompType.circleImage;
    if (has('MultiAutoCompleteTextView')) return CompType.multiAutoComplete;
    if (has('AutoCompleteTextView')) return CompType.autoComplete;
    if (has('TextInputEditText') || has('TextInputLayout')) return CompType.textInput;
    if (has('EditText')) return CompType.input;
    if (has('MaterialButton')) return CompType.materialButton;
    if (has('CircleImageView')) return CompType.circleImage;
    if (has('SearchView')) return CompType.search;
    if (has('VideoView')) return CompType.video;
    if (has('Button') && !has('Radio') && !has('Floating')) return CompType.button;
    if (has('TextView')) return CompType.text;
    if (has('RadioButton')) return CompType.radio;
    if (has('CheckBox')) return CompType.checkbox;
    if (has('Switch')) return CompType.toggle;
    if (has('ImageView')) return CompType.image;
    if (has('SeekBar')) return CompType.seek;
    if (has('ProgressBar')) return CompType.progress;
    if (has('Spinner')) return CompType.spinner;
    if (has('GridView')) return CompType.grid;
    if (has('RatingBar')) return CompType.rating;
    if (t == 48 || has('RecyclerView')) return CompType.recycler;
    if (t == 31 || has('ViewPager')) return CompType.viewPager;
    if (has('ListView')) return CompType.list;
    if (has('WebView')) return CompType.web;
    if (conv.isNotEmpty && conv != 'View' && !conv.startsWith('android.widget')) {
      if (has('Layout') || has('ScrollView') || has('CardView')) return null; // contêiner
    }
    return switch (t) {
      3 => CompType.button,
      41 => CompType.materialButton,
      43 => CompType.circleImage,
      22 => CompType.search,
      21 => CompType.video,
      23 => CompType.autoComplete,
      24 => CompType.multiAutoComplete,
      4 => CompType.text,
      5 => CompType.input,
      7 => CompType.web,
      9 => CompType.list,
      11 => CompType.checkbox,
      19 => CompType.radio,
      13 => CompType.toggle,
      6 => CompType.image,
      8 => CompType.progress,
      10 => CompType.spinner,
      14 => CompType.seek,
      20 => CompType.rating,
      25 => CompType.grid,
      15 => CompType.calendarView,
      26 => CompType.analogClock,
      27 => CompType.datePicker,
      28 => CompType.timePicker,
      29 => CompType.digitalClock,
      _ => null,
    };
  }

  static void _views(AppScreen s, List<Map<String, dynamic>> list, Map<String, String> ids, List<String> notes, Set<String> missing,
      {String code = ''}) {
    final children = <String, List<Map<String, dynamic>>>{};
    for (final v in list) {
      children.putIfAbsent('${v['parent'] ?? 'root'}', () => []).add(v);
    }
    for (final l in children.values) {
      l.sort((a, b) => ((a['index'] as num?) ?? 0).compareTo((b['index'] as num?) ?? 0));
    }
    // rolagem da tela inteira exportada pelo Criador: volta a ser "a tela rola" e o layout principal fica na raiz
    final roll = children['root'];
    if (roll != null && roll.length == 1 && roll.single['id'] == 'rolagem_raiz' && children['rolagem_raiz']?.length == 1) {
      final main = Map<String, dynamic>.of(children.remove('rolagem_raiz')!.single);
      main['layout'] = {...?main['layout'] as Map?, 'height': -1};
      children['root'] = [main];
      s.rootScroll = true;
    }
    final skipped = <String, int>{};
    int nOf(Map m, String k, [int d = 0]) => (m[k] as num?)?.toInt() ?? d;
    CompType? containerOf(Map<String, dynamic> v) {
      final t = nOf(v, 'type', -1);
      final conv = '${v['convert'] ?? ''}';
      final layout = v['layout'] is Map ? v['layout'] as Map : const {};
      if (t == 39 || conv.contains('SwipeRefreshLayout')) return CompType.swipeRefresh;
      if (t == 12 || (conv.contains('ScrollView') && !conv.contains('Horizontal'))) return CompType.scrollV;
      if (t == 40 || conv.contains('RadioGroup')) return CompType.radioGroup;
      if (t == 1 || conv.contains('RelativeLayout')) return CompType.relative;
      if (t == 36 || conv.contains('CardView')) return CompType.card;
      if (t == 37 || conv.contains('CollapsingToolbarLayout')) return CompType.collapsingToolbar;
      if (t == 0 || t == 2 || t == 36 || t == 38 || conv.contains('LinearLayout') || conv.contains('HorizontalScrollView') || conv.contains('CardView')) {
        if (t == 2 || conv.contains('HorizontalScrollView')) return CompType.scrollH;
        return (t == 0 && nOf(layout, 'orientation', 1) == 0) ? CompType.linearH : CompType.linearV;
      }
      return null;
    }

    void visit(String parent, int depth, List<AppComponent> into) {
      final kids = children[parent] ?? const <Map<String, dynamic>>[];
      for (final v in kids) {
        final id = '${v['id']}';
        final t = v['type'] is num ? (v['type'] as num).toInt() : -1;
        final type = _typeOf(v);
        final hasKids = children[id]?.isNotEmpty ?? false;
        final box = type == null ? containerOf(v) : null;
        // o layout principal (único, de tela cheia, vertical) some: os filhos vão direto para a tela
        final layout = v['layout'] is Map ? v['layout'] as Map : const {};
        final wrapper = box == CompType.linearV && parent == 'root' && kids.length == 1 && nOf(layout, 'height', -2) == -1;
        final h0 = nOf(layout, 'height', -2);
        // ...a não ser que a lógica use esse layout (ex.: preenchido por código): aí continua LinearLayout
        final usedInCode = code.isNotEmpty && RegExp('\\b${RegExp.escape(id)}\\b').hasMatch(code);
        if (box != null && !hasKids && h0 >= 0 && h0 <= 64 && !usedInCode) {
          // LinearLayout vazio e baixo: divisor (1dp) ou espaço
          final c = _component(v, h0 <= 2 ? CompType.divider : CompType.space, s, ids);
          if (c.type == CompType.space) c.height = h0.toDouble();
          into.add(c);
          continue;
        }
        if (box != null && depth < 30 && !wrapper && (hasKids || t == 0 || box == CompType.radioGroup)) {
          final c = _component(v, box, s, ids);
          // RadioGroup do Pro: horizontal por padrão (orientation 0)
          if (box == CompType.radioGroup && nOf(layout, 'orientation', 1) == 0) c.customAttrs['android:orientation'] = 'horizontal';
          final pd = [for (final k in const ['paddingLeft', 'paddingTop', 'paddingRight', 'paddingBottom']) nOf(layout, k, 8).clamp(0, 500)];
          c.padding = pd.first.clamp(0, 64);
          if (pd.any((x) => x != pd.first)) c.paddingSides = pd;
          c.align = alignOf(nOf(layout, 'gravity'));
          final h = nOf(layout, 'height', -2);
          c.height = h > 0 ? h.toDouble() : (h == -1 && depth > 0 ? -1 : 0);
          // peso do layout (ex.: o linear do meio do chat que empurra a barra de mensagem para o fim);
          // antes só os widgets traziam o peso e os layouts ficavam do tamanho do conteúdo
          final wt = (layout['weight'] as num?)?.toDouble() ?? 0;
          if (wt > 0 && parent != 'root') {
            c.weight = wt;
            if (int.tryParse(c.width) != null) c.width = '';
          }
          into.add(c);
          if (depth < 30) visit(id, depth + 1, c.children);
          continue;
        }
        if (wrapper && RegExp(r'^[A-Za-z_]\w{0,60}$').hasMatch(id)) {
          s.rootId = id;
          final pads = [for (final k in const ['paddingLeft', 'paddingTop', 'paddingRight', 'paddingBottom']) nOf(layout, k).clamp(0, 500)];
          if (pads.any((x) => x > 0)) s.rootPadding = pads;
          // o fundo do layout principal vira o fundo da tela (antes se perdia: app escuro ficava branco
          // e o texto branco do título sumia)
          final rbg = (layout['backgroundColor'] as num?)?.toInt() ?? 0;
          if (s.background == 0 && ((rbg & 0xFFFFFFFF) >> 24) != 0) s.background = rbg & 0xFFFFFFFF;
        } else if (type != null) {
          final c = _component(v, type, s, ids);
          final w = (layout['weight'] as num?)?.toDouble() ?? 0;
          if (w > 0 && parent != 'root') c.weight = w;
          into.add(c);
        } else {
          missing.add(id);
        }
        if (type == null && !_containers.contains(t) && !hasKids) {
          final k = '${v['convert'] ?? ''}'.isEmpty ? 'tipo $t' : '${v['convert']}'.split('.').last;
          skipped[k] = (skipped[k] ?? 0) + 1;
        }
        if (depth < 30) visit(id, depth + 1, into);
      }
    }

    visit('root', 0, s.components);
    for (final e in skipped.entries) {
      notes.add('${s.name}: ${e.value}× ${e.key} não importado (ainda não existe no Criador).');
    }
  }

  /// More Block que devolve valor: o tipo vem dos blocos que o usam como valor (peça redonda/hexagonal).
  static void _inferReturns(AppScreen s) {
    void visit(Object? x) {
      if (x is! Block) return;
      if (x.op == 'definedFunc' && const {'b', 'd', 's'}.contains(x.type.trim())) {
        final f = s.func(x.funcName);
        if (f != null && f.returns.isEmpty) f.returns = x.type.trim();
      }
      x.params.forEach(visit);
    }

    for (final a in CodeGen.actionsOf(s)) {
      visit(a.block);
    }
  }

  static const _reserved = {'raiz', 'intent', 'class', 'new', 'int', 'double', 'string', 'public', 'private', 'return', 'if', 'else', 'for', 'while', 'this', 'super', 'final', 'static', 'void', 'null', 'true', 'false'};

  static AppComponent _component(Map<String, dynamic> v, CompType type, AppScreen s, Map<String, String> ids) {
    final old = '${v['id']}';
    // o Sketchware aceita maiúsculas no id (ex.: linearUs) e o código direto do projeto usa esse nome: mantém igual
    var id = old.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
    if (!RegExp(r'^[A-Za-z]').hasMatch(id)) id = 'v_$id';
    if (id.length > 60) id = id.substring(0, 60);
    if (_reserved.contains(id)) id = '${id}_1';
    var n = 2;
    final base = id;
    while (s.all.any((c) => c.id == id)) {
      id = '$base$n';
      n++;
    }
    ids[old] = id;
    final text = v['text'] is Map ? Map<String, dynamic>.from(v['text'] as Map) : <String, dynamic>{};
    final layout = v['layout'] is Map ? Map<String, dynamic>.from(v['layout'] as Map) : <String, dynamic>{};
    int argb(Object? x) => x is num ? x.toInt() & 0xFFFFFFFF : 0;
    var color = argb(text['textColor']);
    if (color == 0xFF000000 || (color >> 24) == 0) color = 0;
    var bg = argb(layout['backgroundColor']);
    if ((bg >> 24) == 0) bg = 0;
    final g = (layout['gravity'] as num?)?.toInt() ?? 0;
    final h = (layout['height'] as num?)?.toDouble() ?? -2;
    var txt = '${text['text'] ?? ''}';
    if (type == CompType.image) {
      final img = v['image'] is Map ? '${(v['image'] as Map)['resName'] ?? ''}'.toLowerCase() : '';
      txt = img == 'default_image' ? '' : img;
    } else if (!type.hasText) {
      txt = '';
    }
    final c = AppComponent(
      id: id,
      type: type,
      text: txt,
      hint: '${text['hint'] ?? ''}',
      textSize: ((text['textSize'] as num?)?.toDouble() ?? 14).clamp(8, 60).toDouble(),
      bold: (((text['textType'] as num?)?.toInt() ?? 0) & 1) == 1,
      color: type == CompType.button && color == 0 ? 0xFFFFFFFF : color,
      background: bg,
      align: type.isButton && g != 0 && alignOf(g) == 'start' ? 'start|top' : alignOf(g),
      height: ((type.hasItemLayout && type != CompType.spinner) || type == CompType.web || type == CompType.image || type == CompType.drawPad) ? (h > 0 ? h : 0) : 0,
    );
    if (type.hasItemLayout) c.itemLayout = '${v['customView'] ?? ''}'.trim();
    _props(c, v, text, layout);
    if (type.hasValue) {
      c.max = ((v['max'] as num?)?.toInt() ?? 100).clamp(1, 1000000);
      c.value = ((v['progress'] as num?)?.toInt() ?? 0).clamp(0, c.max);
      if (type == CompType.rating && c.max > 10) {
        c.max = 5;
        c.value = c.value.clamp(0, 5);
      }
    }
    return c;
  }

  /// alpha, escala, deslocamento, linhas, itálico, gravidade do layout, margens e "inject".
  static void _props(AppComponent c, Map<String, dynamic> v, Map<String, dynamic> text, Map<String, dynamic> layout) {
    double d(Object? x, double def) => x is num && x.isFinite ? x.toDouble() : def;
    c
      ..alpha = d(v['alpha'], 1).clamp(0, 1).toDouble()
      ..scaleX = d(v['scaleX'], 1)
      ..scaleY = d(v['scaleY'], 1)
      ..translationX = d(v['translationX'], 0)
      ..translationY = d(v['translationY'], 0);
    if (c.type.hasText) {
      c
        ..lines = ((text['line'] as num?)?.toInt() ?? 0).clamp(0, 100)
        ..italic = (((text['textType'] as num?)?.toInt() ?? 0) & 2) == 2;
    }
    final lg = (layout['layoutGravity'] as num?)?.toInt() ?? 0;
    c.layoutGravity = switch (lg) {
      3 || 8388611 => 'start',
      5 || 8388613 => 'end',
      17 => 'center',
      48 => 'top',
      80 => 'bottom',
      1 => 'center_horizontal',
      16 => 'center_vertical',
      _ => [
          switch (lg & 0x70) { 48 => 'top', 80 => 'bottom', 16 => 'center_vertical', _ => '' },
          switch (lg & 7) { 3 => 'start', 5 => 'end', 1 => 'center_horizontal', _ => '' },
        ].where((x) => x.isNotEmpty).join('|'),
    };
    if (c.type == CompType.circleImage) c.layoutGravity = '';
    final m = [for (final k in const ['marginLeft', 'marginRight', 'marginTop', 'marginBottom']) (layout[k] as num?)?.toInt() ?? 0];
    if (m.every((x) => x == m.first)) {
      if (m.first > 0) c.margin = m.first.clamp(0, 500);
    } else {
      // ordem do Sketchware aqui é esquerda, direita, cima, baixo; no Criador é esquerda, cima, direita, baixo
      c.marginSides = [m[0], m[2], m[1], m[3]].map((x) => x.clamp(0, 500)).toList();
    }
    final w = (layout['width'] as num?)?.toInt() ?? -1;
    if (w > 0 && c.weight <= 0) c.width = '${w.clamp(1, 2000)}';
    // no layout livre o padrão é wrap para widgets e match para layouts/listas
    // match_parent do Sketchware: também nos layouts (dentro de um Linear (H) o padrão do Criador é wrap)
    if (w == -1 && (CodeGen.freeWrap(c.type) || c.type.isContainer)) c.width = 'match';
    if (w == -2 && !CodeGen.freeWrap(c.type) && !const {CompType.rating, CompType.space, CompType.divider}.contains(c.type)) c.width = 'wrap';
    final bgRes = '${layout['backgroundResource'] ?? ''}'.trim();
    if (bgRes.isNotEmpty && bgRes != 'null' && RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(bgRes)) c.bgImage = bgRes;
    ProViewProps.fromBean(c, v, text, layout); // inputType, checked, scaleType... do painel do Pro
    final inject = '${v['inject'] ?? ''}';
    for (final mm in RegExp(r'((?:android|app):[A-Za-z][A-Za-z0-9_]{0,60}|\bstyle)\s*=\s*"([^"]*)"').allMatches(inject)) {
      final k = mm.group(1)!, val = mm.group(2)!;
      if (k == 'android:id') continue;
      if (k == 'android:rotation' && double.tryParse(val) != null) {
        c.rotation = double.parse(val);
      } else if (k == 'android:tag' && c.type == CompType.drawPad) {
        final cor = RegExp(r'cor=(#[0-9A-Fa-f]{6,8})').firstMatch(val);
        c
          ..hint = DrawPadOptions.of(val).encode()
          ..color = parseColor(cor?.group(1), 0);
      } else if (k == 'android:background' && val.startsWith('@drawable/')) {
        c.bgImage = val.substring(10);
      } else {
        c.customAttrs[k] = val;
      }
    }
  }

  static void _logic(AppProject p, AppScreen s, String act, Map<String, List<String>> logic, Map<String, String> ids, List<String> notes, Set<String> missing) {
    List<String> sec(String k) => logic['${act}_$k'] ?? const [];

    for (final l in sec('var')) {
      final i = l.indexOf(':');
      if (i < 0) continue;
      final t = l.substring(0, i).trim(), n = l.substring(i + 1).trim();
      final kind = switch (t) { '0' => VarKind.boolean, '1' => VarKind.number, '2' => VarKind.string, '3' => VarKind.map, '6' => VarKind.custom, _ => null };
      if (kind == null) {
        notes.add('${s.name}: variável "$n" (tipo $t) não importada.');
      } else if (RegExp(r'/\*criador:(bottomSheet|floatingMenu):([^*]*)\*/').firstMatch(n) case final mk?) {
        // BottomSheet / menu flutuante exportados pelo Criador
        final name = RegExp(r'([A-Za-z_][A-Za-z0-9_]*)\s*/\*').firstMatch(n)?.group(1) ?? 'painel${s.vars.length}';
        s.vars.add(ScreenVar(kind: mk.group(1) == 'bottomSheet' ? VarKind.bottomSheet : VarKind.floatingMenu, name: name, extra: mk.group(2)!.trim()));
      } else if (kind == VarKind.custom) {
        final m = RegExp(r'([A-Za-z_][A-Za-z0-9_]*)\s*(=|$)').allMatches(n.replaceAll(';', '')).map((m) => m.group(1)!).toList();
        s.vars.add(ScreenVar(kind: kind, name: m.isEmpty ? 'custom${s.vars.length}' : m.first, extra: n.startsWith('private') || n.startsWith('public') ? n : 'private $n'));
      } else {
        s.vars.add(ScreenVar(kind: kind, name: n));
      }
    }
    for (final l in sec('list')) {
      final i = l.indexOf(':');
      if (i < 0) continue;
      final t = l.substring(0, i).trim(), n = l.substring(i + 1).trim();
      final kind = switch (t) { '1' => VarKind.listNum, '2' => VarKind.listStr, '3' => VarKind.listMap, _ => null };
      if (kind == null) {
        notes.add('${s.name}: lista "$n" (tipo $t) não importada.');
      } else {
        s.vars.add(ScreenVar(kind: kind, name: n));
      }
    }
    for (final l in sec('components')) {
      try {
        final j = jsonDecode(l) as Map;
        final n = '${j['componentId']}';
        final kind = switch ((j['type'] as num?)?.toInt()) {
          1 => VarKind.intent,
          2 => VarKind.file,
          3 => VarKind.calendar,
          4 => VarKind.vibrator,
          5 => VarKind.timer,
          7 => VarKind.dialog,
          8 => VarKind.mediaPlayer,
          9 => VarKind.soundPool,
          10 => VarKind.objectAnimator,
          6 => VarKind.firebase,
          12 => VarKind.firebaseAuth,
          14 => VarKind.firebaseStorage,
          11 => VarKind.gyroscope,
          20 => VarKind.bluetooth,
          21 => VarKind.locationManager,
          15 => VarKind.camera,
          23 => VarKind.progressDialog,
          24 => VarKind.datePickerDialog,
          25 => VarKind.timePickerDialog,
          27 => VarKind.fragmentAdapter,
          16 => VarKind.filePicker,
          17 => VarKind.requestNetwork,
          18 => VarKind.textToSpeech,
          19 => VarKind.speechToText,
          _ => null,
        };
        if (kind == null) {
          notes.add('${s.name}: componente "$n" (tipo ${j['type']}) ainda não é suportado.');
        } else {
          s.vars.add(ScreenVar(kind: kind, name: n, extra: switch (kind) {
            VarKind.file => '${j['param1'] ?? n}',
            VarKind.filePicker => '${j['param1'] ?? ''}',
            VarKind.firebase => '${j['param1'] ?? ''}',
            _ => '',
          }));
        }
      } catch (_) {}
    }
    // nomes de variáveis que batem com ids de componentes
    for (final v in [...s.vars]) {
      if (s.all.any((c) => c.id == v.name)) {
        notes.add('${s.name}: variável "${v.name}" tem o mesmo nome de um componente (renomeie uma delas).');
      }
    }

    var off = 0;
    var customOff = false;
    List<AppAction> blocks(String key) => _chain(logic['${act}_$key'] ?? const [], ids, missing, () => off++,
        layouts: {for (final x in p.screens) x.name, s.name}, onCustomOff: () => customOff = true);

    s.onOpen.addAll(blocks('onCreate_initializeLogic'));
    final done = <String>{'${act}_onCreate_initializeLogic', '${act}_Import_Import'};
    // evento "Import" do Sketchware Pro: viram linhas import no Java da tela
    for (final l in logic['${act}_Import_Import'] ?? const <String>[]) {
      try {
        final j = jsonDecode(l) as Map;
        final ps = j['parameters'] is List ? j['parameters'] as List : const [];
        final raw = ps.isEmpty ? '' : '${ps.first}';
        final names = j['opCode'] == 'customImport'
            ? [raw]
            : RegExp(r'^\s*import\s+([\w.*\s]+?)\s*;', multiLine: true).allMatches(raw).map((m) => m.group(1)!);
        for (var n in names) {
          n = n.trim().replaceFirst(RegExp(r'^import\s+'), '').replaceFirst(RegExp(r';$'), '').trim();
          if (AppScreen.validImport.hasMatch(n) && !s.imports.contains(n)) s.imports.add(n);
        }
      } catch (_) {}
    }
    if (s.imports.isNotEmpty) notes.add('${s.name}: ${s.imports.length} import(s) do evento "Import" importado(s).');
    // More Blocks: "nome:spec" + corpo em "_nome_moreBlock"
    for (final l in sec('func')) {
      final i = l.indexOf(':');
      if (i <= 0) continue;
      final n = l.substring(0, i).trim(), spec = l.substring(i + 1).trim();
      done.add('${act}_${n}_moreBlock');
      final f = ScreenFunc(name: n, spec: spec.isEmpty ? n : spec, actions: blocks('${n}_moreBlock'));
      final bad = f.problem;
      if (bad != null) notes.add('${s.name}: More Block "$n": $bad.');
      if (s.func(n) == null) s.funcs.add(f);
    }
    for (final l in sec('events')) {
      try {
        final j = jsonDecode(l) as Map;
        final target = '${j['targetId']}', ev = '${j['eventName']}';
        if (target == 'Import' && ev == 'Import') continue;
        final key = '${target}_$ev';
        done.add('${act}_$key');
        final acts = blocks(key);
        if (acts.isEmpty) continue;
        if (target == '_fab' && ev == 'onClick') {
          s.fab = true;
          s.onFab.addAll(acts);
          continue;
        }
        if (target.trim() == ev.trim() && AppScreen.activityEventNames.containsKey(ev.trim())) {
          s.activityEvents.putIfAbsent(ev.trim(), () => []).addAll(acts);
          continue;
        }
        final cv = s.vars.where((v) => v.name == target && v.kind.events.any((e) => e.name == ev)).firstOrNull;
        if (cv != null) {
          cv.events.putIfAbsent(ev, () => []).addAll(acts);
          continue;
        }
        // eventType 4 = widget do menu lateral
        final c = s.all.where((c) => c.id == ((j['eventType'] as num?)?.toInt() == 4 ? ids['${AppScreen.drawerPrefix}$target'] : ids[target])).firstOrNull;
        final type = switch (ev.trim()) {
          'onClick' => EventType.click,
          'onLongClick' => EventType.longClick,
          'onTextChanged' => EventType.textChange,
          'onCheckedChange' || 'onCheckedChanged' => EventType.change,
          'onItemClick' || 'onItemClicked' => EventType.itemClick,
          'onItemLongClick' || 'onItemLongClicked' => EventType.itemLongClick,
          'onProgressChanged' || 'onRatingChanged' => EventType.progress,
          'onItemSelected' => EventType.itemSelect,
          'onBindCustomView' => EventType.bindItem,
          'onQueryTextSubmit' => EventType.querySubmit,
          'onQueryTextChanged' || 'onQueryTextChange' => EventType.queryChange,
          'onCompletion' => EventType.videoEnd,
          'onTabSelected' => EventType.tabSelected,
          'onNavigationItemSelected' => EventType.navSelected,
          'onRefresh' || 'onSwipeRefreshLayout' => EventType.refresh,
          'onStartTrackingTouch' => EventType.startTouch,
          'onStopTrackingTouch' => EventType.stopTouch,
          'onPrepared' => EventType.videoPrepared,
          'onError' when c?.type == CompType.video => EventType.videoError,
          'onDateChange' || 'onDateChanged' || 'onSelectedDayChange' => EventType.dateChange,
          'onTimeChanged' => EventType.timeChange,
          'onPatternLockComplete' => EventType.patternDone,
          'onPatternLockStarted' => EventType.patternStart,
          'onPatternLockProgress' => EventType.patternProgress,
          'onPatternLockCleared' => EventType.patternClear,
          'onLetterSelected' => EventType.letterSelected,
          'onPageSelected' => EventType.pageSelected,
          _ => null,
        };
        if (c == null || type == null || !c.type.events.contains(type)) {
          notes.add('${s.name}: evento "$ev" de "$target" não importado (${acts.length} bloco(s)).');
          continue;
        }
        c.events.putIfAbsent(type, () => []).addAll(acts);
      } catch (_) {}
    }
    if (customOff) {
      // blocos personalizados costumam depender uns dos outros: desativa o conjunto da tela
      void walk(List<AppAction> l) {
        for (final a in l) {
          final b = a.block;
          if (b == null) continue;
          final cd = customBlockDefs[b.op];
          if (cd != null) {
            var code = cd.java;
            for (var i = 0; i < b.params.length; i++) {
              final v = b.params[i];
              code = code.replaceAll('{$i}', v is String ? v : '');
            }
            final subs = [...b.sub1, ...b.sub2];
            a.block = Block(op: 'javaOff', spec: 'Meu bloco "${b.op}" desativado (depende de outro bloco desativado)', type: ' ', params: [code]);
            off++;
            walk(subs);
            a.block!.sub1.addAll(subs);
            continue;
          }
          walk(b.sub1);
          walk(b.sub2);
        }
      }

      walk(s.onOpen);
      for (final c in s.components) {
        c.events.values.forEach(walk);
      }
      s.activityEvents.values.forEach(walk);
    }
    if (off > 0) {
      notes.add('${s.name}: $off bloco(s) de código Java foram desativados porque citam peças não importadas ou bibliotecas externas '
          '(ex.: binding, Material, AndroidX). Eles aparecem em cinza; apague ou reescreva.');
    }
    for (final k in logic.keys) {
      if (!k.startsWith('${act}_') || done.contains(k)) continue;
      final rest = k.substring(act.length + 1);
      if (const {'var', 'list', 'components', 'events', 'func'}.contains(rest)) continue;
      if ((logic[k] ?? const []).isEmpty) continue;
      notes.add('${s.name}: "$rest" não importado (blocos "Mais"/eventos especiais ainda não existem no Criador).');
    }
  }

  /// Biblioteca externa citada no código Java (não vem no APK gerado).
  /// Com AppCompat/Material ligado, o código que usa androidx/Material compila e não é desativado.
  static bool _androidxOn = false;
  static bool _firebaseOn = false;

  static final _firebaseFqn = RegExp(
      r'\b(?:com\.google\.firebase\.(?:database|auth|storage)|com\.google\.android\.gms\.tasks)\.'
      r'(FirebaseDatabase|DatabaseReference|Query|DataSnapshot|DatabaseError|ValueEventListener|ChildEventListener|GenericTypeIndicator|'
      r'FirebaseAuth|FirebaseUser|AuthResult|FirebaseStorage|StorageReference|Task|OnCompleteListener|OnSuccessListener|OnFailureListener)\b');

  /// Com Firebase no projeto, "com.google.firebase.database.Query" (e outras classes que o FirebaseLite
  /// do Criador tem) vira só "Query", que o app gerado acha no FirebaseLite; sem Firebase, fica igual.
  static String firebaseToLite(String code) {
    if (!_firebaseOn || !code.contains('com.google')) return code;
    return code
        .replaceAll(RegExp(r'^\s*import\s+(?:com\.google\.firebase|com\.google\.android\.gms\.tasks)\.[\w.]+;[ \t]*\r?\n?', multiLine: true), '')
        .replaceAllMapped(_firebaseFqn, (m) => m[1]!);
  }

  /// O projeto tem componente do Firebase (banco 6, login 12, armazenamento 14): o FirebaseLite vai junto.
  static bool _hasFirebase(String logic) {
    var inComponents = false;
    for (final l in logic.split('\n')) {
      if (l.startsWith('@')) {
        inComponents = l.trim().endsWith('_components');
      } else if (inComponents && RegExp(r'"type"\s*:\s*(6|12|14)\s*[,}]').hasMatch(l)) {
        return true;
      }
    }
    return false;
  }

  static String? _library(String code) {
    final hit = _libraryHit(code);
    if (hit != null && _androidxOn && (hit.startsWith('androidx') || hit == 'com.google.android.material')) {
      return null;
    }
    return hit;
  }

  static String? _libraryHit(String code) => RegExp(
        r'\b(androidx\.[a-z]+|com\.google\.android\.material|com\.google\.firebase|com\.google\.android\.gms|com\.bumptech\.glide|okhttp3|com\.squareup\.[a-z]+|com\.airbnb\.lottie|de\.hdodenhof)\b',
      ).firstMatch(code)?.group(1);

  /// Converte as linhas de blocos de uma seção (encadeadas por nextBlock/subStack) em ações.
  static List<AppAction> _chain(List<String> lines, Map<String, String> ids, Set<String> missing, void Function() onOff,
      {Set<String> layouts = const {}, void Function()? onCustomOff}) {
    final byId = <String, Map<String, dynamic>>{};
    for (final l in lines) {
      try {
        final j = jsonDecode(l);
        if (j is Map<String, dynamic> && j.containsKey('opCode')) byId['${j['id']}'] = j;
      } catch (_) {}
    }
    if (byId.isEmpty) return [];
    final rawText = lines.join('\n');
    final referenced = <String>{};
    for (final b in byId.values) {
      for (final f in ['nextBlock', 'subStack1', 'subStack2']) {
        final v = b[f];
        if (v is num && v >= 0) referenced.add('${v.toInt()}');
      }
      for (final p in (b['parameters'] as List? ?? const [])) {
        final m = RegExp(r'^@(\d+)$').firstMatch('$p');
        if (m != null) referenced.add(m.group(1)!);
      }
    }
    final start = byId.keys.where((k) => !referenced.contains(k)).firstOrNull ?? byId.keys.first;
    final seen = <String>{};
    late final List<AppAction> Function(String?) listFrom;
    String? ptr(Object? v) => v is num && v >= 0 ? '${v.toInt()}' : null;

    Block block(Map<String, dynamic> j) {
      var op = '${j['opCode']}';
      // Sketchware antigo grava os blocos do menu lateral com espaço no nome
      op = const {'close drawer': 'closeDrawer', 'open drawer': 'openDrawer', 'is drawer open': 'isDrawerOpen'}[op] ?? op;
      final asd = op == 'addSourceDirectly' ? const {'s': 'asdString', 'd': 'asdNumber', 'b': 'asdBoolean', 'v': 'asdView'}['${j['type']}'.trim()] : null;
      if (op == 'getVar' || op == 'getArg') return Block(op: op, spec: '${j['spec']}', type: '${j['type']}'.trim());
      // texto de recurso: no Sketchware o nome fica no spec do bloco
      if (op == 'getResStr') return Block(op: op, params: ['${j['spec']}'.trim()]);
      final params = <Object?>[];
      for (final p in (j['parameters'] as List? ?? const [])) {
        final m = RegExp(r'^@(\d+)$').firstMatch('$p');
        final ref = m == null ? null : byId[m.group(1)!];
        if (ref != null && seen.add(m!.group(1)!)) {
          params.add(block(ref));
        } else {
          final v = '$p';
          params.add(ids[v] ?? v);
        }
      }
      if (asd != null && params.isNotEmpty && params.first is String) {
        params[0] = (params.first as String).trim().replaceAll(RegExp(r';+$'), '');
      }
      if (op == 'addSourceDirectly' && params.isNotEmpty && params.first is String) {
        final code = firebaseToLite(params.first as String);
        params[0] = code;
        final hit = RegExp(r'\bbinding\.').hasMatch(code)
            ? 'binding'
            : (_library(code) ?? missing.where((m) => RegExp('\\b${RegExp.escape(m)}\\b').hasMatch(code)).firstOrNull);
        if (hit != null && asd != null) {
          // valor: troca por um valor neutro para a tela continuar compilando
          onOff();
          return Block(op: asd, params: [const {'asdString': '""', 'asdNumber': '0', 'asdBoolean': 'false', 'asdView': 'null'}[asd]!]);
        }
        if (hit != null) {
          onOff();
          return Block(op: 'javaOff', spec: 'Java desativado (usa "$hit", não importado): ${code.trim().split('\n').first}', type: ' ', params: [code]);
        }
      }
      if (asd != null) op = asd;
      final cd = customBlockDefs[op];
      if (cd != null) {
        // bloco personalizado: desativa se o código cita peças que não vieram
        var code = firebaseToLite(cd.java);
        for (var i = 0; i < params.length; i++) {
          final v = params[i];
          code = code.replaceAll('{$i}', v is String ? v : '');
        }
        String? hit;
        if (RegExp(r'\bbinding\.').hasMatch(code)) hit = 'binding';
        hit ??= _library(code);
        hit ??= RegExp(r'R\.layout\.([A-Za-z0-9_]+)').allMatches(code).map((m) => m.group(1)!).where((x) => !layouts.contains(x)).firstOrNull;
        hit ??= RegExp(r'R\.id\.([A-Za-z0-9_]+)').allMatches(code).map((m) => m.group(1)!).where((x) => !ids.values.contains(x) && !(_androidxOn && SketchwareImport.materialLibraryIds.contains(x))).firstOrNull;
        hit ??= missing.where((m) => RegExp('\\b${RegExp.escape(m)}\\b').hasMatch(code)).firstOrNull;
        if (hit != null) {
          onOff();
          onCustomOff?.call();
          return Block(op: 'javaOff', spec: 'Meu bloco "$op" desativado (usa "$hit", não importado)', type: ' ', params: [code]);
        }
      }
      final b = Block(op: op, params: params, spec: findBlockDef(op) != null ? '' : '${j['spec'] ?? ''}', type: findBlockDef(op) != null ? '' : '${j['type'] ?? ''}'.trim());
      b.sub1.addAll(listFrom(ptr(j['subStack1'])));
      b.sub2.addAll(listFrom(ptr(j['subStack2'])));
      // código colado dentro do "repeat" usa a variável do Sketchware Pro (_repeat<id do bloco>): guarda o id
      if (op == 'repeat' && RegExp('\\b_repeat${j['id']}\\b').hasMatch(rawText)) b.spec = '${j['id']}';
      return b;
    }

    listFrom = (String? id) {
      final out = <AppAction>[];
      var cur = id;
      while (cur != null && byId.containsKey(cur) && seen.add(cur)) {
        final j = byId[cur]!;
        out.add(AppAction.ofBlock(block(j)));
        cur = ptr(j['nextBlock']);
      }
      return out;
    };

    return listFrom(start);
  }
}
