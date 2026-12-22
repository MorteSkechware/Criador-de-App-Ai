import 'package:material_ui/material_ui.dart';

import 'code_text.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/storage.dart';
import '../services/ai_service.dart';
import '../services/codegen.dart';
import 'puzzle.dart';
import 'blocks_ui.dart';
import 'my_blocks.dart';
import 'block_drag.dart';

IconData actionIcon(ActionType t) => switch (t) {
  ActionType.toast => Icons.chat_bubble_outline,
  ActionType.setText => Icons.edit_note,
  ActionType.clearField => Icons.backspace_outlined,
  ActionType.show => Icons.visibility,
  ActionType.hide => Icons.visibility_off,
  ActionType.goTo => Icons.open_in_new,
  ActionType.back => Icons.arrow_back,
  ActionType.dialog => Icons.info_outline,
  ActionType.openUrl => Icons.link,
  ActionType.shareText => Icons.share,
  ActionType.vibrate => Icons.vibration,
  ActionType.save => Icons.save_outlined,
  ActionType.numSet => Icons.pin,
  ActionType.numAdd => Icons.exposure_plus_1,
  ActionType.listAdd => Icons.playlist_add,
  ActionType.listRemoveItem => Icons.playlist_remove,
  ActionType.listClear => Icons.clear_all,
  ActionType.webLoad => Icons.public,
  ActionType.ifCond => Icons.call_split,
  ActionType.java => Icons.code,
  ActionType.block => Icons.extension,
};

/// Lista de ações editável (usada em eventos, "ao abrir" e dentro do "Se").
class ActionListEditor extends StatefulWidget {
  const ActionListEditor({
    super.key,
    required this.project,
    required this.screen,
    required this.actions,
    required this.onChanged,
    this.inItem = false,
    this.depth = 0,
    this.args = const [],
    this.eventName = '',
    this.loose = false,
    this.preview = false,
    this.clean = false,
  });
  final AppProject project;
  final AppScreen screen;
  final List<AppAction> actions;
  final VoidCallback onChanged;
  final bool inItem;
  final int depth;

  /// Argumentos do evento disponíveis para os blocos (ex.: position, isChecked).
  final List<String> args;

  /// Nome do evento (para a IA): ex. "Ao tocar em botao1".
  final String eventName;

  /// Pilha solta na área de blocos (sem chapéu de evento e sem botões).
  final bool loose;

  /// Só desenho (a peça que acompanha o dedo ao arrastar).
  final bool preview;

  /// Área de blocos limpa, como no Sketchware Pro: sem botões nem textos de ajuda embaixo da pilha
  /// (adicionar e IA ficam no menu ⋮ da tela de blocos).
  final bool clean;

  @override
  State<ActionListEditor> createState() => ActionListEditorState();
}

class ActionListEditorState extends State<ActionListEditor> {
  BlockDragController? _drag;
  Offset _downAt = Offset.zero;
  Offset _grab = const Offset(24, 18);
  final _itemKeys = <GlobalKey>[];
  GlobalKey _itemKey(int i) {
    while (_itemKeys.length <= i) {
      _itemKeys.add(GlobalKey());
    }
    return _itemKeys[i];
  }

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  /// Usado pelo menu ⋮ da tela de blocos.
  Future<void> add() => _add();

  Future<void> generateAi() async {
    final ok = await aiMakeBlocks(
      context,
      project: widget.project,
      screen: widget.screen,
      target: widget.actions,
      event: widget.eventName.isEmpty ? 'Ao abrir a tela (onCreate)' : widget.eventName,
      args: _args,
    );
    if (ok) _changed();
  }

  Future<void> _add() async {
    final t = await pickActionType(context);
    if (t == null || !mounted) return;
    if (t == ActionType.block) {
      final b = await pickBlock(context, widget.screen, args: _args, project: widget.project);
      if (b == null || !mounted) return;
      if (b.op == collectionGroupOp) {
        // item da coleção: entra com todos os comandos
        widget.actions.addAll(b.sub1);
        _changed();
        return;
      }
      if (await editBlock(context, widget.project, widget.screen, b, args: _args)) {
        widget.actions.add(AppAction.ofBlock(b));
        _changed();
      }
      return;
    }
    final a = AppAction(type: t);
    final ok = await editAction(context, widget.project, widget.screen, a, inItem: widget.inItem);
    if (ok) {
      widget.actions.add(a);
      _changed();
    }
  }

  /// Encaixa blocos soltos (arrastados da paleta) na posição [i].
  void _drop(int i, Block b) {
    Storage.instance.tick();
    if (b.op == collectionGroupOp) {
      widget.actions.insertAll(i, [for (final a in b.sub1) a.copy()]);
    } else {
      widget.actions.insert(i, AppAction.ofBlock(b.copy()));
    }
    _changed();
  }

  /// Faixa onde dá para soltar um bloco: acende quando ele passa por cima.
  final _slotKeys = <GlobalKey>[];
  GlobalKey _slotKey(int i) {
    while (_slotKeys.length <= i) {
      _slotKeys.add(GlobalKey());
    }
    return _slotKeys[i];
  }

  /// [tight]: na área de blocos os blocos ficam colados, como no Sketchware Pro (a sombra só abre espaço ao arrastar).
  Widget _slotBox(bool on, bool end, {Key? key, bool tight = false}) => AnimatedContainer(
    key: key,
    duration: const Duration(milliseconds: 120),
    height: on ? 24 : (end ? 22 : (tight ? 0 : 6)),
    width: on ? 160 : (end ? 160 : 120),
    margin: EdgeInsets.symmetric(vertical: tight && !on && !end ? 0 : 1),
    decoration: on
        ? BoxDecoration(
            color: Colors.black26,
            border: Border.all(color: Colors.white70, width: 1.5),
            borderRadius: BorderRadius.circular(4),
          )
        : null,
  );

  /// Ponto de encaixe [i]. Na área de blocos o encaixe é por proximidade (a sombra mostra onde a peça vai entrar);
  /// fora dela (ex.: coleção) é a faixa que acende quando a peça passa por cima.
  Widget _slot(int i, {bool end = false}) {
    if (widget.preview) return const SizedBox(height: 2);
    final dc = _drag;
    if (dc != null) {
      final k = _slotKey(i);
      dc.register(k, widget.actions, i);
      return _slotBox(identical(dc.hover?.key, k), end, key: k, tight: true);
    }
    return DragTarget<Block>(
      onWillAcceptWithDetails: (d) => d.data.def?.isReporter != true,
      onAcceptWithDetails: (d) => _drop(i, d.data),
      builder: (ctx, cand, _) => _slotBox(cand.isNotEmpty, end),
    );
  }

  List<String> get _args => [...widget.args, if (widget.inItem && !widget.args.contains('position')) 'position'];

  void _menu(int i, String v) {
    final a = widget.actions[i];
    switch (v) {
      case 'up':
        if (i > 0) widget.actions.insert(i - 1, widget.actions.removeAt(i));
      case 'down':
        if (i < widget.actions.length - 1) widget.actions.insert(i + 1, widget.actions.removeAt(i));
      case 'dup':
        widget.actions.insert(i + 1, a.copy());
      case 'del':
        widget.actions.removeAt(i);
      case 'col':
        _saveToCollection([a]);
        return;
      case 'colDown':
        _saveToCollection(widget.actions.sublist(i));
        return;
    }
    _changed();
  }

  static const _menuItems = [
    PopupMenuItem(value: 'up', child: Text('Subir')),
    PopupMenuItem(value: 'down', child: Text('Descer')),
    PopupMenuItem(value: 'dup', child: Text('Duplicar')),
    PopupMenuItem(value: 'del', child: Text('Excluir')),
    PopupMenuItem(value: 'col', child: Text('Salvar na coleção')),
    PopupMenuItem(value: 'colDown', child: Text('Salvar daqui para baixo na coleção')),
  ];

  /// Guarda os blocos (com os de dentro) na coleção, para usar e editar em qualquer projeto.
  Future<void> _saveToCollection(List<AppAction> list) async {
    if (list.isEmpty) return;
    final first = list.first;
    final name = await askCollectionName(context, initial: first.block?.def?.spec.split('%').first.trim() ?? first.summary, count: list.length);
    if (name == null || !mounted) return;
    await Storage.instance.addToCollection(name, [for (final a in list) a.copy()]);
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Salvo na coleção (paleta → Coleção, ou 🔖).'), duration: Duration(seconds: 2)));
    }
  }

  /// Segurar a peça abre o menu (subir, descer, duplicar, excluir).
  Future<void> _pieceMenu(int i, Offset at) async {
    final o = Overlay.of(context).context.findRenderObject() as RenderBox;
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & o.size),
      items: _menuItems,
    );
    if (v != null) _menu(i, v);
  }

  Widget _touch(int i, Widget child, VoidCallback onTap) {
    if (widget.preview) return child;
    final dc = _drag;
    if (dc == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPressStart: (d) => _pieceMenu(i, d.globalPosition),
        child: child,
      );
    }
    // Como no Sketchware Pro: segurar e arrastar leva a peça e as de baixo; segurar sem mexer abre o menu.
    return Listener(
      onPointerDown: (e) {
        _downAt = e.position;
        final box = _itemKey(i).currentContext?.findRenderObject();
        if (box is RenderBox && box.attached) _grab = e.position - box.localToGlobal(Offset.zero);
      },
      child: LongPressDraggable<StackDrag>(
        data: StackDrag(widget.actions, i),
        // como no Sketchware Pro: metade do tempo de toque longo do Android (~200 ms) e a peça já sai
        delay: proHoldDelay,
        hapticFeedbackOnStart: false, // só a vibração de 100 ms do Pro, sem o clique extra do Flutter
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () {
          Storage.instance.grab(); // vibra ao segurar (como no Pro)
          dc.start(StackDrag(widget.actions, i), _downAt, grab: _grab);
        },
        onDragUpdate: (d) => dc.update(d.globalPosition),
        onDragEnd: (_) => _dragEnded(dc, i),
        onDraggableCanceled: (_, _) => _dragEnded(dc, i),
        feedback: Material(
          color: Colors.transparent,
          // o Builder lê onde o dedo pegou só na hora do arraste
          child: Builder(
            builder: (_) => Transform.translate(
              offset: -_grab,
              child: Opacity(
                opacity: 0.9,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: ActionListEditor(
                    project: widget.project,
                    screen: widget.screen,
                    actions: widget.actions.sublist(i),
                    onChanged: () {},
                    inItem: widget.inItem,
                    args: widget.args,
                    depth: 1,
                    preview: true,
                  ),
                ),
              ),
            ),
          ),
        ),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
      ),
    );
  }

  void _dragEnded(BlockDragController dc, int i) {
    if (dc.active == null) return;
    final moved = dc.moved;
    dc.end();
    // no Sketchware Pro não há menu: soltar sem mexer devolve a peça; excluir/duplicar/coleção ficam no menu de cima
    if (!moved && !widget.clean && mounted && i < widget.actions.length) _pieceMenu(i, _downAt);
  }

  Widget _inner(List<AppAction> l) => Padding(
    padding: const EdgeInsets.only(top: 0),
    child: ActionListEditor(
      project: widget.project,
      screen: widget.screen,
      actions: l,
      onChanged: _changed,
      inItem: widget.inItem,
      depth: widget.depth + 1,
      args: _args,
      preview: widget.preview,
      clean: widget.clean,
    ),
  );

  /// Campos das peças direto na área (como no Sketchware): tocar abre o diálogo, peças de valor encaixam pelo formato.
  BlockSlotHooks? get _hooks => widget.preview
      ? null
      : BlockSlotHooks(
          onTap: (owner, i, tok) async {
            if (await editSlotDialog(context, widget.project, widget.screen, owner, i, tok) && mounted) _changed();
          },
          onDrop: (owner, i, tok, data) {
            _drag?.end();
            final Block? b;
            if (data is ReporterDrag) {
              if (identical(data.owner, owner) && data.index == i) return;
              b = data.take();
            } else {
              b = data is Block ? data.copy() : null;
            }
            if (b == null) return;
            while (owner.params.length <= i) {
              owner.params.add('');
            }
            owner.params[i] = b;
            Storage.instance.tick();
            _changed();
          },
          onDragStart: (d) => _drag?.startReporter(d),
          onDragEnd: () => _drag?.end(),
        );

  /// Bloco como peça de quebra-cabeça; blocos "se/repetir" abraçam os de dentro (forma de C).
  Widget _blockItem(int i) {
    final a = widget.actions[i];
    final b = a.block!;
    final known = b.def != null || customBlockColor(b.op) != null;
    final color = known ? Color(customBlockColor(b.op) ?? blockColor(b.def)) : Colors.grey.shade600;
    final warn = _warning(widget.screen, a);
    Future<void> edit() async {
      final copy = b.copy();
      if (await editBlock(context, widget.project, widget.screen, copy, args: _args)) {
        b.params = copy.params;
        _changed();
      }
    }

    const inAt = Puzzle.arm + Puzzle.notchX;
    if (!(b.def?.hasSub1 ?? false)) {
      return _touch(i, _withWarn(BlockView(block: b, hooks: _hooks), warn), edit);
    }
    // forma de C: cabeçalho, braço com os blocos de dentro, (senão), rodapé
    Widget mouth(List<AppAction> l) => Container(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: color, width: Puzzle.arm),
        ),
      ),
      padding: const EdgeInsets.only(top: 0, bottom: 2),
      child: _inner(l),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _touch(i, _withWarn(BlockView(block: b, bottomAt: inAt, hooks: _hooks), warn), edit),
        mouth(b.sub1),
        if (b.def!.hasSub2) ...[
          _touch(
            i,
            PuzzlePiece(
              color: color,
              topAt: inAt,
              bottomAt: inAt,
              padding: const EdgeInsets.fromLTRB(10, 6, 16, 6),
              child: Text(
                b.def!.op == 'tryCatch' ? 'se der erro' : 'senão',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
            edit,
          ),
          mouth(b.sub2),
        ],
        _touch(
          i,
          PuzzlePiece(
            color: color,
            topAt: inAt,
            bottom: true,
            padding: const EdgeInsets.fromLTRB(0, 6, 80, 6),
            child: const SizedBox(height: 2),
          ),
          edit,
        ),
      ],
    );
  }

  /// Aviso de problema junto da peça (sem desencaixar a pilha).
  Widget _withWarn(Widget piece, Widget? warn) => warn == null
      ? piece
      : Stack(
          clipBehavior: Clip.none,
          children: [
            piece,
            const Positioned(
              right: -6,
              top: -6,
              child: CircleAvatar(
                radius: 9,
                backgroundColor: Colors.orange,
                child: Text(
                  '!',
                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        );

  /// Ação fácil também vira peça (cinza-azulada) na pilha.
  Widget _actionItem(int i) {
    final a = widget.actions[i];
    final warn = _warning(widget.screen, a);
    return _touch(
      i,
      _withWarn(
        PuzzlePiece(
          color: const Color(0xFF546E7A),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(actionIcon(a.type), color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  a.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        warn,
      ),
      () async {
        final copy = widget.actions[i].copy();
        if (await editAction(context, widget.project, widget.screen, copy, inItem: widget.inItem)) {
          widget.actions[i] = copy;
          _changed();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _drag = widget.preview ? null : BlockDragScope.of(context);
    final top = widget.depth == 0 && !widget.loose && !widget.preview;
    final warns = <String>[
      if (top)
        for (final a in widget.actions)
          if (CodeGen.checkAction(widget.project, widget.screen, a, args: _args) case final w?) '${a.summary}: $w',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (top && widget.eventName.isNotEmpty)
          PuzzlePiece(
            color: const Color(0xFF6B8E23),
            hat: true,
            top: false,
            child: Text(
              widget.eventName,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        for (var i = 0; i < widget.actions.length; i++) ...[
          _slot(i),
          Opacity(
            key: _itemKey(i),
            opacity: (_drag?.isDragged(widget.actions, i) ?? false) ? 0.25 : 1,
            child: widget.actions[i].type == ActionType.block && widget.actions[i].block != null ? _blockItem(i) : _actionItem(i),
          ),
        ],
        _slot(widget.actions.length, end: !widget.loose),
        if (!widget.preview && !widget.loose && !(widget.clean && widget.depth == 0))
          Wrap(
            children: [
              if (widget.depth > 0 && widget.actions.isEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: _add,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Encaixar', style: TextStyle(fontSize: 12)),
                )
              else if (widget.depth == 0)
                TextButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Adicionar ação ou bloco')),
              if (widget.depth == 0)
                TextButton.icon(
                  onPressed: () async {
                    final ok = await aiMakeBlocks(
                      context,
                      project: widget.project,
                      screen: widget.screen,
                      target: widget.actions,
                      event: widget.eventName.isEmpty ? 'Ao abrir a tela (onCreate)' : widget.eventName,
                      args: _args,
                    );
                    if (ok) _changed();
                  },
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Gerar blocos com IA'),
                ),
            ],
          ),
        if (top && warns.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(warns.map((w) => '⚠ $w').join('\n'), style: const TextStyle(color: Colors.orange, fontSize: 11)),
          ),
        if (top && widget.actions.isNotEmpty && !widget.clean)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              _drag != null
                  ? 'Toque num campo da peça para digitar ou escolher · arraste peças de valor até um campo do mesmo formato · segure e arraste para mover (leva as de baixo junto) · segure sem mexer para o menu'
                  : 'Toque num campo da peça para digitar ou escolher · segure para subir, descer, duplicar ou excluir',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
      ],
    );
  }

  Widget? _warning(AppScreen s, AppAction a) {
    final w = CodeGen.checkAction(widget.project, s, a, args: _args);
    if (w == null) return null;
    return Text('⚠ $w', style: const TextStyle(color: Colors.orange, fontSize: 11));
  }
}

Future<ActionType?> pickActionType(BuildContext context) => showModalBottomSheet<ActionType>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    builder: (ctx, sc) => ListView(
      controller: sc,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('Escolha a ação', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        ),
        ListTile(
          leading: const Icon(Icons.extension, color: Color(0xFFE1A92A)),
          title: const Text('Blocos (peças de encaixar)'),
          subtitle: const Text('Controle, variáveis, listas, operadores, views, componentes, arquivos'),
          onTap: () => Navigator.pop(ctx, ActionType.block),
        ),
        const Divider(),
        const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 4), child: Text('Ações fáceis')),
        for (final t in ActionType.values.where((t) => t != ActionType.block))
          ListTile(leading: Icon(actionIcon(t)), title: Text(t.label), onTap: () => Navigator.pop(ctx, t)),
      ],
    ),
  ),
);

/// Edita uma ação (em página cheia). Retorna true se o usuário confirmou.
Future<bool> editAction(BuildContext context, AppProject p, AppScreen s, AppAction a, {bool inItem = false}) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _ActionPage(project: p, screen: s, action: a, inItem: inItem),
    ),
  );
  return r == true;
}

class _ActionPage extends StatefulWidget {
  const _ActionPage({required this.project, required this.screen, required this.action, required this.inItem});
  final AppProject project;
  final AppScreen screen;
  final AppAction action;
  final bool inItem;

  @override
  State<_ActionPage> createState() => _ActionPageState();
}

class _ActionPageState extends State<_ActionPage> {
  AppAction get a => widget.action;
  late final _text = TextEditingController(text: a.text);
  late final _text2 = TextEditingController(text: a.text2);
  late final _key = TextEditingController(text: a.key);
  late final _num = TextEditingController(text: a.number == 0 ? '' : _fmt(a.number));
  late final _code = CodeController(text: a.code);
  bool _busy = false;

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';

  @override
  void dispose() {
    for (final c in [_text, _text2, _key, _num, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    a
      ..text = _text.text
      ..text2 = _text2.text
      ..key = _key.text.trim()
      ..number = double.tryParse(_num.text.trim().replaceAll(',', '.')) ?? 0
      ..code = _code.text;
    Navigator.pop(context, true);
  }

  List<String> get _markers => [
    for (final c in widget.screen.all.where((c) => c.type.hasText || c.type.isList)) '{${c.id}}',
    for (final k in _knownKeys('num')) '{num:$k}',
    for (final k in _knownKeys('salvo')) '{salvo:$k}',
    if (widget.inItem) '{item}',
  ];

  Set<String> _knownKeys(String kind) {
    final out = <String>{};
    for (final s in widget.project.screens) {
      for (final x in CodeGen.actionsOf(s)) {
        if (kind == 'num' && (x.type == ActionType.numAdd || x.type == ActionType.numSet) && x.key.isNotEmpty) out.add(x.key);
        if (kind == 'salvo' && x.type == ActionType.save && x.key.isNotEmpty) out.add(x.key);
      }
    }
    return out;
  }

  Widget _textField(TextEditingController c, String label, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: c,
          minLines: 1,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
        if (_markers.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final m in _markers)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(m, style: const TextStyle(fontSize: 11)),
                  onPressed: () {
                    final sel = c.selection;
                    final pos = sel.isValid ? sel.start : c.text.length;
                    c.text = c.text.substring(0, pos) + m + c.text.substring(sel.isValid ? sel.end : pos);
                    c.selection = TextSelection.collapsed(offset: pos + m.length);
                  },
                ),
            ],
          ),
      ],
    ),
  );

  Widget _targetPicker(Set<CompType>? types) {
    final comps = widget.screen.all.where((c) => types == null || types.contains(c.type)).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        initialValue: comps.any((c) => c.id == a.target) ? a.target : null,
        decoration: const InputDecoration(labelText: 'Componente', border: OutlineInputBorder()),
        items: [for (final c in comps) DropdownMenuItem(value: c.id, child: Text('${c.id} · ${c.type.label}'))],
        onChanged: (v) => setState(() => a.target = v ?? ''),
        hint: Text(comps.isEmpty ? 'Nenhum componente compatível nesta tela' : 'Escolha'),
      ),
    );
  }

  Future<void> _aiJava() async {
    final ai = AiService.instance;
    if (!ai.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Configure a IA primeiro (ícone ✦ na tela inicial).')));
      return;
    }
    final ask = TextEditingController();
    final req = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('O que o código deve fazer?'),
        content: TextField(controller: ask, maxLines: 4, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ask.text), child: const Text('Gerar')),
        ],
      ),
    );
    if (req == null || req.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final comps = widget.screen.all.map((c) => '${c.id}: ${c.type.androidClass}').join(', ');
      final r = await ai.run(
        AiTask.javaCode,
        req,
        context: 'Tela "${widget.screen.name}". Componentes: $comps.\nCódigo atual:\n${_code.text}',
      );
      _code.text = '${r['code']}';
      if (mounted && '${r['explanation']}'.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['explanation']}')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = a.type.fields;
    final targetTypes = switch (a.type) {
      ActionType.setText || ActionType.clearField => {CompType.text, CompType.button, CompType.input, CompType.checkbox, CompType.toggle},
      ActionType.listAdd || ActionType.listClear || ActionType.listRemoveItem => {CompType.list, CompType.grid},
      ActionType.webLoad => {CompType.web},
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(a.type.label),
        actions: [IconButton(icon: const Icon(Icons.check), onPressed: _save)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (f.contains('target')) _targetPicker(targetTypes),
          if (f.contains('screen'))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<String>(
                initialValue: widget.project.screens.any((s) => s.name == a.screen) ? a.screen : null,
                decoration: const InputDecoration(labelText: 'Tela', border: OutlineInputBorder()),
                items: [
                  for (final s in widget.project.screens.where((s) => s.name != widget.screen.name))
                    DropdownMenuItem(value: s.name, child: Text(s.title.isEmpty ? s.name : '${s.title} (${s.name})')),
                ],
                onChanged: (v) => setState(() => a.screen = v ?? ''),
              ),
            ),
          if (a.type == ActionType.ifCond) ...[
            DropdownButtonFormField<String>(
              initialValue: a.cond,
              decoration: const InputDecoration(labelText: 'Condição', border: OutlineInputBorder()),
              items: [for (final e in conditions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => a.cond = v ?? 'nao_vazio'),
            ),
            const SizedBox(height: 12),
            if (a.cond == 'marcado')
              DropdownButtonFormField<String>(
                initialValue: widget.screen.all.any((c) => c.id == a.text) ? a.text : null,
                decoration: const InputDecoration(labelText: 'Caixa/Interruptor', border: OutlineInputBorder()),
                items: [
                  for (final c in widget.screen.all.where((c) => c.type == CompType.checkbox || c.type == CompType.toggle))
                    DropdownMenuItem(value: c.id, child: Text(c.id)),
                ],
                onChanged: (v) => _text.text = v ?? '',
              )
            else
              _textField(_text, 'Texto a testar (use os marcadores)'),
            if (!const {'vazio', 'nao_vazio', 'marcado'}.contains(a.cond)) _textField(_text2, 'Comparar com'),
            const SizedBox(height: 8),
            const Text('Então:', style: TextStyle(fontWeight: FontWeight.bold)),
            ActionListEditor(project: widget.project, screen: widget.screen, actions: a.then, onChanged: () {}, inItem: widget.inItem),
            const Text('Senão:', style: TextStyle(fontWeight: FontWeight.bold)),
            ActionListEditor(project: widget.project, screen: widget.screen, actions: a.otherwise, onChanged: () {}, inItem: widget.inItem),
          ] else ...[
            if (f.contains('key'))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _key,
                  decoration: InputDecoration(
                    labelText: a.type == ActionType.save ? 'Nome do valor (ex.: nome)' : 'Nome do número (ex.: pontos)',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            if (f.contains('text'))
              _textField(_text, switch (a.type) {
                ActionType.dialog => 'Título',
                ActionType.openUrl || ActionType.webLoad => 'Endereço (URL)',
                ActionType.save => 'Valor a salvar',
                _ => 'Texto',
              }, lines: 4),
            if (f.contains('text2')) _textField(_text2, 'Mensagem', lines: 5),
            if (f.contains('number'))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _num,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                    labelText: a.type == ActionType.vibrate ? 'Duração (ms)' : 'Número',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            if (f.contains('code')) ...[
              TextField(
                controller: _code,
                minLines: 10,
                maxLines: null,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Java'),
              ),
              CodeBar(controller: _code),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _aiJava,
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome),
                label: const Text('IA escreve o código'),
              ),
              const SizedBox(height: 8),
              Text(
                'Use os componentes pelo id (ex.: ${widget.screen.all.firstOrNull?.id ?? 'campo'}.getText().toString()). '
                'Auxiliares: _num(texto), _fmt(número), _prefs.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (f.isEmpty) const Text('Esta ação não precisa de configuração.'),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Salvar ação')),
        ],
      ),
    );
  }
}

/// Bloco tocado na paleta presa embaixo: encaixa no fim da pilha (grupo da coleção entra inteiro).
Future<void> addPicked(
  BuildContext context,
  AppProject p,
  AppScreen s,
  List<AppAction> target,
  Block b,
  VoidCallback changed, {
  List<String> args = const [],
}) async {
  if (b.op == collectionGroupOp) {
    target.addAll([for (final a in b.sub1) a.copy()]);
    changed();
    return;
  }
  if (reporterKind(b).isNotEmpty) {
    // peça de valor: não entra sozinha na pilha, vai dentro de um campo
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Segure e arraste esta peça até um campo do mesmo formato (retângulo = texto, redondo = número, losango = condição).'),
        duration: Duration(seconds: 3),
      ));
    return;
  }
  if (await editBlock(context, p, s, b, args: args)) {
    target.add(AppAction.ofBlock(b));
    changed();
  }
}

/// "Salvar bloco na Minha coleção", como o Pro: explica que vale para todos os projetos e
/// não aceita nome vazio nem repetido ("Este nome já está em uso").
Future<String?> askCollectionName(BuildContext context, {String initial = '', int count = 0}) {
  final c = TextEditingController(text: initial);
  final used = {for (final e in Storage.instance.collection) '${e['name'] ?? ''}'.trim().toLowerCase()};
  String? error(String t) => t.trim().isEmpty ? null : (used.contains(t.trim().toLowerCase()) ? 'Este nome já está em uso' : null);
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final t = c.text.trim();
        final ok = t.isNotEmpty && error(t) == null;
        return AlertDialog(
          title: const Text('Salvar bloco na Minha coleção'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${count > 0 ? '$count bloco(s), com os comandos de dentro. ' : ''}'
                'Os blocos salvos vão para a Minha coleção e ficam disponíveis em todos os projetos.', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('collectionName'),
              controller: c,
              autofocus: true,
              onChanged: (_) => set(() {}),
              onSubmitted: (_) {
                if (ok) Navigator.pop(ctx, t);
              },
              decoration: InputDecoration(labelText: 'Nome', border: const OutlineInputBorder(), errorText: error(t)),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(key: const ValueKey('collectionSave'), onPressed: ok ? () => Navigator.pop(ctx, t) : null, child: const Text('Salvar')),
          ],
        );
      },
    ),
  );
}
