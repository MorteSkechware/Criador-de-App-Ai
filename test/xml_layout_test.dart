import 'package:flutter_test/flutter_test.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/xml_layout.dart';

import 'codegen_test.dart' show everything, blocksApp;

void main() {
  test('editor XML: ler o XML gerado devolve a mesma tela', () {
    final projects = [for (final t in appTemplates) t.build('App ${t.title}'), everything(), blocksApp(), blocksApp()..freeLayout = true];
    for (final p in projects) {
      for (final s in [...p.screens, ...p.customViews]) {
        final custom = p.isCustomView(s);
        final xml = CodeGen.layoutBody(p, s, item: custom);
        final r = XmlLayout(p, s).parse(xml);
        final copy = AppScreen(name: s.name, title: s.title, components: r.components, vars: s.vars, funcs: s.funcs, fab: s.fab);
        expect(CodeGen.layoutBody(p, copy, item: custom), xml, reason: '${p.name}/${s.name}: ${r.notes}');
        // eventos continuam ligados pelo id
        for (final c in s.all.where((c) => c.includeOf != AppScreen.navViewId)) {
          if (c.events.isEmpty) continue;
          expect(copy.find(c.id)?.events, same(c.events), reason: '${p.name}/${c.id}');
        }
      }
    }
  });

  test('editor XML: toda peça da paleta volta com o mesmo tipo', () {
    for (final t in CompType.values.where((t) => t != CompType.include)) {
      final p = AppProject(id: 'x', name: 'X', packageName: 'com.t.x');
      final s = p.screens.first;
      s.components
        ..clear()
        ..add(AppComponent(id: 'peca', type: t, text: 'abc', height: 200, padding: t.isContainer ? 10 : 8, children: [
          if (t.isContainer) AppComponent(id: 'dentro', type: CompType.text, text: 'oi'),
        ]));
      final xml = CodeGen.layoutBody(p, s);
      final r = XmlLayout(p, s).parse(xml);
      expect(r.components.single.type, t, reason: xml);
      expect(r.components.single.customAttrs, isEmpty, reason: t.name);
      final copy = AppScreen(name: s.name, title: s.title, components: r.components);
      expect(CodeGen.layoutBody(p, copy), xml, reason: '${t.name}: ${r.notes}');
    }
  });

  test('editor XML: mudanças à mão viram componentes', () {
    final p = appTemplates.first.build('XML');
    final s = p.screens.first;
    const xml = '''
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent" android:layout_height="match_parent" android:orientation="vertical">
  <TextView android:id="@+id/titulo" android:text="Olá" android:textSize="22sp" android:textStyle="bold" android:textColor="#FF0000" android:gravity="center" />
  <LinearLayout android:id="@+id/linha" android:orientation="horizontal" android:padding="4dp">
    <Button android:id="@+id/ok" android:text="OK" android:layout_weight="1" />
    <com.google.android.material.button.MaterialButton android:text="Sair" />
  </LinearLayout>
  <ImageView android:src="@drawable/logo" android:layout_height="120dp" android:foo="x" />
  <Chronometer android:id="@+id/relogio" />
</LinearLayout>''';
    final r = XmlLayout(p, s).parse(xml);
    expect(r.components.map((c) => c.type), [CompType.text, CompType.linearH, CompType.image]);
    final t = r.components.first;
    expect([t.id, t.text, t.textSize, t.bold, t.color, t.align], ['titulo', 'Olá', 22, true, 0xFFFF0000, 'center']);
    final row = r.components[1];
    expect(row.padding, 4);
    expect(row.children.map((c) => c.id), ['ok', 'materialbutton1']);
    expect(row.children.first.weight, 1);
    expect(r.components[2].height, 120);
    expect(r.notes.join(' '), contains('Chronometer'));
    expect(r.notes.join(' '), contains('android:foo'));
    expect(() => XmlLayout(p, s).parse('<LinearLayout><TextView></LinearLayout>'), throwsFormatException);
  });
}
