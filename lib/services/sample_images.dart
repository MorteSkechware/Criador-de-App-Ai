import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../models/app_project.dart';

/// Imagem de exemplo que a IA pede para o app criado (capa de filme, produto, banner…).
class SampleImage {
  const SampleImage(this.name, this.label, this.width, this.height);
  final String name;
  final String label;
  final int width;
  final int height;

  static final _name = RegExp(r'^[a-z][a-z0-9_]{0,40}$');

  /// Lê a lista "images" da resposta da IA (nomes inválidos ou repetidos ficam de fora; no máximo 24).
  static List<SampleImage> listFrom(Object? raw) {
    final out = <SampleImage>[];
    for (final m in (raw is List ? raw : const []).whereType<Map>()) {
      final n = '${m['name'] ?? ''}'.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
      if (!_name.hasMatch(n) || out.any((x) => x.name == n)) continue;
      int dim(Object? v, int def) => v is num && v >= 48 ? v.round().clamp(48, 1200) : def;
      out.add(SampleImage(n, '${m['label'] ?? m['subject'] ?? n}'.trim(), dim(m['width'], 400), dim(m['height'], 400)));
      if (out.length >= 24) break;
    }
    return out;
  }
}

/// Imagens fictícias para os cards dos apps que a IA cria: primeiro um desenho feito aqui mesmo
/// (degradê na cor do app com o nome do item, funciona sem internet) e, quando der, uma foto de
/// exemplo (picsum.photos, fotos livres) no lugar. Tudo vai para as Imagens do projeto (drawable).
class SampleImages {
  static const _palette = [0xFF6A1B9A, 0xFF1565C0, 0xFF00838F, 0xFF2E7D32, 0xFFEF6C00, 0xFFC62828, 0xFFAD1457, 0xFF4527A0, 0xFF37474F];

  /// Desenho de exemplo (PNG em base64): degradê, faixa escura embaixo e o nome do item.
  static String placeholder(SampleImage s, {int index = 0}) {
    // reduz para no máximo 480 px no lado maior (o PNG fica leve)
    final k = 480 / (s.width > s.height ? s.width : s.height);
    final w = (s.width * (k < 1 ? k : 1)).round(), h = (s.height * (k < 1 ? k : 1)).round();
    final c1 = _palette[(s.name.hashCode.abs() + index) % _palette.length];
    final c2 = _palette[(s.name.hashCode.abs() + index + 3) % _palette.length];
    final im = img.Image(width: w, height: h);
    int ch(int c, int shift) => (c >> shift) & 0xFF;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final t = (x / w + y / h) / 2;
        int mix(int shift) => (ch(c1, shift) * (1 - t) + ch(c2, shift) * t).round();
        im.setPixelRgb(x, y, mix(16), mix(8), mix(0));
      }
    }
    // círculos claros de enfeite
    img.fillCircle(im, x: (w * 0.8).round(), y: (h * 0.25).round(), radius: (w * 0.22).round(), color: img.ColorRgba8(255, 255, 255, 40));
    img.fillCircle(im, x: (w * 0.15).round(), y: (h * 0.7).round(), radius: (w * 0.3).round(), color: img.ColorRgba8(255, 255, 255, 25));
    final band = (h * 0.28).round().clamp(28, 120);
    img.fillRect(im, x1: 0, y1: h - band, x2: w, y2: h, color: img.ColorRgba8(0, 0, 0, 110));
    final font = w >= 300 ? img.arial48 : (w >= 160 ? img.arial24 : img.arial14);
    var text = s.label.isEmpty ? s.name : s.label;
    final maxChars = (w / (font.size * 0.55)).floor().clamp(3, 40);
    if (text.length > maxChars) text = '${text.substring(0, maxChars - 1)}…';
    img.drawString(im, _ascii(text), font: font, x: 12, y: h - band + ((band - font.lineHeight) / 2).round(), color: img.ColorRgb8(255, 255, 255));
    return base64Encode(img.encodePng(im, level: 6));
  }

  /// As fontes de bitmap só têm ASCII: tira os acentos.
  static String _ascii(String s) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
    const to = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : (r < 128 ? c : ''));
    }
    return b.toString();
  }

  /// Põe no projeto os desenhos das imagens que ainda não existem. Retorna quantas entraram.
  static int addPlaceholders(AppProject p, List<SampleImage> list) {
    var n = 0;
    for (final (i, s) in list.indexed) {
      if (p.images.containsKey(s.name)) continue;
      p.images[s.name] = placeholder(s, index: i);
      n++;
    }
    return n;
  }

  /// Troca os desenhos por fotos de exemplo (precisa de internet). Retorna quantas fotos vieram.
  static Future<int> fetchPhotos(AppProject p, List<SampleImage> list, {http.Client? client, Duration timeout = const Duration(seconds: 10)}) async {
    final c = client ?? http.Client();
    var n = 0;
    try {
      await Future.wait(list.map((s) async {
        final k = 600 / (s.width > s.height ? s.width : s.height);
        final w = (s.width * (k < 1 ? k : 1)).round(), h = (s.height * (k < 1 ? k : 1)).round();
        try {
          final r = await c.get(Uri.parse('https://picsum.photos/seed/${s.name}/$w/$h.jpg')).timeout(timeout);
          final Uint8List b = r.bodyBytes;
          final jpeg = b.length > 3 && b[0] == 0xFF && b[1] == 0xD8;
          if (r.statusCode == 200 && jpeg && b.length < 1024 * 1024) {
            p.images[s.name] = base64Encode(b);
            n++;
          }
        } catch (_) {
          // sem internet: fica o desenho
        }
      }));
    } finally {
      if (client == null) c.close();
    }
    return n;
  }
}
