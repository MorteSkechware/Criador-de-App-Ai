import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/pro_view_props.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

AppProject _projeto() {
  final p = AppProject(id: 'pp', name: 'Props', packageName: 'com.teste.props');
  final s = p.screens.first;
  final senha = AppComponent(id: 'senha', type: CompType.input, hint: 'Senha');
  ProViewProps.all.firstWhere((x) => x.attr == 'android:inputType').set(senha, 'textPassword');
  ProViewProps.all.firstWhere((x) => x.attr == 'android:imeOptions').set(senha, 'actionDone');
  ProViewProps.all.firstWhere((x) => x.attr == 'android:textColorHint').set(senha, '#FFFF0000');
  final marca = AppComponent(id: 'marca', type: CompType.checkbox, text: 'Lembrar');
  marca.customAttrs['android:checked'] = 'true';
  marca.customAttrs['android:enabled'] = 'false';
  final foto = AppComponent(id: 'foto', type: CompType.image)..customAttrs['android:scaleType'] = 'centerCrop';
  final carregando = AppComponent(id: 'carregando', type: CompType.progress)
    ..customAttrs['style'] = ProViewProps.progressCircle
    ..customAttrs['android:indeterminate'] = 'true';
  final lista = AppComponent(id: 'lista', type: CompType.list)..customAttrs['android:dividerHeight'] = '4dp';
  final cal = AppComponent(id: 'cal', type: CompType.calendarView)..customAttrs['android:firstDayOfWeek'] = '2';
  final sp = AppComponent(id: 'sp', type: CompType.spinner)..customAttrs['android:spinnerMode'] = 'dialog';
  final rel = AppComponent(id: 'rel', type: CompType.relative, children: [
    AppComponent(id: 'titulo', type: CompType.text, text: 'Título')..customAttrs['android:layout_centerHorizontal'] = 'true',
    AppComponent(id: 'sub', type: CompType.text, text: 'Sub')
      ..customAttrs['android:layout_below'] = '@id/titulo'
      ..customAttrs['android:layout_alignParentEnd'] = 'true',
  ]);
  final lin = AppComponent(id: 'lin', type: CompType.linearH)..customAttrs['android:weightSum'] = '3';
  s.components.addAll([senha, marca, foto, carregando, lista, cal, sp, rel, lin]);
  return p;
}

AppProject _idaEVolta(AppProject p) {
  final e = SketchwareExport.export(p);
  final zip = Archive();
  for (final f in e.files.entries) {
    zip.addFile(ArchiveFile(f.key, f.value.length, f.value));
  }
  final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
  return SketchwareImport.convert(SketchwareImport.fromSwb(bytes, 'x.swb')).project;
}

void main() {
  test('propriedades do Pro aparecem só nos widgets certos', () {
    List<String> of(CompType t) => [for (final p in ProViewProps.of(t)) p.attr];
    expect(of(CompType.input), containsAll(['android:inputType', 'android:imeOptions', 'android:textColorHint', 'android:singleLine']));
    expect(of(CompType.checkbox), contains('android:checked'));
    expect(of(CompType.image), contains('android:scaleType'));
    expect(of(CompType.text), isNot(contains('android:inputType')));
    expect(of(CompType.include), isEmpty);
    final c = AppComponent(id: 'x', type: CompType.input);
    final it = ProViewProps.all.firstWhere((x) => x.attr == 'android:inputType');
    it.set(c, 'phone');
    expect(c.customAttrs['android:inputType'], 'phone');
    it.set(c, 'text'); // padrão limpa
    expect(c.customAttrs, isEmpty);
  });

  test('o XML gerado leva as propriedades', () {
    final p = _projeto();
    final xml = CodeGen.layout(p, p.screens.first);
    expect(xml, contains('android:inputType="textPassword"'));
    expect(xml, isNot(contains('android:inputType="text"')));
    expect(xml, contains('android:imeOptions="actionDone"'));
    expect(xml, contains('android:checked="true"'));
    expect(xml, contains('android:enabled="false"'));
    expect(xml, contains('android:scaleType="centerCrop"'));
    expect(xml, isNot(contains('android:scaleType="fitCenter"')));
    expect(xml, contains('style="?android:attr/progressBarStyle"'));
    expect(xml, contains('android:dividerHeight="4dp"'));
    expect(xml, contains('android:layout_below="@id/titulo"'));
    expect(xml, contains('android:layout_alignParentEnd="true"'));
    expect(xml, contains('android:weightSum="3"'));
  });

  test('ida e volta pelo .swb: campos do Pro, não inject', () {
    final p = _projeto();
    final view = SketchwareImport.decodeText(SketchwareExport.export(p).files.entries.firstWhere((e) => e.key.endsWith('view')).value);
    expect(view, contains('"inputType":129'));
    expect(view, contains('"imeOption":6'));
    expect(view, contains('"scaleType":"CENTER_CROP"'));
    expect(view, contains('"parentAttributes"'));
    expect(view, isNot(contains('android:inputType')));

    final q = _idaEVolta(p);
    AppComponent f(String id) => q.screens.first.find(id)!;
    expect(f('senha').customAttrs['android:inputType'], 'textPassword');
    expect(f('senha').customAttrs['android:imeOptions'], 'actionDone');
    expect(f('senha').customAttrs['android:textColorHint'], '#FFFF0000');
    expect(f('marca').customAttrs['android:checked'], 'true');
    expect(f('marca').customAttrs['android:enabled'], 'false');
    expect(f('foto').customAttrs['android:scaleType'], 'centerCrop');
    expect(f('carregando').customAttrs['style'], ProViewProps.progressCircle);
    expect(f('carregando').customAttrs['android:indeterminate'], 'true');
    expect(f('lista').customAttrs['android:dividerHeight'], '4dp');
    expect(f('cal').customAttrs['android:firstDayOfWeek'], '2');
    expect(f('sp').customAttrs['android:spinnerMode'], 'dialog');
    expect(f('sub').customAttrs['android:layout_below'], '@id/titulo');
    expect(f('sub').customAttrs['android:layout_alignParentEnd'], 'true');
    expect(f('titulo').customAttrs['android:layout_centerHorizontal'], 'true');
    expect(f('lin').customAttrs['android:weightSum'], '3');
  });

  test('texto das regras do Relativo', () {
    final c = AppComponent(id: 'a', type: CompType.text)
      ..customAttrs['android:layout_below'] = '@id/b'
      ..customAttrs['android:layout_centerInParent'] = 'true';
    expect(ProViewProps.rulesOf(c), 'below b, centerInParent');
    expect(ProViewProps.rulesOf(AppComponent(id: 'x', type: CompType.text)), 'nenhuma');
  });

  test('atalhos de atributos por tipo (como no Pro)', () {
    final img = ProViewProps.attrSuggestions(CompType.image);
    expect(img, containsAll(['android:src', 'android:scaleType', 'android:background']));
    expect(img, isNot(contains('android:inputType')));
    final inp = ProViewProps.attrSuggestions(CompType.input);
    expect(inp, containsAll(['android:inputType', 'android:maxLength', 'android:textSize']));
    expect(inp.toSet().length, inp.length);
  });
}
