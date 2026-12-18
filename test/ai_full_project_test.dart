import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/ai_project_check.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// Resposta da IA para "app de fotos com lembrete": telas, More Block, evento da tela,
/// classe Java (serviço), permissões e manifesto, tudo de uma vez.
Map<String, dynamic> _app() => {
      'summary': 'Fotos com lembrete.',
      'name': 'Fotos',
      'color': '#6750A4',
      'darkTheme': false,
      'useAndroidx': false,
      'permissions': ['CAMERA', 'android.permission.POST_NOTIFICATIONS'],
      'manifestApp': '<meta-data android:name="tema" android:value="claro" />',
      'javaFiles': [
        {
          'name': 'Lembrete',
          'code': 'import android.app.Service;\nimport android.content.Intent;\nimport android.os.IBinder;\n'
              'public class Lembrete extends Service {\n  public IBinder onBind(Intent i) { return null; }\n}\n',
        },
      ],
      'screens': [
        {
          'name': 'main',
          'title': 'Fotos',
          'components': [
            {'id': 'titulo', 'type': 'text', 'text': 'Fotos', 'children': [], 'events': []},
            {'id': 'btn_foto', 'type': 'button', 'text': 'Tirar foto', 'children': [], 'events': []},
            {'id': 'btn_lista', 'type': 'button', 'text': 'Minhas fotos', 'children': [], 'events': []},
          ],
          'onOpen': [],
          'vars': [
            {'kind': 'intent', 'name': 'intent', 'extra': ''},
            {'kind': 'number', 'name': 'total', 'extra': ''},
          ],
          'onOpenBlocks': [
            {'op': 'definedFunc', 'spec': 'contar', 'type': ' ', 'args': [], 'inside': [], 'otherwise': []},
          ],
          'logic': [
            {
              'target': 'btn_foto',
              'event': 'click',
              'blocks': [
                {
                  'op': 'addSourceDirectly',
                  'args': [
                    'ExecutorService ex = Executors.newSingleThreadExecutor();\n'
                        'startActivityForResult(new Intent(MediaStore.ACTION_IMAGE_CAPTURE), 1);'
                  ],
                  'inside': [],
                  'otherwise': [],
                },
              ],
            },
            {
              'target': 'btn_lista',
              'event': 'click',
              'blocks': [
                {'op': 'intentSetScreen', 'args': ['intent', 'lista'], 'inside': [], 'otherwise': []},
                {'op': 'startActivity', 'args': ['intent'], 'inside': [], 'otherwise': []},
              ],
            },
          ],
          'funcs': [
            {
              'name': 'contar',
              'spec': 'contar',
              'returns': '',
              'blocks': [
                {'op': 'setVarInt', 'args': ['total', '=+(=var:total, 1)'], 'inside': [], 'otherwise': []},
              ],
            },
          ],
          'activityEvents': [
            {
              'event': 'onResume',
              'blocks': [
                {'op': 'doToast', 'args': ['De volta!'], 'inside': [], 'otherwise': []},
              ],
            },
          ],
          'imports': ['java.text.DecimalFormat'],
        },
        {
          'name': 'lista',
          'title': 'Minhas fotos',
          'components': [
            {'id': 'vazio', 'type': 'text', 'text': 'Nenhuma foto ainda.', 'children': [], 'events': []},
            {'id': 'voltar', 'type': 'button', 'text': 'Voltar', 'children': [], 'events': []},
          ],
          'onOpen': [],
          'vars': [],
          'onOpenBlocks': [],
          'logic': [
            {
              'target': 'voltar',
              'event': 'click',
              'blocks': [
                {'op': 'finishActivity', 'args': [], 'inside': [], 'otherwise': []},
              ],
            },
          ],
          'funcs': [],
          'activityEvents': [],
          'imports': [],
        },
      ],
      'customViews': [],
      'images': [],
      'newBlocks': [],
      'resFiles': [],
      'materials': [],
    };

void main() {
  test('o esquema do "Criar app com IA" pede o projeto inteiro', () {
    final sc = AiService.debugSchema(AiTask.createApp)['properties'] as Map;
    expect(sc.keys, containsAll(['javaFiles', 'permissions', 'manifestApp', 'useAndroidx', 'customViews']));
    final screen = ((sc['screens'] as Map)['items'] as Map)['properties'] as Map;
    expect(screen.keys, containsAll(['funcs', 'activityEvents', 'imports', 'logic', 'vars']));
    expect(AiService.targetRules(AppTarget.sketchware, material3: true), allOf(contains('Sketchware Pro'), contains('Material 3')));
  });

  test('a IA cria tudo: More Blocks, eventos, imports, classes Java, permissões e manifesto', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_app(), notes: notes);
    final main = p.screen('main')!;
    expect(main.funcs.single.name, 'contar');
    expect(main.funcs.single.actions, isNotEmpty);
    expect(main.activityEvents['onResume'], isNotEmpty);
    expect(main.imports, containsAll(['java.text.DecimalFormat', 'java.util.concurrent.Executors', 'java.util.concurrent.ExecutorService']));
    expect(main.imports, contains('android.provider.MediaStore'));
    expect(p.javaFiles.keys, ['Lembrete.java']);
    expect(p.permissions, containsAll(['android.permission.CAMERA', 'android.permission.POST_NOTIFICATIONS']));
    expect(p.manifestApp, contains('android:name=".Lembrete"'));
    final man = CodeGen.manifest(p);
    expect('android:name=".Lembrete"'.allMatches(man).length, 1, reason: 'serviço registrado uma vez só');
    expect(man, contains('<meta-data android:name="tema"'));
    expect(man, contains('android.permission.CAMERA'));
    expect(notes.where((n) => n.contains('imports acrescentados')), isNotEmpty);
    expect(CodeGen.problems(p), isEmpty);
    final out = Platform.environment['GEN_OUT']; // GEN_OUT=pasta para testar com javac
    if (out != null) {
      for (final e in CodeGen.generate(p).entries) {
        if (e.value is String) (File('$out/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
  }, skip: false);

  test('o .swb leva imports, More Blocks, eventos, permissões, manifesto e Material 3', () {
    final p = AiService.projectFrom(_app())
      ..material3 = true
      ..target = AppTarget.sketchware;
    expect(CodeGen.styles(p), contains('Theme.Material3.Light'));
    expect(CodeGen.usesAndroidx(p), isTrue);
    final ex = SketchwareExport.export(p);
    expect(String.fromCharCodes(ex.files['data/Injection/androidmanifest/app_components.txt']!), contains('.Lembrete'));
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(ex.swb, 'x.swb')).project;
    final m = back.screen('main')!;
    expect(m.imports, containsAll(['java.text.DecimalFormat', 'java.util.concurrent.Executors']));
    expect(m.funcs.map((f) => f.name), contains('contar'));
    expect(m.activityEvents['onResume'], isNotEmpty);
    expect(back.permissions, contains('android.permission.CAMERA'));
    expect(back.material3, isTrue);
    expect(back.javaFiles.keys, contains('Lembrete.java'));
    final out = Platform.environment['GEN_OUT_M3'];
    if (out != null) {
      for (final e in CodeGen.generate(p).entries) {
        if (e.value is String) (File('$out/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
    final check = AiProjectCheck.run(p);
    expect(check, isEmpty, reason: check.join('\n'));
  });

  test('tipo de projeto e Material 3 ficam salvos no projeto', () {
    final p = AppProject(id: 'x', name: 'X', material3: true, target: AppTarget.sketchware);
    final q = AppProject.fromJson(p.toJson());
    expect(q.material3, isTrue);
    expect(q.target, AppTarget.sketchware);
    expect(AppProject.fromJson(AppProject(id: 'y', name: 'Y').toJson()).target, AppTarget.apk);
  });
}
