import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import 'blocks_ui.dart';
import 'prop_dialogs.dart';

/// Tipos de variável de um More Block: (rótulo, token do spec).
const moreBlockVarTypes = <(String, String)>[
  ('String', 's'),
  ('Número', 'd'),
  ('Boolean', 'b'),
  ('View', 'm.view'),
  ('TextView', 'm.textview'),
  ('EditText', 'm.edittext'),
  ('ImageView', 'm.imageview'),
  ('ListView', 'm.listview'),
  ('Map', 'm.varMap'),
  ('Lista de texto', 'm.listStr'),
  ('Lista de números', 'm.listInt'),
  ('Lista de maps', 'm.listMap'),
];

/// Argumentos do corpo de um More Block no formato "nome:tipo" (tipo '' = componente/lista).
List<String> moreBlockArgs(ScreenFunc f) => [
      for (final (k, n) in f.params) '$n:${ScreenFunc.argType(k)}',
      '$funcReturnMarker${f.returns}',
    ];

/// Cria (ou edita) um More Block, como o diálogo "Moreblock" do Sketchware Pro.
Future<ScreenFunc?> editMoreBlock(BuildContext context, AppScreen s, {ScreenFunc? func}) =>
    Navigator.push<ScreenFunc>(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => _MoreBlockPage(screen: s, func: func)));

/// Troca o nome de um parâmetro nos blocos do corpo (os "getArg" que o leem).
void renameMoreBlockArg(List<AppAction> list, String from, String to) {
  for (final a in list) {
    _renameInAction(a, from, to);
  }
}

void _renameInAction(AppAction a, String from, String to) {
  if (a.block != null) _renameInBlock(a.block!, from, to);
  renameMoreBlockArg(a.then, from, to);
  renameMoreBlockArg(a.otherwise, from, to);
}

void _renameInBlock(Block b, String from, String to) {
  if (b.op == 'getArg' && b.spec == from) b.spec = to;
  for (final p in b.params) {
    if (p is Block) _renameInBlock(p, from, to);
  }
  renameMoreBlockArg(b.sub1, from, to);
  renameMoreBlockArg(b.sub2, from, to);
}

class _MoreBlockPage extends StatefulWidget {
  const _MoreBlockPage({required this.screen, this.func});
  final AppScreen screen;
  final ScreenFunc? func;

  @override
  State<_MoreBlockPage> createState() => _MoreBlockPageState();
}

class _MoreBlockPageState extends State<_MoreBlockPage> {
  final _name = TextEditingController();
  String _returns = '';
  // partes depois do nome: tokens "%b.nome" ou palavras
  final _parts = <String>[];
  // parâmetro renomeado: nome novo -> nome antigo (para arrumar os blocos do corpo)
  final _renamed = <String, String>{};

  static final _argName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,30}$');

  @override
  void initState() {
    super.initState();
    final f = widget.func;
    if (f != null) {
      _name.text = f.name;
      _returns = f.returns;
      final words = f.spec.trim().split(RegExp(r'\s+'));
      _parts.addAll(words.length > 1 ? words.sublist(1) : const []);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _spec => [_name.text.trim(), ..._parts].where((x) => x.isNotEmpty).join(' ');

  List<String> get _varNames => [for (final x in _parts) if (moreBlockParam.hasMatch(x)) moreBlockParam.firstMatch(x)!.group(2)!];

  String? get _nameError {
    final n = _name.text.trim();
    if (n.isEmpty) return null;
    if (!ScreenFunc.validName.hasMatch(n)) return 'Use letras, números e _ (começando com letra).';
    if (widget.screen.funcs.any((f) => f.name == n && f != widget.func)) return 'Já existe um More Block com esse nome.';
    return null;
  }

  static String _typeLabel(String tok) => moreBlockVarTypes.where((e) => e.$2 == tok).firstOrNull?.$1 ?? tok;

  /// Pede o nome de um parâmetro (ou o texto de um rótulo) num balão pequeno.
  Future<String?> _ask(String title, {String value = '', bool label = false, String? except}) async {
    String? out;
    await pickText(context, title, value, (v) {
      final t = v.trim();
      if (label) {
        if (t.isEmpty) return 'Escreva o texto';
        if (t.contains('%')) return 'Sem o símbolo %';
      } else {
        if (!_argName.hasMatch(t)) return 'Use letras, números e _ (começando com letra)';
        if (t != except && _varNames.contains(t)) return 'Já existe um parâmetro com esse nome';
      }
      out = t;
      return null;
    });
    return out;
  }

  Future<void> _add(String tok) async {
    if (tok == 'label') {
      final t = await _ask('Texto do bloco', label: true);
      if (t != null) setState(() => _parts.addAll(t.split(RegExp(r'\s+'))));
      return;
    }
    final n = await _ask('Parâmetro ${_typeLabel(tok)}');
    if (n != null) setState(() => _parts.add('%$tok.$n'));
  }

  Future<void> _partMenu(int i) async {
    final part = _parts[i];
    final m = moreBlockParam.firstMatch(part);
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(m == null ? 'Texto "$part"' : 'Parâmetro "${m.group(2)}" (${_typeLabel(m.group(1)!)})',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (i > 0) ListTile(leading: const Icon(Icons.arrow_back), title: const Text('Mover para a esquerda'), onTap: () => Navigator.pop(ctx, 'left')),
          if (i < _parts.length - 1)
            ListTile(leading: const Icon(Icons.arrow_forward), title: const Text('Mover para a direita'), onTap: () => Navigator.pop(ctx, 'right')),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Renomear'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Remover'), onTap: () => Navigator.pop(ctx, 'remove')),
        ]),
      ),
    );
    if (r == null || !mounted) return;
    switch (r) {
      case 'left':
        setState(() => _parts.insert(i - 1, _parts.removeAt(i)));
      case 'right':
        setState(() => _parts.insert(i + 1, _parts.removeAt(i)));
      case 'remove':
        setState(() => _parts.removeAt(i));
      case 'rename':
        if (m == null) {
          final t = await _ask('Texto do bloco', value: part, label: true);
          if (t != null) setState(() => _parts.replaceRange(i, i + 1, t.split(RegExp(r'\s+'))));
        } else {
          final old = m.group(2)!;
          final t = await _ask('Nome do parâmetro', value: old, except: old);
          if (t != null && t != old) {
            setState(() {
              _parts[i] = '%${m.group(1)}.$t';
              _renamed[t] = _renamed.remove(old) ?? old;
            });
          }
        }
    }
  }

  /// A definição do bloco, como uma peça: nome, textos e parâmetros (toque para mexer).
  Widget _definition() {
    const purple = Color(moreBlocksColor);
    Widget param(int i, String tok, String name) {
      final shape = switch (tok) {
        'b' => const BeveledRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
        'd' => const StadiumBorder(),
        's' => RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        _ => RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      };
      final light = tok == 'b' || tok == 'd' || tok == 's';
      return Material(
        key: ValueKey('mbPart$i'),
        color: light ? Colors.white : const Color(0xFF5E35B1),
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => _partMenu(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(name, style: TextStyle(fontSize: 13, color: light ? Colors.black87 : Colors.white, fontWeight: FontWeight.w600)),
          ),
        ),
      );
    }

    final name = _name.text.trim();
    return Container(
      key: const ValueKey('mbPreview'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: purple,
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomLeft: Radius.circular(6), bottomRight: Radius.circular(6)),
      ),
      child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        const Text('definir', style: TextStyle(color: Colors.white70, fontSize: 12)),
        Text(name.isEmpty ? 'nome do bloco' : name,
            style: TextStyle(color: name.isEmpty ? Colors.white54 : Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        for (var i = 0; i < _parts.length; i++)
          if (moreBlockParam.firstMatch(_parts[i]) case final m?)
            param(i, m.group(1)!, m.group(2)!)
          else
            InkWell(
              key: ValueKey('mbPart$i'),
              onTap: () => _partMenu(i),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_parts[i], style: const TextStyle(color: Colors.white, fontSize: 14))),
            ),
        if (_returns.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
            child: Text('devolve ${_typeLabel(_returns)}', style: const TextStyle(color: Colors.white, fontSize: 11)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ok = _name.text.trim().isNotEmpty && _nameError == null;
    Widget section(String t, [String? sub]) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: tt.titleSmall),
            if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(widget.func == null ? 'Novo More Block' : 'Editar More Block')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        _definition(),
        const SizedBox(height: 8),
        Row(children: [
          Text('Na paleta:', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: BlockView(block: Block.func(_spec.isEmpty ? 'bloco' : _spec, returns: _returns)),
            ),
          ),
        ]),
        if (_parts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Toque numa parte do bloco para mover, renomear ou remover.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
        section('Nome do bloco'),
        TextField(
          key: const ValueKey('mbName'),
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(isDense: true, hintText: 'ex.: mostrarAviso', errorText: _nameError, counterText: ''),
          onChanged: (_) => setState(() {}),
        ),
        section('O bloco devolve', 'Como no Sketchware Pro: "Nada" executa ações; os outros encaixam como valor e usam o bloco "devolver".'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in ScreenFunc.returnTypes.entries)
            ChoiceChip(
              key: ValueKey('mbRet:${e.key}'),
              visualDensity: VisualDensity.compact,
              label: Text(e.value),
              selected: _returns == e.key,
              onSelected: (_) => setState(() => _returns = e.key),
            ),
        ]),
        section('Adicionar ao bloco', 'Texto aparece escrito na peça; os outros viram espaços para encaixar valores.'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ActionChip(
            key: const ValueKey('mbAdd:label'),
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.text_fields, size: 18),
            label: const Text('Texto'),
            onPressed: () => _add('label'),
          ),
          for (final (l, tok) in moreBlockVarTypes)
            ActionChip(
              key: ValueKey('mbAdd:$tok'),
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                switch (tok) { 's' => Icons.abc, 'd' => Icons.pin_outlined, 'b' => Icons.toggle_on_outlined, _ => tok.startsWith('m.list') ? Icons.list : Icons.widgets_outlined },
                size: 18,
              ),
              label: Text(l),
              onPressed: () => _add(tok),
            ),
        ]),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const ValueKey('mbSave'),
                onPressed: ok
                    ? () {
                        final f = widget.func ?? ScreenFunc(name: '', spec: '');
                        for (final e in _renamed.entries) {
                          if (_varNames.contains(e.key)) renameMoreBlockArg(f.actions, e.value, e.key);
                        }
                        f
                          ..name = _name.text.trim()
                          ..spec = _spec
                          ..returns = _returns;
                        Navigator.pop(context, f);
                      }
                    : null,
                child: Text(widget.func == null ? 'Criar' : 'Salvar'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
