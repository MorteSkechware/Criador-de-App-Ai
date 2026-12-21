import 'dart:convert';
import 'dart:typed_data';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

// Daniel (21/12): ao restaurar um projeto do Sketchware Pro faltavam coisas do projeto interno.
// O AndroidManifest Manager do Pro (data/Injection/androidmanifest) não vinha: atributos das telas e do app,
// XML dentro de cada <activity> e a tela que abre o app. Sons em files/resource/raw também ficavam de fora.

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));
String _act(String name) => jsonEncode({'fileName': name, 'fileType': 0, 'keyboardSetting': 0, 'options': 0, 'orientation': 0, 'theme': -1});

AppProject _restore() {
  final src = SwSource(name: 'x', origin: 'x', texts: {
    'project': jsonEncode({'my_app_name': 'Teste', 'my_sc_pkg_name': 'com.teste.manifesto'}),
    'file': '@activity\n${_act('main')}\n${_act('splash')}',
    'view': '@main.xml\n@splash.xml\n',
    'logic': '',
  }, dataFiles: {
    'Injection/androidmanifest/attributes.json': _b(jsonEncode([
      {'name': 'MainActivity', 'value': 'android:windowSoftInputMode="adjustResize"'},
      {'name': 'SplashActivity', 'value': 'android:theme="@style/AppTheme.FullScreen"'},
      {'name': '_application_attrs', 'value': 'android:usesCleartextTraffic="true"'},
      {'name': '_application_permissions', 'value': 'android:name="android.permission.POST_NOTIFICATIONS"'},
    ])),
    'Injection/androidmanifest/activities_components.json': _b(jsonEncode([
      {'name': 'MainActivity', 'value': '<meta-data android:name="tela" android:value="principal" />'},
    ])),
    'Injection/androidmanifest/activity_launcher.txt': _b('splash'),
    'files/resource/raw/clique.mp3': Uint8List.fromList(List.generate(64, (i) => i)),
  });
  expect(SwSource.wantedData('Injection/androidmanifest/attributes.json'), isTrue);
  expect(SwSource.wantedData('files/resource/raw/clique.mp3'), isTrue);
  return SketchwareImport.convert(src).project;
}

String _tag(String xml, String act) {
  final i = xml.indexOf('android:name=".$act"');
  return xml.substring(xml.lastIndexOf('<activity', i), xml.indexOf('>', i) + 1);
}

void main() {
  test('restaurar traz o AndroidManifest Manager e os sons do Pro', () {
    final p = _restore();
    expect(p.manifestAttrs, hasLength(4));
    expect(p.activityXml['MainActivity'], contains('meta-data'));
    expect(p.launcher, 'splash');
    expect(p.sounds.keys, contains('clique'));

    final m = '${CodeGen.generate(p)['AndroidManifest.xml']}';
    expect(_tag(m, 'MainActivity'), contains('android:windowSoftInputMode="adjustResize"'));
    expect(_tag(m, 'MainActivity'), contains('android:exported="false"'), reason: 'a splash é que abre o app');
    expect(_tag(m, 'SplashActivity'), contains('android:theme="@style/AppTheme.FullScreen"'));
    expect(_tag(m, 'SplashActivity'), contains('android:exported="true"'));
    final splash = m.substring(m.indexOf('android:name=".SplashActivity"'));
    expect(splash.substring(0, splash.indexOf('</activity>')), contains('android.intent.category.LAUNCHER'));
    expect(m, contains('<meta-data android:name="tela" android:value="principal" />'));
    expect(m, contains('android:usesCleartextTraffic="true"'));
    expect(m, contains('<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />'));
    expect('LAUNCHER'.allMatches(m), hasLength(1));
  });

  test('salva no projeto e volta igual pelo .swb', () {
    final p = _restore();
    final back = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(back.manifestAttrs, p.manifestAttrs);
    expect(back.activityXml, p.activityXml);
    expect(back.launcher, 'splash');
    final q = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    expect(q.manifestAttrs, p.manifestAttrs);
    expect(q.activityXml, p.activityXml);
    expect(q.launcher, 'splash');
  });

  test('projeto sem AndroidManifest Manager continua igual (main abre o app)', () {
    final p = AppProject(id: 'a', name: 'A', packageName: 'com.teste.a');
    final m = '${CodeGen.generate(p)['AndroidManifest.xml']}';
    expect(m, contains('android:theme="@style/AppTheme">'));
    expect(_tag(m, 'MainActivity'), contains('android:exported="true"'));
  });
}
