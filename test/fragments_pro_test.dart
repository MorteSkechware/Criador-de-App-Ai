import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/core/sketchware/sketchware_diagnosis.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/apk_builder.dart';
import 'package:criador_apps_ia/services/app_ideas.dart';
import 'package:criador_apps_ia/services/block_java.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/fragment_java.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/widgets/new_screen_dialog.dart';
import 'package:criador_apps_ia/screens/screen_settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppAction _b(String op, List<Object?> params, {List<AppAction>? sub}) => AppAction.ofBlock(Block(op: op, params: params, sub1: sub));
Block _r(String op, List<Object?> params) => Block(op: op, params: params);
AppAction _toast(String t) => AppAction(type: ActionType.toast, text: t);
AppAction _java(String code) => AppAction(type: ActionType.java, code: code);

/// Tela com quase tudo que o gerador escreve: serve para conferir os mesmos blocos dentro de um Fragment.
AppScreen _full(String name) => AppScreen(
      name: name,
      fab: true,
      onFab: [_toast('fab')],
      rootId: 'linear1',
      components: [
        AppComponent(id: 'texto', type: CompType.text, text: 'Oi'),
        AppComponent(id: 'campo', type: CompType.input),
        AppComponent(id: 'botao', type: CompType.button, text: 'Ok', events: {
          EventType.click: [
            AppAction(type: ActionType.back),
            AppAction(type: ActionType.openUrl, text: 'https://x.com'),
            AppAction(type: ActionType.shareText, text: 'oi'),
            AppAction(type: ActionType.dialog, text: 'a', text2: 'b'),
            AppAction(type: ActionType.save, key: 'k', text: '{campo}'),
            AppAction(type: ActionType.vibrate, number: 50),
            AppAction(type: ActionType.goTo, screen: 'main'),
          ],
        }),
        AppComponent(id: 'lista', type: CompType.list, items: 'a\nb', saveItems: true, events: {
          EventType.itemClick: [_toast('{item}')],
        }),
        AppComponent(id: 'escolha', type: CompType.spinner, items: 'a\nb'),
        AppComponent(id: 'pagina', type: CompType.web, text: 'https://x.com'),
        AppComponent(id: 'reciclada', type: CompType.recycler),
        AppComponent(id: 'filme', type: CompType.video),
        AppComponent(id: 'sugestoes', type: CompType.autoComplete, items: 'a\nb'),
        AppComponent(id: 'puxar', type: CompType.swipeRefresh),
        AppComponent(id: 'abas', type: CompType.tabLayout, items: 'Um\nDois'),
        AppComponent(id: 'painel', type: CompType.linearV),
      ],
      vars: [
        for (final k in const [
          VarKind.intent, VarKind.file, VarKind.dialog, VarKind.vibrator, VarKind.progressDialog, VarKind.textToSpeech, //
          VarKind.speechToText, VarKind.requestNetwork, VarKind.filePicker, VarKind.camera, VarKind.gyroscope, VarKind.bluetooth,
          VarKind.locationManager, VarKind.datePickerDialog, VarKind.timePickerDialog, VarKind.timer, VarKind.calendar,
        ])
          ScreenVar(kind: k, name: 'v_${k.name}'),
        ScreenVar(kind: VarKind.bottomSheet, name: 'gaveta', extra: 'painel', events: {'onDismiss': [_toast('fechou')]}),
        ScreenVar(kind: VarKind.floatingMenu, name: 'bolha', extra: 'painel'),
      ],
      activityEvents: {
        for (final n in AppScreen.activityEventNames.keys) n: [_toast(n)],
      },
      funcs: [ScreenFunc(name: 'somar', spec: 'somar %d.a', actions: [_toast('x')])],
      onOpen: [
        _b('copyToClipboard', ['x']),
        // código colado de uma Activity do Sketchware
        _java('final Context ctx = this;\n'
            'new AlertDialog.Builder(this).setTitle("a // this").setPositiveButton("ok", new DialogInterface.OnClickListener() {\n'
            '    @Override public void onClick(DialogInterface d, int w) {\n'
            '        Object o = this;\n'
            '        ${AppScreen(name: name).activity}.this._somar(1);\n'
            '        Toast.makeText(${AppScreen(name: name).activity}.this, "x", Toast.LENGTH_SHORT).show();\n'
            '        startActivityForResult(new Intent(Intent.ACTION_VIEW), RESULT_OK);\n'
            '    }\n'
            '});\n'
            'SharedPreferences sp = getSharedPreferences("a", Activity.MODE_PRIVATE);\n'
            'android.app.AlarmManager am = (android.app.AlarmManager) getSystemService(ALARM_SERVICE);\n'
            'getWindow().setStatusBarColor(0xFF000000); setTitle("t"); linear1.setPadding(0, 0, 0, 0);\n'
            'if (getSupportActionBar() != null) getSupportActionBar().hide();\n'
            'View v = getLayoutInflater().inflate(R.layout.main, null);\n'
            'int c = getColor(android.R.color.black); String s = getString(R.string.app_name);\n'
            'runOnUiThread(new Runnable() { @Override public void run() { getWindow(); } });\n'
            'overridePendingTransition(0, 0); _toolbar.setTitle("x"); _coordinator.getId();'),
      ],
    );

AppProject fragmentProject() {
  final p = AppProject(id: 'frag', name: 'Fragmentos', packageName: 'com.teste.fragmentos');
  final main = p.screens.first;
  main.components.addAll([
    AppComponent(id: 'abas', type: CompType.tabLayout),
    AppComponent(id: 'paginas', type: CompType.viewPager, height: 300),
    AppComponent(id: 'caixa', type: CompType.linearV, height: 200),
    AppComponent(id: 'abrir', type: CompType.button, text: 'Abrir', events: {
      EventType.click: [
        AppAction(type: ActionType.goTo, screen: 'inicio_fragment'),
        AppAction(type: ActionType.goTo, screen: 'aviso_dialog_fragment'),
        AppAction(type: ActionType.goTo, screen: 'opcoes_bottomdialog_fragment'),
        _b('dialogFragmentShow', ['opcoes_bottomdialog_fragment']),
        _b('fragmentShow', ['caixa', 'inicio_fragment']),
        _b('intentSetScreen', ['ir', 'InicioFragmentActivity']),
        _b('startActivity', ['ir']),
      ],
    }),
    AppComponent(id: 'desenho', type: CompType.patternLock, events: {
      EventType.patternStart: [_toast('começou')],
      EventType.patternProgress: [_b('doToast', [Block(op: 'getArg', spec: 'pattern', type: 's')])],
      EventType.patternDone: [
        _b('doToast', [_r('patternToSha1', ['desenho', Block(op: 'getArg', spec: 'pattern', type: 's')])]),
        _b('doToast', [_r('patternToString', ['desenho', 'pattern'])]),
        _b('patternSetViewMode', ['desenho', 'WRONG']),
      ],
      EventType.patternClear: [_toast('limpou')],
    }),
  ]);
  main.vars.addAll([
    ScreenVar(kind: VarKind.intent, name: 'ir'),
    ScreenVar(kind: VarKind.fragmentAdapter, name: 'telas', events: {
      'onTabAdded': [
        _b('if', [_r('=', [Block(op: 'getArg', spec: 'position', type: 'd'), '0'])], sub: [_b('returnTitle', ['Início'])]),
        _b('returnTitle', ['Outra']),
      ],
      'onFragmentAdded': [_b('returnFragment', ['inicio_fragment'])],
    }),
  ]);
  main.onOpen.addAll([
    _b('pagerSetFragmentAdapter', ['paginas', 'telas', '2']),
    _b('setupWithViewPager', ['abas', 'paginas']),
    _b('patternSetDotCount', ['desenho', '4']),
    _b('patternSetNormalStateColor', ['desenho', '0xFF000000']),
    _b('patternSetCorrectStateColor', ['desenho', '0xFF00FF00']),
    _b('patternSetWrongStateColor', ['desenho', '0xFFFF0000']),
    _b('patternLockClear', ['desenho']),
    _b('doToast', [_r('patternToMD5', ['desenho', ''])]),
  ]);
  p.screens.addAll([_full('inicio_fragment'), _full('aviso_dialog_fragment'), _full('opcoes_bottomdialog_fragment'), _full('comum')]);
  // Fragment com páginas dentro dele
  p.screens.add(AppScreen(name: 'abas_fragment', components: [AppComponent(id: 'pg', type: CompType.viewPager)], vars: [
    ScreenVar(kind: VarKind.fragmentAdapter, name: 'telas', events: {
      'onFragmentAdded': [_b('returnFragment', ['InicioFragmentActivity'])],
    }),
  ], onOpen: [
    _b('pagerSetFragmentAdapter', ['pg', 'telas', '1']),
  ]));
  return p;
}

void _write(AppProject p, String dir) {
  for (final e in CodeGen.generate(p).entries) {
    final f = File('$dir/${e.key}')..createSync(recursive: true);
    e.value is String ? f.writeAsStringSync(e.value as String) : f.writeAsBytesSync(e.value as List<int>);
  }
}

AppProject _roundTrip(AppProject p) =>
    SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;

Uint8List _utf(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  test('o final do nome diz o tipo da tela, como no Sketchware Pro', () {
    expect(AppScreen(name: 'main').type, ScreenType.activity);
    expect(AppScreen(name: 'home_fragment').type, ScreenType.fragment);
    expect(AppScreen(name: 'home_dialog_fragment').type, ScreenType.dialogFragment);
    expect(AppScreen(name: 'home_bottomdialog_fragment').type, ScreenType.bottomSheet);
    expect(AppScreen(name: 'home_fragment').activity, 'HomeFragmentActivity');
    final p = AppProject(id: 'n', name: 'N', packageName: 'com.a.b');
    expect(newScreenName(p, 'Início', ScreenType.fragment), 'inicio_fragment');
    p.screens.add(AppScreen(name: 'inicio_fragment'));
    expect(newScreenName(p, 'Início', ScreenType.fragment), 'inicio2_fragment');
    expect(newScreenName(p, 'Main', ScreenType.activity), 'main2');
  });

  test('Fragment, DialogFragment e BottomSheet: classe certa, fora do manifesto e sem problema', () {
    final p = fragmentProject();
    expect(CodeGen.problems(p), isEmpty);
    final f = CodeGen.generate(p);
    String java(String c) => '${f['src/com/teste/fragmentos/$c.java']}';
    expect(java('InicioFragmentActivity'), contains('extends androidx.fragment.app.Fragment {'));
    expect(java('AvisoDialogFragmentActivity'), contains('extends androidx.fragment.app.DialogFragment {'));
    expect(java('OpcoesBottomdialogFragmentActivity'), contains('BottomSheetDialogFragment {'));
    final ini = java('InicioFragmentActivity');
    expect(ini, contains('_view = _inflater.inflate(R.layout.inicio_fragment, _container, false);'));
    expect(ini, contains('final Context ctx = _act;'));
    expect(ini, contains('Object o = this;')); // dentro do listener, "this" é o listener
    expect(ini, contains('"a // this"'));
    expect(ini, contains('InicioFragmentActivity.this._somar(1);'));
    expect(ini, contains('Toast.makeText(_act, "x"'));
    expect(ini, contains('Context.ALARM_SERVICE'));
    expect(ini, isNot(contains('        setContentView(')));
    final man = '${f['AndroidManifest.xml']}';
    expect(man, isNot(contains('FragmentActivity" android:label')));
    expect(man, contains('.${FragmentJava.hostClass}"'));
    expect(man, contains('.ComumActivity'));
    expect(f['src/com/teste/fragmentos/${FragmentJava.hostClass}.java'], isNotNull);
    expect(java('MainActivity'), contains('class TelasFragmentAdapter extends androidx.fragment.app.FragmentStatePagerAdapter'));
    expect(java('MainActivity'), contains('if (true) return new InicioFragmentActivity();'));
    expect(java('AbasFragmentActivity'), contains('getChildFragmentManager()'));
    final out = Platform.environment['FRAG_OUT'];
    if (out != null) {
      _write(p, '$out/frag');
      _write(_roundTrip(p), '$out/frag_volta');
    }
  });

  test('app só com Fragment avisa que falta uma tela para abrir', () {
    final p = AppProject(id: 'n', name: 'N', packageName: 'com.a.b');
    p.screens
      ..clear()
      ..add(AppScreen(name: 'home_fragment'));
    expect(CodeGen.problems(p).join(), contains('precisa de uma tela Activity'));
  });

  test('blocos de Fragment avisam quando a tela escolhida é de outro tipo ou fora do evento', () {
    final p = fragmentProject();
    String? check(String op, List<Object?> a) => CodeGen.checkAction(p, p.screens.first, _b(op, a));
    expect(check('fragmentShow', ['caixa', 'comum']), contains('precisa ser Fragment'));
    expect(check('dialogFragmentShow', ['inicio_fragment']), contains('DialogFragment ou BottomSheet'));
    expect(check('returnFragment', ['inicio_fragment']), contains('onFragmentAdded'));
    expect(BlockJava.options(p, p.screens.first, 'fragment'), ['inicio_fragment', 'abas_fragment']);
  });

  test('.swb: Fragments, FragmentAdapter e eventos do PatternLock vão e voltam', () {
    final e = SketchwareExport.export(fragmentProject());
    final logic = SketchwareImport.decrypt(e.files['data/logic']!);
    expect(logic, contains('"type":27'));
    expect(logic, contains('onPatternLockProgress'));
    expect(logic, contains('"InicioFragmentActivity"')); // o Pro guarda a classe da tela
    expect(logic, isNot(contains('%m.fragment ')));
    final back = _roundTrip(fragmentProject());
    expect(back.screen('opcoes_bottomdialog_fragment')!.type, ScreenType.bottomSheet);
    final m = back.screen('main')!;
    expect(m.vars.firstWhere((v) => v.name == 'telas').events.keys, {'onTabAdded', 'onFragmentAdded'});
    expect(m.all.firstWhere((c) => c.id == 'desenho').events.keys,
        {EventType.patternStart, EventType.patternProgress, EventType.patternDone, EventType.patternClear});
    expect(CodeGen.problems(back), isEmpty);
    expect(RegExp(FragmentJava.hostClass).allMatches(CodeGen.manifest(back)).length, 1);
  });

  test('YouTube: blocos do Pro preparam e tocam o vídeo', () {
    final p = AppProject(id: 'y', name: 'Y', packageName: 'com.a.y');
    p.screens.first
      ..components.add(AppComponent(id: 'video', type: CompType.youtube))
      ..onOpen.addAll([
        _b('YTPVLifecycle', ['video']),
        _b('YTPVSetListener', ['video', 'https://youtu.be/aqz-KE-bpKQ'], sub: [_toast('pronto')]),
        _b('YTPVSetListenerAutoplay', ['video', 'aqz-KE-bpKQ']),
      ]);
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, p.screens.first);
    expect(java, contains('getLifecycle().addObserver(video);'));
    expect(java, contains('youTubePlayer.cueVideo(_videoId("https://youtu.be/aqz-KE-bpKQ"), 0);'));
    expect(java, contains('youTubePlayer.loadVideo('));
    expect(java, contains('private String _videoId('));
    expect(java, contains('extends androidx.appcompat.app.AppCompatActivity'));
    final out = Platform.environment['FRAG_OUT'];
    if (out != null) _write(p, '$out/youtube');
    final back = _roundTrip(p);
    expect(back.screens.first.onOpen.map((a) => a.block?.op), containsAll(['YTPVLifecycle', 'YTPVSetListener', 'YTPVSetListenerAutoplay']));
  });

  group('.swb completo do Pro', () {
    AppProject import(Map<String, Uint8List> data, {List<String>? notes, Map<String, Uint8List> root = const {}}) {
      final base = SketchwareExport.export(AppProject(id: 's', name: 'S', packageName: 'com.a.s')).files;
      final a = Archive();
      ({...base, for (final e in data.entries) 'data/${e.key}': e.value, ...root}).forEach((k, v) => a.addFile(ArchiveFile(k, v.length, v)));
      final r = SketchwareImport.convert(SketchwareImport.fromSwb(Uint8List.fromList(ZipEncoder().encode(a)), 's.swb'));
      notes?.addAll(r.notes);
      return r.project;
    }

    final jar = Uint8List.fromList(ZipEncoder().encode(Archive()..addFile(ArchiveFile('a/B.class', 3, [1, 2, 3]))));
    final data = {
      'proguard': _utf('{"enabled":"true","shrink":"false","debug":"false"}'),
      'proguard-rules.pro': _utf('-keep class com.a.s.** { *; }'),
      'files/java/Util.kt': _utf('package com.a.s\n\nobject Util { fun a() = 1 }\n'),
      'files/library/jar/minha-lib.jar': jar,
      'files/service/Musica.java': _utf('package com.a.s;\nimport android.app.Service;\nimport android.content.Intent;\nimport android.os.IBinder;\n'
          'public class Musica extends Service { public IBinder onBind(Intent i) { return null; } }'),
      'files/broadcast/Alarme.java': _utf('package com.a.s;\nimport android.content.*;\n'
          'public class Alarme extends BroadcastReceiver { public void onReceive(Context c, Intent i) {} }'),
      'service': _utf('["Musica"]'),
      'broadcast': _utf('["Alarme","NaoVeio"]'),
    };

    test('ProGuard, Kotlin, .jar, service e broadcast entram no projeto e no manifesto', () {
      final notes = <String>[];
      final p = import(data, notes: notes);
      expect(p.proguardOn, isTrue);
      expect(p.proguardRules, contains('-keep class com.a.s'));
      expect(p.kotlinFiles.keys, ['Util.kt']);
      expect(p.jars.keys, ['minha-lib.jar']);
      expect(p.javaFiles.keys, containsAll(['Musica.java', 'Alarme.java']));
      final man = CodeGen.manifest(p);
      expect(RegExp('<service android:name=".Musica"').allMatches(man).length, 1);
      expect(RegExp('<receiver android:name=".Alarme" android:exported="true"').allMatches(man).length, 1);
      expect(man, contains('<action android:name="Alarme" />'));
      expect(man, isNot(contains('NaoVeio')));
      expect(notes.join('\n'), contains('NaoVeio'));
      expect(CodeGen.problems(p), isEmpty);
      // nada se perde ao salvar o projeto nem ao voltar para o Sketchware
      for (final q in [AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>), _roundTrip(p)]) {
        expect(q.proguard['shrink'], 'false');
        expect(q.proguardRules, p.proguardRules);
        expect(q.kotlinFiles, p.kotlinFiles);
        expect(q.jars, p.jars);
        expect(q.javaFiles.keys.toSet(), p.javaFiles.keys.toSet());
        expect(RegExp('<receiver android:name=".Alarme"').allMatches(CodeGen.manifest(q)).length, 1);
      }
    });

    test('na nuvem: plugin do Kotlin, ProGuard ligado e o .jar em libs', () {
      final g = GradleExport.files(import(data));
      expect(g['build.gradle'], contains("org.jetbrains.kotlin.android' version"));
      expect(g['app/build.gradle'], contains("id 'org.jetbrains.kotlin.android'"));
      expect(g['app/build.gradle'], contains('minifyEnabled true'));
      expect(g['app/build.gradle'], contains("jvmTarget = '1.8'"));
      expect(g['app/proguard-rules.pro'], allOf(contains('-keep class com.a.s'), contains('-dontshrink')));
      expect(g['app/libs/minha-lib.jar'], jar);
      expect(g['app/src/main/java/com/a/s/Util.kt'], contains('object Util'));
      expect(ApkBuilder.kotlinMessage, contains('Compilar na nuvem'));
      final plain = GradleExport.files(AppProject(id: 's', name: 'S', packageName: 'com.a.s'));
      expect(plain['app/build.gradle'], allOf(contains('minifyEnabled false'), isNot(contains('kotlin'))));
      final out = Platform.environment['FRAG_OUT'];
      if (out != null) {
        for (final e in g.entries) {
          final f = File('$out/gradle/${e.key}')..createSync(recursive: true);
          e.value is String ? f.writeAsStringSync(e.value as String) : f.writeAsBytesSync(e.value as List<int>);
        }
      }
    });

    test('chave e senha não entram; .jar estragado e bibliotecas locais do backup', () {
      final notes = <String>[];
      final p = import({
        'files/library/jar/ruim.jar': _utf('não é zip'),
        'files/assets/minha.keystore': _utf('segredo'),
        'local_library': _utf('[{"name":"lib1"}]'),
      }, notes: notes);
      expect(p.jars, isEmpty);
      expect(p.assets, isEmpty);
      expect(notes.join('\n'), contains('ruim.jar'));
      final a = Archive();
      ({
        ...SketchwareExport.export(AppProject(id: 's', name: 'S', packageName: 'com.a.s')).files,
        'local_libs/lib1/classes.jar': jar,
        'local_libs/../fora/classes.jar': jar,
      }).forEach((k, v) => a.addFile(ArchiveFile(k, v.length, v)));
      final src = SketchwareImport.fromSwb(Uint8List.fromList(ZipEncoder().encode(a)), 's.swb');
      expect(src.localLibs.keys, ['lib1']);
    });

    test('diagnóstico: Fragment não é mais um problema; Kotlin avisa', () {
      final src = SketchwareImport.fromSwb(SketchwareExport.export(fragmentProject()).swb, 'x.swb');
      final d = SketchwareDiagnosis.of(src);
      expect(d.issues.map((i) => i.title).join('\n'), isNot(contains('Fragment')));
      expect(d.canCompile, isTrue);
    });
  });

  testWidgets('Nova tela: tipo Fragment esconde as barras e vira nome_fragment; Empty é tela cheia', (t) async {
    ({String title, ScreenKind kind, ScreenType type, ScreenFeatures features, CustomPreset preset})? r;
    await t.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) => Scaffold(body: TextButton(onPressed: () async => r = await askNewScreen(ctx), child: const Text('nova')))),
    ));
    Future<void> tap(String key) async {
      await t.ensureVisible(find.byKey(ValueKey(key)));
      await t.tap(find.byKey(ValueKey(key)));
      await t.pumpAndSettle();
    }

    await t.tap(find.text('nova'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('newScreenTitle')), 'Home');
    await tap('screenType:fragment');
    expect(find.byKey(const ValueKey('newScreenFeature:toolbar')), findsNothing);
    expect(find.byKey(const ValueKey('newScreenFeature:fab')), findsOneWidget);
    expect(find.byKey(const ValueKey('newScreenKind:empty')), findsNothing);
    await t.tap(find.text('Criar'));
    await t.pumpAndSettle();
    expect(r?.type, ScreenType.fragment);

    await t.tap(find.text('nova'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('newScreenTitle')), 'Cheia');
    await tap('newScreenKind:empty');
    await t.tap(find.text('Criar'));
    await t.pumpAndSettle();
    expect(r?.features, (statusBar: false, toolbar: false, drawer: false, fab: false));
    expect(AppIdeas.buildScreen(ScreenKind.text, name: 'x', title: 'X').components.length, 7);
  });

  testWidgets('Editar um Fragment só mostra o que ele tem', (t) async {
    final p = fragmentProject();
    await t.pumpWidget(MaterialApp(home: ScreenSettingsPage(project: p, screen: p.screen('inicio_fragment'))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('optFab')), findsOneWidget);
    expect(find.byKey(const ValueKey('optToolbar')), findsNothing);
    expect(find.byKey(const ValueKey('optOrientation')), findsNothing);
    expect(t.takeException(), isNull);
  });
}
