import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/screens/team_screen.dart';
import 'package:criador_apps_ia/services/github_service.dart';

final contributors = [
  {'login': 'MorteSkechware', 'avatar_url': '', 'contributions': 42, 'html_url': 'https://github.com/MorteSkechware', 'type': 'User'},
  {'login': 'github-actions[bot]', 'avatar_url': '', 'contributions': 3, 'html_url': '', 'type': 'Bot'},
];
final commits = [
  {
    'sha': 'e4431581234567',
    'html_url': 'https://github.com/x/y/commit/e443158',
    'author': {'login': 'MorteSkechware', 'avatar_url': ''},
    'commit': {
      'message': 'README: assinatura\n\nExplica a chave.\n\nCo-Authored-By: Alguém <a@b.c>',
      'author': {'name': 'Daniel', 'date': '2026-12-11T23:25:00Z'},
    },
  },
];
final runs = {
  'workflow_runs': [
    {'id': 1, 'run_number': 12, 'name': 'Build APK', 'display_title': 'v10', 'status': 'completed', 'conclusion': 'success', 'head_sha': '1a7734bxx', 'created_at': '2026-12-11T22:00:00Z', 'updated_at': '2026-12-11T22:07:30Z', 'html_url': 'https://github.com/x/y/actions/runs/1', 'head_branch': 'main', 'event': 'push', 'head_commit': {'message': 'v10: include', 'author': {'name': 'Daniel'}}},
    {'id': 2, 'run_number': 13, 'name': 'Build APK', 'display_title': 'GPL', 'status': 'in_progress', 'conclusion': null, 'head_sha': '061c4c7xx', 'created_at': '2026-12-11T23:11:00Z', 'html_url': ''},
  ],
};

final release = {
  'tag_name': 'ultima-versao',
  'target_commitish': '1a7734bxx',
  'published_at': '2026-12-11T22:08:00Z',
  'assets': [
    {'name': 'CriadorDeAppsIA.apk', 'size': 52428800, 'browser_download_url': 'https://github.com/x/y/releases/download/ultima-versao/CriadorDeAppsIA.apk'},
  ],
};

http.Client ok() => MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('.apk')) return http.Response('APKDATA', 200);
      final body = p.endsWith('/contributors') ? contributors : p.endsWith('/commits') ? commits : p.contains('/releases/') ? release : runs;
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('internet lenta: tenta de novo uma vez antes de mostrar "demorou demais"', () async {
    var calls = 0;
    final slowOnce = MockClient((r) async {
      calls++;
      if (calls == 1) await Future<void>.delayed(const Duration(milliseconds: 300));
      return http.Response(jsonEncode(contributors), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final t = await GithubService(client: slowOnce, timeout: const Duration(milliseconds: 100)).contributors();
    expect(t.error, isNull);
    expect(t.data, isNotEmpty);
    expect(calls, 2);
  });

  test('lê colaboradores, commits e builds', () async {
    final gh = GithubService(client: ok());
    final t = await gh.contributors();
    expect(t.error, isNull);
    expect(t.data.first.login, 'MorteSkechware');
    expect(t.data.first.contributions, 42);
    expect(t.data.last.bot, isTrue);
    final c = (await gh.commits()).data.single;
    expect(c.title, 'README: assinatura');
    expect(c.body, 'Explica a chave.');
    expect(c.short, 'e443158');
    expect(c.author, 'MorteSkechware');
    final b = (await gh.builds()).data;
    expect(b.first.ok, isTrue);
    expect(b.last.running, isTrue);
  });

  test('sem internet usa o cache e não lança exceção', () async {
    await GithubService(client: ok()).commits();
    final off = GithubService(client: MockClient((_) async => throw const SocketException('offline')));
    final r = await off.commits(force: true);
    expect(r.error, 'Sem internet.');
    expect(r.fromCache, isTrue);
    expect(r.data.single.short, 'e443158');
    final r2 = await off.contributors(force: true);
    expect(r2.error, 'Sem internet.');
    expect(r2.data, isEmpty);
  });

  test('repositório privado, limite da API e JSON quebrado', () async {
    final priv = await GithubService(client: MockClient((_) async => http.Response('{}', 404))).builds();
    expect(priv.error, contains('privado'));
    final lim = await GithubService(client: MockClient((_) async => http.Response('{}', 403, headers: {'x-ratelimit-reset': '1800000000'}))).commits();
    expect(lim.error, contains('limitou'));
    final bad = await GithubService(client: MockClient((_) async => http.Response('<html>', 200))).commits();
    expect(bad.error, isNotNull);
    expect(bad.data, isEmpty);
  });

  test('cache recente não gasta pedido', () async {
    var n = 0;
    final gh = GithubService(client: MockClient((r) async {
      n++;
      return http.Response(jsonEncode(contributors), 200);
    }));
    await gh.contributors();
    await gh.contributors();
    expect(n, 1);
    await gh.contributors(force: true);
    expect(n, 2);
  });

  testWidgets('tela mostra as três abas', (t) async {
    await t.pumpWidget(MaterialApp(home: TeamScreen(service: GithubService(client: ok()))));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('MorteSkechware'), findsOneWidget);
    expect(find.text('42 contribuição(ões)'), findsOneWidget);
    await t.tap(find.text('Changelog'));
    await t.pumpAndSettle();
    expect(find.text('README: assinatura'), findsOneWidget);
    await t.tap(find.text('Builds'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sucesso'), findsOneWidget);
    expect(find.textContaining('Rodando'), findsOneWidget);
  });

  testWidgets('build abre com a setinha, mostra detalhes e instala o APK sem sair do app', (t) async {
    File? installed;
    await t.pumpWidget(MaterialApp(
      home: TeamScreen(service: GithubService(client: ok()), downloadDir: () async => Directory.systemTemp.createTemp('upd'), installer: (f) async {
        installed = f;
        return 'ok';
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    await t.tap(find.text('Builds'));
    await t.pumpAndSettle();
    expect(find.textContaining('APK disponível'), findsOneWidget);
    await t.tap(find.text('v10'));
    await t.pumpAndSettle();
    expect(find.text('v10: include'), findsOneWidget);
    expect(find.textContaining('Levou 7 min 30 s'), findsOneWidget);
    expect(find.textContaining('50.0 MB'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('updateApk')));
      for (var i = 0; i < 20 && installed == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await t.pumpAndSettle();
    expect(installed, isNotNull);
    expect(await t.runAsync(() => installed!.readAsString()), 'APKDATA');
  });

  testWidgets('tela sem internet mostra aviso', (t) async {
    await t.pumpWidget(MaterialApp(home: TeamScreen(service: GithubService(client: MockClient((_) async => throw const SocketException('x'))))));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Sem internet.'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
  });

  test('builds: só o workflow do APK e ETag (304 não gasta o limite)', () async {
    SharedPreferences.setMockInitialValues({});
    final paths = <String>[];
    var calls = 0;
    final c = MockClient((r) async {
      paths.add(r.url.path);
      calls++;
      if (r.headers['If-None-Match'] == '"abc"') return http.Response('', 304);
      return http.Response(jsonEncode(runs), 200, headers: {'content-type': 'application/json; charset=utf-8', 'etag': '"abc"'});
    });
    final gh = GithubService(client: c, repo: 'x/y');
    final a = await gh.builds(force: true);
    expect(a.data.length, 2);
    expect(paths.single, contains('/actions/workflows/build-apk.yml/runs'));
    final b = await gh.builds(force: true);
    expect(calls, 2);
    expect(b.error, isNull);
    expect(b.data.length, 2);
  });
}
