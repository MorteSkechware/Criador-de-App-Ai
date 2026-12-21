import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/apk_builder.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';

/// Projeto com a paleta nova do Sketchware Pro (AndroidX, Library e Google).
AppProject paletteProject({bool google = true}) {
  final p = AppProject(id: 'pal', name: 'Paleta', packageName: 'com.teste.paleta');
  p.screens..clear()..add(AppScreen(name: 'main', title: 'Paleta', components: [
    AppComponent(id: 'cartao1', type: CompType.cardView, padding: 12, children: [
      AppComponent(id: 'titulo', type: CompType.text, text: 'Dentro do CardView'),
    ]),
    AppComponent(id: 'collapsing1', type: CompType.collapsingToolbar, children: [
      AppComponent(id: 'sub', type: CompType.text, text: 'Topo'),
    ]),
    AppComponent(id: 'pattern1', type: CompType.patternLock, events: {
      EventType.patternDone: [AppAction(type: ActionType.toast, text: 'ok')],
    }),
    AppComponent(id: 'letras', type: CompType.waveSideBar, events: {
      EventType.letterSelected: [AppAction(type: ActionType.toast, text: 'letra')],
    }),
    AppComponent(id: 'codigo', type: CompType.codeView, text: 'int x = 1;', textSize: 13),
    AppComponent(id: 'otp1', type: CompType.otp, max: 6),
    if (google) ...[
      AppComponent(id: 'anim', type: CompType.lottie, text: 'https://exemplo.com/a.json'),
      AppComponent(id: 'anuncio', type: CompType.adView),
      AppComponent(id: 'mapa', type: CompType.mapView),
      AppComponent(id: 'entrar', type: CompType.signIn),
      AppComponent(id: 'video', type: CompType.youtube, text: 'https://youtu.be/aqz-KE-bpKQ'),
    ],
  ]));
  return p;
}

void main() {
  test('paleta do Pro: XML/Java/manifesto de CardView, Collapsing, Library e Google', () {
    final p = paletteProject();
    final f = CodeGen.generate(p);
    final xml = '${f['res/layout/main.xml']}';
    expect(xml, contains('xmlns:app="http://schemas.android.com/apk/res-auto"'));
    expect(xml, contains('<androidx.cardview.widget.CardView'));
    expect(xml, contains('app:cardCornerRadius="8dp"'));
    expect(xml, contains('<com.google.android.material.appbar.CollapsingToolbarLayout'));
    expect(xml, contains('<criador.widget.PatternLockView'));
    expect(xml, contains('<criador.widget.WaveSideBar'));
    expect(xml, contains('android:typeface="monospace"'));
    expect(xml, contains('android:maxLength="6"'));
    expect(xml, contains('app:lottie_url="https://exemplo.com/a.json"'));
    expect(xml, contains('app:adUnitId="ca-app-pub-3940256099942544/6300978111"'));
    expect(xml, contains('app:videoId="aqz-KE-bpKQ"'));
    expect(f['src/criador/widget/PatternLockView.java'], isNotNull);
    expect(f['src/criador/widget/WaveSideBar.java'], isNotNull);
    final java = '${f['src/com/teste/paleta/MainActivity.java']}';
    expect(java, contains('setOnPatternListener'));
    expect(java, contains('setOnSelectIndexItemListener'));
    expect(java, contains('loadAd('));
    final man = '${f['AndroidManifest.xml']}';
    expect(man, contains('com.google.android.gms.ads.APPLICATION_ID'));
    expect(man, contains('android.permission.INTERNET'));
    expect(CodeGen.usesAndroidx(p), isTrue);
    expect(CodeGen.libModules(p), {'lottie', 'admob', 'maps', 'gauth', 'youtube'});
    // na nuvem as bibliotecas entram sozinhas
    final g = '${GradleExport.files(p)['app/build.gradle']}';
    for (final d in ['com.airbnb.android:lottie', 'play-services-ads', 'play-services-maps', 'play-services-auth', 'androidyoutubeplayer:core']) {
      expect(g, contains(d));
    }
    expect(ApkBuilder.needsCloudMessage(CodeGen.libModules(p)), contains('Compilar na nuvem'));
    expect(CodeGen.problems(p), isEmpty);
    // arquivos para compilar de verdade (javac com android.jar), quando pedido
    final out = Platform.environment['PALETTE_OUT'];
    if (out != null) {
      final q = CodeGen.generate(paletteProject(google: false));
      for (final e in q.entries) {
        final file = File('$out/${e.key}')..createSync(recursive: true);
        e.value is String ? file.writeAsStringSync(e.value as String) : file.writeAsBytesSync(e.value as List<int>);
      }
    }
  });

  test('paleta do Pro: .swb leva os tipos do Pro e volta igual', () {
    final p = paletteProject();
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    final types = {for (final c in back.screen('main')!.all) c.id: c.type};
    expect(types['pattern1'], CompType.patternLock);
    expect(types['letras'], CompType.waveSideBar);
    expect(types['codigo'], CompType.codeView);
    expect(types['otp1'], CompType.otp);
    expect(types['anim'], CompType.lottie);
    expect(types['anuncio'], CompType.adView);
    expect(types['mapa'], CompType.mapView);
    expect(types['entrar'], CompType.signIn);
    expect(types['video'], CompType.youtube);
    expect(types['collapsing1'], CompType.collapsingToolbar);
  });

  test('id do YouTube a partir do link', () {
    expect(youtubeId('https://www.youtube.com/watch?v=aqz-KE-bpKQ&t=3'), 'aqz-KE-bpKQ');
    expect(youtubeId('https://youtu.be/aqz-KE-bpKQ'), 'aqz-KE-bpKQ');
    expect(youtubeId('aqz-KE-bpKQ'), 'aqz-KE-bpKQ');
    expect(youtubeId('nada'), '');
  });
}
