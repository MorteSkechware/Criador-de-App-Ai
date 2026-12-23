import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/screens/cloud_build_page.dart';
import 'package:criador_apps_ia/services/build_doctor.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_assistant_test.dart' as assistant;
import 'codegen_test.dart' as cg;
import 'firebase_drawer_test.dart' as fb;
import 'include_test.dart' as inc;
import 'panels_test.dart' as panels;
import 'resources_test.dart' as res;
import 'sketchware_export_test.dart' as swe;

void main() {
  group('Checagem rápida antes de compilar', () {
    test('o código que o Criador gera passa sem nenhum erro (sem alarme falso)', () {
      final apps = {
        'everything': cg.everything(),
        'blocks': cg.blocksApp(),
        'assistant': assistant.app(),
        'firebase+drawer': fb.app(),
        'include': inc.includeApp(),
        'panels': panels.panelsApp(),
        'recursos': res.recursos(),
        'custom': swe.withCustom(),
        'nested': swe.nested(),
      };
      for (final e in apps.entries) {
        final issues = SourceCheck.check(CodeGen.generate(e.value)).where((i) => i.isError).toList();
        expect(issues, isEmpty, reason: '${e.key}: ${issues.join('; ')}');
      }
    });

    test('acha XML quebrado com a linha', () {
      final r = SourceCheck.check({'res/layout/main.xml': '<LinearLayout>\n  <TextView>\n</LinearLayout>', 'res/a.png': Uint8List(4)});
      expect(r, hasLength(1));
      expect(r.first.title, 'XML com erro');
      expect(r.first.path, 'res/layout/main.xml');
      expect(r.first.line, greaterThan(0));
    });

    test('chaves do Java: ignora textos, caracteres e comentários', () {
      const ok = '''
class A {
  // { comentário
  /* } bloco
     { */
  String s = "{ ( \\" ";
  char c = '{';
  char d = '\\'';
  void f() { if (x) { g("}"); } }
}''';
      expect(SourceCheck.braceError(ok), isNull);
      final open = SourceCheck.braceError('class A {\n  void f() {\n}\n');
      expect(open, isNotNull);
      expect(open!.$2, contains('nunca fechado'));
      expect(SourceCheck.braceError('void f() { g(); }}')!.$2, contains('a mais'));
      expect(SourceCheck.braceError('void f() { g(; }')!.$2, contains('fecha'));
    });

    test('manifesto: exported faltando e pacote inválido', () {
      const m =
          '<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.1ruim">'
          '<application><activity android:name=".Main"><intent-filter><action android:name="a"/></intent-filter></activity>'
          '<activity android:name=".Outra" android:exported="false"><intent-filter/></activity>'
          '<activity android:name=".Sem" /></application></manifest>';
      expect(SourceCheck.componentsWithoutExported(m), ['.Main']);
      final r = SourceCheck.check({'AndroidManifest.xml': m});
      expect(r.map((i) => i.title), containsAll(['Nome do pacote inválido', 'android:exported faltando']));
      expect(SourceCheck.manifestIssues(m, targetSdk: 30).map((i) => i.title), isNot(contains('android:exported faltando')));
    });

    test('JSON quebrado', () {
      expect(SourceCheck.checkFile('assets/a.json', '{"a": 1,}').single.title, 'JSON com erro');
      expect(SourceCheck.checkFile('assets/a.json', '{"a": [1, 2]}'), isEmpty);
    });
  });

  group('Reaproveitar o APK', () {
    test('a impressão digital muda só quando algo muda', () {
      final p = cg.everything();
      final a = BuildFingerprint.of(CodeGen.generate(p), {'versionCode': 1});
      expect(BuildFingerprint.of(CodeGen.generate(p), {'versionCode': 1}), a);
      expect(BuildFingerprint.of(CodeGen.generate(p), {'versionCode': 2}), isNot(a));
      p.name = '${p.name} 2';
      expect(BuildFingerprint.of(CodeGen.generate(p), {'versionCode': 1}), isNot(a));
      expect(
        BuildFingerprint.of({
          'a': Uint8List.fromList([1]),
        }, {}),
        isNot(
          BuildFingerprint.of({
            'a': Uint8List.fromList([2]),
          }, {}),
        ),
      );
    });
  });

  group('Permissões explicadas', () {
    test('conhecidas, perigosas e desconhecidas', () {
      expect(PermissionInfo.describe('android.permission.CAMERA').asksUser, isTrue);
      expect(PermissionInfo.describe('android.permission.INTERNET').asksUser, isFalse);
      expect(PermissionInfo.describe('com.x.permission.MEU_NEGOCIO').label, 'Meu negocio');
      final l = PermissionInfo.fromManifest(
        '<uses-permission android:name="android.permission.VIBRATE"/>'
        '<uses-permission android:name="android.permission.CAMERA"/><uses-permission android:name="android.permission.CAMERA"/>',
      );
      expect(l.map((x) => x.label), ['Câmera', 'Vibrar']);
    });
  });

  group('Projeto Gradle (compilar na nuvem)', () {
    test('mapeia src/res/assets, tira o package e põe namespace, catálogo e workflow', () {
      final p = cg.everything()..useAndroidx = true;
      final f = GradleExport.files(p, modules: ['glide', 'camerax', 'mpchart'], jars: {'minhalib_classes': Uint8List(3)});
      final m = f['app/src/main/AndroidManifest.xml'] as String;
      expect(m, isNot(contains('package="')));
      expect(m, isNot(contains('androidx.startup.InitializationProvider')));
      expect(m, contains('android.permission.CAMERA'));
      expect(SourceCheck.xmlError(m), isNull);
      expect(f.keys.where((k) => k.startsWith('app/src/main/java/com/teste/tudo/')), isNotEmpty);
      expect(f.keys.where((k) => k.startsWith('app/src/main/res/layout/')), isNotEmpty);
      expect(f.keys.where((k) => k.startsWith('src/') || k.startsWith('res/')), isEmpty);
      expect(f['app/libs/minhalib_classes.jar'], isA<Uint8List>());
      final g = f['app/build.gradle'] as String;
      expect(g, contains("namespace 'com.teste.tudo'"));
      expect(g, contains("implementation 'com.github.bumptech.glide:glide:4.16.0'"));
      expect(g, contains("annotationProcessor 'com.github.bumptech.glide:compiler:4.16.0'"));
      expect(g, contains("implementation 'androidx.appcompat:appcompat:1.7.0'"));
      expect(SourceCheck.braceError(g), isNull);
      expect(f['settings.gradle'] as String, contains('jitpack.io'));
      expect(f['settings.gradle'] as String, contains("rootProject.name = 'Teste Tudo & Mais'")); // o Gradle recusa " < >
      final w = f[GradleExport.workflowPath] as String;
      expect(w, contains('branches: [criador-build, main, master]'));
      expect(f['README.md'] as String, contains('gradle assembleRelease'));
      expect(w, contains('assembleRelease'));
      final zip = ZipDecoder().decodeBytes(GradleExport.zip(f, root: 'app_x/'));
      expect(zip.findFile('app_x/app/build.gradle'), isNotNull);
    });

    test('nome com aspas não quebra o Groovy', () {
      final p = AppProject(id: 'q', name: "App d'Água", packageName: 'com.teste.q')..versionName = "1'0";
      final f = GradleExport.files(p);
      expect(f['settings.gradle'] as String, contains(r"rootProject.name = 'App d\'Água'"));
      expect(f['app/build.gradle'] as String, contains(r"versionName '1\'0'"));
    });

    test('catálogo sem ids repetidos', () {
      final ids = LibraryCatalog.all.map((m) => m.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(LibraryCatalog.pick(['okhttp', 'nada']).single.name, 'OkHttp');
    });
  });

  group('GitHub (um commit só)', () {
    test('envia blobs só para binários, cria árvore, commit e branch; acompanha e baixa o APK', () async {
      final calls = <String>[];
      Map<String, dynamic>? treeBody;
      final apkZip = Uint8List.fromList(
        ZipEncoder().encodeBytes(Archive()..addFile(ArchiveFile.bytes('app-release-unsigned.apk', [80, 75, 1, 2]))),
      );
      final client = MockClient((r) async {
        calls.add('${r.method} ${r.url.path}${r.url.query.isEmpty ? '' : '?${r.url.query}'}');
        expect(r.headers['Authorization'], 'Bearer tok');
        final path = r.url.path.replaceFirst('/repos/eu/app', '');
        http.Response j(Object o, [int code = 200]) => http.Response(jsonEncode(o), code);
        switch ('${r.method} $path') {
          case 'GET ':
            return j({'default_branch': 'main'});
          case 'GET /git/ref/heads/criador-build':
            return j({'message': 'Not Found'}, 404);
          case 'GET /git/ref/heads/main':
            return j({
              'object': {'sha': 'base1'},
            });
          case 'POST /git/blobs':
            return j({'sha': 'blob1'}, 201);
          case 'POST /git/trees':
            treeBody = jsonDecode(r.body) as Map<String, dynamic>;
            return j({'sha': 'tree1'}, 201);
          case 'POST /git/commits':
            expect((jsonDecode(r.body) as Map)['parents'], ['base1']);
            return j({'sha': 'c1'}, 201);
          case 'POST /git/refs':
            expect((jsonDecode(r.body) as Map)['ref'], 'refs/heads/criador-build');
            return j({}, 201);
          case 'GET /actions/runs':
            return j({
              'workflow_runs': [
                {'id': 7, 'status': 'completed', 'conclusion': 'success', 'html_url': 'https://github.com/eu/app/actions/runs/7'},
              ],
            });
          case 'GET /actions/runs/7/artifacts':
            return j({
              'artifacts': [
                {'archive_download_url': 'https://api.github.com/repos/eu/app/actions/artifacts/9/zip', 'expired': false},
              ],
            });
          case 'GET /actions/artifacts/9/zip':
            return http.Response.bytes(apkZip, 200);
        }
        return j({'message': 'inesperado ${r.method} $path'}, 500);
      });
      final cb = CloudBuild(token: 'tok', repo: 'eu/app', client: client);
      final progress = <double>[];
      final sha = await cb.push({
        'a.txt': 'oi',
        'img.png': Uint8List.fromList([1, 2]),
      }, onProgress: progress.add);
      expect(sha, 'c1');
      expect(calls.where((c) => c == 'POST /repos/eu/app/git/blobs'), hasLength(1));
      final tree = (treeBody!['tree'] as List).cast<Map>();
      expect(tree.firstWhere((t) => t['path'] == 'a.txt')['content'], 'oi');
      expect(tree.firstWhere((t) => t['path'] == 'img.png')['sha'], 'blob1');
      expect(treeBody!.containsKey('base_tree'), isFalse);
      expect(progress.last, 1);
      final run = await cb.runFor(sha);
      expect(run!.ok, isTrue);
      expect(run.label, contains('Pronto'));
      expect(calls, contains('GET /repos/eu/app/actions/runs?head_sha=c1&per_page=5'));
      final (name, bytes) = await cb.downloadApk(run.id);
      expect(name, 'app-release-unsigned.apk');
      expect(bytes, [80, 75, 1, 2]);
    });

    test('só o nome do repositório, link copiado e repositório vazio', () async {
      expect(CloudBuild.cleanRepo(' https://github.com/eu/app.git '), 'eu/app');
      expect(CloudBuild.cleanRepo('github.com/eu/app/tree/main'), 'eu/app');
      final calls = <String>[];
      final cb = CloudBuild(
        token: 't',
        repo: 'app ',
        client: MockClient((r) async {
          final k = '${r.method} ${r.url.path}';
          calls.add(k);
          return switch (k) {
            'GET /user' => http.Response('{"login":"eu"}', 200),
            'GET /repos/eu/app' => http.Response('{"default_branch":"main"}', 200),
            'GET /repos/eu/app/git/ref/heads/criador-build' || 'GET /repos/eu/app/git/ref/heads/main' => http.Response('{"message":"Git Repository is empty."}', 409),
            'PUT /repos/eu/app/contents/README.md' => http.Response('{"commit":{"sha":"c0"}}', 201),
            'POST /repos/eu/app/git/commits' when '${(jsonDecode(r.body) as Map)['parents']}' != '[c0]' => http.Response('{}', 422),
            _ => http.Response('{"sha":"x"}', 201),
          };
        }),
      );
      expect(await cb.push({'a.txt': 'oi'}), 'x');
      expect(cb.repo, 'eu/app');
      expect(calls.last, 'POST /repos/eu/app/git/refs');
    });

    test('erros explicados e validação', () async {
      expect(() => CloudBuild(token: 'x', repo: 'nome inválido').verify(), throwsA(isA<CloudBuildException>()));
      expect(() => CloudBuild(token: ' ', repo: 'a/b').verify(), throwsA(isA<CloudBuildException>()));
      final c401 = CloudBuild(
        token: 't',
        repo: 'a/b',
        client: MockClient((_) async => http.Response('{"message":"Bad credentials"}', 401)),
      );
      await expectLater(c401.verify(), throwsA(predicate((e) => '$e'.contains('Token do GitHub inválido'))));
      final cwf = CloudBuild(
        token: 't',
        repo: 'a/b',
        client: MockClient(
          (r) async => r.method == 'GET'
              ? http.Response(
                  r.url.path.endsWith('/main')
                      ? '{"object":{"sha":"s"}}'
                      : (r.url.path.contains('/git/ref') ? '{}' : '{"default_branch":"main"}'),
                  r.url.path.contains('criador-build') ? 404 : 200,
                )
              : http.Response('{"message":"refusing to allow a Personal Access Token to create or update workflow"}', 403),
        ),
      );
      await expectLater(cwf.push({'a': 'b'}), throwsA(predicate((e) => '$e'.contains('workflow'))));
    });

    test('artifact sem APK', () {
      final z = Uint8List.fromList(ZipEncoder().encodeBytes(Archive()..addFile(ArchiveFile.bytes('log.txt', [1]))));
      expect(() => CloudBuild.apkFromZip(z), throwsA(isA<CloudBuildException>()));
    });
  });

  group('google-services.json', () {
    test('preenche URL, chave e bucket do app certo', () {
      final raw = jsonEncode({
        'project_info': {
          'project_number': '1',
          'firebase_url': 'https://meuapp-default-rtdb.firebaseio.com/',
          'project_id': 'meuapp',
          'storage_bucket': 'meuapp.appspot.com',
        },
        'client': [
          {
            'client_info': {
              'android_client_info': {'package_name': 'com.outro'},
            },
            'api_key': [
              {'current_key': 'AIza-outro'},
            ],
          },
          {
            'client_info': {
              'android_client_info': {'package_name': 'com.meu.app'},
            },
            'api_key': [
              {'current_key': 'AIza-meu'},
            ],
          },
        ],
      });
      final g = GoogleServicesInfo.parse(raw, package: 'com.meu.app');
      expect(g.projectId, 'meuapp');
      expect(g.databaseUrl, 'meuapp-default-rtdb.firebaseio.com');
      expect(g.apiKey, 'AIza-meu');
      expect(g.bucket, 'meuapp.appspot.com');
      expect(g.packages, ['com.outro', 'com.meu.app']);
      expect(GoogleServicesInfo.parse(raw).apiKey, 'AIza-outro');
    });

    test('arquivo errado dá mensagem clara', () {
      expect(() => GoogleServicesInfo.parse('nada'), throwsFormatException);
      expect(() => GoogleServicesInfo.parse('{"a":1}'), throwsA(predicate((e) => '$e'.contains('project_info'))));
    });
  });

  testWidgets('tela Compilar na nuvem abre com o catálogo', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: CloudBuildPage(
          project: AppProject(id: 'n', name: 'Nuvem', packageName: 'com.teste.nuvem'),
        ),
      ),
    );
    await t.pump();
    expect(find.text('Compilar na nuvem'), findsOneWidget);
    expect(find.text('OkHttp'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Enviar e compilar'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Enviar e compilar'), findsOneWidget);
  });
}
