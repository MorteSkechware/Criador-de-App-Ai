import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:criador_apps_ia/widgets/ai_floating.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('criadorapps/builder');
  String? spoken = 'coloque um botão Entrar';
  var asked = 0;

  setUp(() {
    asked = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'voice') {
        asked++;
        expect(call.arguments['lang'], 'pt-BR');
        return spoken;
      }
      return null;
    });
  });

  Future<List<String>> open(WidgetTester t) async {
    final got = <String>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AiFloating(onRequest: (r) async => got.add(r), child: const Center(child: Text('editor'))),
      ),
    ));
    return got;
  }

  testWidgets('botão flutuante: arrasta, abre, escreve e manda o pedido', (t) async {
    final got = await open(t);
    final btn = find.byKey(const ValueKey('aiFloatingButton'));
    final before = t.getTopLeft(btn);
    await t.drag(btn, const Offset(-120, 80));
    await t.pumpAndSettle();
    // soltou do lado direito: encosta na direita, mais para baixo
    expect(t.getTopLeft(btn).dy, greaterThan(before.dy + 40));
    expect(t.getTopLeft(btn).dx, greaterThanOrEqualTo(before.dx));
    // arrastou para a esquerda: encosta na esquerda
    await t.drag(btn, const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(btn).dx, lessThan(10));
    await t.tap(btn);
    await t.pump();
    expect(find.byKey(const ValueKey('aiFloatingPanel')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('aiFloatingSend')));
    await t.pump();
    expect(find.text('Escreva ou fale o pedido.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('aiFloatingText')), 'mude a cor do botão');
    await t.tap(find.byKey(const ValueKey('aiFloatingSend')));
    await t.pump();
    expect(got, ['mude a cor do botão']);
    expect(find.byKey(const ValueKey('aiFloatingPanel')), findsNothing);
  });

  testWidgets('comando de voz: microfone preenche e segurar manda direto', (t) async {
    final got = await open(t);
    await t.tap(find.byKey(const ValueKey('aiFloatingButton')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('aiFloatingMic')));
    await t.pumpAndSettle();
    expect(asked, 1);
    expect(find.text('coloque um botão Entrar'), findsOneWidget);
    expect(got, isEmpty);
    await t.tap(find.byKey(const ValueKey('aiFloatingSend')));
    await t.pump();
    expect(got, ['coloque um botão Entrar']);

    spoken = 'crie uma tela de login';
    await t.longPress(find.byKey(const ValueKey('aiFloatingButton')));
    await t.pumpAndSettle();
    expect(got.last, 'crie uma tela de login');
    spoken = null; // cancelou: nada é enviado
    await t.longPress(find.byKey(const ValueKey('aiFloatingButton')));
    await t.pumpAndSettle();
    expect(got.length, 2);
  });
}
