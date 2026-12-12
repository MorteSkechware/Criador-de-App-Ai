import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/codegen.dart';
import '../widgets/action_list.dart';
import '../widgets/save_action.dart';

const _palette = [
  0, 0xFFFFFFFF, 0xFF000000, 0xFF424242, 0xFF9E9E9E, 0xFF3F51B5, 0xFF1E88E5, 0xFF00897B,
  0xFF43A047, 0xFFFDD835, 0xFFF4511E, 0xFFE53935, 0xFFD81B60, 0xFF8E24AA,
];

/// Propriedades + eventos de um componente (edita direto; salva ao voltar).
class ComponentEditor extends StatefulWidget {
  const ComponentEditor({super.key, required this.project, required this.screen, required this.component});
  final AppProject project;
  final AppScreen screen;
  final AppComponent component;

  @override
  State<ComponentEditor> createState() => _ComponentEditorState();
}

class _ComponentEditorState extends State<ComponentEditor> {
  AppComponent get c => widget.component;
  late final _id = TextEditingController(text: c.id);
  String? _idError;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _renameId(String v) {
    final n = v.trim();
    if (n == c.id) {
      setState(() => _idError = null);
      return;
    }
    if (!AppComponent.validId.hasMatch(n)) {
      setState(() => _idError = 'Use minúsculas, números e _ (começando com letra)');
      return;
    }
    if (widget.screen.all.any((o) => o != c && o.id == n) || n == 'raiz') {
      setState(() => _idError = 'Já existe ou é reservado');
      return;
    }
    final old = c.id;
    c.id = n;
    // atualiza referências nas ações desta tela
    for (final a in CodeGen.actionsOf(widget.screen)) {
      if (a.target == old) a.target = n;
      if (a.type == ActionType.ifCond && a.cond == 'marcado' && a.text == old) a.text = n;
      a.text = a.text.replaceAll('{$old}', '{$n}');
      a.text2 = a.text2.replaceAll('{$old}', '{$n}');
    }
    setState(() => _idError = null);
  }

  Widget _field(String label, String value, ValueChanged<String> on, {int lines = 1, TextInputType? kb}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value,
          minLines: 1,
          maxLines: lines,
          keyboardType: kb,
          decoration: InputDecoration(labelText: label),
          onChanged: on,
        ),
      );

  Widget _colors(String label, int value, ValueChanged<int> on) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final col in _palette)
              GestureDetector(
                onTap: () => setState(() => on(col)),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: col == 0 ? null : Color(col),
                    shape: BoxShape.circle,
                    border: Border.all(color: col == value ? Colors.orange : Colors.grey, width: col == value ? 3 : 1),
                  ),
                  child: col == 0 ? const Icon(Icons.format_color_reset, size: 16) : null,
                ),
              ),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = c.type;
    final textual = t.hasText;
    return Scaffold(
      appBar: AppBar(title: Text('${t.label} · ${c.id}'), actions: [SaveAction(project: widget.project)]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _id,
            decoration: InputDecoration(labelText: 'Id (nome no código)', errorText: _idError),
            onChanged: _renameId,
          ),
        ),
        if (textual) _field(t == CompType.input ? 'Texto inicial' : 'Texto', c.text, (v) => c.text = v, lines: 4),
        if (t == CompType.web) _field('Endereço inicial (URL)', c.text, (v) => c.text = v),
        if (t == CompType.input) _field('Dica (aparece quando vazio)', c.hint, (v) => c.hint = v),
        if (t.isList) ...[
          _field('Itens iniciais (um por linha)', c.items, (v) => c.items = v, lines: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Guardar itens no aparelho'),
            subtitle: const Text('Itens adicionados continuam lá ao reabrir o app'),
            value: c.saveItems,
            onChanged: (v) => setState(() => c.saveItems = v),
          ),
        ],
        if (textual) ...[
          Row(children: [
            const Text('Tamanho'),
            Expanded(
              child: Slider(
                value: c.textSize.clamp(10, 40),
                min: 10,
                max: 40,
                divisions: 30,
                label: '${c.textSize.round()}',
                onChanged: (v) => setState(() => c.textSize = v.roundToDouble()),
              ),
            ),
            Text('${c.textSize.round()}'),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Negrito'),
            value: c.bold,
            onChanged: (v) => setState(() => c.bold = v),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'start', icon: Icon(Icons.format_align_left)),
                ButtonSegment(value: 'center', icon: Icon(Icons.format_align_center)),
                ButtonSegment(value: 'end', icon: Icon(Icons.format_align_right)),
              ],
              selected: {c.align},
              onSelectionChanged: (s) => setState(() => c.align = s.first),
            ),
          ),
          _colors('Cor do texto', c.color, (v) => c.color = v),
        ],
        if (t != CompType.space && t != CompType.web)
          _colors(t == CompType.button ? 'Cor do botão' : (t == CompType.divider ? 'Cor da linha' : 'Fundo'), c.background,
              (v) => c.background = v),
        if (t.hasItemLayout || t == CompType.web || t == CompType.space)
          _field(
            t == CompType.space ? 'Altura (dp)' : 'Altura (dp, 0 = ocupar o resto da tela)',
            c.height == 0 ? '' : '${c.height.round()}',
            (v) => setState(() => c.height = double.tryParse(v) ?? 0),
            kb: TextInputType.number,
          ),
        for (final e in t.events) ...[
          const Divider(height: 24),
          Text(e.label, style: Theme.of(context).textTheme.titleMedium),
          if (e == EventType.itemClick || e == EventType.itemLongClick)
            const Text('Use {item} para o texto do item tocado.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          ActionListEditor(
            project: widget.project,
            screen: widget.screen,
            actions: c.events.putIfAbsent(e, () => []),
            inItem: e == EventType.itemClick || e == EventType.itemLongClick,
            args: e == EventType.change ? const ['isChecked'] : const [],
            eventName: '${c.id} · ${e.label}',
            onChanged: () => setState(() {}),
          ),
        ],
      ]),
    );
  }
}
