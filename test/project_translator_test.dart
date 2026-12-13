import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/project_translator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('acha só os textos que aparecem e traduz mantendo {item}', () {
    final p = AppProject(id: 't', name: 'Tr', packageName: 'com.teste.tr');
    final s = p.screens.first..title = 'Home';
    s.components.add(AppComponent(id: 'button1', type: CompType.button, text: 'Send message'));
    s.components.add(AppComponent(id: 'edit1', type: CompType.input, text: '', hint: 'Type your name'));
    s.components.add(AppComponent(id: 'text1', type: CompType.text, text: 'com.example.app'));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: ['Hello {item}'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'setText', params: ['text1', 'https://x.com'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'addSourceDirectly', params: ['String a = "Hi there";'])));
    final items = ProjectTranslator.collect(p);
    expect({for (final i in items) i.text}, {'Home', 'Send message', 'Type your name', 'Hello {item}'});
    final n = ProjectTranslator.apply(items, {
      'Home': 'Início',
      'Send message': 'Enviar mensagem',
      'Type your name': 'Digite seu nome',
      'Hello {item}': 'Olá', // perdeu o {item}: não aplica
    });
    expect(n, 3);
    expect(s.title, 'Início');
    expect(s.components[0].text, 'Enviar mensagem');
    expect(s.components[1].hint, 'Digite seu nome');
    expect(s.onOpen[0].block!.params[0], 'Hello {item}');
  });
}
