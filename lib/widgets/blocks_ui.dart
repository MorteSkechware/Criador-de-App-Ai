import 'package:material_ui/material_ui.dart';

import 'code_text.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/block_java.dart';
import '../services/storage.dart';
import 'block_drag.dart';
import 'block_translation_page.dart';
import 'my_blocks.dart';
import 'puzzle.dart';

/// Desenho de um bloco como peça de quebra-cabeça (como no Sketchware Pro):
/// comandos com encaixe em cima e dente embaixo; valores com formato pelo tipo
/// (texto = retângulo, número = arredondado, condição = hexágono).
class BlockView extends StatelessWidget {
  const BlockView({
    super.key,
    required this.block,
    this.dense = false,
    this.colorOverride,
    this.top = true,
    this.bottom = true,
    this.bottomAt = Puzzle.notchX,
    this.hooks,
  });
  final Block block;
  final bool dense;

  /// Na área de blocos: tocar num campo abre o diálogo, e os campos recebem peças de valor do mesmo formato.
  final BlockSlotHooks? hooks;

  /// Cor fixa (pré-visualização de bloco novo).
  final int? colorOverride;

  /// Encaixes da peça de comando.
  final bool top, bottom;
  final double bottomAt;

  @override
  Widget build(BuildContext context) {
    final d = block.def;
    final known = colorOverride != null || d != null || block.op == 'getVar' || block.op == 'getArg';
    final custom = customBlockColor(block.op);
    final color = known
        ? Color(colorOverride ??
            (block.op == 'getVar' ? 0xFFEE7D16 : (block.op == 'getArg' ? 0xFF7E57C2 : custom ?? blockColor(d))))
        : Colors.grey.shade600;
    final t = colorOverride != null ? block.type : block.blockType;
    final reporter = block.op == 'getVar' || block.op == 'getArg' || (known && (t == 's' || t == 'd' || t == 'b'));
    final content = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: _parts(context),
    );
    if (reporter) {
      final shape = block.op == 'getVar' || block.op == 'getArg' ? (block.type == 'b' ? 'b' : (block.type == 's' ? 's' : 'd')) : t;
      return Container(
        padding: EdgeInsets.symmetric(horizontal: shape == 'b' ? 12 : (dense ? 7 : 10), vertical: dense ? 3 : 6),
        decoration: ShapeDecoration(color: color, shape: reporterShape(shape, side: BorderSide(color: puzzleEdge(color)))),
        child: content,
      );
    }
    return PuzzlePiece(
      color: color,
      top: top,
      bottom: bottom && t != 'f',
      bottomAt: bottomAt,
      padding: dense ? const EdgeInsets.fromLTRB(8, 5, 10, 5) : const EdgeInsets.fromLTRB(10, 6, 12, 6),
      child: content,
    );
  }

  List<Widget> _parts(BuildContext context) {
    const txt = TextStyle(color: Colors.white, fontSize: 12); // como no Sketchware Pro: texto branco simples
    if (block.op == 'getVar' || block.op == 'getArg') return [Text(block.spec, style: txt)];
    final spec = block.shownSpec;
    if (spec.isEmpty) return [Text('⚠ ${block.op} (não suportado)', style: txt)];
    final out = <Widget>[];
    var last = 0, i = 0;
    for (final m in BlockDef.specToken.allMatches(spec)) {
      final t = spec.substring(last, m.start).trim();
      if (t.isNotEmpty) out.add(Text(t, style: txt));
      final v = i < block.params.length ? block.params[i] : null;
      final tok = m.group(0)!;
      final h = hooks;
      if (v is Block) {
        final nested = BlockView(block: v, dense: true, hooks: h);
        out.add(h == null ? nested : _filledSlot(h, i, tok.substring(1), v, nested));
      } else {
        final s = '${v ?? ''}';
        final menu = tok.startsWith('%m');
        final shown = s.length > 40 ? '${s.substring(0, 40)}…' : s.split('\n').first;
        Widget slot(bool on) => Container(
              padding: EdgeInsets.symmetric(horizontal: tok == '%b' ? 12 : 6, vertical: 2),
              constraints: const BoxConstraints(minWidth: 22, minHeight: 20),
              decoration: ShapeDecoration(
                color: on ? const Color(0xFFFFF59D) : (menu || tok == '%b' ? Colors.black.withValues(alpha: 0.22) : Colors.white),
                shape: menu
                    ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))
                    : reporterShape(tok == '%d' ? 'd' : (tok == '%b' ? 'b' : 's'),
                        side: on ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  shown.isEmpty ? ' ' : shown,
                  style: TextStyle(color: !on && (menu || tok == '%b') ? Colors.white : Colors.black87, fontSize: 12),
                ),
                if (menu) const Icon(Icons.arrow_drop_down, color: Colors.white, size: 16),
              ]),
            );
        out.add(h == null ? slot(false) : _emptySlot(h, i, tok.substring(1), slot));
      }
      last = m.end;
      i++;
    }
    final t = spec.substring(last).trim();
    if (t.isNotEmpty) out.add(Text(t, style: txt));
    return out;
  }

  bool _fits(String tok, Object? data) {
    final b = data is ReporterDrag ? data.block : (data is Block ? data : null);
    if (b == null || !slotAccepts(tok, b)) return false;
    // não deixa pôr uma peça dentro dela mesma
    return !blockContains(b, block);
  }

  /// Campo vazio: tocar abre o diálogo; uma peça de valor do mesmo formato acende o campo e encaixa ao soltar.
  Widget _emptySlot(BlockSlotHooks h, int i, String tok, Widget Function(bool on) slot) => DragTarget<Object>(
        onWillAcceptWithDetails: (d) => _fits(tok, d.data),
        onAcceptWithDetails: (d) => h.onDrop(block, i, tok, d.data),
        builder: (ctx, cand, _) => GestureDetector(
          key: ValueKey('slot:${block.op}:$i'),
          behavior: HitTestBehavior.opaque,
          onTap: () => h.onTap(block, i, tok),
          child: slot(cand.isNotEmpty),
        ),
      );

  /// Campo com uma peça encaixada: segurar e arrastar tira a peça (para outro campo ou para a lixeira);
  /// soltar outra peça compatível em cima troca.
  Widget _filledSlot(BlockSlotHooks h, int i, String tok, Block v, Widget nested) => DragTarget<Object>(
        onWillAcceptWithDetails: (d) => _fits(tok, d.data) && !(d.data is ReporterDrag && identical((d.data as ReporterDrag).block, v)),
        onAcceptWithDetails: (d) => h.onDrop(block, i, tok, d.data),
        builder: (ctx, cand, _) {
          final drag = ReporterDrag(block, i, tok);
          return LongPressDraggable<Object>(
            data: drag,
            delay: proHoldDelay,
            hapticFeedbackOnStart: false, // só a vibração de 100 ms do Pro, sem o clique extra do Flutter
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: () {
              Storage.instance.grab(); // vibra ao segurar (como no Pro)
              h.onDragStart?.call(drag);
            },
            onDragEnd: (_) => h.onDragEnd?.call(),
            onDraggableCanceled: (_, _) => h.onDragEnd?.call(),
            feedback: Material(
              color: Colors.transparent,
              child: Opacity(opacity: 0.9, child: Transform.translate(offset: const Offset(-20, -20), child: BlockView(block: v))),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: nested),
            child: cand.isEmpty
                ? nested
                : DecoratedBox(
                    decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.yellow.shade200, blurRadius: 6, spreadRadius: 2)]),
                    child: nested,
                  ),
          );
        },
      );
}

/// O que a área de blocos faz com os campos das peças (veja [BlockView.hooks]).
class BlockSlotHooks {
  const BlockSlotHooks({required this.onTap, required this.onDrop, this.onDragStart, this.onDragEnd});

  /// Tocou no campo [i] (do tipo [tok], ex.: s, d, b, m.view) da peça [owner].
  final void Function(Block owner, int i, String tok) onTap;

  /// Soltou no campo uma peça da paleta ([Block]) ou tirada de outro campo ([ReporterDrag]).
  final void Function(Block owner, int i, String tok, Object data) onDrop;
  final void Function(ReporterDrag d)? onDragStart;
  final VoidCallback? onDragEnd;
}

/// Nome do tipo de campo, para os diálogos e a tela do bloco.
String slotLabel(String tok) => switch (tok) {
      's' || 's.url' || 's.intentData' => 'Texto',
      's.inputOnly' => 'Código Java',
      'd' => 'Número',
      'b' => 'Condição',
      'm.view' => 'Componente',
      'm.textview' => 'Componente com texto',
      'm.edittext' => 'Campo de texto',
      'm.checkbox' => 'Caixa/Interruptor',
      'm.listview' => 'Lista',
      'm.webview' => 'Página web',
      'm.activity' => 'Tela',
      'm.color' => 'Cor',
      'm.visible' => 'Visibilidade',
      'm.efeitoAnim' => 'Efeito',
      'm.curvaAnim' => 'Curva',
      'm.varBool' => 'Variável verdadeiro/falso',
      'm.varInt' => 'Variável número',
      'm.varStr' => 'Variável texto',
      'm.varMap' => 'Mapa',
      'm.list' => 'Lista (variável)',
      'm.listInt' => 'Lista de números',
      'm.listStr' => 'Lista de textos',
      'm.listMap' => 'Lista de mapas',
      _ => tok.startsWith('m.') ? tok.substring(2) : tok,
    };

/// Diálogo pequeno de um campo (como no Sketchware): caixa para digitar no campo de texto/número/código,
/// verdadeiro/falso no losango e lista de escolha (spinner) no campo com setinha. Retorna true se mudou.
Future<bool> editSlotDialog(BuildContext context, AppProject p, AppScreen s, Block owner, int i, String tok) async {
  while (owner.params.length <= i) {
    owner.params.add(Block.emptyParam(tok));
  }
  final cur = owner.params[i] is Block ? '' : '${owner.params[i] ?? ''}';
  var title = slotLabel(tok);
  if (owner.op == 'definedFunc') {
    final names = [for (final m in moreBlockParam.allMatches(owner.spec)) m.group(2)!];
    if (i < names.length) title = names[i];
  }
  String? r;
  if (tok.startsWith('m.')) {
    final opts = BlockJava.options(p, s, tok.substring(2));
    final items = [...opts, if (cur.isNotEmpty && !opts.contains(cur)) cur];
    r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        contentPadding: const EdgeInsets.only(top: 12, bottom: 4),
        content: items.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text('Nada disponível: crie em Variáveis ou adicione o componente na tela.'),
              )
            : SizedBox(
                width: 320,
                child: ListView(shrinkWrap: true, children: [
                  for (final o in items)
                    ListTile(
                      dense: true,
                      leading: Icon(o == cur ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                          color: o == cur ? Theme.of(ctx).colorScheme.primary : null),
                      title: tok == 'm.color'
                          ? Row(children: [
                              Container(width: 18, height: 18, color: Color(int.tryParse(o.substring(2), radix: 16) ?? 0)),
                              const SizedBox(width: 8),
                              Flexible(child: Text(o)),
                            ])
                          : Text(o),
                      onTap: () => Navigator.pop(ctx, o),
                    ),
                ]),
              ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
      ),
    );
  } else if (tok == 'b') {
    r = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final (v, l) in const [('true', 'verdadeiro'), ('false', 'falso')])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, v),
              child: Row(children: [
                Icon(cur == v ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20),
                const SizedBox(width: 10),
                Text(l),
              ]),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text('Dica: arraste um bloco em losango até este campo.', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        ],
      ),
    );
  } else {
    r = await showDialog<String>(context: context, builder: (ctx) => _SlotTextDialog(title: title, tok: tok, initial: cur));
  }
  if (r == null || r == owner.params[i]) return false;
  owner.params[i] = r;
  return true;
}

class _SlotTextDialog extends StatefulWidget {
  const _SlotTextDialog({required this.title, required this.tok, required this.initial});
  final String title, tok, initial;

  @override
  State<_SlotTextDialog> createState() => _SlotTextDialogState();
}

class _SlotTextDialogState extends State<_SlotTextDialog> {
  late final _c = widget.tok == 's.inputOnly' ? CodeController(text: widget.initial) : TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = _c.text;
    if (widget.tok == 'd' && v.trim().isNotEmpty && num.tryParse(v.trim()) == null) {
      setState(() => _error = 'Só número aqui (para outro valor, encaixe um bloco arredondado).');
      return;
    }
    Navigator.pop(context, widget.tok == 'd' ? (v.trim().isEmpty ? '0' : v.trim()) : v);
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.tok == 's.inputOnly';
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: TextField(
          key: const ValueKey('slotField'),
          controller: _c,
          autofocus: true,
          minLines: code ? 6 : 1,
          maxLines: code ? 12 : (widget.tok == 'd' ? 1 : 4),
          keyboardType: widget.tok == 'd' ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          style: code ? const TextStyle(fontFamily: 'monospace', fontSize: 13) : null,
          decoration: InputDecoration(errorText: _error, border: const OutlineInputBorder()),
          onSubmitted: code ? null : (_) => _ok(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _ok, child: const Text('Salvar')),
      ],
    );
  }
}

/// Paleta de blocos. [reporter] = true mostra só blocos de valor (para encaixar num parâmetro).
Future<Block?> pickBlock(BuildContext context, AppScreen screen,
    {bool reporter = false, List<String> args = const [], AppProject? project}) {
  return showModalBottomSheet<Block>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => BlockPalette(screen: screen, reporter: reporter, args: args, project: project, onPick: (b) => Navigator.pop(ctx, b)),
  );
}

/// Grupo de blocos de um item da coleção (o editor desfaz o grupo ao encaixar).
Block collectionGroup(int i) => Block(
      op: collectionGroupOp,
      spec: '${Storage.instance.collection[i]['name'] ?? 'blocos'}',
      sub1: Storage.instance.collectionActions(i),
    );

/// Paleta de blocos (blocos à esquerda, categorias à direita, como no Sketchware).
/// [docked] = presa embaixo do editor: os blocos podem ser arrastados até a pilha.
class BlockPalette extends StatefulWidget {
  const BlockPalette({
    super.key,
    required this.screen,
    required this.onPick,
    this.reporter = false,
    this.args = const [],
    this.project,
    this.docked = false,
    this.side = false,
    this.onEditCollection,
    this.onVarsChanged,
  });
  final AppScreen screen;
  final bool reporter;
  final List<String> args;
  final AppProject? project;
  final bool docked;

  /// Paleta estreita na lateral (como no Sketchware Pro): categorias e peças menores.
  final bool side;
  final ValueChanged<Block> onPick;
  final VoidCallback? onEditCollection;

  /// Variável criada ou removida pela paleta (para salvar o projeto).
  final VoidCallback? onVarsChanged;

  @override
  State<BlockPalette> createState() => _PaletteState();
}

class _PaletteState extends State<BlockPalette> {
  static String? _last; // última categoria usada (como no Sketchware)
  String _cat = _last ?? blockCategories.keys.first;
  final _search = TextEditingController();

  static const collectionCategory = 'Coleção';
  static const _varsCategory = 'Variáveis desta tela';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// O que falta na tela para o bloco [d] servir: um [VarKind] (componente) ou um tipo de view (String). null = serve.
  Object? _missing(BlockDef d, AppProject? pr) {
    for (final t in d.params) {
      if (!t.startsWith('m.')) continue;
      final k = t.substring(2);
      final vk = VarKind.values.where((v) => v.menu == k).firstOrNull;
      if (vk != null && vk.isComponent && !widget.screen.vars.any((v) => v.kind == vk)) return vk;
      if (pr != null && BlockJava.isViewMenu(k) && BlockJava.options(pr, widget.screen, k).isEmpty) return k;
    }
    return null;
  }

  static const _viewNames = {
    'textview': 'TextView', 'edittext': 'EditText', 'checkbox': 'CheckBox', 'compoundButton': 'CheckBox/Switch',
    'imageview': 'ImageView', 'seekbar': 'SeekBar', 'progressbar': 'ProgressBar', 'spinner': 'Spinner',
    'switch': 'Switch', 'listview': 'ListView/GridView', 'webview': 'WebView', 'cardview': 'Cartão', 'gridview': 'GridView', 'patternview': 'PatternLockView', 'drawpad': 'Área de desenho', 'youtubeview': 'YouTube Player', 'viewpager': 'ViewPager', 'view': 'uma view',
  };

  Widget _missingBar(Set<Object> missing) {
    final kinds = missing.whereType<VarKind>().toList()..sort((a, b) => a.index.compareTo(b.index));
    final views = missing.whereType<String>().map((k) => _viewNames[k] ?? k).toSet().toList()..sort();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (kinds.isNotEmpty) ...[
          Text('Adicione um componente para ver os blocos dele:', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final k in kinds)
              ActionChip(
                key: ValueKey('addComp:${k.name}'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.add, size: 16),
                label: Text(k.label.split(' (').first, style: const TextStyle(fontSize: 12)),
                onPressed: () async {
                  if (await addVarDialog(context, widget.screen, [k], title: 'Novo ${k.label}')) {
                    setState(() {});
                    widget.onVarsChanged?.call();
                  }
                },
              ),
          ]),
        ],
        if (views.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Mais blocos aparecem quando a tela tiver: ${views.join(', ')} (aba Tela).',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
          ),
      ]),
    );
  }

  /// "Adicionar variável" / "Remover variável" direto na paleta (como no Sketchware).
  /// Na paleta do editor (como no Sketchware Pro) as peças ficam um pouco menores; as categorias, não.
  Widget _scaled(Widget child) =>
      widget.side ? MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.8)), child: child) : child;

  Widget _varButtons(bool lists) {
    final kinds = lists
        ? const [VarKind.listNum, VarKind.listStr, VarKind.listMap]
        : const [VarKind.boolean, VarKind.number, VarKind.string, VarKind.map];
    final mine = [for (final v in widget.screen.vars) if (kinds.contains(v.kind) || (!lists && v.kind == VarKind.custom)) v];
    void changed() {
      setState(() {});
      widget.onVarsChanged?.call();
    }

    final small = widget.side
        ? FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 30),
          )
        : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.side ? 6 : 12, 6, widget.side ? 6 : 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.tonal(
          style: small,
          key: ValueKey(lists ? 'addList' : 'addVar'),
          onPressed: () async {
            if (await addVarDialog(context, widget.screen, kinds, title: lists ? 'Nova lista' : 'Nova variável')) changed();
          },
          child: Text(lists ? 'Adicionar lista' : 'Adicionar variável', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (!lists) ...[
          const SizedBox(height: 4),
          FilledButton.tonal(
            style: small,
            onPressed: () async {
              if (await addVarDialog(context, widget.screen, const [VarKind.custom], title: 'Variável personalizada')) changed();
            },
            child: Text(widget.side ? 'Personalizada' : 'Adicionar variável personalizada'),
          ),
        ],
        const SizedBox(height: 4),
        FilledButton.tonal(
          style: small,
          onPressed: mine.isEmpty
              ? null
              : () async {
                  final v = await showDialog<ScreenVar>(
                    context: context,
                    builder: (ctx) => SimpleDialog(
                      title: Text(lists ? 'Remover lista' : 'Remover variável'),
                      children: [
                        for (final v in mine)
                          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, v), child: Text('${v.name}  (${v.kind.label})')),
                      ],
                    ),
                  );
                  if (v != null) {
                    widget.screen.vars.remove(v);
                    changed();
                  }
                },
          child: Text(lists ? 'Remover lista' : 'Remover variável', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (mine.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(spacing: 4, runSpacing: 4, children: [
              for (final v in mine) Chip(visualDensity: VisualDensity.compact, label: Text(v.name, style: const TextStyle(fontSize: 12))),
            ]),
          ),
      ]),
    );
  }

  int _catColor(String c) => switch (c) {
        myBlocksCategory => myBlocksColor,
        moreBlocksCategory => moreBlocksColor,
        collectionCategory => 0xFFF47C7C,
        _ => blockCategories[c] ?? 0xFFEE7D16,
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vars = [
      for (final v in widget.screen.vars)
        if (v.kind.reporter.isNotEmpty) Block.variable(v.name, v.kind.reporter),
      for (final a in realArgs(widget.args).where((a) => !a.startsWith('@')))
        if (a.contains(':'))
          Block(op: 'getArg', spec: a.substring(0, a.indexOf(':')), type: a.endsWith(':') ? 's' : a.substring(a.indexOf(':') + 1))
        else
          Block(op: 'getArg', spec: a, type: a == 'isChecked' ? 'b' : 'd'),
    ];
    final pr = widget.project;
    if (pr != null) useProjectBlocks(pr.customBlocks);
    // paleta presa embaixo da área de blocos: mostra peças de comando e de valor juntas (como no Sketchware);
    // as de valor são arrastadas até um campo do mesmo formato
    final both = widget.docked && !widget.reporter;
    bool want(bool isReporter) => both || isReporter == widget.reporter;
    // More Blocks: os que executam ações são peças; os que devolvem valor encaixam em parâmetros
    final inFunc = funcReturnOf(widget.args);
    final funcs = [
      for (final f in widget.screen.funcs)
        if (f.problem == null && want(f.returns.isNotEmpty)) Block.func(f.spec, returns: f.returns),
      if (!widget.reporter && inFunc != null) Block.funcReturn(inFunc),
    ];
    final cats = [
      if ((widget.reporter || both) && vars.isNotEmpty) _varsCategory,
      ...blockCategories.keys,
      if (!widget.reporter || both || funcs.isNotEmpty) moreBlocksCategory,
      if (pr != null || customBlockDefs.isNotEmpty) myBlocksCategory,
      if (!widget.reporter) collectionCategory,
    ];
    if (!cats.contains(_cat)) _cat = cats.first;
    final defs = [...blockDefs.where((d) => d.category != moreBlocksCategory && d.op != 'asdView'), ...customBlockDefs.values];
    final coll = Storage.instance.collection;

    final q = _search.text.trim().toLowerCase();
    // (bloco, índice na coleção ou -1)
    final List<(Block, int)> list;
    if (q.isNotEmpty) {
      list = [
        if (widget.reporter || both)
          for (final v in vars)
            if (v.spec.toLowerCase().contains(q)) (v, -1),
        for (final d in defs)
          if (want(d.isReporter) && (d.spec.toLowerCase().contains(q) || d.op.toLowerCase().contains(q) || (blockLabels[d.op] ?? '').toLowerCase().contains(q))) (Block.of(d), -1),
        for (final f in funcs)
          if (f.shownSpec.toLowerCase().contains(q) || f.spec.toLowerCase().contains(q)) (f, -1),
      ];
    } else if (_cat == _varsCategory) {
      list = [for (final v in vars) (v, -1)];
    } else if (_cat == moreBlocksCategory) {
      list = [for (final f in funcs) (f, -1)];
    } else if (_cat == collectionCategory) {
      list = [for (var i = 0; i < coll.length; i++) (collectionGroup(i), i)];
    } else {
      list = [
        // comandos primeiro, depois os de valor
        for (final rep in [false, true])
          for (final d in defs)
            if (d.isReporter == rep && d.category == _cat && want(d.isReporter) && (Storage.instance.allPaletteBlocks || _missing(d, pr) == null))
              (Block.of(d), -1),
      ];
    }
    // componentes que faltam para mostrar mais blocos desta categoria (como no Sketchware: os blocos aparecem
    // depois de adicionar o componente)
    final missing = q.isNotEmpty || _cat == collectionCategory || Storage.instance.allPaletteBlocks
        ? const <Object>{}
        : {
            for (final d in defs)
              if (d.category == _cat && want(d.isReporter)) _missing(d, pr),
          }.whereType<Object>().toSet();

    Widget catItem(String c) {
      final sel = q.isEmpty && c == _cat;
      final color = Color(_catColor(c));
      return InkWell(
        key: ValueKey('cat:$c'),
        onTap: () => setState(() {
          _cat = c;
          _last = c;
          _search.clear();
        }),
        child: Container(
          color: sel ? color : null,
          padding: EdgeInsets.fromLTRB(0, widget.side ? 2 : 7, 4, widget.side ? 2 : 7),
          child: Row(children: [
            Container(width: 4, height: 20, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(c,
                  maxLines: widget.side ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: widget.side ? 13 : 14, color: sel ? Colors.white : cs.onSurface, fontWeight: sel ? FontWeight.w600 : null)),
            ),
          ]),
        ),
      );
    }

    String empty() {
      if (q.isNotEmpty) return 'Nenhum bloco com "$q".';
      return switch (_cat) {
        moreBlocksCategory => 'Nenhum More Block nesta tela. Crie um na aba Eventos → MORE BLOCKS.',
        myBlocksCategory => 'Nenhum bloco ${widget.reporter ? 'de valor ' : ''}seu ainda. Crie um bloco novo (à mão ou com IA).',
        collectionCategory => 'Coleção vazia. Segure uma peça no editor e toque em "Salvar na coleção" (ou "daqui para baixo") para guardar os blocos com os comandos e reutilizar em qualquer projeto.',
        'Variáveis' when !widget.reporter => 'Crie variáveis na aba Componentes (ou {x}) para usar estes blocos.',
        _ => 'Nada nesta categoria.',
      };
    }

    Widget item(Block b, int ci) {
      final view = ci >= 0 ? CollectionPreview(block: b) : BlockView(block: b);
      Widget piece = InkWell(onTap: () => widget.onPick(b.copy()), child: view);
      if (widget.docked && !widget.reporter) {
        // segurar e arrastar até a pilha (como no Sketchware)
        piece = LongPressDraggable<Block>(
          delay: proHoldDelay,
          hapticFeedbackOnStart: false,
          data: b,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: Storage.instance.grab,
          feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: Transform.translate(offset: const Offset(-20, -20), child: view))),
          childWhenDragging: Opacity(opacity: 0.35, child: view),
          child: piece,
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ci >= 0)
            Row(children: [
              Expanded(
                child: Text('${coll[ci]['name'] ?? ''}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
              IconButton(
                tooltip: 'Tirar da coleção',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () async {
                  await Storage.instance.removeFromCollection(ci);
                  if (mounted) setState(() {});
                },
              ),
            ]),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: piece),
        ]),
      );
    }

    Widget body(ScrollController? sc) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // blocos
          Expanded(
            child: _scaled(ListView(controller: sc, padding: const EdgeInsets.only(top: 4, bottom: 24), children: [
              if (q.isEmpty && _cat == myBlocksCategory && pr != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Wrap(spacing: 8, runSpacing: 4, children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Novo bloco'),
                      onPressed: () async {
                        await Navigator.push(
                            context, MaterialPageRoute(builder: (_) => CustomBlockPage(project: pr, block: CustomBlock(name: '', spec: ''), isNew: true)));
                        if (mounted) setState(() {});
                      },
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Criar com IA'),
                      onPressed: () async {
                        await aiNewBlock(context, pr);
                        if (mounted) setState(() {});
                      },
                    ),
                  ]),
                ),
              if (q.isEmpty && !widget.reporter && (_cat == 'Variáveis' || _cat == 'Listas'))
                _varButtons(_cat == 'Listas'),
              if (q.isEmpty && _cat == collectionCategory && widget.onEditCollection != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Editar coleção'),
                      onPressed: () {
                        widget.onEditCollection!();
                      },
                    ),
                  ),
                ),
              if (list.isEmpty)
                Padding(padding: const EdgeInsets.all(20), child: Text(empty()))
              else ...[
                if (widget.docked && !widget.reporter && !widget.side)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                    child: Text('Toque para encaixar no fim · segure e arraste para soltar onde quiser',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ),
                for (final (b, ci) in list) Padding(padding: EdgeInsets.fromLTRB(widget.side ? 6 : 12, 0, widget.side ? 4 : 8, 0), child: item(b, ci)),
              ],
              if (missing.isNotEmpty) _missingBar(missing),
            ])),
          ),
          // categorias (à direita, como no Sketchware)
          Container(
            width: widget.side ? 120 : 136,
            decoration: widget.side ? null : BoxDecoration(border: Border(left: BorderSide(color: cs.outlineVariant))),
            child: ListView(padding: EdgeInsets.only(left: widget.side ? 8 : 0), children: [
              Padding(
                padding: widget.side ? const EdgeInsets.fromLTRB(2, 4, 6, 2) : const EdgeInsets.fromLTRB(8, 4, 6, 6),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Buscar…',
                    isDense: true,
                    border: widget.side ? InputBorder.none : null,
                    prefixIcon: Icon(Icons.search, size: 18),
                    prefixIconConstraints: BoxConstraints(minWidth: 28),
                  ),
                ),
              ),
              for (final c in cats) catItem(c),
              const Divider(height: 12),
              InkWell(
                key: const ValueKey('translate'),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => BlockTranslationPage(project: widget.project)));
                  if (mounted) setState(() {});
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 7, 6, 7),
                  child: Row(children: [
                    const Icon(Icons.translate, size: 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text('Tradução', style: TextStyle(fontSize: widget.side ? 11 : 14))),
                  ]),
                ),
              ),
            ]),
          ),
        ]);

    if (widget.side) return Material(color: cs.surfaceContainer, child: body(null));
    if (widget.docked) {
      return Material(color: cs.surfaceContainer, child: body(null));
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (ctx, sc) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(widget.reporter ? 'Escolha um bloco de valor' : 'Escolha um bloco', style: Theme.of(context).textTheme.titleMedium),
        ),
        Expanded(child: body(sc)),
      ]),
    );
  }
}

/// Prévia de um grupo da coleção: os primeiros blocos empilhados (com os de dentro).
class CollectionPreview extends StatelessWidget {
  const CollectionPreview({super.key, required this.block});
  final Block block;

  @override
  Widget build(BuildContext context) {
    final acts = block.sub1;
    if (acts.isEmpty) return BlockView(block: Block(op: 'x', spec: block.spec));
    final shown = acts.take(4).toList();
    Widget one(AppAction a, int depth) {
      final b = a.block;
      final head = b != null
          ? BlockView(block: b)
          : PuzzlePiece(color: const Color(0xFF546E7A), child: Text(a.summary, style: const TextStyle(color: Colors.white, fontSize: 13)));
      if (b == null || depth > 1 || (b.sub1.isEmpty && b.sub2.isEmpty)) return head;
      final color = Color(customBlockColor(b.op) ?? blockColor(b.def));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        head,
        Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: Puzzle.arm))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final x in [...b.sub1, ...b.sub2].take(3)) one(x, depth + 1),
          ]),
        ),
        Container(width: 60, height: 10, color: color),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      for (final a in shown) one(a, 0),
      if (acts.length > shown.length) Text('+ ${acts.length - shown.length} bloco(s)', style: const TextStyle(fontSize: 11)),
    ]);
  }
}

/// Edita os valores de um bloco. Retorna true se confirmou.
Future<bool> editBlock(BuildContext context, AppProject p, AppScreen s, Block b, {List<String> args = const []}) async {
  if (b.def == null || b.def!.params.isEmpty) return true;
  final r = await Navigator.push<bool>(
      context, MaterialPageRoute(builder: (_) => _BlockPage(project: p, screen: s, block: b, args: args)));
  return r == true;
}

class _BlockPage extends StatefulWidget {
  const _BlockPage({required this.project, required this.screen, required this.block, required this.args});
  final AppProject project;
  final AppScreen screen;
  final Block block;
  final List<String> args;

  @override
  State<_BlockPage> createState() => _BlockPageState();
}

class _BlockPageState extends State<_BlockPage> {
  Block get b => widget.block;

  static String _label(String tok) => slotLabel(tok);

  Widget _param(int i, String tok) {
    while (b.params.length <= i) {
      b.params.add('');
    }
    if (b.op == 'definedFunc') {
      final names = [for (final m in moreBlockParam.allMatches(b.spec)) m.group(2)!];
      if (i < names.length) return _labeled(names[i], _param0(i, tok));
    }
    return _param0(i, tok);
  }

  Widget _labeled(String name, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
        child,
      ]);

  Widget _param0(int i, String tok) {
    final v = b.params[i];
    if (tok.startsWith('m.')) {
      final opts = BlockJava.options(widget.project, widget.screen, tok.substring(2));
      final cur = v is Block ? '' : '${v ?? ''}';
      final items = [...opts, if (cur.isNotEmpty && !opts.contains(cur)) cur];
      return DropdownButtonFormField<String>(
        initialValue: items.contains(cur) ? cur : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _label(tok),
          helperText: opts.isEmpty ? 'Nada disponível: crie em Variáveis ou adicione o componente na tela.' : null,
        ),
        items: [
          for (final o in items)
            DropdownMenuItem(
              value: o,
              child: tok == 'm.color'
                  ? Row(children: [
                      Container(width: 18, height: 18, color: Color(int.tryParse(o.substring(2), radix: 16) ?? 0)),
                      const SizedBox(width: 8),
                      Text(o),
                    ])
                  : Text(o),
            ),
        ],
        onChanged: (x) => setState(() => b.params[i] = x ?? ''),
      );
    }
    if (v is Block) {
      return InputDecorator(
        decoration: InputDecoration(labelText: _label(tok)),
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () async {
                  await editBlock(context, widget.project, widget.screen, v, args: widget.args);
                  setState(() {});
                },
                child: BlockView(block: v),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Tirar bloco',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => b.params[i] = ''),
          ),
        ]),
      );
    }
    final ctrl = tok == 's.inputOnly' ? CodeController(text: '${v ?? ''}') : TextEditingController(text: '${v ?? ''}');
    Widget field;
    if (tok == 'b') {
      field = SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'true', label: Text('verdadeiro')),
          ButtonSegment(value: 'false', label: Text('falso')),
        ],
        selected: {'$v' == 'false' ? 'false' : 'true'},
        onSelectionChanged: (x) => setState(() => b.params[i] = x.first),
      );
    } else {
      field = TextField(
        controller: ctrl,
        minLines: tok == 's.inputOnly' ? 6 : 1,
        maxLines: tok == 's.inputOnly' ? null : 3,
        keyboardType: tok == 'd' ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
        style: tok == 's.inputOnly' ? const TextStyle(fontFamily: 'monospace', fontSize: 13) : null,
        decoration: InputDecoration(labelText: _label(tok)),
        onChanged: (x) => b.params[i] = x,
      );
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: field),
      if (tok != 's.inputOnly')
        IconButton(
          tooltip: 'Encaixar bloco de valor',
          icon: const Icon(Icons.extension),
          onPressed: () async {
            final r = await pickBlock(context, widget.screen, reporter: true, args: widget.args, project: widget.project);
            if (r == null || !mounted) return;
            await editBlock(context, widget.project, widget.screen, r, args: widget.args);
            setState(() => b.params[i] = r);
          },
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final toks = b.def!.params;
    final w = BlockJava(widget.project, widget.screen, (_, _, _) {})
      ..args = {for (final a in realArgs(widget.args)) a.split(':').first: a.split(':').first}
      ..funcReturn = funcReturnOf(widget.args);
    final problem = b.def!.isReporter ? null : w.check(b);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bloco'),
        actions: [IconButton(icon: const Icon(Icons.check), onPressed: () => Navigator.pop(context, true))],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Align(alignment: Alignment.centerLeft, child: BlockView(block: b)),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('⚠ $problem', style: const TextStyle(color: Colors.orange)),
          ),
        const SizedBox(height: 16),
        for (var i = 0; i < toks.length; i++) Padding(padding: const EdgeInsets.only(bottom: 14), child: _param(i, toks[i])),
        if (b.def!.hasSub1)
          const Text('Os blocos de dentro você encaixa na lista, logo abaixo deste bloco.', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pronto')),
      ]),
    );
  }
}

/// Variáveis, listas e componentes não visuais da tela.
class VarsPage extends StatefulWidget {
  const VarsPage({super.key, required this.screen, required this.onChanged, this.embedded = false});
  final AppScreen screen;
  final VoidCallback onChanged;

  /// Dentro de uma aba (sem barra de título própria).
  final bool embedded;

  @override
  State<VarsPage> createState() => _VarsPageState();
}

class _VarsPageState extends State<VarsPage> {
  static IconData kindIcon(VarKind k) => switch (k) {
        VarKind.intent => Icons.alt_route,
        VarKind.file => Icons.save_outlined,
        VarKind.calendar => Icons.calendar_month_outlined,
        VarKind.vibrator => Icons.vibration,
        VarKind.timer => Icons.timer_outlined,
        VarKind.dialog => Icons.web_asset,
        VarKind.mediaPlayer => Icons.movie_outlined,
        VarKind.soundPool => Icons.volume_up_outlined,
        VarKind.objectAnimator => Icons.animation,
        VarKind.textToSpeech => Icons.record_voice_over_outlined,
        VarKind.speechToText => Icons.mic_none,
        VarKind.requestNetwork => Icons.wifi,
        VarKind.filePicker => Icons.description_outlined,
        VarKind.firebase => Icons.cloud_outlined,
        VarKind.firebaseAuth => Icons.person_outline,
        VarKind.firebaseStorage => Icons.cloud_upload_outlined,
        VarKind.gyroscope => Icons.screen_rotation_outlined,
        VarKind.bluetooth => Icons.bluetooth,
        VarKind.locationManager => Icons.location_on_outlined,
        VarKind.camera => Icons.photo_camera_outlined,
        VarKind.progressDialog => Icons.hourglass_empty,
        VarKind.datePickerDialog => Icons.event_outlined,
        VarKind.timePickerDialog => Icons.schedule,
        VarKind.bottomSheet => Icons.vertical_align_top,
        VarKind.floatingMenu => Icons.bubble_chart,
        VarKind.fragmentAdapter => Icons.view_carousel_outlined,
        VarKind.custom => Icons.code,
        VarKind.boolean => Icons.toggle_on_outlined,
        VarKind.number => Icons.pin_outlined,
        VarKind.string => Icons.text_fields,
        VarKind.map => Icons.data_object,
        _ => Icons.list,
      };

  /// Grade "Adicionar componente", como no Sketchware.
  Future<void> _pick() async {
    final k = await showModalBottomSheet<VarKind>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        Widget cell(VarKind k) => InkWell(
              key: ValueKey('kind:${k.name}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.pop(ctx, k),
              child: SizedBox(
                width: 84,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: Theme.of(ctx).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
                    child: Icon(kindIcon(k)),
                  ),
                  const SizedBox(height: 4),
                  Text(k.label.split(' (').first, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 11.5)),
                ]),
              ),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Adicionar componente', textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 12, children: [
                for (final k in VarKind.values)
                  if (k.isComponent) cell(k),
              ]),
              const Divider(height: 28),
              const Text('Variáveis', textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 12, children: [
                for (final k in VarKind.values)
                  if (!k.isComponent) cell(k),
              ]),
            ]),
          ),
        );
      },
    );
    if (k != null) await _add(k);
  }

  Future<void> _add([VarKind? preset]) async {
    var kind = preset ?? VarKind.string;
    var suggestion = '';
    if (preset != null && preset.isComponent) {
      for (var i = 1;; i++) {
        final n = '${preset.menu.toLowerCase()}$i';
        if (!widget.screen.vars.any((v) => v.name == n) && !widget.screen.all.any((x) => x.id == n)) {
          suggestion = n;
          break;
        }
      }
    }
    final name = TextEditingController(text: suggestion);
    final extra = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(preset == null ? 'Nova variável' : 'Novo: ${kind.label}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (preset == null)
            DropdownButtonFormField<VarKind>(
              initialValue: kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tipo'),
              items: [for (final k in VarKind.values) DropdownMenuItem(value: k, child: Text(k.label))],
              onChanged: (v) => set(() => kind = v ?? kind),
            ),
            const SizedBox(height: 10),
            TextField(controller: name, decoration: InputDecoration(labelText: 'Nome', errorText: err)),
            if (kind == VarKind.file || kind == VarKind.custom || kind == VarKind.filePicker || kind == VarKind.firebase || kind == VarKind.firebaseStorage) ...[
              const SizedBox(height: 10),
              TextField(
                controller: extra,
                decoration: InputDecoration(
                  labelText: switch (kind) {
                    VarKind.file => 'Nome do arquivo de dados',
                    VarKind.filePicker => 'Tipo de arquivo (ex.: image/*, audio/*; vazio = qualquer)',
                    VarKind.firebase => 'Caminho no banco (ex.: usuarios)',
                    VarKind.firebaseStorage => 'Pasta dos arquivos (ex.: fotos)',
                    _ => 'Declaração (ex.: private int x = 0)',
                  },
                ),
              ),
            ],
            if (kind.events.isNotEmpty || kind == VarKind.mediaPlayer || kind == VarKind.soundPool)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  [
                    if (kind == VarKind.mediaPlayer || kind == VarKind.soundPool) 'Os sons ficam em "Sons do projeto" (aba Eventos → Mais).',
                    if (kind.events.isNotEmpty) 'Os eventos (${kind.events.map((e) => e.label.toLowerCase()).join(', ')}) aparecem na aba Eventos.',
                  ].join('\n'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final n = name.text.trim();
                if (!ScreenVar.validName.hasMatch(n)) {
                  set(() => err = 'Use letras, números e _ (começando com letra)');
                } else if (widget.screen.vars.any((v) => v.name == n) || widget.screen.all.any((c) => c.id == n)) {
                  set(() => err = 'Esse nome já existe nesta tela');
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Criar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => widget.screen.vars.add(ScreenVar(kind: kind, name: name.text.trim(), extra: extra.text.trim())));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final vars = widget.screen.vars;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: Text('Variáveis · ${widget.screen.title.isEmpty ? widget.screen.name : widget.screen.title}')),
      floatingActionButton: FloatingActionButton.extended(key: const ValueKey('addComponent'), onPressed: _pick, icon: const Icon(Icons.add), label: const Text('Adicionar')),
      body: vars.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Variáveis guardam valores enquanto a tela está aberta (texto, número, listas, mapas) '
                  'e componentes como Intent, Diálogo, Temporizador e Dados salvos. Use-as nos blocos.'),
            )
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              for (final v in vars)
                ListTile(
                  leading: Icon(kindIcon(v.kind)),
                  title: Text(v.name),
                  subtitle: Text(v.kind.label + (v.extra.isEmpty ? '' : ' · ${v.extra}')),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      setState(() => vars.remove(v));
                      widget.onChanged();
                    },
                  ),
                ),
            ]),
    );
  }
}

/// Caixa "Nova variável": tipo (rádio) + nome. Retorna true se criou.
Future<bool> addVarDialog(BuildContext context, AppScreen screen, List<VarKind> kinds, {String title = 'Nova variável'}) async {
  var kind = kinds.length > 1 ? kinds[1] : kinds.first;
  var suggestion = '';
  if (kinds.length == 1 && kind.isComponent) {
    // nome pronto, como no Sketchware (ex.: mediaplayer1)
    for (var i = 1;; i++) {
      final n = '${kind.menu.toLowerCase()}$i';
      if (!screen.vars.any((v) => v.name == n) && !screen.all.any((x) => x.id == n)) {
        suggestion = n;
        break;
      }
    }
  }
  final c = TextEditingController(text: suggestion);
  final mod = TextEditingController(text: 'private');
  final type = TextEditingController();
  final init = TextEditingController();
  final custom = kinds.length == 1 && kinds.first == VarKind.custom;
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!custom)
          RadioGroup<VarKind>(
            groupValue: kind,
            onChanged: (v) => set(() => kind = v ?? kind),
            child: Column(children: [
              for (final k in kinds) RadioListTile<VarKind>(dense: true, contentPadding: EdgeInsets.zero, value: k, title: Text(k.label)),
            ]),
          ),
          if (custom) ...[
            TextField(
              controller: mod,
              decoration: const InputDecoration(
                  labelText: 'private, public ou public static (opcional)', helperText: 'Vazio = visível no pacote.'),
            ),
            const SizedBox(height: 8),
            TextField(controller: type, autofocus: true, decoration: const InputDecoration(labelText: 'Tipo, ex.: File, int, ArrayList<String>')),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: c,
            autofocus: !custom,
            decoration: InputDecoration(labelText: custom ? 'Nome, ex.: arquivo' : 'Nome da variável (diferencia maiúsculas)', errorText: err),
          ),
          if (custom) ...[
            const SizedBox(height: 8),
            TextField(controller: init, decoration: const InputDecoration(labelText: 'Valor inicial, ex.: new File("a.txt") (opcional)')),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final n = c.text.trim();
              final m = mod.text.trim();
              if (custom && !RegExp(r'^[A-Za-z_][\w.]*(<[\w<>,.\s?\[\]]*>)?(\[\])*$').hasMatch(type.text.trim())) {
                set(() => err = 'Informe um tipo Java válido.');
              } else if (custom && !const ['', 'private', 'public', 'protected', 'public static', 'private static', 'static', 'protected static'].contains(m)) {
                set(() => err = 'Modificador: private, public, public static ou vazio.');
              } else if (!ScreenVar.validName.hasMatch(n)) {
                set(() => err = 'Use letras, números e _ (começando com letra).');
              } else if (screen.vars.any((v) => v.name == n) || screen.all.any((x) => x.id == n)) {
                set(() => err = 'Já existe "$n" nesta tela.');
              } else {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Adicionar'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  final n = c.text.trim();
  final iv = init.text.trim().replaceAll(RegExp(r';+$'), '');
  final d = [mod.text.trim(), type.text.trim(), n].where((x) => x.isNotEmpty).join(' ') + (iv.isEmpty ? '' : ' = $iv');
  screen.vars.add(ScreenVar(kind: kind, name: n, extra: custom ? d : ''));
  return true;
}
