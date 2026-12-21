import 'dart:convert';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Tela "chat" do AI.Senix restaurada no Criador (Daniel, 20/12): ficava branca (o fundo preto do linear1
// sumia e o título branco não aparecia), o meio não empurrava a barra de mensagem para o fim (peso dos
// layouts se perdia) e o título do topo ficava espremido no meio.

Map<String, dynamic> _v(String id, String parent, int index, int type,
        {int w = -1, int h = -2, double weight = 0, int orientation = 1, int bg = 16777215, String text = '', int textColor = -16777216, String convert = ''}) =>
    {
      'id': id,
      'parent': parent,
      'index': index,
      'type': type,
      'convert': convert,
      'text': {'text': text, 'textColor': textColor, 'textSize': 14},
      'layout': {'width': w, 'height': h, 'weight': weight, 'orientation': orientation, 'backgroundColor': bg, 'gravity': 0},
    };

AppProject _restore() {
  final views = [
    _v('linear1', 'root', 0, 0, h: -1, bg: -16777216),
    _v('topo', 'linear1', 0, 0, orientation: 0),
    _v('voltar', 'topo', 0, 6, w: 53, h: 53),
    _v('titulo', 'topo', 1, 4, w: -2, weight: 1, text: 'Chatbot', textColor: -1),
    _v('menu', 'topo', 2, 6, w: 53, h: 53),
    _v('meio', 'linear1', 1, 0, h: -1, weight: 1, orientation: 0),
    _v('rolar', 'meio', 0, 0, h: -1, convert: 'androidx.core.widget.NestedScrollView'),
    _v('aviso', 'rolar', 0, 4, w: -2, text: 'Proibida a conversa aqui!', textColor: -1),
    _v('barra', 'linear1', 2, 0, orientation: 0),
    _v('caixa', 'barra', 0, 0, w: -2, weight: 1),
    _v('campo', 'caixa', 0, 5),
    _v('enviar', 'barra', 1, 6, w: 49, h: 49),
  ];
  final src = SwSource(name: 'x', origin: 'x', texts: {
    'project': jsonEncode({'my_app_name': 'Chat', 'my_sc_pkg_name': 'com.teste.chat'}),
    'file': '@activity\n${jsonEncode({'fileName': 'main', 'fileType': 0, 'keyboardSetting': 0, 'options': 0, 'orientation': 0, 'theme': -1})}',
    'view': '@main.xml\n${views.map(jsonEncode).join('\n')}\n',
    'logic': '',
  });
  return SketchwareImport.convert(src).project;
}

String _tag(String xml, String id) {
  final i = xml.indexOf('android:id="@+id/$id"');
  return xml.substring(i, xml.indexOf('>', i));
}

void main() {
  test('fundo do linear1 vira o fundo da tela; layouts trazem o peso e o match', () {
    final p = _restore();
    final s = p.screens.first;
    expect(s.background, 0xFF000000);
    AppComponent c(String id) => s.all.firstWhere((x) => x.id == id);
    expect(c('meio').weight, 1);
    expect(c('caixa').weight, 1);
    expect(c('rolar').width, 'match');

    final xml = CodeGen.layoutBody(p, s);
    expect(xml.split('\n')[1], startsWith('<LinearLayout'), reason: 'a tela não rola inteira: o meio tem rolagem dentro');
    expect(_tag(xml, 'raiz'), contains('android:background="#FF000000"'));
    expect(_tag(xml, 'meio'), contains('android:layout_weight="1.0"'));
    expect(_tag(xml, 'meio'), contains('android:layout_height="0dp"'));
    expect(_tag(xml, 'caixa'), contains('android:layout_width="0dp"'));
  });

  testWidgets('prévia: fundo escuro, título ocupa o meio do topo e a barra fica no fim', (t) async {
    final p = _restore();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: PhonePreview(project: p, screen: p.screens.first))),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final tela = t.getRect(find.byType(PhonePreview));
    // o título com peso 1 ocupa o meio e empurra o ícone do menu para a direita (antes o menu ficava no meio)
    final icones = find.descendant(of: find.byType(PhonePreview), matching: find.text('ImageView'));
    final menu = t.getRect(icones.at(1));
    expect(tela.right - menu.right, lessThan(60));
    final enviar = t.getRect(icones.at(2)); // botão de enviar da barra
    expect(tela.bottom - enviar.bottom, lessThan(140));
    final fundo = t.widget<Material>(find.descendant(of: find.byType(PhonePreview), matching: find.byType(Material)).first);
    expect(fundo.color, const Color(0xFF000000));
  });

  test('prévia com a largura do aparelho, como no ViewEditor do Pro (antes: sempre 360 dp, parecia zoom)', () {
    expect(PhonePreview.virtualWidth(683, 300), 683);
    expect(PhonePreview.virtualWidth(411, 300), 411);
    expect(PhonePreview.virtualWidth(null, 300), 360);
  });
}
