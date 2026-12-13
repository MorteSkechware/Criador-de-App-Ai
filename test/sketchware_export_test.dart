import 'package:archive/archive.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

import 'codegen_test.dart' as ct;

/// SWB_OUT=pasta GEN_OUT=pasta flutter test test/sketchware_export_test.dart
AppProject withCustom() {
  final p = AppProject(id: 'c', name: 'Meus Blocos', packageName: 'com.teste.meusblocos');
  p.customBlocks.addAll([
    CustomBlock(name: 'alerta', spec: 'alerta título %s mensagem %s', java: 'new AlertDialog.Builder(MainActivity.this).setTitle({0}).setMessage({1}).show();'),
    CustomBlock(name: 'dobro', spec: 'dobro de %d', type: 'd', java: '(({0}) * 2)'),
    CustomBlock(name: 'tresVezes', spec: 'repetir 3 vezes', type: 'c', java: 'for (int _t = 0; _t < 3; _t++) {\n{s1}}'),
  ]);
  final s = p.screens.first;
  s.components.add(AppComponent(id: 'botao1', type: CompType.button, text: 'Ok', events: {
    EventType.click: [
      AppAction.ofBlock(Block(op: 'tresVezes', sub1: [
        AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'toString', params: [Block(op: 'dobro', params: ['21'])])])),
      ])),
      AppAction.ofBlock(Block(op: 'alerta', params: ['Oi', 'Tudo bem? 100%'])),
    ],
  }));
  return p;
}

/// Layouts aninhados: Linear (H) com pesos, Scroll (V) e Linear (V) dentro.
AppProject nested() {
  final p = AppProject(id: 'n', name: 'Layouts', packageName: 'com.teste.layouts');
  final s = p.screens.first;
  s.components.addAll([
    AppComponent(id: 'titulo', type: CompType.text, text: 'Layouts'),
    AppComponent(id: 'linha', type: CompType.linearH, padding: 4, children: [
      AppComponent(id: 'nome', type: CompType.input, hint: 'Nome', weight: 1),
      AppComponent(id: 'ok', type: CompType.button, text: 'OK', events: {
        EventType.click: [AppAction.ofBlock(Block(op: 'setText', params: ['rotulo', Block(op: 'getText', params: ['nome'])]))],
      }),
    ]),
    AppComponent(id: 'rolagem', type: CompType.scrollV, height: 200, children: [
      AppComponent(id: 'coluna', type: CompType.linearV, background: 0xFFEEEEEE, children: [
        AppComponent(id: 'rotulo', type: CompType.text, text: 'Olá'),
        AppComponent(id: 'aceito', type: CompType.checkbox, text: 'Aceito'),
      ]),
    ]),
  ]);
  return p;
}

void main() {
  test('layouts aninhados: exporta para o Sketchware com pais certos', () {
    final p = nested();
    expect(CodeGen.problems(p), isEmpty);
    final r = SketchwareExport.export(p);
    final src = SketchwareImport.fromSwb(r.swb, 'x.swb');
    final view = src.texts['view']!;
    expect(view, contains('"id":"nome"'));
    expect(view, contains('"parent":"linha"'));
    expect(view, contains('"parent":"coluna"'));
    final q = SketchwareImport.convert(src).project;
    final qs = q.screens.first;
    expect(qs.components.map((c) => c.id), ['titulo', 'linha', 'rolagem']);
    expect(qs.find('linha')!.type, CompType.linearH);
    expect(qs.find('linha')!.children.map((c) => c.id), ['nome', 'ok']);
    expect(qs.find('nome')!.weight, 1);
    expect(qs.find('rolagem')!.type, CompType.scrollV);
    expect(qs.find('coluna')!.children.map((c) => c.id), ['rotulo', 'aceito']);
  });

  test('.backup do Sketchware Pro novo (pasta temp/) importa igual ao .swb', () {
    expect(SketchwareImport.backupEntryName('temp//list//project'), 'project');
    expect(SketchwareImport.backupEntryName('temp//data//logic'), 'data/logic');
    expect(SketchwareImport.backupEntryName('temp//images//a.png'), 'resources/images/a.png');
    expect(SketchwareImport.backupEntryName('data/view'), 'data/view');
    final e = SketchwareExport.export(nested());
    final a = Archive();
    for (final f in e.files.entries) {
      var n = f.key;
      if (n == 'project') {
        n = 'list/project';
      } else if (n.startsWith('resources/')) {
        n = n.substring(10);
      }
      a.addFile(ArchiveFile('temp//${n.replaceAll('/', '//')}', f.value.length, f.value));
    }
    a.addFile(ArchiveFile('temp//icons//icon.png', 0, Uint8List(0)));
    final bytes = Uint8List.fromList(ZipEncoder().encode(a));
    final src = SketchwareImport.fromSwb(bytes, '601 - teste.backup');
    expect(src.icon, isNull);
    final q = SketchwareImport.convert(src).project;
    expect(q.screens.first.components.map((c) => c.id), ['titulo', 'linha', 'rolagem']);
    expect(CodeGen.problems(q), isEmpty);
  });

  test('formato de código dos blocos personalizados ida e volta', () {
    expect(SketchwareExport.fromFormat('a(%s, %s);', 2, ' '), 'a({0}, {1});');
    expect(SketchwareExport.fromFormat('b(%2\$s, %1\$s) 50%%', 2, ' '), 'b({1}, {0}) 50%');
    expect(SketchwareExport.fromFormat('if (%s) {\n%s}', 1, 'c'), 'if ({0}) {\n{s1}}');
  });

  test('exporta .swb e importa de volta igual', () {
    final out = Platform.environment['SWB_OUT'];
    final gen = Platform.environment['GEN_OUT'];
    final projects = [for (final t in appTemplates) t.build('App ${t.title}'), ct.everything(), ct.blocksApp(), withCustom(), nested()];
    for (final p in projects) {
      final e = SketchwareExport.export(p);
      final bytes = e.swb;
      if (out != null) File('$out/${SketchwareExport.fileName(p)}').writeAsBytesSync(bytes, flush: true);
      final back = SketchwareImport.convert(SketchwareImport.fromSwb(bytes, 'x.swb'));
      final q = back.project;
      expect(q.name, p.name);
      expect(q.packageName, p.packageName);
      expect(q.screens.map((s) => s.name), p.screens.map((s) => s.name), reason: p.name);
      for (var i = 0; i < p.screens.length; i++) {
        expect(q.screens[i].all.map((c) => '${c.id}:${c.type.name}').toList(),
            p.screens[i].all.map((c) => '${c.id}:${c.type.name}').toList(),
            reason: '${p.name}/${p.screens[i].name}');
        for (final c in p.screens[i].components) {
          final cq = q.screens[i].components.where((x) => x.id == c.id).firstOrNull;
          if (cq == null) continue;
          for (final ev in c.events.entries) {
            if (ev.value.isEmpty) continue;
            expect(cq.events[ev.key], isNotEmpty, reason: '${p.name}: evento ${ev.key} de ${c.id}');
          }
        }
      }
      expect(q.customBlocks.map((c) => c.name), p.customBlocks.map((c) => c.name));
      expect(q.images.keys.toSet(), p.images.keys.toSet(), reason: '${p.name}: imagens');
      expect(q.screens.map((x) => '${x.fab}:${x.onFab.length}'), p.screens.map((x) => '${x.fab}:${x.onFab.length}'), reason: 'FAB');
      expect(q.customViews.map((v) => '${v.name}:${v.all.length}'), p.customViews.map((v) => '${v.name}:${v.all.length}'));
      for (var i = 0; i < p.screens.length; i++) {
        expect(q.screens[i].funcs.map((f) => f.spec), p.screens[i].funcs.map((f) => f.spec), reason: '${p.name}: More Blocks');
        for (var k = 0; k < p.screens[i].funcs.length; k++) {
          expect(q.screens[i].funcs[k].actions.length, p.screens[i].funcs[k].actions.length);
        }
      }
      for (final c in p.screens.expand((s) => s.all).where((c) => c.type.hasValue || c.type == CompType.image)) {
        final cq = q.screens.expand((s) => s.all).firstWhere((x) => x.id == c.id);
        expect([cq.text, cq.value, cq.max], [c.text, c.value, c.max], reason: c.id);
      }
      final est = q.screens.expand((s) => s.all).where((x) => x.id == 'estilizado').firstOrNull;
      if (est != null) {
        expect(
          [est.alpha, est.rotation, est.scaleX, est.translationY, est.lines, est.italic, est.margin, est.width, est.layoutGravity, est.bgImage, est.customAttrs],
          [0.8, 10, 1.1, -2, 2, true, 4, '200', 'center_horizontal', 'foto', {'android:letterSpacing': '0.1'}],
        );
      }
      final probs = CodeGen.problems(q);
      // ignore: avoid_print
      print('== ${p.name}: ${bytes.length} bytes, notas=${e.notes.length + back.notes.length}${probs.isEmpty ? '' : ' avisos=$probs'}');
      for (final n in [...e.notes, ...back.notes]) {
        // ignore: avoid_print
        print('   nota: $n');
      }
      expect(probs, isEmpty, reason: p.name);
      if (gen != null) {
        for (final f in CodeGen.generate(q).entries) {
          final file = File('$gen/${q.packageName}/${f.key}')..createSync(recursive: true);
          final v = f.value;
          v is String ? file.writeAsStringSync(v) : file.writeAsBytesSync(v as Uint8List);
        }
      }
    }
  });

  test('CardView liga AppCompat e Design (senão o Sketchware dá contentPadding not found)', () {
    String compat(AppProject p) {
      final lib = SketchwareImport.decrypt(SketchwareExport.export(p).files['data/library']!);
      return lib.split('\n').skipWhile((l) => l != '@compat').elementAt(1);
    }

    final p = AppProject(id: 'c', name: 'Card', packageName: 'com.teste.card');
    expect(compat(p), contains('"useYn":"N"'));
    p.screens.first.components.add(AppComponent(id: 'cartao', type: CompType.card));
    expect(compat(p), contains('"useYn":"Y"'));
  });
}
