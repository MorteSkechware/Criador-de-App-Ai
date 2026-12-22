import 'code_text.dart';
import '../services/sketchware_blocks.dart';
import '../services/apk_builder.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../screens/ai_settings_screen.dart';
import '../services/ai_blocks.dart';
import '../services/ai_service.dart';
import '../services/missing_blocks.dart';
import '../services/storage.dart';
import 'blocks_ui.dart';
import 'save_action.dart';
import 'sketchware_blocks_page.dart';

const _blockColors = [
  0xFF8A55D7, 0xFFE1A92A, 0xFFEE7D16, 0xFF5CB722, 0xFF23B9A9, 0xFF4A6CD4, 0xFF2CA5E2, 0xFFD32F2F, 0xFF6D4C41, 0xFF455A64,
];

Future<void> _saveProject(AppProject p) async {
  useProjectBlocks(p.customBlocks);
  await Storage.instance.changed(p);
}

Future<bool> _ensureAi(BuildContext context) async {
  if (AiService.instance.isReady) return true;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen()));
  return AiService.instance.isReady;
}

Future<String?> _ask(BuildContext context, String title, String hint) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, maxLines: 4, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Pedir à IA')),
      ],
    ),
  );
}

Future<T?> _busy<T>(BuildContext context, Future<T> Function() job) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('A IA está montando…'))]),
    ),
  );
  try {
    return await job();
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    return null;
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

/// Pede à IA um bloco novo; mostra para revisar e salva em "Meus blocos".
Future<CustomBlock?> aiNewBlock(BuildContext context, AppProject p) async {
  if (!await _ensureAi(context) || !context.mounted) return null;
  final req = await _ask(context, 'Criar bloco com IA', 'Ex.: um bloco que mostra um alerta com título e mensagem');
  if (req == null || req.trim().isEmpty || !context.mounted) return null;
  useProjectBlocks(p.customBlocks);
  final r = await _busy(
    context,
    () => AiService.instance.run(AiTask.newBlock, req,
        context: 'App "${p.name}". Telas: ${p.screens.map((s) => '${s.name} (${s.activity})').join(', ')}.\n'
            'Meus blocos atuais: ${p.customBlocks.map((c) => c.name).join(', ')}'),
  );
  if (r == null || !context.mounted) return null;
  final c = AiBlocks.customFrom(r);
  if (c == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A IA não devolveu um bloco. Tente pedir de novo.')));
    return null;
  }
  // Guarda na hora (antes só ficava salvo se tocasse em "Salvar bloco" no editor; voltando, o bloco sumia).
  final problem = AiBlocks.keepNewBlock(p, c);
  final kept = problem == null;
  if (kept) {
    await _saveProject(p);
    if (!context.mounted) return c;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bloco "${c.name}" salvo em "Meus blocos".')));
  }
  final explanation = '${r['explanation'] ?? ''}';
  // abre o editor já preenchido para revisar (ou corrigir, se a IA errou algo)
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => CustomBlockPage(project: p, block: c, isNew: !kept, note: explanation, firstError: problem),
    ),
  );
  return kept || ok == true ? c : null;
}

/// Pede à IA os blocos de um evento; mostra a proposta e, se aprovar, acrescenta em [target].
Future<bool> aiMakeBlocks(
  BuildContext context, {
  required AppProject project,
  required AppScreen screen,
  required List<AppAction> target,
  required String event,
  List<String> args = const [],
}) async {
  if (!await _ensureAi(context) || !context.mounted) return false;
  final req = await _ask(context, 'Gerar blocos com IA', 'Ex.: se o campo nome estiver vazio mostre um erro, senão vá para a tela 2');
  if (req == null || req.trim().isEmpty || !context.mounted) return false;
  useProjectBlocks(project.customBlocks);
  final ctx = StringBuffer()
    ..writeln('App "${project.name}". Tela atual: ${screen.name} (${screen.activity}).')
    ..writeln('Outras telas: ${project.screens.map((s) => s.name).join(', ')}.')
    ..writeln('Evento: $event. Argumentos do evento: ${args.isEmpty ? 'nenhum' : args.join(', ')}.')
    ..writeln('Componentes (id: tipo): ${screen.all.map((c) => '${c.id}: ${c.type.androidClass}').join(', ')}')
    ..writeln('Variáveis (nome: tipo): ${screen.vars.map((v) => '${v.name}: ${v.kind.name}').join(', ')}')
    ..writeln('Blocos já neste evento: ${target.map((a) => a.summary).join(' | ')}');
  final r = await _busy(context, () => AiService.instance.run(AiTask.blocks, req, context: ctx.toString()));
  if (r == null || !context.mounted) return false;
  final d = AiBlocks.parse(r, project, screen);
  if (d.actions.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('A IA não montou blocos válidos. ${d.issues.take(3).join(' ')}')));
    return false;
  }
  // pré-visualização com os blocos novos registrados
  final saved = Map.of(customBlockDefs);
  for (final c in d.newBlocks) {
    customBlockDefs[c.name] = c.def;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => AlertDialog(
      title: const Text('Blocos propostos pela IA'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (d.summary.isNotEmpty) Text(d.summary),
            const SizedBox(height: 10),
            for (final a in d.actions) _Tree(action: a),
            if (d.newBlocks.isNotEmpty) ...[
              const Divider(),
              const Text('Blocos novos (vão para "Meus blocos"):', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final c in d.newBlocks)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    BlockView(block: Block.of(c.def)),
                    Text(c.java, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                  ]),
                ),
            ],
            if (d.newVars.isNotEmpty) ...[
              const Divider(),
              Text('Variáveis novas: ${d.newVars.map((v) => '${v.name} (${v.kind.label})').join(', ')}'),
            ],
            if (d.issues.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Avisos:\n${d.issues.join('\n')}', style: const TextStyle(color: Colors.orange, fontSize: 12)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Descartar')),
        FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Aplicar')),
      ],
    ),
  );
  customBlockDefs
    ..clear()
    ..addAll(saved);
  if (ok != true) return false;
  project.customBlocks.addAll(d.newBlocks);
  screen.vars.addAll(d.newVars);
  target.addAll(d.actions);
  await _saveProject(project);
  return true;
}

class _Tree extends StatelessWidget {
  const _Tree({required this.action});
  final AppAction action;

  @override
  Widget build(BuildContext context) {
    final b = action.block!;
    Widget inner(List<AppAction> l) => Padding(
          padding: const EdgeInsets.only(left: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final a in l) _Tree(action: a)]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        BlockView(block: b, dense: true),
        if (b.sub1.isNotEmpty) inner(b.sub1),
        if (b.sub2.isNotEmpty) ...[const Text('senão', style: TextStyle(fontSize: 11)), inner(b.sub2)],
      ]),
    );
  }
}

/// Cria/edita um bloco personalizado.
class CustomBlockPage extends StatefulWidget {
  const CustomBlockPage({super.key, required this.project, required this.block, this.isNew = false, this.note = '', this.firstError});
  final AppProject project;
  final CustomBlock block;
  final bool isNew;
  final String note;

  /// Problema já encontrado ao abrir (ex.: bloco da IA que não pôde ser salvo sozinho).
  final String? firstError;

  @override
  State<CustomBlockPage> createState() => _CustomBlockPageState();
}

class _CustomBlockPageState extends State<CustomBlockPage> {
  CustomBlock get c => widget.block;
  late final _name = TextEditingController(text: c.name);
  late final _spec = TextEditingController(text: c.spec);
  late final _java = CodeController(text: c.java);
  late String _type = c.type;
  late int _color = c.color;
  late String? _err = widget.firstError;
  bool _saved = false;

  CustomBlock get _draft => CustomBlock(name: _name.text.trim(), spec: _spec.text.trim(), type: _type, java: _java.text, color: _color);

  Future<void> _save() async {
    final d = _draft;
    var err = d.problem;
    if (err == null && widget.isNew && !CustomBlock.simpleName.hasMatch(d.name)) {
      err = 'Nome: use letras, números e _ (começando com letra).';
    }
    if (err == null && widget.project.customBlocks.any((x) => x != c && x.name == d.name)) err = 'Já existe "${d.name}" em Meus blocos.';
    if (err != null) {
      setState(() => _err = err);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não salvou: $err')));
      return;
    }
    final old = c.name;
    c
      ..name = d.name
      ..spec = d.spec
      ..type = d.type
      ..java = d.java
      ..color = d.color;
    if (!widget.project.customBlocks.contains(c)) widget.project.customBlocks.add(c);
    if (old != c.name && !widget.isNew) _renameUses(old, c.name);
    await _saveProject(widget.project);
    _saved = true;
    if (mounted) Navigator.pop(context, true);
  }

  void _renameUses(String from, String to) {
    void walk(List<AppAction> l) {
      for (final a in l) {
        final b = a.block;
        if (b == null) continue;
        void fix(Block x) {
          if (x.op == from) x.op = to;
          for (final p in x.params) {
            if (p is Block) fix(p);
          }
          walk(x.sub1);
          walk(x.sub2);
        }

        fix(b);
      }
    }

    for (final s in widget.project.screens) {
      walk(s.onOpen);
      for (final comp in s.all) {
        comp.events.values.forEach(walk);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    final preview = d.spec.isEmpty ? null : Block(op: '_preview', spec: d.spec, type: d.type);
    // bloco novo ainda fora de "Meus blocos": pergunta antes de sair sem salvar
    final unsavedNew = widget.isNew && !_saved && !widget.project.customBlocks.contains(c) && d.spec.isNotEmpty;
    return PopScope(
      canPop: !unsavedNew,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (dc) => AlertDialog(
            title: const Text('Sair sem salvar?'),
            content: const Text('Este bloco ainda não está em "Meus blocos". Se sair agora, ele será perdido.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Sair sem salvar')),
              FilledButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Continuar editando')),
            ],
          ),
        );
        if (leave == true && context.mounted) Navigator.pop(context, false);
      },
      child: _scaffold(context, preview),
    );
  }

  Widget _scaffold(BuildContext context, Block? preview) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'Novo bloco' : 'Editar bloco'),
        actions: [IconButton(icon: const Icon(Icons.check), onPressed: _save)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.note.isNotEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Text('IA: ${widget.note}'))),
        if (_err != null)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('⚠ $_err', style: const TextStyle(color: Colors.orange))),
        if (preview != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _ColoredPreview(block: preview, color: _color),
            ),
          ),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome (no código)', helperText: 'Ex.: mostrarAlerta'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _spec,
          decoration: const InputDecoration(
            labelText: 'Texto do bloco',
            helperText: '%s texto · %d número · %b condição · %m.view componente · %m.varStr variável · %m.activity tela',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _type,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Formato'),
          items: [for (final e in CustomBlock.types.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _type = v ?? ' '),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _java,
          minLines: 6,
          maxLines: null,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Código Java',
            helperText: 'Use {0}, {1}… para cada parâmetro${_type == 'c' ? ' e {s1} para os blocos de dentro' : ''}.'
                '${_type == ' ' || _type == 'c' ? ' Termine com ;' : ' Uma expressão, sem ;'}',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in _blockColors)
            GestureDetector(
              onTap: () => setState(() => _color = col),
              child: CircleAvatar(
                radius: 15,
                backgroundColor: Color(col),
                child: col == _color ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
              ),
            ),
        ]),
        const SizedBox(height: 16),
        FilledButton(onPressed: _save, child: const Text('Salvar bloco')),
      ]),
    );
  }
}

class _ColoredPreview extends StatelessWidget {
  const _ColoredPreview({required this.block, required this.color});
  final Block block;
  final int color;

  @override
  Widget build(BuildContext context) {
    final b = Block.of(BlockDef(myBlocksCategory, block.op, block.spec, block.type, ''))
      ..spec = block.spec
      ..type = block.type;
    return BlockView(block: b, colorOverride: color);
  }
}

/// Lista de "Meus blocos" do projeto.
class MyBlocksPage extends StatefulWidget {
  const MyBlocksPage({super.key, required this.project});
  final AppProject project;

  @override
  State<MyBlocksPage> createState() => _MyBlocksPageState();
}

class _MyBlocksPageState extends State<MyBlocksPage> {
  AppProject get p => widget.project;

  /// Exporta "Meus blocos" (inclusive os que a IA criou) no formato do Sketchware Pro.
  Future<void> _export(String how) async {
    final ok = p.customBlocks.where((c) => c.problem == null).toList();
    final skipped = p.customBlocks.length - ok.length;
    final extra = skipped > 0 ? ' ($skipped com problema ficaram de fora)' : '';
    try {
      if (how == 'direct') {
        if (!await ApkBuilder.instance.storageStatus()) {
          await ApkBuilder.instance.requestStorage();
          if (!await ApkBuilder.instance.storageStatus()) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Permita o acesso a todos os arquivos para gravar na pasta do Sketchware Pro e toque de novo.'),
                ),
              );
            }
            return;
          }
        }
        final n = await SketchwareBlocks.exportToDevice(ok);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '$n bloco(s) gravado(s) no Sketchware Pro, na paleta "Criador de Apps IA"$extra. Feche e abra o Sketchware Pro.',
              ),
            ),
          );
        }
      } else {
        final dir = Directory('${(await getTemporaryDirectory()).path}/blocos');
        await dir.create(recursive: true);
        final f = File('${dir.path}/${AppProject.slug(p.name)}_blocos.json');
        await f.writeAsString(SketchwareBlocks.exportJson(ok));
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'Blocos de ${p.name} para o Sketchware Pro$extra'));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não deu para exportar: $e')));
    }
  }

  Future<void> _new() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => CustomBlockPage(project: p, block: CustomBlock(name: '', spec: ''), isNew: true)));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    useProjectBlocks(p.customBlocks);
    return Scaffold(
      appBar: AppBar(title: const Text('Meus blocos'), actions: [
        IconButton(
          tooltip: 'Trazer blocos do Sketchware Pro',
          icon: const Icon(Icons.extension_outlined),
          onPressed: () async {
            final n = await Navigator.push<int>(context, MaterialPageRoute(builder: (_) => SketchwareBlocksPage(project: p)));
            if (!context.mounted) return;
            setState(() {});
            if (n != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n bloco(s) do Sketchware Pro adicionado(s).')));
          },
        ),
        PopupMenuButton<String>(
          key: const ValueKey('exportBlocks'),
          tooltip: 'Exportar para o Sketchware Pro',
          icon: const Icon(Icons.ios_share),
          enabled: p.customBlocks.isNotEmpty,
          onSelected: _export,
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'direct',
              child: ListTile(
                leading: Icon(Icons.install_mobile),
                title: Text('Pôr no Sketchware Pro'),
                subtitle: Text('Paleta "Criador de Apps IA" no Gerenciador de blocos'),
              ),
            ),
            PopupMenuItem(
              value: 'file',
              child: ListTile(
                leading: Icon(Icons.share),
                title: Text('Compartilhar arquivo .json'),
                subtitle: Text('Importe no Gerenciador de blocos do Sketchware Pro'),
              ),
            ),
          ],
        ),
        SaveAction(project: p),
      ]),
      floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        FloatingActionButton.extended(
          heroTag: 'ia',
          onPressed: () async {
            await aiNewBlock(context, p);
            setState(() {});
          },
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Criar com IA'),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.extended(heroTag: 'novo', onPressed: _new, icon: const Icon(Icons.add), label: const Text('Novo bloco')),
      ]),
      body: p.customBlocks.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Crie peças novas com o seu próprio código Java (ou peça à IA). '
                  'Elas aparecem na paleta em "Meus blocos" e vão junto quando você exporta para o Sketchware Pro.'),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 160), children: [
              for (final c in [...p.customBlocks])
                Card(
                  child: ListTile(
                    title: Align(alignment: Alignment.centerLeft, child: BlockView(block: Block.of(c.def))),
                    subtitle: Text('${c.name} · ${CustomBlock.types[c.type]}${c.problem == null ? '' : '\n⚠ ${c.problem}'}'),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomBlockPage(project: p, block: c)));
                      setState(() {});
                    },
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        p.customBlocks.remove(c);
                        await _saveProject(p);
                        setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

/// Pede à IA os blocos que o projeto usa e que o app não conhece; mostra para revisar e, se aprovar,
/// salva em "Meus blocos" (assim eles passam a aparecer e a gerar código).
Future<int> aiFillMissing(BuildContext context, AppProject p, {List<MissingBlock>? missing}) async {
  useProjectBlocks(p.customBlocks);
  final list = missing ?? MissingBlocks.of(p);
  if (list.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nada faltando: todos os blocos são conhecidos.')));
    return 0;
  }
  if (!await _ensureAi(context) || !context.mounted) return 0;
  final r = await _busy(
    context,
    () => AiService.instance.run(AiTask.missingBlocks, 'Crie os ${list.length} blocos que faltam.',
        context: MissingBlocks.context(p, list)),
  );
  if (r == null || !context.mounted) return 0;
  final byOp = {for (final m in list) m.op: m};
  final made = <CustomBlock>[];
  final notes = <String, String>{};
  final issues = <String>[];
  for (final m in (r['blocks'] as List? ?? const []).whereType<Map>()) {
    final c = AiBlocks.customFrom(m);
    final want = c == null ? null : byOp[c.name];
    if (c == null || want == null) continue; // só aceita blocos que realmente faltam
    c
      ..spec = want.spec // o texto (e os parâmetros) têm que ser os do bloco usado
      ..type = want.customType;
    final w = c.problem;
    if (w != null) {
      issues.add('${c.name}: $w');
      continue;
    }
    if (made.any((x) => x.name == c.name)) continue;
    made.add(c);
    notes[c.name] = '${m['explanation'] ?? ''}';
  }
  if (made.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('A IA não conseguiu criar os blocos que faltam. ${issues.take(2).join(' ')}')));
    return 0;
  }
  final chosen = {for (final c in made) c.name};
  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) => AlertDialog(
        icon: const Icon(Icons.auto_fix_high),
        title: const Text('Blocos criados pela IA'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('${made.length} de ${list.length} blocos que faltavam. Revise o código antes de aplicar; '
                  'depois você pode editar cada um em "Meus blocos".'),
              const SizedBox(height: 8),
              for (final c in made)
                Card.outlined(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: CheckboxListTile(
                    value: chosen.contains(c.name),
                    onChanged: (v) => set(() => v == true ? chosen.add(c.name) : chosen.remove(c.name)),
                    title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c.spec}  ·  usado ${byOp[c.name]!.count}x'),
                      if (notes[c.name]!.isNotEmpty) Text(notes[c.name]!),
                      const SizedBox(height: 4),
                      Text(c.java, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                    ]),
                  ),
                ),
              if (made.length < list.length)
                Text('Ainda faltam: ${list.where((m) => !chosen.contains(m.op) && !made.any((c) => c.name == m.op)).map((m) => m.op).join(', ')}',
                    style: const TextStyle(fontSize: 12)),
              if (issues.isNotEmpty)
                Text('Avisos:\n${issues.join('\n')}', style: const TextStyle(color: Colors.orange, fontSize: 12)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Descartar')),
          FilledButton(onPressed: chosen.isEmpty ? null : () => Navigator.pop(dc, true), child: const Text('Aplicar')),
        ],
      ),
    ),
  );
  if (ok != true) return 0;
  final add = made.where((c) => chosen.contains(c.name)).toList();
  p.customBlocks.addAll(add);
  await _saveProject(p);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${add.length} bloco(s) adicionados em "Meus blocos".')));
  }
  return add.length;
}
