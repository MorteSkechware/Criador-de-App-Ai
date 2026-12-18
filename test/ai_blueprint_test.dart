import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_blueprint.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

AppProject _broken() {
  final p = AppProject(id: 'g', name: 'Gab', packageName: 'com.teste.gab');
  final s = p.screens.first;
  s.components.addAll([
    AppComponent(id: 'linha', type: CompType.linearH, children: [
      AppComponent(id: 'nome', type: CompType.input, width: 'match'),
      AppComponent(id: 'ok', type: CompType.button, text: 'OK', width: 'match'),
    ]),
    // botão com widgets dentro (a IA às vezes faz isso)
    AppComponent(id: 'enviar', type: CompType.button, text: 'Enviar', children: [AppComponent(id: 'dica', type: CompType.text)]),
    AppComponent(id: 'rolar', type: CompType.scrollV, children: [
      AppComponent(id: 'dentro', type: CompType.scrollV, children: [AppComponent(id: 't1', type: CompType.text, weight: 1)]),
      AppComponent(id: 'alto', type: CompType.text, height: -1),
    ]),
    AppComponent(id: 'new', type: CompType.text, textSize: 0),
    AppComponent(id: 'ok', type: CompType.text, text: 'repetido'),
  ]);
  s.components.first.children.first.events[EventType.itemClick] = [AppAction(type: ActionType.toast, text: 'x')];
  s.onOpen.add(AppAction.ofBlock(Block(op: 'setText', params: ['new', 'oi'])));
  return p;
}

void main() {
  test('gabarito vai no prompt da IA com a tabela de widgets', () {
    final r = AiService.debugRules(AiTask.createApp);
    expect(r, contains('GABARITO'));
    expect(r, contains('linearH | sim'));
    expect(r, contains('só para entender o padrão'));
    expect(AiService.debugRules(AiTask.editScreen), contains('GABARITO'));
    expect(AiService.debugRules(AiTask.assistant), contains('GABARITO'));
  });

  test('correção automática conserta Linear, children, scroll, ids e eventos', () {
    final p = _broken();
    final s = p.screens.first;
    final notes = AiBlueprint.apply(p, fix: true);
    expect(notes, isNotEmpty);
    final linha = s.find('linha')!;
    expect(linha.children.map((c) => (c.width, c.weight)), [('', 1.0), ('', 1.0)]);
    expect(s.find('enviar')!.children, isEmpty);
    expect(s.components.map((c) => c.id), contains('dica'));
    expect(s.find('dentro')!.type, CompType.linearV);
    expect(s.find('t1')!.weight, 0);
    expect(s.find('alto')!.height, 0);
    expect(s.find('new'), isNull);
    expect(s.find('new_1')!.textSize, 16);
    expect(s.onOpen.first.block!.params.first, 'new_1', reason: 'o bloco segue o id novo');
    expect(s.all.where((c) => c.id == 'ok'), hasLength(1));
    expect(s.find('nome')!.events, isEmpty);
    expect(CodeGen.problems(p), isEmpty);
    expect(AiBlueprint.apply(p, fix: true), isEmpty, reason: 'já está no gabarito');
  });

  test('desligada, só avisa e não muda nada', () {
    final p = _broken();
    final before = p.toJson().toString();
    final notes = AiBlueprint.apply(p, fix: false);
    expect(notes, isNotEmpty);
    expect(notes.every((n) => n.contains('(aviso)')), isTrue);
    expect(p.toJson().toString(), before);
  });
}
