import 'dart:convert';
import 'dart:io';

import '../models/blocks.dart';
import 'sketchware_export.dart';
import 'sketchware_import.dart';

/// Uma paleta de blocos do Sketchware Pro ("Gerenciador de blocos").
class SwPalette {
  SwPalette(this.name, this.color, this.blocks);
  final String name;
  final int color;
  final List<CustomBlock> blocks;
}

/// Blocos personalizados que o Sketchware Pro guarda no aparelho:
/// `.sketchware/resources/block/My Block/palette.json` (nome e cor de cada paleta) e
/// `block.json` (os blocos; "palette" é o número da paleta, começando em 9, como no Sketchware Pro).
/// Os blocos exportados pelo Sketchware Pro (`resources/block/export/*.json`) têm o mesmo formato do block.json.
class SketchwareBlocks {
  /// Primeiro número de paleta do usuário no Sketchware Pro (0 a 8 são as paletas de fábrica).
  static const firstPalette = 9;

  static String blockFile(String root) => '$root/resources/block/My Block/block.json';
  static String paletteFile(String root) => '$root/resources/block/My Block/palette.json';

  /// Cor "#RRGGBB" ou "#AARRGGBB" → int (null se não der para ler).
  static int? parseColor(Object? v) {
    if (v is num) return v.toInt() & 0xFFFFFFFF;
    var s = '${v ?? ''}'.trim();
    if (!s.startsWith('#')) return null;
    s = s.substring(1);
    if (s.length == 6) s = 'FF$s';
    if (s.length != 8) return null;
    return int.tryParse(s, radix: 16);
  }

  /// Converte um bloco do formato do Sketchware Pro (name, type, spec, code, color/palette) para "Meus blocos".
  /// [type] já resolvido; devolve null para cabeçalhos ('h') e blocos sem nome.
  static CustomBlock? blockOf(Map m, {String? type, int? paletteColor}) {
    final name = '${m['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    var t = type ?? '${m['type'] ?? ' '}';
    if (t.isEmpty) t = ' ';
    if (t == 'h') return null;
    if (t == 'f') t = ' ';
    // valores de outros formatos do Sketchware Pro (v = view, p = objeto, l = lista, a = mapa) viram valor de texto:
    // o código entra do jeito que está no campo onde a peça for encaixada
    if (const {'v', 'p', 'l', 'a'}.contains(t)) t = 's';
    if (!CustomBlock.types.containsKey(t) && t != 'e') t = ' ';
    final spec = '${m['spec'] ?? name}';
    final n = BlockDef.specToken.allMatches(spec).length;
    final java = SketchwareExport.fromFormat('${m['code'] ?? ''}', n, t);
    final c = parseColor(m['color']) ?? paletteColor ?? myBlocksColor;
    return CustomBlock(name: name, spec: spec, type: t == 'e' ? 'c' : t, java: java, color: c == 0 ? myBlocksColor : c);
  }

  /// Lê palette.json + block.json. Blocos com número de paleta que não existe vão para "Outros blocos".
  static List<SwPalette> parse(String blockJson, String paletteJson) {
    final palettes = <SwPalette>[];
    try {
      final l = jsonDecode(paletteJson.trim().isEmpty ? '[]' : paletteJson);
      if (l is List) {
        for (final m in l.whereType<Map>()) {
          palettes.add(SwPalette('${m['name'] ?? 'Paleta ${palettes.length + 1}'}', parseColor(m['color']) ?? 0xFF8A55D7, []));
        }
      }
    } catch (_) {}
    final others = SwPalette('Outros blocos', myBlocksColor, []);
    List list;
    try {
      final l = jsonDecode(blockJson.trim().isEmpty ? '[]' : blockJson);
      list = l is List ? l : const [];
    } catch (_) {
      list = const [];
    }
    final seen = <String>{};
    for (final m in list.whereType<Map>()) {
      final idx = int.tryParse('${m['palette'] ?? ''}'.trim());
      final pal = idx != null && idx >= firstPalette && idx - firstPalette < palettes.length ? palettes[idx - firstPalette] : others;
      final b = blockOf(m, paletteColor: pal.color);
      if (b == null || !seen.add(b.name)) continue;
      pal.blocks.add(b);
    }
    return [...palettes.where((p) => p.blocks.isNotEmpty), if (others.blocks.isNotEmpty) others];
  }

  /// Lê um arquivo .json exportado pelo Sketchware Pro (lista de blocos) ou um block.json.
  /// Se houver um palette.json na mesma pasta, usa os nomes e as cores das paletas.
  static Future<List<SwPalette>> fromFile(String path) async {
    final f = File(path);
    final dir = f.parent.path;
    final pal = File('$dir/palette.json');
    return parse(await f.readAsString(), await pal.exists() ? await pal.readAsString() : '[]');
  }

  /// Procura os blocos do Sketchware Pro nas pastas de sempre e devolve as paletas (vazio se não achar).
  static Future<List<SwPalette>> fromDevice({List<String>? roots}) async {
    for (final r in roots ?? SketchwareImport.roots()) {
      try {
        final bf = File(blockFile(r));
        if (!await bf.exists()) continue;
        final pf = File(paletteFile(r));
        final out = parse(await bf.readAsString(), await pf.exists() ? await pf.readAsString() : '[]');
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    return const [];
  }

  /// Carrega os blocos do aparelho para a importação de projetos usar quando o projeto não trouxer o bloco.
  static Future<void> loadForImport({List<String>? roots}) async {
    try {
      SketchwareImport.deviceBlocks = [for (final p in await fromDevice(roots: roots)) ...p.blocks];
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Exportar (Criador -> Sketchware Pro)
  // ---------------------------------------------------------------------------
  static String _hex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// Um bloco no formato do block.json do Sketchware Pro (Gerenciador de blocos).
  static Map<String, String> toSketchware(CustomBlock c, int palette) => {
        'name': c.name,
        'type': c.type,
        'typeName': '',
        'spec': c.spec,
        'color': _hex(c.color),
        'palette': '$palette',
        'code': SketchwareExport.toFormat(c),
      };

  /// Arquivo .json para compartilhar: o Sketchware Pro importa em Gerenciador de blocos > Importar.
  static String exportJson(Iterable<CustomBlock> blocks) =>
      const JsonEncoder.withIndent('  ').convert([for (final c in blocks) if (c.problem == null) toSketchware(c, firstPalette)]);

  /// Põe os blocos direto no Sketchware Pro do aparelho, numa paleta própria ([paletteName]).
  /// Blocos com o mesmo nome nessa paleta são trocados pelos novos. Devolve quantos foram gravados.
  static Future<int> exportToDevice(Iterable<CustomBlock> blocks,
      {String paletteName = 'Criador de Apps IA', int paletteColor = myBlocksColor, String root = '/storage/emulated/0/.sketchware'}) async {
    final ok = [for (final c in blocks) if (c.problem == null) c];
    if (ok.isEmpty) return 0;
    final pf = File(paletteFile(root)), bf = File(blockFile(root));
    await pf.parent.create(recursive: true);
    List<dynamic> read(String t) {
      try {
        final l = jsonDecode(t.trim().isEmpty ? '[]' : t);
        return l is List ? l : [];
      } catch (_) {
        return [];
      }
    }

    final palettes = read(await pf.exists() ? await pf.readAsString() : '[]');
    var idx = palettes.indexWhere((m) => m is Map && m['name'] == paletteName);
    if (idx < 0) {
      palettes.add({'name': paletteName, 'color': _hex(paletteColor)});
      idx = palettes.length - 1;
    }
    final number = firstPalette + idx;
    final names = {for (final c in ok) c.name};
    final list = read(await bf.exists() ? await bf.readAsString() : '[]')
      ..removeWhere((m) => m is Map && '${m['palette']}' == '$number' && names.contains(m['name']));
    list.addAll([for (final c in ok) toSketchware(c, number)]);
    await pf.writeAsString(jsonEncode(palettes));
    await bf.writeAsString(jsonEncode(list));
    return ok.length;
  }

  /// Junta os blocos em "Meus blocos" do projeto. Devolve quantos entraram (os que já existem ficam como estão).
  static int addTo(List<CustomBlock> target, Iterable<CustomBlock> blocks) {
    var n = 0;
    for (final b in blocks) {
      if (blockDefByOp.containsKey(b.name) || target.any((c) => c.name == b.name)) continue;
      target.add(CustomBlock(name: b.name, spec: b.spec, type: b.type, java: b.java, color: b.color));
      n++;
    }
    return n;
  }
}
