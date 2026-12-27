import 'dart:io';

import 'package:path/path.dart' as pth;

import '../models/app_project.dart';
import '../models/motion.dart';
import 'codegen.dart';
import 'sketchware_export.dart';
import 'sketchware_import.dart';

/// Pasta de animações do aparelho. Cada arquivo é um .swb comum, com um projeto pequeno que só tem a animação:
/// o Sketchware Pro restaura como projeto e o Criador lê de volta para usar em qualquer app.
class MotionFolder {
  static const path = '/storage/emulated/0/Download/CriadorDeAppsIA/Animacoes';

  static AppProject asProject(AppProject from, String name) {
    final title = name.replaceAll('_', ' ');
    final p = AppProject(id: AppProject.newId(), name: title[0].toUpperCase() + title.substring(1), packageName: 'com.criador.${name.replaceAll('_', '')}')..color = from.color;
    bring(from, p, name);
    p.screens.first.components.add(component(p, p.screens.first, name));
    return p;
  }

  /// Peça pronta para mostrar a animação [name] na tela [s].
  static AppComponent component(AppProject p, AppScreen s, String name) {
    var i = 1;
    while (s.all.any((c) => c.id == 'animacao$i') || s.vars.any((v) => v.name == 'animacao$i')) {
      i++;
    }
    return AppComponent(id: 'animacao$i', type: CompType.linearV, width: 'match', height: p.motions[name]!.height, padding: 0, bgImage: name);
  }

  /// Usa a animação como fundo de uma peça que já existe. Um layout vazio de altura automática teria zero de altura
  /// (a animação não aparecia), então ganha o tamanho dela.
  static void setBackground(AppProject p, AppComponent c, String name) {
    c.bgImage = name;
    final m = p.motions[name];
    if (m == null || p.images.containsKey(name) || !c.type.isContainer || c.children.isNotEmpty) return;
    if (c.height == 0 && c.weight <= 0) c.height = m.height;
    if (c.width == 'wrap') c.width = 'match';
  }

  /// Põe a animação atrás de tudo que está na tela.
  static AppComponent behind(AppProject p, AppScreen s, String name) {
    if (s.components.length == 1 && CodeGen.fullPage(s.components.first)) return s.components.first..bgImage = name;
    final page = component(p, s, name)..height = -1;
    page.children.addAll(s.components);
    s.components
      ..clear()
      ..add(page);
    return page;
  }

  static Future<File> save(AppProject p, String name, {String dir = path}) async {
    final d = Directory(dir);
    await d.create(recursive: true);
    final f = File(pth.join(dir, '$name.swb'));
    await f.writeAsBytes(SketchwareExport.export(asProject(p, name)).swb);
    return f;
  }

  static Future<List<File>> list({String dir = path}) async {
    try {
      final d = Directory(dir);
      if (!await d.exists()) return [];
      return [
        await for (final f in d.list())
          if (f is File && f.path.toLowerCase().endsWith('.swb')) f,
      ]..sort((a, b) => a.path.compareTo(b.path));
    } catch (_) {
      return [];
    }
  }

  /// Traz as animações de um .swb para o projeto. Devolve os nomes que elas ganharam.
  static Future<List<String>> load(AppProject p, File f) async {
    final from = SketchwareImport.convert(SketchwareImport.fromSwb(await f.readAsBytes(), f.path)).project;
    return [for (final n in from.motions.keys.toList()) bring(from, p, n)];
  }

  /// Copia a animação [name] de um projeto para outro, com as fontes e imagens dela. Devolve o nome que ficou.
  static String bring(AppProject from, AppProject to, String name, [void Function(String name)? then]) {
    final m = Motion.fromJson(from.motions[name]!.toJson());
    for (final l in m.layers) {
      if (l.font.startsWith('projeto:')) l.font = 'projeto:${_copy(from.fonts, to.fonts, l.font.substring(8))}';
      if (l.kind == MotionKind.image) l.image = _copy(from.images, to.images, l.image);
    }
    // a mesma animação, trazida outra vez, não vira duas
    final same = to.motions.entries.where((e) => e.value.encode() == m.encode()).firstOrNull?.key;
    final n = same ?? to.addMotion(name, m);
    then?.call(n);
    return n;
  }

  static String _copy(Map<String, String> from, Map<String, String> to, String name) {
    final data = from[name];
    if (data == null) return name;
    var n = name;
    for (var i = 2; to.containsKey(n) && to[n] != data; i++) {
      n = '${name}_$i';
    }
    to[n] = data;
    return n;
  }
}
