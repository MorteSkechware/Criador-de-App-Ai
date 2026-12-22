import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/codegen.dart';
import '../services/xml_layout.dart';
import 'code_text.dart';
import 'phone_preview.dart';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.45);
const _strut = StrutStyle(fontFamily: 'monospace', fontSize: 13, height: 1.45, forceStrutHeight: true);

/// Código com números de linha (só leitura, dá para selecionar e copiar).
class CodeView extends StatelessWidget {
  const CodeView({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lines = code.trimRight().split('\n');
    return SingleChildScrollView(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          color: cs.surfaceContainerHigh,
          padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
          child: Text([for (var i = 1; i <= lines.length; i++) '$i'].join('\n'),
              textAlign: TextAlign.right, strutStyle: _strut, style: _mono.copyWith(color: cs.onSurfaceVariant)),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(6, 8, 16, 8),
            child: SelectableText.rich(
              TextSpan(children: CodeHighlight.spans(lines.join('\n'), CodeColors.of(Theme.of(context).brightness))),
              strutStyle: _strut,
              style: _mono,
            ),
          ),
        ),
      ]),
    );
  }
}

/// "Mostrar código-fonte": arquivos gerados (XML e Java), um por aba.
void showSourceCode(BuildContext context, String subtitle, Map<String, String> files) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (ctx) => DefaultTabController(
        length: files.length,
        child: Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Code Viewer'),
              Text(subtitle, style: const TextStyle(fontSize: 13)),
            ]),
            bottom: files.length < 2 ? null : TabBar(isScrollable: true, tabs: [for (final n in files.keys) Tab(text: n)]),
          ),
          body: files.length < 2
              ? CodeView(code: files.values.first)
              : TabBarView(children: [for (final c in files.values) CodeView(code: c)]),
        ),
      ),
    ),
  );
}

/// Código-fonte da tela: layout XML e, se for Activity, o Java.
void showScreenSource(BuildContext context, AppProject p, AppScreen s) {
  final custom = p.isCustomView(s);
  showSourceCode(context, '${s.name}.xml', {
    '${s.name}.xml': CodeGen.layout(p, s, item: custom),
    if (!custom) '${s.activity}.java': CodeGen.activity(p, s),
  });
}

/// "Editor XML direto": edita o layout como XML; ao salvar, vira componentes da tela de novo.
class XmlEditorPage extends StatefulWidget {
  const XmlEditorPage({super.key, required this.project, required this.screen, required this.onApplied});
  final AppProject project;
  final AppScreen screen;
  final VoidCallback onApplied;

  @override
  State<XmlEditorPage> createState() => _XmlEditorPageState();
}

class _XmlEditorPageState extends State<XmlEditorPage> {
  late final _c = CodeController(text: _generated());
  final _undo = <String>[];
  final _redo = <String>[];
  late String _last = _c.text;
  late String _saved = _c.text;
  bool _restoring = false;

  String _generated() =>
      CodeGen.layoutBody(widget.project, widget.screen, item: widget.project.isCustomView(widget.screen)).replaceFirst('<?xml version="1.0" encoding="utf-8"?>\n', '');

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_restoring || _c.text == _last) return;
      _undo.add(_last);
      if (_undo.length > 200) _undo.removeAt(0);
      _redo.clear();
      _last = _c.text;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(_c.text);
    _restoring = true;
    _c.text = from.removeLast();
    _last = _c.text;
    _restoring = false;
    setState(() {});
  }

  XmlLayoutResult? _parse() {
    try {
      return XmlLayout(widget.project, widget.screen).parse(_c.text);
    } on FormatException catch (e) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Não deu para ler o XML'),
          content: Text(e.message),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return null;
    }
  }

  Future<void> _save() async {
    final r = _parse();
    if (r == null || !mounted) return;
    if (r.notes.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Aplicar o XML?'),
          content: SingleChildScrollView(child: Text(r.notes.map((n) => '• $n').join('\n'))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aplicar')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    widget.screen.components
      ..clear()
      ..addAll(r.components);
    widget.onApplied();
    _saved = _c.text;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Layout salvo: ${r.components.length} componente(s) na tela.'), duration: const Duration(seconds: 2)));
    setState(() {});
  }

  void _preview() {
    final r = _parse();
    if (r == null) return;
    final s = widget.screen;
    final draft = AppScreen(name: s.name, title: s.title, components: r.components, vars: s.vars, funcs: s.funcs, fab: s.fab);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('Visualizar layout')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Center(child: SizedBox(width: 280, child: IgnorePointer(child: PhonePreview(project: widget.project, screen: draft)))),
            if (r.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(r.notes.map((n) => '• $n').join('\n'), style: const TextStyle(fontSize: 12))),
          ]),
        ),
      ),
    );
  }

  Future<bool> _confirmLeave() async {
    if (_c.text == _saved) return true;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sair sem salvar?'),
        content: const Text('O XML foi mudado e ainda não foi salvo na tela.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'out'), child: const Text('Descartar')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Continuar editando')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Salvar')),
        ],
      ),
    );
    if (r == 'save') {
      await _save();
      return _c.text == _saved;
    }
    return r == 'out';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lines = _c.text.split('\n');
    final longest = lines.fold<int>(0, (m, l) => l.length > m ? l.length : m);
    final width = (longest + 4) * 8.0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Editor XML'),
            Text('${widget.screen.name}.xml', style: const TextStyle(fontSize: 13)),
          ]),
          actions: [
            IconButton(tooltip: 'Desfazer', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : () => _restore(_undo, _redo)),
            IconButton(tooltip: 'Refazer', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : () => _restore(_redo, _undo)),
            IconButton(tooltip: 'Salvar', icon: const Icon(Icons.save_outlined), onPressed: _save),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'preview') _preview();
                if (v == 'reset') _c.text = _generated();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'preview', child: Text('Visualizar layout')),
                PopupMenuItem(value: 'reset', child: Text('Voltar ao XML da tela')),
              ],
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: CodeBar(controller: _c),
        ),
        body: LayoutBuilder(
          builder: (ctx, box) => SingleChildScrollView(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                color: cs.surfaceContainerHigh,
                padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
                child: Text([for (var i = 1; i <= lines.length; i++) '$i'].join('\n'),
                    textAlign: TextAlign.right, strutStyle: _strut, style: _mono.copyWith(color: cs.onSurfaceVariant)),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width < box.maxWidth - 40 ? box.maxWidth - 40 : width,
                    child: TextField(
                      key: const ValueKey('xmlField'),
                      controller: _c,
                      maxLines: null,
                      style: _mono,
                      strutStyle: _strut,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.multiline,
                      scrollPhysics: const NeverScrollableScrollPhysics(),
                      decoration: const InputDecoration(border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false, isCollapsed: true, contentPadding: EdgeInsets.fromLTRB(6, 8, 16, 200)),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
