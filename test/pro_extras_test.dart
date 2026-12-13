import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';

AppAction b(String op, [List<Object?> ps = const [], List<AppAction> sub1 = const []]) =>
    AppAction.ofBlock(Block(op: op, params: [...ps], sub1: [...sub1]));

void main() {
  test('gera projeto com o que veio do Pro', () {
    final p = AppProject(id: 'pro', name: 'Pro Tudo', packageName: 'com.teste.protudo');
    final s = p.screens.first;
    s.fab = true;
    s.components.addAll([
      AppComponent(id: 'cal', type: CompType.calendarView),
      AppComponent(id: 'hora', type: CompType.timePicker),
      AppComponent(id: 'estrelas', type: CompType.rating),
      AppComponent(id: 'linha', type: CompType.linearV),
      AppComponent(id: 'barra', type: CompType.seek, events: {
        EventType.progress: [b('doToast', ['mudou'])],
        EventType.stopTouch: [b('doToast', ['soltou'])],
      }),
      AppComponent(id: 'video', type: CompType.video, events: {
        EventType.videoPrepared: [b('doToast', ['pronto'])],
        EventType.videoError: [b('doToast', ['erro'])],
      }),
      AppComponent(id: 'dia', type: CompType.datePicker, events: {EventType.dateChange: [b('doToast', ['data'])]}),
      AppComponent(id: 'linearUs', type: CompType.linearH),
    ]);
    s.components.firstWhere((c) => c.id == 'cal').events[EventType.dateChange] = [b('doToast', ['dia'])];
    s.components.firstWhere((c) => c.id == 'hora').events[EventType.timeChange] = [b('doToast', ['hora'])];
    s.vars.addAll([
      ScreenVar(kind: VarKind.progressDialog, name: 'pd'),
      ScreenVar(kind: VarKind.datePickerDialog, name: 'dp', events: {
        'onDateSet': [b('doToast', [Block(op: 'toString', params: [Block(op: 'getArg', spec: 'year', type: 'd')])])],
      }),
      ScreenVar(kind: VarKind.timePickerDialog, name: 'tp', events: {'onTimeSet': [b('doToast', ['hora'])]}),
      ScreenVar(kind: VarKind.file, name: 'dados', extra: 'dados'),
      ScreenVar(kind: VarKind.custom, name: 'arq', extra: 'private java.io.File arq = new java.io.File("/sdcard")'),
      ScreenVar(kind: VarKind.string, name: 'txt'),
      ScreenVar(kind: VarKind.dialog, name: 'dlg'),
    ]);
    p.images['icone'] = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    s.onOpen.addAll([
      b('addPermission', ['CAMERA']),
      b('addCustomVariable', ['private int contador = 0']),
      b('addInitializer', ['contador = 1;']),
      b('progressdialogCreate', ['pd', 'main']),
      b('progressdialogSetStyle', ['pd', 'STYLE_SPINNER']),
      b('progressdialogShow', ['pd']),
      b('datePickerDialogShow'),
      b('timePickerDialogShow', ['tp']),
      b('resizeBitmapFileRetainRatio', ['/sdcard/a.png', '/sdcard/b.png', '512']),
      b('resizeBitmapFileToCircle', ['/sdcard/a.png', '/sdcard/c.png']),
      b('cropBitmapFileFromCenter', ['/sdcard/a.png', '/sdcard/d.png', '100', '50']),
      b('rotateBitmapFile', ['/sdcard/a.png', '/sdcard/e.png', '90']),
      b('scaleBitmapFile', ['/sdcard/a.png', '/sdcard/e.png', '2', '2']),
      b('skewBitmapFile', ['/sdcard/a.png', '/sdcard/e.png', '0.1', '0']),
      b('setBitmapFileColorFilter', ['/sdcard/a.png', '/sdcard/e.png', '0xFFFF0000']),
      b('setBitmapFileBrightness', ['/sdcard/a.png', '/sdcard/e.png', '20']),
      b('setBitmapFileContrast', ['/sdcard/a.png', '/sdcard/e.png', '1.5']),
      b('calendarViewSetDate', ['cal', '0']),
      b('calendarViewSetMinDate', ['cal', '0']),
      b('calnedarViewSetMaxDate', ['cal', '99999999999']),
      b('setVarString', ['txt', Block(op: 'getResStr', params: ['app_name'])]),
      b('fileSetFileName', ['dados', 'outro']),
      b('fabSize', ['MINI']),
      b('setVarString', ['txt', Block(op: 'fileGetName', params: ['arq'])]),
      b('customToast', ['oi', '0xFFFFFFFF', '14', '0xFF000000', '8', 'TOP']),
      b('Dialog SetIcon', ['dlg', 'icone']),
      b('setRating', ['estrelas', '3']),
      b('timepickerSetIs24Hour', ['hora', 'true']),
      b('switchStr', ['txt'], [b('caseStrAnd', ['a']), b('caseStr', ['b'], [b('doToast', ['ab'])])]),
      b('if', [Block(op: 'instanceOfOperator', params: ['txt', 'String'])], [b('doToast', ['é texto'])]),
      b('CommandBlockJava', ['x', '0', '0', '0', 'add'], [b('doToast', ['comando'])]),
    ]);
    final probs = CodeGen.problems(p);
    print(probs.join('\n'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in CodeGen.generate(p).entries) {
        final f = File('$out/${e.key}')..createSync(recursive: true);
        final v = e.value;
        if (v is String) f.writeAsStringSync(v); else f.writeAsBytesSync(v as List<int>);
      }
    }
    expect(probs, isEmpty);
  });
}
