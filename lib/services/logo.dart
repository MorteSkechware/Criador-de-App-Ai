import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;

/// Logo do app gerado: qualquer foto vira um PNG quadrado 192×192 (base64).
class Logo {
  Logo._();

  /// Converte uma imagem (PNG, JPG, WEBP...) no ícone. null se não for imagem.
  static String? fromBytes(Uint8List bytes) {
    final im = img.decodeImage(bytes);
    if (im == null) return null;
    final side = im.width < im.height ? im.width : im.height;
    final sq = img.copyCrop(im, x: (im.width - side) ~/ 2, y: (im.height - side) ~/ 2, width: side, height: side);
    final out = img.copyResize(sq, width: 192, height: 192, interpolation: img.Interpolation.average);
    return base64Encode(img.encodePng(out));
  }

  /// Abre a galeria/arquivos para escolher a foto.
  static Future<String?> pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final f = r?.files.singleOrNull;
    if (f == null) return null;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    return bytes == null ? null : fromBytes(bytes);
  }

  static Uint8List? bytes(String b64) {
    if (b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }
}
