import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/screens/home_screen.dart';
import 'package:criador_apps_ia/services/ads_service.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/ad_banner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _unit = 'ca-app-pub-1234567890123456/9876543210';
Map<String, Object> _json({bool on = true, bool test = false, String banner = _unit}) => {'admob': {'ativo': on, 'teste': test, 'banner': banner}};

AdsService _serve(Object json, {void Function()? hit, void Function()? started}) => AdsService(
      client: MockClient((r) async {
        hit?.call();
        expect(r.url.toString(), AdsService.url);
        return http.Response(jsonEncode(json), 200);
      }),
      start: () async {
        started?.call();
        return true;
      },
    );

/// Faixa que não fala com o Google: só diz se carregou.
class _FakeBanner extends BannerAd {
  _FakeBanner(String unit, BannerAdListener l, this.ok) : super(adUnitId: unit, size: AdSize.banner, request: const AdRequest(), listener: l);
  final bool ok;
  @override
  Future<void> load() async => ok ? listener.onAdLoaded?.call(this) : listener.onAdFailedToLoad?.call(this, LoadAdError(3, 'x', 'sem anúncio', null));
  @override
  Future<void> dispose() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('desligado ou com id errado: o AdMob nem começa', () async {
    // o App ID (com ~) no lugar do bloco é o engano mais comum
    for (final j in [_json(on: false), _json(banner: ''), _json(banner: 'ca-app-pub-1234567890123456~9876543210'), {}, []]) {
      SharedPreferences.setMockInitialValues({});
      var started = false;
      final s = _serve(j, started: () => started = true);
      await s.load();
      expect(s.ready.value, isNull);
      expect(started, isFalse);
    }
  });

  // 24/12: a build do main falhou porque um teste baixou o anúncio já ligado e chamou o AdMob, que não existe no computador
  test('fora do Android não baixa nada nem chama o AdMob', () async {
    final s = AdsService(client: MockClient((_) async => fail('não pode usar a internet')));
    await s.load();
    expect(s.ready.value, isNull);
  });

  test('em teste usa o bloco do Google; valendo usa o do Criador', () {
    expect(AdConfig.of(_json(test: true))!.banner, AdConfig.testBanner);
    expect(AdConfig.of(_json())!.banner, _unit);
  });

  test('guarda por 1 hora e funciona sem internet', () async {
    var hits = 0;
    final d = DateTime(2026, 12, 23, 10);
    final s = _serve(_json(), hit: () => hits++);
    await s.config(now: d);
    await s.config(now: d.add(const Duration(minutes: 30)));
    expect(hits, 1);
    final off = AdsService(client: MockClient((_) async => throw const SocketException('sem rede')));
    expect((await off.config(now: d.add(const Duration(hours: 5))))!.banner, _unit);
    SharedPreferences.setMockInitialValues({});
    expect(await off.config(), isNull);
  });

  test('o arquivo do repositório é válido e o manifesto tem o App ID (sem ele o app fecha ao abrir)', () {
    final j = jsonDecode(File('docs/anuncio.json').readAsStringSync()) as Map;
    expect((j['admob'] as Map).keys, containsAll(['ativo', 'teste', 'banner']));
    // o bloco e o App ID são da mesma conta
    final conta = RegExp(r'ca-app-pub-\d{16}').stringMatch('${(j['admob'] as Map)['banner']}')!;
    expect(AdConfig.of({'admob': {...j['admob'] as Map, 'ativo': true, 'teste': false}}), isNotNull);
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        matches(RegExp('com\\.google\\.android\\.gms\\.ads\\.APPLICATION_ID"\\s+android:value="$conta~\\d+"')));
  });

  testWidgets('a faixa só ocupa espaço quando o anúncio carrega', (t) async {
    for (final (on, ok) in [(false, true), (true, false), (true, true)]) {
      SharedPreferences.setMockInitialValues({});
      AdsService.instance = _serve(_json(on: on));
      await AdsService.instance.load();
      await t.pumpWidget(MaterialApp(
        home: Scaffold(key: ValueKey('$on$ok'), bottomNavigationBar: AdBanner(make: (u, l) => _FakeBanner(u, l, ok))),
      ));
      await t.pump();
      expect(find.byKey(const ValueKey('adBanner'), skipOffstage: false), on && ok ? findsOneWidget : findsNothing);
      t.takeException(); // o desenho de verdade só existe no aparelho
    }
  });

  testWidgets('tela inicial abre normal com o anúncio desligado', (t) async {
    final dir = Directory.systemTemp.createTempSync('ads');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    await t.runAsync(() => Storage.instance.init());
    AdsService.instance = _serve(_json(on: false));
    await t.pumpWidget(const MaterialApp(home: HomeScreen()));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('adBanner')), findsNothing);
    expect(t.takeException(), isNull);
  });
}
