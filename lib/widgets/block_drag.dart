import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';

/// Arraste de uma peça já colocada: leva ela e todas as de baixo (como no Sketchware Pro).
class StackDrag {
  StackDrag(this.from, this.index);
  final List<AppAction> from;
  final int index;
  List<AppAction> get items => from.sublist(index);
}

/// Arraste de uma peça de valor que já está encaixada no campo [index] de [owner].
class ReporterDrag {
  ReporterDrag(this.owner, this.index, this.tok);
  final Block owner;
  final int index;
  final String tok;
  Block? get block => index < owner.params.length && owner.params[index] is Block ? owner.params[index] as Block : null;

  /// Tira a peça do campo (que volta a ficar vazio) e devolve ela.
  Block? take() {
    final b = block;
    if (b != null) owner.params[index] = Block.emptyParam(tok);
    return b;
  }
}

/// Estado do arraste na área de blocos, compartilhado por todas as pilhas (inclusive as de dentro dos "se").
/// Ponto de encaixe achado perto da peça arrastada.
class SlotHit {
  SlotHit(this.key, this.list, this.index);
  final GlobalKey key;
  final List<AppAction> list;
  final int index;
}

class BlockDragController extends ChangeNotifier {
  StackDrag? active;

  /// Peça de valor tirada de um campo, sendo arrastada agora (a lixeira aparece).
  ReporterDrag? reporter;

  void startReporter(ReporterDrag d) {
    reporter = d;
    notifyListeners();
  }

  /// Encaixe mais perto da peça arrastada agora (a "sombra" do Sketchware).
  SlotHit? hover;
  final _slots = <GlobalKey, (List<AppAction>, int)>{};

  void register(GlobalKey k, List<AppAction> l, int i) => _slots[k] = (l, i);

  /// Distância máxima (na tela) entre o canto da peça arrastada e o ponto de encaixe.
  static const snapY = 34.0, snapLeft = 48.0, snapRight = 140.0;

  /// Procura o encaixe mais perto do canto de cima da peça (o dedo fica em [pointer]; a peça, um pouco acima e à esquerda).
  void hoverAt(Offset pointer, Object data) {
    if (data is Block && data.def?.isReporter == true) return clearHover();
    final corner = cornerOf(pointer, data);
    SlotHit? best;
    var bestD = double.infinity;
    final dead = <GlobalKey>[];
    _slots.forEach((k, v) {
      final ctx = k.currentContext;
      final box = ctx?.findRenderObject();
      if (ctx == null || box is! RenderBox || !box.attached) {
        dead.add(k);
        return;
      }
      final (l, i) = v;
      if (data is StackDrag) {
        if (containsList(data.items, l)) return;
        if (identical(data.from, l) && i > data.index) return;
      }
      final at = box.localToGlobal(Offset.zero);
      final dx = corner.dx - at.dx, dy = corner.dy - at.dy;
      if (dy.abs() > snapY || dx < -snapLeft || dx > snapRight) return;
      final d = dy.abs() * 2 + dx.abs();
      if (d < bestD) {
        bestD = d;
        best = SlotHit(k, l, i);
      }
    });
    dead.forEach(_slots.remove);
    if (best?.key != hover?.key) {
      hover = best;
      notifyListeners();
    }
  }

  void clearHover() {
    if (hover == null) return;
    hover = null;
    notifyListeners();
  }

  /// O dedo andou o bastante para valer como arraste (e não só "segurar" para abrir o menu).
  bool moved = false;
  Offset _start = Offset.zero;

  /// Onde o dedo pegou na peça (distância do canto de cima à esquerda da pilha arrastada).
  Offset grab = const Offset(24, 18);

  /// Canto da peça para quem arrasta [data] com o dedo em [pointer] (as da paleta vêm 20,20 acima do dedo).
  Offset cornerOf(Offset pointer, Object data) => pointer - (data is StackDrag ? grab : const Offset(20, 20));

  void start(StackDrag d, Offset at, {Offset? grab}) {
    if (grab != null) this.grab = grab;
    active = d;
    moved = false;
    _start = at;
    notifyListeners();
  }

  void update(Offset at) {
    if (!moved && (at - _start).distance > 14) {
      moved = true;
      notifyListeners();
    }
  }

  void end() {
    if (active == null && hover == null && reporter == null) return;
    active = null;
    reporter = null;
    hover = null;
    notifyListeners();
  }

  /// A peça [i] da lista [l] está sendo arrastada (então aparece apagada e não recebe blocos).
  bool isDragged(List<AppAction> l, int i) {
    final a = active;
    if (a == null) return false;
    if (identical(a.from, l)) return i >= a.index;
    return false;
  }

  /// A lista [l] fica dentro das peças arrastadas (não dá para soltar uma peça dentro dela mesma).
  bool insideDragged(List<AppAction> l) {
    final a = active;
    if (a == null) return false;
    return containsList(a.items, l);
  }
}

/// [l] é uma das listas de dentro (então/senão) de alguma peça de [items].
bool containsList(List<AppAction> items, List<AppAction> l) {
  for (final a in items) {
    if (identical(a.then, l) || identical(a.otherwise, l)) return true;
    if (containsList(a.then, l) || containsList(a.otherwise, l)) return true;
    final b = a.block;
    if (b != null) {
      if (identical(b.sub1, l) || identical(b.sub2, l)) return true;
      if (containsList(b.sub1, l) || containsList(b.sub2, l)) return true;
    }
  }
  return false;
}

/// Tira as peças arrastadas do lugar de origem e encaixa em [to] na posição [at].
/// Retorna false quando não muda nada (soltou no mesmo lugar ou dentro dela mesma).
bool moveStack(StackDrag d, List<AppAction> to, int at) {
  if (containsList(d.items, to)) return false;
  if (identical(d.from, to)) {
    if (at >= d.index) return false; // mesmo lugar (ou no meio dela mesma)
  }
  final moved = d.items;
  d.from.removeRange(d.index, d.from.length);
  to.insertAll(at.clamp(0, to.length), moved);
  return true;
}

/// Dá acesso ao arraste para as pilhas da área de blocos.
class BlockDragScope extends InheritedNotifier<BlockDragController> {
  const BlockDragScope({super.key, required BlockDragController controller, required super.child}) : super(notifier: controller);

  static BlockDragController? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<BlockDragScope>()?.notifier;
}
