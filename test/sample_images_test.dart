import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/sample_images.dart';

void main() {
  test('imagens de exemplo: lista da IA e desenhos PNG no projeto', () {
    final list = SampleImage.listFrom([
      {'name': 'Filme 1', 'label': 'Filme 1', 'width': 300, 'height': 450},
      {'name': 'filme_1', 'label': 'repetido'},
      {'name': '9ruim'},
      {'name': 'produto_tenis', 'label': 'Tênis'},
    ]);
    expect(list.map((s) => s.name), ['filme_1', 'produto_tenis']);
    expect(list.first.height, 450);
    final p = AppProject(id: 'i1', name: 'Loja', packageName: 'com.teste.loja');
    expect(SampleImages.addPlaceholders(p, list), 2);
    final png = base64Decode(p.images['produto_tenis']!);
    expect(png.sublist(1, 4), utf8.encode('PNG'));
    expect(SampleImages.addPlaceholders(p, list), 0);
  });
}
