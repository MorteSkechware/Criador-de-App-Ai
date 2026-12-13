import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';

AppAction b(String op, [List<Object?> ps = const []]) => AppAction.ofBlock(Block(op: op, params: [...ps]));

AppProject panelsApp() {
  final p = AppProject(id: 'pn', name: 'Paineis', packageName: 'com.teste.paineis');
  final s = p.screens.first;
  s.components.addAll([
    AppComponent(id: 'abrir', type: CompType.button, text: 'Abrir painel', events: {
      EventType.click: [b('bottomSheetShow', ['painel']), b('floatingMenuShow', ['menu'])],
    }),
    AppComponent(id: 'linear_painel', type: CompType.linearV, padding: 16, children: [
      AppComponent(id: 'titulo_painel', type: CompType.text, text: 'Opções'),
      AppComponent(id: 'fechar', type: CompType.button, text: 'Fechar', events: {
        EventType.click: [b('bottomSheetDismiss', ['painel'])],
      }),
    ]),
    AppComponent(id: 'linear_menu', type: CompType.linearV, padding: 8, children: [
      AppComponent(id: 'chave_mod', type: CompType.toggle, text: 'Modo turbo'),
      AppComponent(id: 'esconder', type: CompType.button, text: 'Esconder', events: {
        EventType.click: [b('floatingMenuCollapse', ['menu'])],
      }),
    ]),
    AppComponent(id: 'linear_sobre', type: CompType.linearV, children: [AppComponent(id: 'sobre_txt', type: CompType.text, text: 'Por cima')]),
  ]);
  s.vars.addAll([
    ScreenVar(kind: VarKind.bottomSheet, name: 'painel', extra: 'linear_painel', events: {'onDismiss': [b('doToast', ['fechou'])]}),
    ScreenVar(kind: VarKind.floatingMenu, name: 'menu', extra: 'linear_menu', events: {
      'onOpen': [b('doToast', ['abriu'])],
      'onClose': [b('doToast', ['fechou menu'])],
    }),
    ScreenVar(kind: VarKind.floatingMenu, name: 'sobre', extra: 'linear_sobre|apps'),
  ]);
  s.onOpen.addAll([
    b('bottomSheetSetCancelable', ['painel', 'true']),
    b('floatingMenuSetText', ['menu', 'M']),
    b('floatingMenuSetColor', ['menu', '0xFFE91E63']),
    b('if', [Block(op: 'floatingMenuIsShowing', params: ['sobre'])]),
  ]);
  return p;
}

void main() {
  test('BottomSheet e menu flutuante geram código sem biblioteca', () {
    final p = panelsApp();
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final j = files.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(j, contains('painel = new android.app.Dialog(this);'));
    expect(j, contains('painel.setContentView(linear_painel);'));
    expect(j, contains('menu = new FloatingMenu(this, linear_menu, false);'));
    expect(j, contains('sobre = new FloatingMenu(this, linear_sobre, true);'));
    expect(files.keys.any((k) => k.endsWith('/FloatingMenu.java')), isTrue);
    expect(CodeGen.manifest(p), contains('android.permission.SYSTEM_ALERT_WINDOW'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in files.entries) {
        final f = File('$out/${e.key}')..createSync(recursive: true);
        final v = e.value;
        if (v is String) f.writeAsStringSync(v); else f.writeAsBytesSync(v as List<int>);
      }
    }
    // sem o id do layout, o diagnóstico avisa antes do build
    p.screens.first.vars.first.extra = 'nao_existe';
    expect(CodeGen.problems(p).any((x) => x.contains('BottomSheet "painel"')), isTrue);
  });
}
