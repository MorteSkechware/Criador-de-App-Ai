import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'github_service.dart' show githubRepo;

/// Anúncio do Google (AdMob) que ajuda a manter o Criador.
class AdConfig {
  const AdConfig({required this.banner});

  /// Bloco de anúncios da faixa (ca-app-pub-…/…).
  final String banner;

  /// Bloco de teste do Google: aparece sempre e não paga. Tocar nele não prejudica a conta.
  static const testBanner = 'ca-app-pub-3940256099942544/6300978111';

  /// null = desligado ou sem um bloco de anúncios válido.
  static AdConfig? of(Object? json) {
    final j = json is Map ? json['admob'] : null;
    if (j is! Map || j['ativo'] != true) return null;
    if (j['teste'] == true) return const AdConfig(banner: testBanner);
    final b = '${j['banner'] ?? ''}'.trim();
    return RegExp(r'^ca-app-pub-\d{16}/\d{6,}$').hasMatch(b) ? AdConfig(banner: b) : null;
  }
}

/// Lê docs/anuncio.json do repositório (ligar, desligar ou trocar o bloco lá vale para todos, sem APK novo)
/// e só liga o AdMob quando há anúncio ligado. O App ID é a exceção: fica no AndroidManifest.xml.
class AdsService {
  AdsService({http.Client? client, Future<bool> Function()? start})
      : _client = client ?? http.Client(),
        // Platform (e não defaultTargetPlatform, que nos testes diz Android): fora do aparelho não há AdMob
        _on = start != null || Platform.isAndroid,
        _start = start ?? _startAdMob;

  static AdsService instance = AdsService();

  final http.Client _client;
  final Future<bool> Function() _start;
  final bool _on;

  static const url = 'https://raw.githubusercontent.com/$githubRepo/main/docs/anuncio.json';
  static const _body = 'anuncio:body', _at = 'anuncio:at';
  static const ttl = Duration(hours: 1);

  /// Anúncio pronto para aparecer (null = nenhum).
  final ready = ValueNotifier<AdConfig?>(null);
  Future<void>? _loading;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (!_on) return;
    final c = await config();
    if (c == null) return;
    try {
      if (await _start()) ready.value = c;
    } catch (_) {
      // aparelho sem os serviços do Google: o app segue sem anúncio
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

  static Future<bool> _startAdMob() async {
    await MobileAds.instance.initialize().timeout(const Duration(seconds: 30));
    return true;
  }
}
