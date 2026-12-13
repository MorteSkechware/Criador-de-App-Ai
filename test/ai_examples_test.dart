import 'dart:convert';

import 'package:criador_apps_ia/services/ai_examples.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exemplo do AI.Senix: vira projeto sem avisos e gera Java com a resposta da internet', () {
    final notes = <String>[];
    final p = AiService.projectFrom(jsonDecode(jsonEncode(AiExamples.chatApp)) as Map<String, dynamic>, notes: notes);
    expect(notes, isEmpty);
    expect(p.screens.map((s) => s.name), ['main', 'chat']);
    expect(p.customViews.map((s) => s.name), containsAll(['item_conversa', 'item_mensagem']));
    final chat = p.screen('chat')!;
    final api = chat.vars.firstWhere((v) => v.name == 'api');
    expect(api.events['onResponse'], isNotEmpty);
    expect(api.events['onErrorResponse'], isNotEmpty);
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, chat);
    expect(java, contains('startRequestNetwork'));
    expect(java, contains('_jsonMap('));
    // nada de chave de API ou servidor de terceiros no exemplo
    final txt = AiExamples.forPrompt;
    expect(txt, isNot(matches(RegExp(r'sk-[A-Za-z0-9]{8}|AIza|paxsenix|eu5\.org|serv00'))));
    expect(AiService.debugRules(AiTask.createApp), contains('AI.Senix'));
    expect(txt, contains('SecureRandom'));
    expect(txt, contains('não é um JWT'));
    expect(txt, contains('api.telegram.org'));
  });
}
