import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_project.dart';

/// Coleção que vale para todos os projetos (Collection Manager do Sketchware Pro):
/// imagens, sons e fontes (nome -> base64) e More Blocks (JSON).
class AssetCollection {
  AssetCollection._();
  static final instance = AssetCollection._();

  static const kinds = ['images', 'sounds', 'fonts'];

  final Map<String, Map<String, String>> assets = {for (final k in kinds) k: {}};
  final List<Map<String, dynamic>> moreBlocks = [];
  bool _loaded = false;
  File? _file;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final docs = await getApplicationDocumentsDirectory();
      _file = File(p.join(docs.path, 'criador_apps', 'colecao_geral.json'));
      if (await _file!.exists()) {
        final m = jsonDecode(await _file!.readAsString());
        if (m is Map) {
          for (final k in kinds) {
            final x = m[k];
            if (x is Map) assets[k]!.addAll({for (final e in x.entries) '${e.key}': '${e.value}'});
          }
          final mb = m['moreBlocks'];
          if (mb is List) moreBlocks.addAll(mb.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
        }
      }
    } catch (_) {
      // sem pasta (ex.: testes): fica só na memória
    }
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({...assets, 'moreBlocks': moreBlocks}));
    } catch (_) {}
  }

  /// Mapa do projeto que corresponde ao tipo (images/sounds/fonts).
  static Map<String, String> projectMap(AppProject pr, String kind) => switch (kind) {
        'images' => pr.images,
        'sounds' => pr.sounds,
        _ => pr.fonts,
      };

  static String _free(String name, Iterable<String> used) {
    if (!used.contains(name)) return name;
    var i = 2;
    while (used.contains('${name}_$i')) {
      i++;
    }
    return '${name}_$i';
  }

  Future<String> addAsset(String kind, String name, String b64) async {
    await load();
    final n = _free(name, assets[kind]!.keys);
    assets[kind]![n] = b64;
    await _save();
    return n;
  }

  Future<void> removeAsset(String kind, String name) async {
    assets[kind]!.remove(name);
    await _save();
  }

  /// Copia o item da coleção para o projeto (com outro nome se já existir um diferente). Devolve o nome usado.
  String copyToProject(AppProject pr, String kind, String name) {
    final map = projectMap(pr, kind);
    final b64 = assets[kind]![name]!;
    if (map[name] == b64) return name;
    final n = _free(name, map.keys);
    map[n] = b64;
    return n;
  }

  Future<void> addMoreBlock(ScreenFunc f) async {
    await load();
    moreBlocks.insert(0, f.toJson());
    await _save();
  }

  Future<void> removeMoreBlock(int i) async {
    if (i < 0 || i >= moreBlocks.length) return;
    moreBlocks.removeAt(i);
    await _save();
  }

  /// Coloca o More Block [i] na tela [s] (nome livre se já houver um igual).
  ScreenFunc? moreBlockToScreen(AppScreen s, int i) {
    if (i < 0 || i >= moreBlocks.length) return null;
    final f = ScreenFunc.fromJson(jsonDecode(jsonEncode(moreBlocks[i])) as Map<String, dynamic>);
    final used = {for (final x in s.funcs) x.name};
    if (used.contains(f.name)) {
      final n = _free(f.name, used);
      f.spec = f.spec.replaceFirst(f.name, n);
      f.name = n;
    }
    s.funcs.add(f);
    return f;
  }
}
