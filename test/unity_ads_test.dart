import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/screens/home_screen.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/services/unity_ads_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> _json({bool on = true, String game = '1234567'}) =>
    {'unity': {'ativo': on, 'teste': true, 'gameId': game, 'banner': 'Banner_Android', 'video': 'Rewarded_Android'}};

UnityAdsService _serve(Object json, {void Function()? hit, List<String>? log}) => UnityAdsService(
      client: MockClient((r) async {
        hit?.call();
        expect(r.url.toString(), UnityAdsService.url);
        return http.Response(jsonEncode(json), 200);
      }),
      start: (c) async {
        log?.add('liga ${c.gameId}');
        return true;
      },
      play: (id) async {
        log?.add('vídeo $id');
        return true;
      },
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('desligado ou sem Game ID: a Unity nem começa', () async {
    for (final j in [_json(on: false), _json(game: ''), _json(game: 'abc'), {}, []]) {
      SharedPreferences.setMockInitialValues({});
      final log = <String>[];
      final s = _serve(j, log: log);
      await s.load();
      expect(s.ready.value, isNull);
      expect(log, isEmpty);
      expect(await s.watch(), isFalse);
    }
  });

  test('guarda por 1 hora e funciona sem internet', () async {
    var hits = 0;
    final d = DateTime(2026, 12, 23, 10);
    final s = _serve(_json(), hit: () => hits++);
    expect((await s.config(now: d))!.gameId, '1234567');
    await s.config(now: d.add(const Duration(minutes: 30)));
    expect(hits, 1);
    final off = UnityAdsService(client: MockClient((_) async => throw const SocketException('sem rede')));
    expect((await off.config(now: d.add(const Duration(hours: 5))))!.banner, 'Banner_Android');
    SharedPreferences.setMockInitialValues({});
    expect(await off.config(), isNull);
  });

  test('o arquivo do repositório é válido e começa desligado', () {
    final j = jsonDecode(File('docs/anuncio.json').readAsStringSync()) as Map;
    expect((j['unity'] as Map).keys, containsAll(['ativo', 'teste', 'gameId', 'banner', 'video']));
    expect(AdConfig.of(j), isNull);
  });

  testWidgets('tela inicial: faixa embaixo e "Apoiar" no menu só com anúncio ligado', (t) async {
    final dir = Directory.systemTemp.createTempSync('ads');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    await t.runAsync(() => Storage.instance.init());
    for (final on in [false, true]) {
      SharedPreferences.setMockInitialValues({});
      final log = <String>[];
      UnityAdsService.instance = _serve(_json(on: on), log: log);
      await t.pumpWidget(MaterialApp(key: ValueKey(on), home: const HomeScreen()));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('adBanner')), on ? findsOneWidget : findsNothing);
      await t.tap(find.byTooltip('Menu'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.drag(find.byType(ListView).last, const Offset(0, -900));
      await t.pump(const Duration(seconds: 1));
      final item = find.text('Apoiar: ver um anúncio');
      expect(item, on ? findsOneWidget : findsNothing);
      if (!on) continue;
      await t.tap(item);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(log, ['liga 1234567', 'vídeo Rewarded_Android']);
      await t.pump(const Duration(seconds: 10));
    }
  });
}
