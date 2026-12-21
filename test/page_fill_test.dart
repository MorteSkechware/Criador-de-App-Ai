import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/ai_blueprint.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Bug que o Daniel achou no app "PrimeChat" criado pela IA (20/12): o Linear de fora (a "página")
// ficava menor que a tela e o campo de mensagem do chat ficava no meio da tela, não no fim.

AppProject _chat({double pageH = 0, double listH = 0}) {
  final p = AppProject(id: 'c', name: 'PrimeChat', packageName: 'com.teste.chat');
  p.screens.first.components.add(
    AppComponent(id: 'pagina', type: CompType.linearV, height: pageH, background: 0xFFF4F4F4, children: [
      AppComponent(id: 'topo', type: CompType.linearH, children: [
        AppComponent(id: 'voltar', type: CompType.button, text: 'Voltar'),
        AppComponent(id: 'titulo', type: CompType.text, text: 'Assistente IA', weight: 1),
      ]),
      AppComponent(id: 'mensagens', type: CompType.list, height: listH),
      AppComponent(id: 'barra', type: CompType.linearH, children: [
        AppComponent(id: 'campo', type: CompType.input, weight: 1),
        AppComponent(id: 'enviar', type: CompType.button, text: 'Enviar'),
      ]),
    ]),
  );
  return p;
}

AppProject _settings({double pageH = 0}) {
  final p = AppProject(id: 's', name: 'Ajustes', packageName: 'com.teste.ajustes');
  p.screens.first.components.add(
    AppComponent(id: 'pagina', type: CompType.linearV, height: pageH, children: [
      AppComponent(id: 'nome', type: CompType.input),
      AppComponent(id: 'salvar', type: CompType.button, text: 'Salvar'),
    ]),
  );
  return p;
}

String _tag(String xml, String id) {
  final i = xml.indexOf('android:id="@+id/$id"');
  return xml.substring(i, xml.indexOf('>', i));
}

void main() {
  test('IA: chat com página automática e lista fixa vira tela inteira com a barra no fim', () {
    final p = _chat(listH: 400);
    final notes = AiBlueprint.apply(p, fix: true);
    expect(notes.join('\n'), contains('ocupa a tela inteira'));
    expect(notes.join('\n'), contains('ocupa o resto da tela'));
    final s = p.screens.first;
    expect(s.components.first.height, -1);
    expect(s.components.first.children[1].height, 0);

    final xml = CodeGen.layoutBody(p, s);
    expect(xml, isNot(contains('<ScrollView')), reason: 'lista dentro de rolagem quebra');
    expect(_tag(xml, 'pagina'), contains('android:layout_height="match_parent"'));
    final lista = _tag(xml, 'mensagens');
    expect(lista, contains('android:layout_height="0dp"'));
    expect(lista, contains('android:layout_weight="1"'));
    // a barra vem depois da lista: com a lista em peso 1, ela fica colada no fim da tela
    expect(xml.indexOf('@+id/barra'), greaterThan(xml.indexOf('@+id/mensagens')));
  });

  test('IA: tela de ajustes ocupa a tela toda e ainda rola se crescer', () {
    final p = _settings();
    AiBlueprint.apply(p, fix: true);
    expect(p.screens.first.components.first.height, -1);
    final xml = CodeGen.layoutBody(p, p.screens.first);
    expect(xml, contains('android:fillViewport="true"'));
    final pagina = _tag(xml, 'pagina');
    expect(pagina, contains('android:layout_height="0dp"'));
    expect(pagina, contains('android:layout_weight="1"'));
    // e o gabarito não desfaz isso depois (antes tirava o "match" dentro de rolagem)
    expect(AiBlueprint.apply(p, fix: true), isEmpty);
  });

  test('projeto feito à mão não é mexido na build; com 2 coisas no topo também não', () {
    final p = _settings();
    AiBlueprint.validate(p, fix: true);
    expect(p.screens.first.components.first.height, 0);
    final q = _settings()..screens.first.components.add(AppComponent(id: 'extra', type: CompType.text));
    AiBlueprint.apply(q, fix: true);
    expect(q.screens.first.components.first.height, 0);
  });

  test('página "match" feita à mão também enche a tela no APK', () {
    final p = _chat(pageH: -1);
    final xml = CodeGen.layoutBody(p, p.screens.first);
    expect(xml, isNot(contains('<ScrollView')));
    expect(_tag(xml, 'mensagens'), contains('android:layout_weight="1"'));
  });

  testWidgets('prévia: a barra do chat fica no fim da tela', (t) async {
    final p = _chat(pageH: -1);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: PhonePreview(project: p, screen: p.screens.first))),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final tela = t.getRect(find.byType(PhonePreview));
    final campo = t.getRect(find.textContaining(RegExp('enviar', caseSensitive: false)));
    // antes a lista ficava com altura de conteúdo e a barra parava no meio da tela
    expect(tela.bottom - campo.bottom, lessThan(160));
  });
}
