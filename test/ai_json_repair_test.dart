import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

// "A resposta não veio em JSON válido" toda vez num .swb de terceiros (Daniel, 20/12): código Java
// com regex e quebras de linha cruas dentro do JSON, vírgula sobrando e texto/exemplo antes do JSON.
void main() {
  test('JSON certo continua igual', () {
    expect(AiService.parseAiJson('{"a": 1, "b": "x\\ny"}'), {'a': 1, 'b': 'x\ny'});
  });

  test('conserta quebra de linha crua, regex com \\d, vírgula sobrando e comentário', () {
    const t = 'Aqui está o projeto:\n```json\n{\n'
        '  // telas\n'
        '  "java": "if (s.matches("\\\\d+")) {\n  x = 1;\n}\tok",\n'
        '  "regex": "\\d{4}-\\s",\n'
        '  "url": "https://site.com/a",\n'
        '  "lista": [1, 2, 3,],\n'
        '}\n```';
    final j = AiService.parseAiJson(t.replaceAll('matches("\\\\d+")', r'matches(\"\\d+\")'));
    expect(j['java'], contains('x = 1;'));
    expect(j['java'], contains('\n'));
    expect(j['regex'], r'\d{4}-\s');
    expect(j['url'], 'https://site.com/a');
    expect(j['lista'], [1, 2, 3]);
  });

  test('pega o bloco maior quando vem um exemplo pequeno antes', () {
    const t = 'Exemplo: ```json\n{"x": 1}\n```\nResposta:\n```json\n{"screens": [{"name": "main"}], "notes": "ok"}\n```';
    expect(AiService.parseAiJson(t)['screens'], isNotEmpty);
  });

  test('resposta cortada no meio avisa que o projeto é grande demais', () {
    expect(
      () => AiService.parseAiJson('{"screens": [{"name": "main", "components": [{"id": "a", "text": "ol'),
      throwsA(predicate((e) => '$e'.contains('cortada'))),
    );
    expect(() => AiService.parseAiJson('nada de json aqui'), throwsA(predicate((e) => '$e'.contains('JSON válido'))));
  });
}
