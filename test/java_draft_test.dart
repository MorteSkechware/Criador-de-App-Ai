import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_wiring.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/java_draft.dart';
import 'package:flutter_test/flutter_test.dart';

AppAction _a(String op, List<Object?> params) => AppAction.ofBlock(Block(op: op, params: params));

/// O app do Daniel (23/12), com o Java que a IA escreveu e o ECJ recusou.
const _readApk = r'''try { android.content.pm.PackageInfo pi = getPackageManager().getPackageArchiveInfo({path}, android.content.pm.PackageManager.GET_PERMISSIONS | android.content.pm.PackageManager.GET_ACTIVITIES); if (pi != null) { val_pkg.setText(pi.packageName); val_ver.setText("Versão: " + pi.versionName + " (Code: " + pi.versionCode + ")"); if (pi.requestedPermissions != null) { StringBuilder sb = new StringBuilder(); for (String p : pi.requestedPermissions) { sb.append("• ").append(p).append("\n"); } val_perms.setText(sb.toString().trim()); } else { val_perms.setText("Nenhuma permissão declarada."); } } } catch(Exception e) { val_perms.setText("Erro ao ler APK: " + e.getMessage()); }''';
const _listApps = r'''java.util.List<android.content.pm.PackageInfo> packs = getPackageManager().getInstalledPackages(0); for(android.content.pm.PackageInfo p : packs) { java.util.HashMap<String, Object> _m = new java.util.HashMap<>(); _m.put("titulo", p.packageName); _m.put("sub", "Versão: " + p.versionName); apps_map.add(_m); } lista_apps.setAdapter(new android.support.v7.widget.RecyclerView.Adapter() { ... });''';

AppProject _daniel({String how = 'extra'}) {
  final p = AppProject(id: 'd', name: 'Apk Analyzer Pro', packageName: 'com.meusapps.apkanalyzerpro', useAndroidx: true);
  final main = p.screens.first;
  main.vars.add(ScreenVar(kind: VarKind.intent, name: 'i'));
  main.components.add(AppComponent(id: 'btn', type: CompType.button, text: 'Abrir'));
  main.components.first.events[EventType.click] = [
    _a('intentSetScreen', ['i', 'analyzer']),
    if (how == 'extra') _a('intentPutExtra', ['i', 'path', '/sdcard/app.apk']),
    _a('startActivity', ['i']),
  ];
  final an = AppScreen(name: 'analyzer', title: 'Análise', components: [
    for (final id in ['val_pkg', 'val_ver', 'val_perms']) AppComponent(id: id, type: CompType.text, text: '-'),
  ]);
  if (how == 'bloco') {
    p.customBlocks.add(CustomBlock(name: 'lerApk', spec: 'ler apk %s.path', java: _readApk));
    an.onOpen.add(_a('lerApk', ['/sdcard/app.apk']));
  } else {
    an.onOpen.add(_a('addSourceDirectly', [_readApk]));
  }
  final apps = AppScreen(name: 'installed_apps', title: 'Apps', components: [
    AppComponent(id: 'lista_apps', type: CompType.recycler, width: 'match', height: -1),
  ]);
  apps.vars.add(ScreenVar(kind: VarKind.listMap, name: 'apps_map'));
  apps.onOpen.add(_a('addSourceDirectly', [_listApps]));
  p.screens.addAll([an, apps]);
  return p;
}

void main() {
  test('app do Daniel: {path} vira o valor recebido e o adaptador "..." vira os blocos da lista', () {
    for (final how in ['extra', 'bloco']) {
      final p = _daniel(how: how);
      useProjectBlocks(p.customBlocks);
      expect(CodeGen.problems(p).where(JavaDraft.isMissing), hasLength(2), reason: 'antes do conserto o aviso aparece');
      expect(CodeGen.activity(p, p.screen('installed_apps')!).split('\n').where((l) => l.contains('{ ... }')), everyElement(contains('// bloco ignorado')));
      AiWiring.complete(p);
      expect(CodeGen.problems(p), isEmpty);
      final java = CodeGen.activity(p, p.screen('analyzer')!);
      expect(java, contains(how == 'extra' ? 'getPackageArchiveInfo(_extra("path"),' : 'getPackageArchiveInfo("/sdcard/app.apk",'));
      final list = CodeGen.activity(p, p.screen('installed_apps')!);
      expect(list, isNot(contains('android.support')));
      expect(list, contains('lista_apps_dados = apps_map;'));
      expect(list, contains('"titulo"'));
      expect(CodeGen.manifest(p), contains('android.permission.QUERY_ALL_PACKAGES'));
      final out = Platform.environment['GEN_OUT'];
      if (out != null) {
        for (final e in GradleExport.files(p).entries) {
          final f = File('$out/$how/${e.key}')..createSync(recursive: true);
          e.value is String ? f.writeAsStringSync(e.value as String) : f.writeAsBytesSync(e.value as List<int>);
        }
      }
      // rodar de novo não muda nada
      expect(JavaDraft.fix(p), isEmpty);
    }
    useProjectBlocks(const []);
  });

  test('sem saber o que é {path}, não inventa: avisa e deixa o bloco fora do código', () {
    final p = _daniel(how: 'nada');
    AiWiring.complete(p);
    final w = CodeGen.problems(p).where(JavaDraft.isMissing).toList();
    expect(w.single, contains('"{path}" não é uma variável'));
    expect(p.screen('analyzer')!.onOpen.single.block!.params.first, contains('{path}'), reason: 'o código original fica guardado');
  });

  test('Java certo não é mexido nem recusado', () {
    for (final ok in [
      'String[] a = {path};',
      'String a[] = { path };',
      'foo(new String[]{path}, 1);',
      'int[][] m = {{a}, {b}};',
      '@SuppressWarnings({X}) int a = 1;',
      'void f(String... nomes) { }',
      'java.util.List<String>... x',
      'String s = "carregando... {path}"; // ... {path}',
      'if (a) {b();} else {c();}',
      'do {x++;} while (x < 3);',
      '/* ... */ int a = 1;',
      'String json = "{\\"id\\": {id}}";',
    ]) {
      expect(JavaDraft.problem(ok), isNull, reason: ok);
    }
    for (final bad in ['f({path}, 1);', 'String s = {path};', 'return {path};', 'String s = "a" + {path};', 'int n = {path}.length();', 'void f() { ... }', 'x.set(new A() { … });', r'f(${path});']) {
      expect(JavaDraft.problem(bad), isNotNull, reason: bad);
    }
  });

  test('{campo} lê o texto do campo; argumento do evento usa o nome certo', () {
    final p = AppProject(id: 'x', name: 'X', packageName: 'com.a.x');
    final s = p.screens.first;
    s.components.addAll([
      AppComponent(id: 'nome', type: CompType.input),
      AppComponent(id: 'lista', type: CompType.list, items: 'a', events: {
        EventType.itemClick: [AppAction(type: ActionType.java, code: 'int n = 1 + {position}; nome.setText({nome} + n);')],
      }),
    ]);
    AiWiring.complete(p);
    expect(s.components.last.events[EventType.itemClick]!.single.code, 'int n = 1 + _pos; nome.setText(nome.getText().toString() + n);');
  });

  // Daniel (23/12): "canvas.bitmap e canvas.canvas: a classe DesenhoView não expõe esses campos"
  test('Área de desenho: o Java que mexe em bitmap e canvas compila, no APK e no .swb', () {
    const code = 'android.graphics.Bitmap b = android.graphics.BitmapFactory.decodeResource(getResources(), android.R.drawable.ic_menu_camera); '
        'canvas.bitmap = b.copy(android.graphics.Bitmap.Config.ARGB_8888, true); canvas.canvas = new android.graphics.Canvas(canvas.bitmap); canvas.invalidate();';
    AppProject make(String java) {
      final p = AppProject(id: 'f', name: 'Editor', packageName: 'com.a.editor');
      p.screens.first.components.add(AppComponent(id: 'canvas', type: CompType.drawPad, width: 'match', height: 300));
      p.screens.first.onOpen.addAll([
        _a('addSourceDirectly', [java]),
        _a('drawPadOpen', ['canvas', '/sdcard/foto.jpg']),
      ]);
      return p;
    }

    final p = make(code);
    final out = Platform.environment['GEN_OUT'];
    void dump(String name) {
      if (out == null) return;
      for (final e in GradleExport.files(p).entries) {
        final f = File('$out/$name/${e.key}')..createSync(recursive: true);
        e.value is String ? f.writeAsStringSync(e.value as String) : f.writeAsBytesSync(e.value as List<int>);
      }
    }

    dump('desenho_antes'); // compila mesmo sem o conserto
    AiWiring.complete(p);
    dump('desenho');
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, p.screens.first);
    expect(java, contains('DesenhoView.of(canvas).canvas = new android.graphics.Canvas(DesenhoView.of(canvas).bitmap);'));
    expect(java, contains('DesenhoView.of(canvas).abrirImagem("/sdcard/foto.jpg");'));
    expect(JavaDraft.fix(p), isEmpty);
    String pad(AppProject p) => CodeGen.generate(p).entries.firstWhere((e) => e.key.endsWith('DesenhoView.java')).value as String;
    expect(pad(p), contains('TELA = true'));
    expect(pad(make('int a = 1;')), contains('TELA = false'));
  });
}
