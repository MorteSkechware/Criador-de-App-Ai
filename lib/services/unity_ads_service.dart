import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

import 'github_service.dart' show githubRepo;

/// Anúncios da Unity que ajudam a manter o Criador.
class AdConfig {
  const AdConfig({required this.gameId, this.banner = '', this.video = '', this.test = false});
  final String gameId, banner, video;

  /// Anúncios de teste: aparecem sempre, mas não pagam.
  final bool test;

  /// null = desligado ou sem o Game ID (só números, do painel da Unity).
  static AdConfig? of(Object? json) {
    final j = json is Map ? json['unity'] : null;
    if (j is! Map || j['ativo'] != true) return null;
    String t(String k) => '${j[k] ?? ''}'.trim();
    if (!RegExp(r'^\d{5,}$').hasMatch(t('gameId'))) return null;
    return AdConfig(gameId: t('gameId'), banner: t('banner'), video: t('video'), test: j['teste'] == true);
  }
}

/// Lê docs/anuncio.json do repositório (ligar, desligar ou trocar os ids lá vale para todos, sem APK novo)
/// e só liga a Unity quando há anúncio ligado. Sem isso, nada da Unity roda no aparelho.
class UnityAdsService {
  UnityAdsService({http.Client? client, Future<bool> Function(AdConfig c)? start, Future<bool> Function(String id)? play})
      : _client = client ?? http.Client(),
        _start = start ?? _startUnity,
        _play = play ?? _playUnity;

  static UnityAdsService instance = UnityAdsService();

  final http.Client _client;
  final Future<bool> Function(AdConfig c) _start;
  final Future<bool> Function(String id) _play;

  static const url = 'https://raw.githubusercontent.com/$githubRepo/main/docs/anuncio.json';
  static const _body = 'anuncio:body', _at = 'anuncio:at';
  static const ttl = Duration(hours: 1);

  /// Anúncios prontos para aparecer (null = nenhum).
  final ready = ValueNotifier<AdConfig?>(null);
  Future<void>? _loading;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final c = await config();
    if (c == null) return;
    try {
      if (await _start(c)) ready.value = c;
    } catch (_) {
      // sem os serviços da Unity (aparelho antigo, bloqueador): o app segue sem anúncio
    }
  }

  Future<AdConfig?> config({DateTime? now}) async {
    final n = now ?? DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      var body = prefs.getString(_body);
      final at = DateTime.tryParse(prefs.getString(_at) ?? '');
      if (body == null || at == null || n.difference(at).abs() >= ttl) {
        try {
          final r = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
          // 404 = o arquivo saiu do repositório: sem anúncio
          if (r.statusCode == 200 || r.statusCode == 404) {
            body = r.statusCode == 200 ? utf8.decode(r.bodyBytes) : '{}';
            await prefs.setString(_body, body);
            await prefs.setString(_at, n.toIso8601String());
          }
        } catch (_) {
          // sem internet: vale o último que baixou
        }
      }
      return body == null ? null : AdConfig.of(jsonDecode(body));
    } catch (_) {
      return null; // arquivo com erro nunca atrapalha o app
    }
  }

  /// Vídeo que a pessoa escolheu ver para apoiar. true = viu até o fim.
  Future<bool> watch() async {
    final id = ready.value?.video ?? '';
    if (id.isEmpty) return false;
    try {
      return await _play(id);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _startUnity(AdConfig c) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    // anúncio sem usar dados pessoais: ninguém deu permissão para isso
    await UnityAds.setPrivacyConsent(PrivacyConsentType.gdpr, false);
    await UnityAds.setPrivacyConsent(PrivacyConsentType.ccpa, false);
    final done = Completer<bool>();
    void end(bool ok) {
      if (!done.isCompleted) done.complete(ok);
    }

    await UnityAds.init(gameId: c.gameId, testMode: c.test, onComplete: () => end(true), onFailed: (_, _) => end(false));
    return done.future.timeout(const Duration(seconds: 30), onTimeout: () => false);
  }

  static Future<bool> _playUnity(String id) async {
    final loaded = Completer<bool>(), seen = Completer<bool>();
    void end(Completer<bool> c, bool ok) {
      if (!c.isCompleted) c.complete(ok);
    }

    await UnityAds.load(placementId: id, onComplete: (_) => end(loaded, true), onFailed: (_, _, _) => end(loaded, false));
    if (!await loaded.future.timeout(const Duration(seconds: 30), onTimeout: () => false)) return false;
    await UnityAds.showVideoAd(
      placementId: id,
      onComplete: (_) => end(seen, true),
      onSkipped: (_) => end(seen, false),
      onFailed: (_, _, _) => end(seen, false),
    );
    return seen.future;
  }
}
