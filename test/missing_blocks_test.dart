import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/missing_blocks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('acha blocos desconhecidos e some quando viram Meus blocos', () {
    final p = AppProject(id: 'x', name: 'Ola', packageName: 'com.teste.ola');
    final s = p.screens.first;
    s.onOpen
      ..add(AppAction.ofBlock(Block(op: 'mostrarAlertaX', spec: 'alerta %s', type: ' ', params: ['oi'])))
      ..add(AppAction.ofBlock(Block(op: 'mostrarAlertaX', spec: 'alerta %s', type: ' ', params: ['tchau'])))
      ..add(AppAction.ofBlock(Block.of(blockDefByOp['doToast']!)));
    useProjectBlocks(p.customBlocks);
    final m = MissingBlocks.of(p);
    expect(m.map((e) => e.op), ['mostrarAlertaX']);
    expect(m.first.count, 2);
    expect(MissingBlocks.context(p, m), contains('mostrarAlertaX | alerta %s'));
    p.customBlocks.add(CustomBlock(name: 'mostrarAlertaX', spec: 'alerta %s', java: '_toast({0});'));
    useProjectBlocks(p.customBlocks);
    expect(MissingBlocks.of(p), isEmpty);
  });
}
