import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/widget_collection.dart';
import '../services/ai_service.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/save_action.dart';
import '../widgets/action_list.dart';
import '../widgets/block_drag.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/block_collection_page.dart';
import '../widgets/blocks_ui.dart';
import '../widgets/code_pages.dart';
import '../widgets/images_page.dart';
import '../widgets/sounds_page.dart';
import '../widgets/more_block_page.dart';
import '../widgets/my_blocks.dart';
import '../widgets/phone_preview.dart';
import 'ai_settings_screen.dart';
import 'build_screen.dart';
import 'component_editor.dart';
import 'project_screen.dart' show editAppSettings;
import '../widgets/prop_dialogs.dart';

String _baseId(CompType t) => switch (t) {
  CompType.text => 'texto',
  CompType.button => 'botao',
  CompType.input => 'campo',
  CompType.checkbox => 'caixa',
  CompType.toggle => 'interruptor',
  CompType.list => 'lista',
  CompType.web => 'web',
  CompType.divider => 'divisor',
  CompType.space => 'espaco',
  CompType.linearH => 'linear',
  CompType.linearV => 'linear',
  CompType.scrollV => 'scroll',
  CompType.scrollH => 'scroll',
  CompType.image => 'imagem',
  CompType.progress => 'progresso',
  CompType.seek => 'deslizante',
  CompType.spinner => 'escolha',
  CompType.radio => 'opcao',
  CompType.radioGroup => 'grupo',
  CompType.card => 'cartao',
  CompType.grid => 'grade',
  CompType.recycler => 'recyclerview',
  CompType.viewPager => 'viewpager',
  CompType.include => 'include',
  CompType.rating => 'estrelas',
  CompType.relative => 'relativo',
  CompType.autoComplete => 'sugestao',
  CompType.multiAutoComplete => 'sugestoes',
  CompType.materialButton => 'botao',
  CompType.circleImage => 'foto',
  CompType.search => 'busca',
  CompType.video => 'video',
  CompType.textInput => 'campo',
  CompType.tabLayout => 'abas',
  CompType.bottomNav => 'navegacao',
  CompType.swipeRefresh => 'atualizar',
};

class ScreenEditor extends StatefulWidget {
  const ScreenEditor({super.key, required this.project, required this.screen});
  final AppProject project;
  final AppScreen screen;

  @override
  State<ScreenEditor> createState() => _ScreenEditorState();
}

class _ScreenEditorState extends State<ScreenEditor> {
  AppProject get p => widget.project;
  AppScreen get s => widget.screen;
  String? _selected;

  /// Só para testes: seleciona um componente pelo id.
  @visibleForTesting
  void selectForTest(String id) => setState(() => _selected = id);
  bool _aiBusy = false;

  @override
  void initState() {
    super.initState();
    widget.project.link();
    useProjectBlocks(p.customBlocks);
    WidgetCollection.instance.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  ScaffoldMessengerState? _messenger;

  /// 0 = widgets, 1 = coleção (widgets salvos).
  int _paletteTab = 0;

  Future<void> _dropTemplate(WidgetTemplate t, List<AppComponent> into, int at) async {
    final c = t.instantiate(s);
    into.insert(at.clamp(0, into.length), c);
    _selected = c.id;
    await _save();
  }

  /// Salva o componente (com os de dentro) na coleção.
  Future<void> _saveToCollection(AppComponent c) async {
    final name = TextEditingController(text: c.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => PropDialog(
        title: 'Salvar na coleção',
        icon: Icons.bookmark_add_outlined,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
        child: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(isDense: true, labelText: 'Nome do widget', border: OutlineInputBorder()),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await WidgetCollection.instance.add(name.text.trim().isEmpty ? c.id : name.text.trim(), c);
    if (!mounted) return;
    setState(() => _paletteTab = 1);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Salvo na coleção: arraste-o para qualquer tela.')));
  }

  /// "Create a widget": monta um widget configurado e guarda na coleção.
  Future<void> _createWidget() async {
    final types = [..._layouts, ..._widgets];
    var type = CompType.button;
    final name = TextEditingController(text: 'Meu botão');
    final text = TextEditingController(text: 'Botão');
    final hint = TextEditingController();
    final size = TextEditingController(text: '16');
    var bold = false;
    var bg = 0;
    var fg = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Criar um widget'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nome na coleção'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<CompType>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: [
                    for (final t in types)
                      DropdownMenuItem(
                        value: t,
                        child: Row(children: [Icon(compIcon(t), size: 18), const SizedBox(width: 8), Text(_paletteName(t))]),
                      ),
                  ],
                  onChanged: (v) => set(() => type = v ?? type),
                ),
                if (type.hasText) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: text,
                    decoration: const InputDecoration(labelText: 'Texto'),
                  ),
                ],
                if (type.isInput || type == CompType.search) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: hint,
                    decoration: const InputDecoration(labelText: 'Dica'),
                  ),
                ],
                if (type.hasText) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: size,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Tamanho do texto (sp)'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Negrito'),
                    value: bold,
                    onChanged: (v) => set(() => bold = v),
                  ),
                ],
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerLeft, child: Text(type.hasText ? 'Fundo / cor do texto:' : 'Fundo:')),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in const [
                      0,
                      0xFF3F51B5,
                      0xFF2196F3,
                      0xFF009688,
                      0xFF4CAF50,
                      0xFFFF9800,
                      0xFFF44336,
                      0xFF9C27B0,
                      0xFF212121,
                      0xFFFFFFFF,
                    ])
                      GestureDetector(
                        onTap: () => set(() => bg = c),
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: c == 0 ? Colors.grey.shade300 : Color(c),
                          child: bg == c
                              ? Icon(Icons.check, size: 16, color: c == 0 || c == 0xFFFFFFFF ? Colors.black : Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
                if (type.hasText) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in const [0, 0xFF000000, 0xFFFFFFFF, 0xFF3F51B5, 0xFFF44336, 0xFF4CAF50])
                        GestureDetector(
                          onTap: () => set(() => fg = c),
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: c == 0 ? Colors.grey.shade300 : Color(c),
                            child: fg == c
                                ? Icon(Icons.check, size: 14, color: c == 0xFF000000 || c == 0xFF3F51B5 ? Colors.white : Colors.black)
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Criar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final c = AppComponent(
      id: _baseId(type),
      type: type,
      text: type.hasText ? text.text : '',
      hint: hint.text,
      textSize: double.tryParse(size.text.replaceAll(',', '.')) ?? 16,
      bold: bold,
      background: bg,
      color: fg,
      items: switch (type) {
        CompType.spinner || CompType.autoComplete || CompType.multiAutoComplete => 'Opção 1\nOpção 2',
        _ => '',
      },
      max: type == CompType.rating ? 5 : 100,
    );
    await WidgetCollection.instance.add(name.text.trim().isEmpty ? _paletteName(type) : name.text.trim(), c);
    if (mounted) setState(() => _paletteTab = 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    // o aviso "excluído / Desfazer" não segue para outras telas
    _messenger?.hideCurrentSnackBar();
    super.dispose();
  }

  Future<void> _save() async {
    await Storage.instance.changed(p);
    if (mounted) setState(() {});
  }

  /// Cria um componente do tipo [t] em [into] na posição [at].
  Future<void> _create(CompType t, List<AppComponent> into, int at, {bool open = false}) async {
    final c = AppComponent(
      id: s.freeId(_baseId(t)),
      type: t,
      text: switch (t) {
        CompType.text => 'Texto',
        CompType.button || CompType.materialButton => 'Botão',
        CompType.checkbox => 'Opção',
        CompType.toggle => 'Ativar',
        CompType.radio => 'Opção',
        CompType.web => 'https://www.wikipedia.org',
        _ => '',
      },
      items: switch (t) {
        CompType.spinner => 'Opção 1\nOpção 2\nOpção 3',
        CompType.grid => 'A\nB\nC\nD',
        CompType.autoComplete || CompType.multiAutoComplete => 'Brasil\nPortugal\nAngola\nMoçambique',
        CompType.tabLayout => 'Aba 1\nAba 2\nAba 3',
        CompType.bottomNav => 'Início\nBuscar\nPerfil',
        _ => '',
      },
      value: switch (t) {
        CompType.progress => 40,
        CompType.seek => 50,
        CompType.rating => 3,
        _ => 0,
      },
      max: t == CompType.rating ? 5 : 100,
      hint: t == CompType.textInput ? 'Nome' : (t.isInput ? 'Digite aqui' : (t == CompType.search ? 'Buscar…' : '')),
      color: t == CompType.button || t == CompType.materialButton ? 0xFFFFFFFF : 0,
      height: t == CompType.space ? 16 : 0,
      align: t == CompType.linearH ? 'start' : 'start',
    );
    if (t == CompType.radioGroup) {
      c.children.addAll([AppComponent(id: s.freeId('opcao'), type: CompType.radio, text: 'Opção 1')]);
      c.children.add(AppComponent(id: '${c.children.first.id}_2', type: CompType.radio, text: 'Opção 2'));
    }
    into.insert(at.clamp(0, into.length), c);
    _selected = c.id;
    await _save();
    if (open && mounted) await _edit(c);
  }

  bool _dragging = false;

  void _move(AppComponent c, List<AppComponent> into, int at) {
    final from = s.listOf(c);
    if (from == null) return;
    final i = from.indexOf(c);
    if (identical(from, into)) {
      if (at > i) at--;
      if (at == i) return;
    }
    from.removeAt(i);
    into.insert(at.clamp(0, into.length), c);
    _selected = c.id;
    _save();
  }

  // Mesma ordem da paleta do Sketchware Pro (ViewEditor): Layouts e Widgets
  static const _layouts = [
    CompType.linearH,
    CompType.linearV,
    CompType.scrollH,
    CompType.scrollV,
    CompType.radioGroup,
    CompType.relative,
    CompType.tabLayout,
    CompType.bottomNav,
    CompType.card,
    CompType.textInput,
    CompType.swipeRefresh,
    CompType.include,
    CompType.space,
    CompType.divider,
  ];
  static const _widgets = [
    CompType.text,
    CompType.input,
    CompType.autoComplete,
    CompType.multiAutoComplete,
    CompType.button,
    CompType.materialButton,
    CompType.image,
    CompType.circleImage,
    CompType.checkbox,
    CompType.radio,
    CompType.toggle,
    CompType.seek,
    CompType.progress,
    CompType.rating,
    CompType.search,
    CompType.video,
    CompType.web,
    CompType.list,
    CompType.grid,
    CompType.recycler,
    CompType.spinner,
    CompType.viewPager,
  ];

  static String _paletteName(CompType t) => switch (t) {
    CompType.linearH => 'Linear(H)',
    CompType.linearV => 'Linear(V)',
    CompType.scrollV => 'Scroll(V)',
    CompType.scrollH => 'Scroll(H)',
    CompType.image => 'ImageView',
    CompType.progress => 'ProgressBar',
    CompType.seek => 'SeekBar',
    CompType.spinner => 'Spinner',
    CompType.radio => 'RadioButton',
    CompType.text => 'TextView',
    CompType.button => 'Button',
    CompType.input => 'EditText',
    CompType.checkbox => 'CheckBox',
    CompType.toggle => 'Switch',
    CompType.list => 'ListView',
    CompType.web => 'WebView',
    CompType.divider => 'Divisor',
    CompType.space => 'Espaço',
    CompType.radioGroup => 'RadioGroup',
    CompType.card => 'CardView',
    CompType.grid => 'GridView',
    CompType.rating => 'RatingBar',
    CompType.relative => 'RelativeLayout',
    CompType.autoComplete => 'AutoCompleteTextView',
    CompType.multiAutoComplete => 'MultiAutoCompleteTextView',
    CompType.materialButton => 'MaterialButton',
    CompType.circleImage => 'CircleImageView',
    CompType.search => 'SearchView',
    CompType.video => 'VideoView',
    CompType.textInput => 'TextInputLayout',
    CompType.tabLayout => 'TabLayout',
    CompType.bottomNav => 'BottomNavigationView',
    CompType.swipeRefresh => 'SwipeRefreshLayout',
    CompType.recycler => 'RecyclerView',
    CompType.viewPager => 'ViewPager',
    CompType.include => 'Include',
  };

  /// Paleta lateral (como no Sketchware): arraste para o celular ou toque para pôr
  /// no fim (ou dentro do layout selecionado).
  Widget _palette() {
    final cs = Theme.of(context).colorScheme;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
      ),
    );
    Widget item(CompType t) {
      final tile = Container(
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            Icon(compIcon(t), size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text(_paletteName(t), maxLines: 2, style: const TextStyle(fontSize: 11.5))),
          ],
        ),
      );
      return Draggable<Object>(
        data: t,
        affinity: Axis.horizontal, // arrastar para o lado; para cima/baixo rola a lista
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: dragChip(context, compIcon(t), _paletteName(t)),
        child: tile, // só arrastar e soltar (como no Sketchware)
      );
    }

    Widget tabBtn(int i, IconData icon, String tip) => Expanded(
      child: Tooltip(
        message: tip,
        child: InkWell(
          key: ValueKey('paletteTab$i'),
          onTap: () => setState(() => _paletteTab = i),
          child: Container(
            height: 30,
            decoration: BoxDecoration(color: _paletteTab == i ? cs.primaryContainer : null, borderRadius: BorderRadius.circular(6)),
            child: Icon(icon, size: 18, color: _paletteTab == i ? cs.onPrimaryContainer : cs.onSurfaceVariant),
          ),
        ),
      ),
    );

    final top = Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
      child: Column(
        children: [
          Row(children: [tabBtn(0, Icons.widgets_outlined, 'Widgets'), tabBtn(1, Icons.bookmark_outline, 'Coleção')]),
          const SizedBox(height: 4),
          Material(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: const ValueKey('createWidget'),
              borderRadius: BorderRadius.circular(8),
              onTap: _createWidget,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Icon(Icons.add, size: 20),
                    Text('Criar um widget', style: TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (_paletteTab == 1) {
      final col = WidgetCollection.instance.items;
      return Container(
        width: 104,
        color: cs.surfaceContainerLow,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            top,
            header('Coleção'),
            if (col.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Vazia. Crie um widget ou toque num componente e use "coleção".',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            for (final w in col)
              Draggable<Object>(
                data: w,
                affinity: Axis.horizontal,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: dragChip(context, compIcon(w.type), w.name),
                child: GestureDetector(
                  onLongPress: () async {
                    final del = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('Remover "${w.name}" da coleção?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
                        ],
                      ),
                    );
                    if (del == true) {
                      await WidgetCollection.instance.remove(w);
                      if (mounted) setState(() {});
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      children: [
                        Icon(compIcon(w.type), size: 16, color: cs.onTertiaryContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(w.name, maxLines: 2, style: TextStyle(fontSize: 11.5, color: cs.onTertiaryContainer)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      width: 104,
      color: cs.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          top,
          header('Layouts'),
          for (final t in _layouts) item(t),
          header('Widgets'),
          for (final t in _widgets) item(t),
        ],
      ),
    );
  }

  Future<void> _xmlEditor() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => XmlEditorPage(
          project: p,
          screen: s,
          onApplied: () {
            _selected = null;
            _save();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// "Show last compile error" do Sketchware: o erro do último build deste projeto.
  void _lastError() {
    final e = BuildScreen.lastErrors[p.id];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Último erro de compilação'),
        content: SizedBox(
          width: 520,
          child: e == null
              ? const Text('Nenhum erro guardado. Os erros aparecem aqui depois de um "Gerar APK" que falhou.')
              : SingleChildScrollView(
                  child: SelectableText(e, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
                ),
        ),
        actions: [
          if (e != null)
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: e));
                Navigator.pop(ctx);
              },
              child: const Text('Copiar'),
            ),
          if (e != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p)));
                if (mounted) setState(() {});
              },
              child: const Text('Abrir build'),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  /// Lixeira (aparece embaixo enquanto arrasta um componente da tela).
  Widget _trash() {
    final cs = Theme.of(context).colorScheme;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) => d.data is AppComponent,
      onAcceptWithDetails: (d) {
        setState(() => _dragging = false);
        _delete(d.data as AppComponent);
      },
      builder: (_, cand, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 64,
        color: cand.isNotEmpty ? cs.error : cs.errorContainer,
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete, color: cand.isNotEmpty ? cs.onError : cs.onErrorContainer),
            const SizedBox(width: 8),
            Text(
              'Solte aqui para excluir',
              style: TextStyle(color: cand.isNotEmpty ? cs.onError : cs.onErrorContainer, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  AppComponent? get _sel => _selected == null ? null : s.find(_selected!);

  /// Exclui (com "Desfazer" que some sozinho em 4 s).
  void _delete(AppComponent c) {
    final list = s.listOf(c);
    if (list == null) return;
    final i = list.indexOf(c);
    list.removeAt(i);
    if (_selected == c.id) _selected = null;
    _save();
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text('"${c.id}" excluído'),
        duration: const Duration(seconds: 4),
        persist: false,
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            list.insert(i.clamp(0, list.length), c);
            _save();
          },
        ),
      ),
    );
  }

  /// Barra de propriedades do componente selecionado (como a do Sketchware).
  /// Aba do painel de propriedades: 0 = Básico, 1 = Recentes, 2 = Eventos.
  int _propTab = 0;

  /// Propriedades usadas por último (como "Recent" do Sketchware Pro).
  static final _recent = <String>[];

  static const _families = <List<CompType>>[
    [
      CompType.text,
      CompType.button,
      CompType.materialButton,
      CompType.input,
      CompType.textInput,
      CompType.autoComplete,
      CompType.multiAutoComplete,
      CompType.checkbox,
      CompType.radio,
      CompType.toggle,
    ],
    [CompType.image, CompType.circleImage],
    [CompType.linearV, CompType.linearH, CompType.card, CompType.relative, CompType.scrollV, CompType.scrollH, CompType.swipeRefresh],
    [CompType.list, CompType.grid],
    [CompType.progress, CompType.seek],
  ];

  static const _gravities = {
    '': 'padrão',
    'start': 'início',
    'center': 'centro',
    'end': 'fim',
    'top': 'topo',
    'bottom': 'base',
    'center_horizontal': 'centro horizontal',
    'center_vertical': 'centro vertical',
  };

  /// Todas as propriedades do componente, na ordem do painel "Básico".
  List<(IconData, String, String, Future<void> Function())> _propTiles(AppComponent c) {
    final t = c.type;
    String colorName(int v) => v == 0 ? 'padrão' : CodeGen.hex(v);
    final family = _families.where((f) => f.contains(t)).firstOrNull;
    final inLinear = const {CompType.linearH, CompType.linearV}.contains(s.parentOf(c)?.type);
    final noHeight = const {CompType.divider, CompType.rating, CompType.progress, CompType.seek, CompType.search};
    return [
      (Icons.code, 'Atributos personalizados', '${c.customAttrs.length}', () => _customAttrs(c)),
      if (family != null) (Icons.swap_horiz, 'Converter', t.androidClass, () => _convert(c, family)),
      (
        Icons.width_normal_outlined,
        'Largura',
        switch (c.width) {
          '' => 'padrão',
          'match' => 'match_parent',
          'wrap' => 'wrap_content',
          _ => '${c.width}dp',
        },
        () => _propWidth(c),
      ),
      if (!noHeight.contains(t))
        (
          Icons.height,
          'Altura',
          c.height == 0 ? 'wrap_content' : (c.height == -1 ? 'match_parent' : '${c.height.round()}dp'),
          () => _propHeight(c),
        ),
      if (t != CompType.space && t != CompType.divider)
        (
          Icons.padding,
          'Padding',
          c.paddingSides != null ? c.paddingSides!.join(' ') : (t.isContainer || c.padding != 8 ? '${c.padding}dp' : 'padrão'),
          () async {
            final r = await pickSides(
              context,
              'Padding (espaço interno)',
              c.pads,
              icon: _propIcon,
              allLabel: 'Padding igual em todos os lados',
              defaultLabel: t.isContainer ? null : 'Padrão',
            );
            if (r == null) return;
            if (r.reset) {
              c
                ..padding = 8
                ..paddingSides = null;
            } else {
              c
                ..padding = r.sides.first
                ..paddingSides = r.same ? null : r.sides;
            }
          },
        ),
      (
        Icons.margin,
        'Margem',
        c.marginSides != null ? c.marginSides!.join(' ') : (c.margin < 0 ? 'padrão' : '${c.margin}dp'),
        () async {
          final cur = c.marginSides ?? List.filled(4, c.margin < 0 ? (p.freeLayout ? 0 : 8) : c.margin);
          final r = await pickSides(
            context,
            'Margem',
            cur,
            icon: _propIcon,
            allLabel: 'Margem igual em todos os lados',
            defaultLabel: 'Padrão',
          );
          if (r == null) return;
          if (r.reset) {
            c
              ..margin = -1
              ..marginSides = null;
          } else {
            c
              ..margin = r.sides.first
              ..marginSides = r.same ? null : r.sides;
          }
        },
      ),
      if (t.hasText || t.isContainer || t == CompType.circleImage)
        (
          Icons.filter_center_focus,
          'Gravidade',
          c.align.split('|').map((g) => _gravities[g] ?? g).join(' + '),
          () async {
            final v = await pickGravity(context, 'Gravidade (conteúdo)', c.align, icon: _propIcon);
            if (v != null) c.align = v.isEmpty ? 'start' : v;
          },
        ),
      if (t != CompType.circleImage)
        (
          Icons.center_focus_strong_outlined,
          'Gravidade do layout',
          c.layoutGravity.split('|').map((g) => _gravities[g] ?? g).join(' + '),
          () async {
            final v = await pickGravity(context, 'Gravidade do layout', c.layoutGravity, icon: _propIcon);
            if (v != null) c.layoutGravity = v;
          },
        ),
      if (t.hasText)
        (Icons.text_fields, 'Texto', c.text.isEmpty ? '—' : c.text, () => _propText(c, 'Texto', c.text, _set((v) => c.text = v), lines: 4)),
      if (t == CompType.web) (Icons.link, 'URL', c.text, () => _propText(c, 'Endereço (URL)', c.text, _set((v) => c.text = v))),
      if (t == CompType.video)
        (
          Icons.movie_outlined,
          'Vídeo',
          c.text.isEmpty ? '—' : c.text,
          () => _propText(c, 'Endereço do vídeo (https://… ou caminho)', c.text, _set((v) => c.text = v)),
        ),
      if (t.hasSuggestions)
        (
          Icons.manage_search,
          'Sugestões',
          '${c.items.split('\n').where((e) => e.trim().isNotEmpty).length}',
          () => _propText(c, 'Sugestões (uma por linha)', c.items, _set((v) => c.items = v), lines: 8),
        ),
      if (t.isInput || t == CompType.search)
        (Icons.short_text, 'Dica', c.hint.isEmpty ? '—' : c.hint, () => _propText(c, 'Dica', c.hint, _set((v) => c.hint = v))),
      if (t == CompType.image || t == CompType.circleImage)
        (
          Icons.image_outlined,
          'Imagem',
          c.text.isEmpty ? '—' : c.text,
          () async {
            final n = await pickProjectImage(context, p, current: c.text);
            if (n != null) c.text = n;
          },
        ),
      if (t == CompType.grid)
        (
          Icons.view_column_outlined,
          'Colunas',
          '${c.columns}',
          () => _propNum(c, 'Colunas', c.columns.toDouble(), 2, (v) => c.columns = v.round().clamp(1, 12), min: 1, max: 12),
        ),
      if (t.hasValue)
        (
          Icons.linear_scale,
          t == CompType.rating ? 'Estrelas' : 'Valor',
          '${c.value}',
          () => _propNum(
            c,
            t == CompType.rating ? 'Estrelas marcadas' : 'Valor inicial',
            c.value.toDouble(),
            0,
            (v) => c.value = v.round().clamp(0, c.max),
            min: 0,
            max: c.max.toDouble().clamp(1, 1000),
            hardMax: c.max.toDouble(),
            step: t == CompType.rating ? 1 : null,
          ),
        ),
      if (t.hasValue)
        (
          Icons.vertical_align_top,
          'Máximo',
          '${c.max}',
          () => _propNum(
            c,
            'Máximo',
            c.max.toDouble(),
            t == CompType.rating ? 5 : 100,
            (v) => c.max = v.round().clamp(1, t == CompType.rating ? 10 : 1000000),
            min: 1,
            max: t == CompType.rating ? 10 : 1000,
            hardMax: t == CompType.rating ? 10 : 1000000,
          ),
        ),
      if (t.isList || t == CompType.spinner || t == CompType.tabLayout || t == CompType.bottomNav)
        (
          Icons.list,
          t == CompType.tabLayout ? 'Abas' : 'Itens',
          '${c.items.split('\n').where((e) => e.trim().isNotEmpty).length}',
          () => _propText(c, 'Itens (um por linha)', c.items, _set((v) => c.items = v), lines: 8),
        ),
      if (t == CompType.include)
        (
          Icons.copy_all_outlined,
          'Layout incluído',
          c.itemLayout.isEmpty ? 'escolher' : '${c.itemLayout}.xml',
          () => _pickItemLayout(c, include: true),
        ),
      if (t.hasItemLayout)
        (
          Icons.dashboard_customize_outlined,
          'Layout do item',
          c.itemLayout.isEmpty ? 'texto' : '${c.itemLayout}.xml',
          () => _pickItemLayout(c),
        ),
      if (t.hasText) (Icons.format_size, 'Tamanho do texto', '${c.textSize.round()}sp', () => _propSize(c)),
      if (t.hasText)
        (
          Icons.format_paint_outlined,
          'Estilo do texto',
          c.bold || c.italic ? [if (c.bold) 'negrito', if (c.italic) 'itálico'].join('+') : 'normal',
          () async {
            final v = await _choose('Estilo do texto', const {
              'normal': 'normal',
              'bold': 'negrito',
              'italic': 'itálico',
              'bold|italic': 'negrito + itálico',
            }, c.bold ? (c.italic ? 'bold|italic' : 'bold') : (c.italic ? 'italic' : 'normal'));
            if (v == null) return;
            c
              ..bold = v.contains('bold')
              ..italic = v.contains('italic');
          },
        ),
      if (t.hasText)
        (Icons.format_color_text, 'Cor do texto', colorName(c.color), () => _propColor(c, 'Cor do texto', c.color, (v) => c.color = v)),
      if (t.hasText)
        (
          Icons.format_list_numbered,
          'Linhas',
          c.lines == 0 ? 'livre' : '${c.lines}',
          () => _propNum(
            c,
            'Linhas',
            c.lines == 0 ? 1 : c.lines.toDouble(),
            0,
            (v) => c.lines = v.round().clamp(0, 100),
            min: 1,
            max: 20,
            hardMax: 100,
            emptyLabel: 'Livre',
          ),
        ),
      if (t != CompType.space && t != CompType.divider)
        (
          Icons.wallpaper,
          'Recurso de fundo',
          c.bgImage.isEmpty ? 'nenhum' : c.bgImage,
          () async {
            final v = await pickChoice(
              context,
              'Recurso de fundo',
              {'': 'Nenhum', for (final n in p.images.keys) n: n},
              c.bgImage,
              icon: _propIcon,
              thumbs: (k) => Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(6),
                ),
                clipBehavior: Clip.antiAlias,
                child: k.isEmpty ? null : projectImage(p, k, fit: BoxFit.cover),
              ),
              leading: (ctx) => TextButton(
                onPressed: () async {
                  final n = await addProjectImage(ctx, p);
                  if (n != null && ctx.mounted) Navigator.pop(ctx, n);
                },
                child: const Text('Adicionar'),
              ),
            );
            if (v != null) c.bgImage = v;
          },
        ),
      if (!const {CompType.space, CompType.web, CompType.progress, CompType.seek, CompType.rating}.contains(t))
        (
          Icons.format_color_fill,
          'Cor de fundo',
          colorName(c.background),
          () => _propColor(c, 'Cor de fundo', c.background, (v) => c.background = v),
        ),
      (
        Icons.rotate_right,
        'Rotação',
        '${_n(c.rotation)}°',
        () => _propNum(c, 'Rotação', c.rotation, 0, (v) => c.rotation = v, min: -180, max: 180, hardMin: -3600, hardMax: 3600, unit: '°'),
      ),
      (
        Icons.opacity,
        'Alpha',
        _n(c.alpha),
        () => _propNum(
          c,
          'Alpha (0 = invisível, 1 = normal)',
          c.alpha,
          1,
          (v) => c.alpha = v.clamp(0, 1).toDouble(),
          min: 0,
          max: 1,
          hardMax: 1,
          decimals: 2,
          step: 0.05,
        ),
      ),
      (
        Icons.east,
        'TranslationX',
        '${_n(c.translationX)}dp',
        () => _propNum(c, 'Deslocar na horizontal', c.translationX, 0, (v) => c.translationX = v, min: -200, max: 200, unit: 'dp'),
      ),
      (
        Icons.south,
        'TranslationY',
        '${_n(c.translationY)}dp',
        () => _propNum(c, 'Deslocar na vertical', c.translationY, 0, (v) => c.translationY = v, min: -200, max: 200, unit: 'dp'),
      ),
      (
        Icons.unfold_more_double,
        'ScaleX',
        _n(c.scaleX),
        () => _propNum(
          c,
          'Escala horizontal (1 = normal)',
          c.scaleX,
          1,
          (v) => c.scaleX = v,
          min: 0,
          max: 3,
          hardMax: 100,
          decimals: 2,
          step: 0.05,
        ),
      ),
      (
        Icons.expand,
        'ScaleY',
        _n(c.scaleY),
        () => _propNum(
          c,
          'Escala vertical (1 = normal)',
          c.scaleY,
          1,
          (v) => c.scaleY = v,
          min: 0,
          max: 3,
          hardMax: 100,
          decimals: 2,
          step: 0.05,
        ),
      ),
      if (inLinear)
        (
          Icons.open_in_full,
          'Peso',
          c.weight == 0 ? '—' : _n(c.weight),
          () => _propNum(
            c,
            'Peso no Linear',
            c.weight == 0 ? 1 : c.weight,
            0,
            (v) => c.weight = v.clamp(0, 1000).toDouble(),
            min: 0,
            max: 10,
            hardMax: 1000,
            decimals: 1,
            step: 0.5,
            emptyLabel: 'Conteúdo',
          ),
        ),
      (Icons.badge_outlined, 'ID', c.id, () => _propText(c, 'Id', c.id, (v) => _renameId(c, v))),
      (Icons.bookmark_add_outlined, 'Salvar na coleção', '', () => _saveToCollection(c)),
      (Icons.tune, 'Avançado', '', () => _edit(c)),
    ];
  }

  Future<String?> _choose(String title, Map<String, String> options, String current) =>
      pickChoice(context, title, options, current, icon: _propIcon);

  /// Número com campo, − e +, e barra para arrastar (balão pequeno). [empty] = valor quando volta ao padrão.
  Future<void> _propNum(
    AppComponent c,
    String label,
    double value,
    double def,
    void Function(double) apply, {
    double min = -100,
    double max = 100,
    double? hardMin,
    double? hardMax,
    int decimals = 0,
    double? step,
    String unit = '',
    String? emptyLabel,
  }) async {
    final r = await pickNumber(
      context,
      title: label,
      value: value,
      min: min,
      max: max,
      hardMin: hardMin ?? (min < 0 ? -100000 : min),
      hardMax: hardMax ?? 100000,
      decimals: decimals,
      step: step,
      unit: unit,
      icon: _propIcon,
      emptyLabel: emptyLabel ?? 'Padrão',
    );
    if (r == null) return;
    apply(r.value ?? def);
  }

  /// Altura como no Sketchware Pro: match_parent, wrap_content ou valor em dp.
  Future<void> _propHeight(AppComponent c) async {
    final v = await _choose('Altura', const {
      'match': 'match_parent',
      'wrap': 'wrap_content (automático)',
      'dp': 'valor em dp…',
    }, c.height == -1 ? 'match' : (c.height > 0 ? 'dp' : 'wrap'));
    if (v == null) return;
    if (v != 'dp') {
      c.height = v == 'match' ? -1 : 0;
      return;
    }
    if (!mounted) return;
    final r = await pickNumber(
      context,
      title: 'Altura',
      icon: _propIcon,
      value: c.height > 0 ? c.height : 48,
      min: 0,
      max: 600,
      hardMax: 4000,
      unit: 'dp',
    );
    if (r?.value != null) c.height = r!.value!.clamp(0, 4000).toDouble();
  }

  Future<void> _propWidth(AppComponent c) async {
    final v = await _choose('Largura', const {
      '': 'padrão',
      'match': 'match_parent (ocupa tudo)',
      'wrap': 'wrap_content (tamanho do conteúdo)',
      'dp': 'valor em dp…',
    }, int.tryParse(c.width) != null ? 'dp' : c.width);
    if (v == null) return;
    if (v != 'dp') {
      c.width = v;
      return;
    }
    if (!mounted) return;
    final r = await pickNumber(
      context,
      title: 'Largura',
      icon: _propIcon,
      value: double.tryParse(c.width) ?? 120,
      min: 0,
      max: 600,
      hardMax: 2000,
      unit: 'dp',
    );
    if (r?.value != null) c.width = '${r!.value!.round()}';
  }

  /// "Convert" do Sketchware: troca o tipo mantendo id, texto e propriedades.
  Future<void> _convert(AppComponent c, List<CompType> family) async {
    final v = await _choose('Converter ${c.id} para', {
      for (final t in family) t.name: '${_paletteName(t)}  (${t.androidClass})',
    }, c.type.name);
    if (v == null || v == c.type.name || !mounted) return;
    final to = CompType.from(v);
    final lost = c.events.entries.where((e) => e.value.isNotEmpty && !to.events.contains(e.key)).map((e) => e.key.label).toList();
    if (lost.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Converter mesmo assim?'),
          content: Text('${_paletteName(to)} não tem estes eventos, e os blocos deles serão apagados: ${lost.join(', ')}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Converter')),
          ],
        ),
      );
      if (ok != true) return;
    }
    c.events.removeWhere((k, _) => !to.events.contains(k));
    if (c.children.isNotEmpty && !to.isContainer) return;
    if (to.hasSuggestions && c.items.isEmpty) c.items = 'Opção 1\nOpção 2';
    c.type = to;
  }

  /// "Custom attributes": atributos XML extras (só android:…).
  Future<void> _customAttrs(AppComponent c) async {
    final name = TextEditingController(text: 'android:');
    final value = TextEditingController();
    String? err;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Atributos personalizados · ${c.id}', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Vão direto no XML do componente (ex.: android:letterSpacing = 0.1). Só atributos android:.',
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              for (final e in c.customAttrs.entries.toList())
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.key, style: const TextStyle(fontFamily: 'monospace')),
                  subtitle: Text(e.value),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => set(() => c.customAttrs.remove(e.key))),
                  onTap: () => set(() {
                    name.text = e.key;
                    value.text = e.value;
                  }),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: name,
                      decoration: InputDecoration(labelText: 'Atributo', errorText: err),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: value,
                      decoration: const InputDecoration(labelText: 'Valor'),
                    ),
                  ),
                  IconButton.filled(
                    key: const ValueKey('addAttr'),
                    icon: const Icon(Icons.add),
                    onPressed: () => set(() {
                      final n = name.text.trim();
                      if (!AppComponent.validAttr.hasMatch(n) || n == 'android:id') {
                        err = 'Use android:nome, app:nome ou style (o id não)';
                        return;
                      }
                      err = null;
                      c.customAttrs[n] = value.text;
                      name.text = 'android:';
                      value.clear();
                    }),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickItemLayout(AppComponent c, {bool include = false}) async {
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (include)
              const ListTile(
                title: Text('Layout incluído (include)'),
                subtitle: Text(
                  'A Custom View aparece aqui dentro. Cada include tem os seus próprios widgets nos blocos: '
                  'se o id do include for "card1", o texto "titulo" de dentro vira "card1_titulo".',
                ),
              )
            else ...[
              const ListTile(
                title: Text('Layout de cada item'),
                subtitle: Text(
                  'Use uma Custom View e o bloco "mostrar dados personalizados" com uma lista de mapas. '
                  'Preencha os itens no evento "Ao montar cada item".',
                ),
              ),
              ListTile(leading: const Icon(Icons.short_text), title: const Text('Texto simples'), onTap: () => Navigator.pop(ctx, '')),
            ],
            for (final v in p.customViews)
              ListTile(
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: Text('${v.name}.xml'),
                onTap: () => Navigator.pop(ctx, v.name),
              ),
            if (p.customViews.isEmpty)
              const ListTile(title: Text('Nenhuma Custom View: crie no seletor de telas (barra de baixo) → Custom View.')),
          ],
        ),
      ),
    );
    if (r != null) c.itemLayout = r;
  }

  /// Ícone da propriedade aberta agora (aparece no topo do balão, como no Sketchware Pro).
  IconData? _propIcon;

  Future<void> _runProp(String label, Future<void> Function() f, [IconData? icon]) async {
    _propIcon = icon;
    try {
      await f();
    } finally {
      _propIcon = null;
    }
    _recent
      ..remove(label)
      ..insert(0, label);
    if (_recent.length > 10) _recent.removeLast();
    await _save();
  }

  void _duplicate(AppComponent c) {
    final list = s.listOf(c) ?? s.components;
    final n = c.copy();
    // ids novos (inclusive dos de dentro) para não repetir
    final taken = s.all.map((e) => e.id).toSet();
    void fresh(AppComponent x) {
      var k = 1;
      final base = _baseId(x.type);
      while (taken.contains('$base$k')) {
        k++;
      }
      x.id = '$base$k';
      taken.add(x.id);
      x.children.forEach(fresh);
    }

    fresh(n);
    list.insert(list.indexOf(c) + 1, n);
    _selected = n.id;
    _save();
  }

  Widget _propCard(IconData icon, String label, String value, VoidCallback onTap, {bool accent = false, Key? key}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: accent ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 84,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: accent ? cs.onPrimaryContainer : cs.onSurface),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: accent ? cs.onPrimaryContainer : cs.onSurface,
                    ),
                  ),
                  if (value.isNotEmpty)
                    Text(
                      value.split('\n').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "See All": todas as propriedades numa grade.
  Future<void> _seeAll(AppComponent c) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (ctx, sc) => StatefulBuilder(
          builder: (ctx, set) {
            final tiles = _propTiles(c);
            return GridView.extent(
              controller: sc,
              maxCrossAxisExtent: 100,
              padding: const EdgeInsets.fromLTRB(12, 0, 4, 16),
              mainAxisSpacing: 8,
              childAspectRatio: 1.05,
              children: [
                for (final (icon, label, value, onTap) in tiles)
                  _propCard(icon, label, value, () async {
                    await _runProp(label, onTap, icon);
                    set(() {});
                  }),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _props() {
    final c = _sel;
    final cs = Theme.of(context).colorScheme;
    if (c == null) {
      return Container(
        height: 44,
        color: cs.surfaceContainer,
        alignment: Alignment.center,
        child: const Text('Toque num componente para ver as propriedades', style: TextStyle(fontSize: 12)),
      );
    }
    final t = c.type;
    final all = _propTiles(c);
    final shown = switch (_propTab) {
      1 => [for (final l in _recent) ...all.where((x) => x.$2 == l)],
      _ => all,
    };
    Widget tab(int i, String label) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: ValueKey('propTab$i'),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: _propTab == i,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        shape: const StadiumBorder(),
        side: BorderSide.none,
        onSelected: (_) => setState(() => _propTab = i),
      ),
    );
    final List<Widget> cards;
    if (_propTab == 2) {
      cards = [
        for (final e in t.events)
          _propCard(Icons.bolt, e.label, '${(c.events[e] ?? const []).length} bloco(s)', () => _openCompEvent(c, e).then((_) => _save())),
        if (t.events.isEmpty)
          Center(
            child: Text('${t.androidClass} não tem eventos.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
      ];
    } else {
      cards = [
        for (final (icon, label, value, onTap) in shown) _propCard(icon, label, value, () => _runProp(label, onTap, icon)),
        if (shown.isEmpty)
          Center(
            child: Text('As propriedades que você usar aparecem aqui.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
      ];
    }
    return Material(
      color: cs.surfaceContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 0),
            child: Row(
              children: [
                Icon(compIcon(t), size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: PopupMenuButton<String>(
                    key: const ValueKey('pickComp'),
                    tooltip: 'Escolher componente',
                    onSelected: (id) => setState(() => _selected = id),
                    itemBuilder: (_) => [
                      for (final o in s.all)
                        PopupMenuItem(
                          value: o.id,
                          child: Row(
                            children: [
                              Icon(compIcon(o.type), size: 18),
                              const SizedBox(width: 8),
                              Text(o.id, style: TextStyle(fontWeight: o.id == c.id ? FontWeight.bold : FontWeight.normal)),
                            ],
                          ),
                        ),
                    ],
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${c.id}  ·  ${t.androidClass}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Duplicar',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy, size: 20),
                  onPressed: () => _duplicate(c),
                ),
                IconButton(
                  tooltip: 'Excluir',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _delete(c),
                ),
                IconButton(
                  tooltip: 'Salvar',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.save_outlined, size: 20),
                  onPressed: () async {
                    await _save();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Salvo'), duration: Duration(seconds: 1)));
                  },
                ),
                IconButton(
                  tooltip: 'Fechar',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() => _selected = null),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [tab(0, 'Básico'), tab(1, 'Recentes'), tab(2, 'Eventos')]),
          ),
          SizedBox(
            height: 92,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    key: const ValueKey('propList'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
                    children: cards,
                  ),
                ),
                if (_propTab != 2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 10, 8),
                    child: _propCard(Icons.more_horiz, 'Ver tudo', '', () => _seeAll(c), accent: true, key: const ValueKey('seeAll')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openCompEvent(AppComponent c, EventType e) => _openEvent(
    '${c.id} · ${e.label}',
    c.events.putIfAbsent(e, () => []),
    inItem: e == EventType.itemClick || e == EventType.itemLongClick || e == EventType.itemSelect,
    screen: e == EventType.bindItem ? p.bindScreen(s, c) : null,
    args: switch (e) {
      EventType.change => const ['isChecked'],
      EventType.progress => const ['progressValue'],
      EventType.bindItem || EventType.pageSelected => const ['position'],
      EventType.querySubmit || EventType.queryChange || EventType.textChange => const ['charSeq:s'],
      _ => const [],
    },
  );

  static String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  static String? Function(String) _set(void Function(String) f) => (v) {
    f(v);
    return null;
  };

  String? _renameId(AppComponent c, String v) {
    final n = v.trim();
    if (n == c.id) return null;
    if (!AppComponent.validId.hasMatch(n)) return 'Use minúsculas, números e _ (começando com letra)';
    if (s.all.any((o) => o != c && o.id == n) || n == 'raiz' || s.vars.any((x) => x.name == n)) {
      return 'Já existe ou é reservado';
    }
    final old = c.id;
    c.id = n;
    for (final a in CodeGen.actionsOf(s)) {
      if (a.target == old) a.target = n;
      if (a.type == ActionType.ifCond && a.cond == 'marcado' && a.text == old) a.text = n;
      a.text = a.text.replaceAll('{$old}', '{$n}');
      a.text2 = a.text2.replaceAll('{$old}', '{$n}');
    }
    _selected = n;
    return null;
  }

  Future<void> _propText(
    AppComponent c,
    String label,
    String value,
    String? Function(String) apply, {
    int lines = 1,
    bool number = false,
  }) => pickText(context, label, value, apply, lines: lines, number: number, icon: _propIcon);

  Future<void> _propSize(AppComponent c) async {
    final cs = Theme.of(context).colorScheme;
    final sample = c.text.trim().isEmpty ? 'Exemplo de texto' : c.text.trim().split('\n').first;
    final r = await pickNumber(
      context,
      title: 'Tamanho do texto',
      icon: _propIcon ?? Icons.format_size,
      value: c.textSize,
      min: 8,
      max: 60,
      hardMin: 6,
      hardMax: 200,
      unit: 'sp',
      preview: (v) => Text(
        sample,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: TextStyle(
          fontSize: v,
          height: 1.1,
          fontWeight: c.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: c.italic ? FontStyle.italic : FontStyle.normal,
          color: c.color == 0 ? cs.onSurface : Color(c.color),
        ),
      ),
    );
    if (r?.value != null) c.textSize = r!.value!;
  }

  static const _colors = [
    0,
    0xFFFFFFFF,
    0xFF000000,
    0xFF424242,
    0xFF9E9E9E,
    0xFF3F51B5,
    0xFF1E88E5,
    0xFF00897B,
    0xFF43A047,
    0xFFFDD835,
    0xFFF4511E,
    0xFFE53935,
    0xFFD81B60,
    0xFF8E24AA,
  ];

  Future<void> _propColor(AppComponent c, String label, int value, void Function(int) apply) async {
    final r = await showDialog<int>(
      context: context,
      builder: (ctx) => PropDialog(
        title: label,
        icon: _propIcon,
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final col in _colors)
              GestureDetector(
                onTap: () => Navigator.pop(ctx, col),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: col == 0 ? null : Color(col),
                    shape: BoxShape.circle,
                    border: Border.all(color: col == value ? Colors.orange : Colors.grey, width: col == value ? 3 : 1),
                  ),
                  child: col == 0 ? const Icon(Icons.format_color_reset, size: 18) : null,
                ),
              ),
          ],
        ),
      ),
    );
    if (r != null) apply(r);
  }

  Future<void> _edit(AppComponent c) async {
    setState(() => _selected = c.id);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ComponentEditor(project: p, screen: s, component: c),
      ),
    );
    _selected = c.id;
    await _save();
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: s.title);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Título da tela'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (r == null) return;
    s.title = r.trim();
    await _save();
  }

  /// Assistente com liberdade no projeto todo (só aplica o que o criador aprovar).
  Future<void> _assistant() async {
    final nav = Navigator.of(context);
    final r = await openAiAssistant(context, p);
    if (!mounted || r == null) return;
    // as telas agora são a versão aprovada: reabre o editor nesta tela
    final target = p.screen(s.name) ?? p.screens.first;
    nav.pushReplacement(
      MaterialPageRoute(
        builder: (_) => ScreenEditor(project: p, screen: target),
      ),
    );
    if (r == AiAssistantResult.appliedAndTest) {
      await nav.push(MaterialPageRoute(builder: (_) => BuildScreen(project: p, autoStart: true)));
    }
  }

  Future<void> _ai() async {
    if (!AiService.instance.isReady) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen()));
      if (!AiService.instance.isReady) return;
    }
    if (!mounted) return;
    final ask = TextEditingController();
    final req = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Melhorar tela com IA'),
        content: TextField(
          controller: ask,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Ex.: adicione um campo de e-mail e valide antes de salvar'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ask.text), child: const Text('Pedir')),
        ],
      ),
    );
    if (req == null || req.trim().isEmpty) return;
    setState(() => _aiBusy = true);
    try {
      final others = p.screens.map((x) => x.name).join(', ');
      final r = await AiService.instance.run(
        AiTask.editScreen,
        req,
        context: 'App "${p.name}". Telas existentes: $others.\nTela atual (JSON):\n${jsonEncode(s.toJson())}',
      );
      final draft = AiService.screenFrom(r['screen'] as Map)..name = s.name;
      if (!mounted) return;
      final ok = await _review(draft, '${r['summary'] ?? ''}');
      if (ok == true) {
        s
          ..title = draft.title.isEmpty ? s.title : draft.title
          ..components = draft.components
          ..onOpen = draft.onOpen;
        _selected = null;
        await _save();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Future<bool?> _review(AppScreen draft, String summary) {
    final probs = CodeGen.problems(
      AppProject(
        id: 'x',
        name: p.name,
        packageName: p.packageName,
        color: p.color,
        darkTheme: p.darkTheme,
        screens: [for (final x in p.screens) x.name == s.name ? draft : x],
      ),
    );
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Proposta da IA'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (summary.isNotEmpty) Text(summary),
                const SizedBox(height: 12),
                Center(
                  child: SizedBox(
                    width: 220,
                    child: PhonePreview(project: p, screen: draft),
                  ),
                ),
                if (probs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Avisos:\n${probs.join('\n')}', style: const TextStyle(color: Colors.orange, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Descartar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aplicar')),
        ],
      ),
    );
  }

  Widget _preview() => PhonePreview(
    project: p,
    screen: s,
    selected: _selected,
    onTap: (c) => setState(() => _selected = c.id),
    onMove: _move,
    onDropNew: (t, into, at) => _create(t, into, at),
    onDropTemplate: _dropTemplate,
    onDragging: (v) => setState(() => _dragging = v),
  );

  /// Aba "Tela": paleta | celular, e embaixo as propriedades.
  Widget _viewTab() {
    final cs = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: (_) => _endDrag(),
      onPointerCancel: (_) => _endDrag(),
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _palette(),
                Expanded(
                  child: Container(
                    color: Color.lerp(cs.surfaceContainerHighest, Colors.grey, 0.15),
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                    child: Column(
                      children: [
                        Expanded(child: Center(child: _preview())),
                        const SizedBox(height: 4),
                        Text(
                          'Arraste da esquerda para o celular · segure um componente para mover',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_dragging) _trash() else _props(),
        ],
      ),
    );
  }

  /// Ao soltar o dedo, a lixeira sempre fecha — mesmo quando o componente arrastado
  /// foi excluído/movido e o Draggable dele não existe mais para avisar o fim do arraste.
  void _endDrag() {
    if (!_dragging) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _dragging) setState(() => _dragging = false);
    });
  }

  Future<void> _openEvent(
    String title,
    List<AppAction> list, {
    bool inItem = false,
    List<String> args = const [],
    AppScreen? screen,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            EventBlocksPage(project: p, screen: screen ?? s, title: title, actions: list, inItem: inItem, args: args, onChanged: _save),
      ),
    );
    if (mounted) setState(() {});
  }

  /// Aba "Eventos": como a lista de eventos do Sketchware.
  Widget _eventsTab() {
    final cs = Theme.of(context).colorScheme;
    if (p.isCustomView(s)) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.dashboard_customize_outlined, size: 48, color: cs.primary),
          const SizedBox(height: 12),
          Text('${s.name}.xml é uma Custom View', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Custom View é só o desenho (layout extra, ex.: item de lista). Adicione e arrume componentes na aba Tela. '
            'Eventos e blocos ficam nas telas (View).',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(onPressed: _screens, icon: const Icon(Icons.swap_horiz), label: const Text('Ir para uma tela')),
        ],
      );
    }
    Widget tile(IconData icon, String title, String sub, int n, VoidCallback onTap) => Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: cs.primaryContainer,
          child: Icon(icon, color: cs.onPrimaryContainer),
        ),
        title: Text(title),
        subtitle: Text(sub),
        trailing: n == 0 ? const Icon(Icons.chevron_right) : Badge(label: Text('$n'), child: const Icon(Icons.extension)),
        onTap: onTap,
      ),
    );
    int count(List<AppAction> l) => l.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        Text(
          'ATIVIDADE',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: cs.primary),
        ),
        tile(
          Icons.play_circle_outline,
          'Ao abrir a tela',
          'onCreate · ${s.activity}',
          count(s.onOpen),
          () => _openEvent('Ao abrir a tela', s.onOpen),
        ),
        Card(
          child: SwitchListTile(
            secondary: CircleAvatar(
              backgroundColor: cs.primaryContainer,
              child: Icon(Icons.add_circle, color: cs.onPrimaryContainer),
            ),
            title: const Text('Botão flutuante (FAB)'),
            subtitle: const Text('botão redondo no canto da tela'),
            value: s.fab,
            onChanged: (v) {
              setState(() => s.fab = v);
              _save();
            },
          ),
        ),
        if (s.fab) tile(Icons.touch_app, 'Ao tocar no FAB', '_fab · onClick', count(s.onFab), () => _openEvent('Ao tocar no FAB', s.onFab)),
        ExpansionTile(
          key: const ValueKey('actEvents'),
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.phone_android),
          title: const Text('Mais eventos da tela'),
          subtitle: const Text('voltar, onStart, onResume, onPause…'),
          initiallyExpanded: s.activityEvents.values.any((l) => l.isNotEmpty),
          children: [
            for (final e in AppScreen.activityEventNames.entries)
              tile(
                Icons.phone_android,
                e.value,
                e.key,
                count(s.activityEvents[e.key] ?? const []),
                () => _openEvent(e.value, s.activityEvents.putIfAbsent(e.key, () => [])),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'COMPONENTES',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: cs.primary),
        ),
        if (!s.all.any((c) => c.type.events.isNotEmpty) && !s.vars.any((v) => v.kind.events.isNotEmpty))
          const Padding(padding: EdgeInsets.all(12), child: Text('Adicione botões, textos, caixas ou listas para ter eventos.')),
        for (final v in s.vars)
          for (final e in v.kind.events)
            tile(
              Icons.memory,
              '${v.name} · ${e.label}',
              '${e.name} · ${v.kind.label}',
              count(v.events[e.name] ?? const []),
              () => _openEvent(
                '${v.name} · ${e.label}',
                v.events.putIfAbsent(e.name, () => []),
                args: [for (final a in e.args.entries) '${a.key}:${a.value.$2}'],
              ),
            ),
        for (final c in s.all)
          for (final e in c.type.events)
            if (e != EventType.bindItem || c.itemLayout.isNotEmpty || (c.events[e]?.isNotEmpty ?? false))
              tile(
                compIcon(c.type),
                '${c.id} · ${e.label}',
                switch (e) {
                  EventType.click => 'onClick',
                  EventType.longClick => 'onLongClick',
                  EventType.textChange => 'onTextChanged',
                  EventType.change => 'onCheckedChange',
                  EventType.itemClick => 'onItemClicked',
                  EventType.itemLongClick => 'onItemLongClicked',
                  EventType.progress => 'onProgressChanged',
                  EventType.itemSelect => 'onItemSelected',
                  EventType.querySubmit => 'onQueryTextSubmit',
                  EventType.queryChange => 'onQueryTextChanged',
                  EventType.videoEnd => 'onCompletion',
                  EventType.tabSelected => 'onTabSelected',
                  EventType.navSelected => 'onNavigationItemSelected',
                  EventType.refresh => 'onRefresh',
                  EventType.pageSelected => 'onPageSelected',
                  EventType.bindItem =>
                    c.itemLayout.isEmpty
                        ? 'onBindCustomView · escolha a Custom View do item na lista'
                        : 'onBindCustomView · ${c.itemLayout}.xml',
                },
                count(c.events[e] ?? const []),
                () => _openCompEvent(c, e),
              ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'MORE BLOCKS',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: cs.primary),
              ),
            ),
            TextButton.icon(onPressed: _newMoreBlock, icon: const Icon(Icons.add, size: 18), label: const Text('Novo More Block')),
          ],
        ),
        if (s.funcs.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text('Blocos seus, com variáveis próprias, para reaproveitar ações (como o Moreblock do Sketchware).'),
          ),
        for (final f in s.funcs)
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(moreBlocksColor),
                child: Icon(Icons.extension, color: Colors.white),
              ),
              title: Text(f.name),
              subtitle: Text(
                f.problem ?? f.spec,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: f.problem == null ? null : TextStyle(color: cs.error),
              ),
              onTap: () => _openEvent('More Block · ${f.name}', f.actions, args: moreBlockArgs(f)),
              trailing: PopupMenuButton<String>(
                tooltip: 'Opções do More Block',
                onSelected: (v) => v == 'edit' ? _editMoreBlock(f) : _deleteMoreBlock(f),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Editar nome e variáveis')),
                  PopupMenuItem(value: 'del', child: Text('Excluir')),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'MAIS',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: cs.primary),
        ),
        tile(Icons.image_outlined, 'Imagens do projeto', 'fotos e ícones para ImageView e "mostrar imagem"', p.images.length, () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => ImagesPage(project: p)));
          if (mounted) setState(() {});
        }),
        tile(Icons.music_note_outlined, 'Sons do projeto', 'músicas e efeitos para MediaPlayer e SoundPool', p.sounds.length, () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => SoundsPage(project: p)));
          if (mounted) setState(() {});
        }),
        tile(Icons.extension, 'Meus blocos', 'blocos novos criados por você ou pela IA', p.customBlocks.length, () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => MyBlocksPage(project: p)));
          if (mounted) setState(() {});
        }),
      ],
    );
  }

  Iterable<Block> _calls(String name) =>
      CodeGen.actionsOf(s)
          .map((a) => a.block)
          .whereType<Block>()
          .expand(_blockTree)
          .where((b) => b.op == 'definedFunc' && b.funcName == name);

  static Iterable<Block> _blockTree(Block b) sync* {
    yield b;
    for (final x in b.params) {
      if (x is Block) yield* _blockTree(x);
    }
  }

  Future<void> _newMoreBlock() async {
    final f = await editMoreBlock(context, s);
    if (f == null || !mounted) return;
    setState(() => s.funcs.add(f));
    _save();
    await _openEvent('More Block · ${f.name}', f.actions, args: moreBlockArgs(f));
  }

  Future<void> _editMoreBlock(ScreenFunc f) async {
    final oldName = f.name;
    final calls = _calls(oldName).toList();
    final r = await editMoreBlock(context, s, func: f);
    if (r == null || !mounted) return;
    final n = moreBlockParam.allMatches(r.spec).length;
    for (final b in calls) {
      b.spec = r.spec;
      // bloco de valor acompanha o tipo devolvido
      if (b.type.trim().isNotEmpty && r.returns.isNotEmpty) b.type = r.returns;
      while (b.params.length < n) {
        b.params.add('');
      }
      if (b.params.length > n) b.params.removeRange(n, b.params.length);
    }
    setState(() {});
    _save();
  }

  Future<void> _deleteMoreBlock(ScreenFunc f) async {
    final used = _calls(f.name).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Excluir "${f.name}"?'),
        content: Text(
          used == 0 ? 'Os blocos dentro dele também serão apagados.' : 'Ele é usado em $used lugar(es); esses blocos vão ficar com aviso.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => s.funcs.remove(f));
    _save();
  }

  /// Lista de telas e Custom Views (como o seletor "main.xml" do Sketchware Pro).
  Future<void> _screens() async {
    final cs = Theme.of(context).colorScheme;
    var custom = p.isCustomView(s);
    final r = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final list = custom ? p.customViews : p.screens;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('View')),
                          ButtonSegment(value: true, label: Text('Custom View')),
                        ],
                        selected: {custom},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) => set(() => custom = v.first),
                      ),
                    ),
                  ),
                  if (list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nenhuma Custom View ainda. Crie uma para desenhar um layout extra (ex.: item de lista).',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final x in list)
                          Card(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: x == s ? BorderSide(color: cs.primary, width: 2) : BorderSide.none,
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                              leading: Container(
                                width: 34,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border(
                                    top: BorderSide(color: custom ? const Color(0xFF1E88E5) : cs.outline, width: custom ? 5 : 1),
                                    left: BorderSide(color: cs.outline),
                                    right: BorderSide(color: cs.outline),
                                    bottom: BorderSide(color: cs.outline),
                                  ),
                                ),
                              ),
                              title: Text('${x.name}.xml'),
                              subtitle: custom ? Text('${x.all.length} componente(s)') : Text('${x.activity}.java'),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Opções',
                                onSelected: (v) => Navigator.pop(ctx, (v, x)),
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'open', child: Text('Abrir e editar')),
                                  if (!custom) const PopupMenuItem(value: 'title', child: Text('Título da tela')),
                                  if (x.name != 'main') const PopupMenuItem(value: 'del', child: Text('Excluir')),
                                ],
                              ),
                              onTap: () => Navigator.pop(ctx, x),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(ctx, custom ? 'newCustom' : 'new'),
                      icon: const Icon(Icons.add),
                      label: Text(custom ? 'Nova Custom View' : 'Nova tela'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    switch (r) {
      case AppScreen x:
        _switchScreen(x);
      case ('open', AppScreen x):
        _switchScreen(x);
      case ('title', AppScreen x):
        if (x == s) {
          _rename();
        } else {
          _switchScreen(x);
        }
      case ('del', AppScreen x):
        await _deleteLayout(x);
      case 'new':
        await _newScreen();
      case 'newCustom':
        await _newScreen(custom: true);
    }
  }

  Future<void> _deleteLayout(AppScreen x) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Excluir ${x.name}.xml?'),
        content: const Text('Os componentes e blocos dela serão apagados.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    p.screens.remove(x);
    p.customViews.remove(x);
    await _save();
    if (!mounted) return;
    if (x == s) {
      _switchScreen(p.screen('main') ?? p.screens.first);
    } else {
      setState(() {});
    }
  }

  Future<void> _newScreen({bool custom = false}) async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(custom ? 'Nova Custom View' : 'Nova tela'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: custom ? 'Nome (ex.: item_contato)' : 'Título (ex.: Detalhes)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Criar')),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final ns = AppScreen(name: p.freeLayoutName(name), title: name);
    (custom ? p.customViews : p.screens).add(ns);
    p.link();
    await _save();
    if (mounted) _switchScreen(ns);
  }

  void _switchScreen(AppScreen other) {
    if (other == s) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ScreenEditor(project: p, screen: other),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: PopupMenuButton<AppScreen>(
            tooltip: 'Trocar de tela',
            onSelected: _switchScreen,
            itemBuilder: (_) => [
              for (final x in p.screens) CheckedPopupMenuItem(value: x, checked: x == s, child: Text('${x.name}.xml  ·  ${x.title}')),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    // como no Sketchware Pro: nome do app e, embaixo, o número do projeto (a tela fica na barra de baixo)
                    children: [
                      Text(p.name, style: const TextStyle(fontSize: 18), overflow: TextOverflow.ellipsis),
                      Text(
                        [if (p.number > 0) '${p.number}', p.isCustomView(s) ? 'Custom View' : s.activity].join(' · '),
                        style: const TextStyle(fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
          actions: [
            SaveAction(project: p),
            PopupMenuButton<String>(
              tooltip: 'IA',
              enabled: !_aiBusy,
              icon: _aiBusy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              onSelected: (v) => v == 'screen' ? _ai() : _assistant(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'all',
                  child: ListTile(
                    leading: Icon(Icons.auto_fix_high),
                    title: Text('Assistente IA do projeto'),
                    subtitle: Text('Arrumar, ajustar, criar blocos, testar'),
                  ),
                ),
                PopupMenuItem(
                  value: 'screen',
                  child: ListTile(leading: Icon(Icons.auto_awesome), title: Text('Melhorar só esta tela')),
                ),
              ],
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'title') _rename();
                if (v == 'src') showScreenSource(context, p, s);
                if (v == 'xml') {
                  await _xmlEditor();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'title', child: Text('Título da tela')),
                PopupMenuItem(value: 'src', child: Text('Mostrar código-fonte')),
                PopupMenuItem(value: 'xml', child: Text('Editor XML direto')),
              ],
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.phone_android, size: 20), text: 'Tela', iconMargin: EdgeInsets.zero, height: 52),
              Tab(icon: Icon(Icons.bolt, size: 20), text: 'Eventos', iconMargin: EdgeInsets.zero, height: 52),
              Tab(icon: Icon(Icons.data_object, size: 20), text: 'Componentes', iconMargin: EdgeInsets.zero, height: 52),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Row(
              children: [
                Expanded(
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: _screens,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            const Icon(Icons.crop_portrait, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text('${s.name}.xml', overflow: TextOverflow.ellipsis)),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.horizontal(left: Radius.circular(24), right: Radius.circular(6)),
                    ),
                  ),
                  onPressed: () async {
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p)));
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Gerar APK'),
                ),
                const SizedBox(width: 3),
                MenuAnchor(
                  alignmentOffset: const Offset(-180, 0),
                  menuChildren: [
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.settings_outlined),
                      onPressed: () async {
                        await editAppSettings(context, p);
                        if (mounted) setState(() {});
                      },
                      child: const Text('Configurações de build'),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.error_outline),
                      onPressed: _lastError,
                      child: const Text('Último erro de compilação'),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.code),
                      onPressed: () => showScreenSource(context, p, s),
                      child: const Text('Mostrar código-fonte'),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.data_object),
                      onPressed: _xmlEditor,
                      child: const Text('Editor XML direto'),
                    ),
                  ],
                  builder: (ctx, ctl, _) => IconButton.filled(
                    key: const ValueKey('runMenu'),
                    style: IconButton.styleFrom(
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.horizontal(left: Radius.circular(6), right: Radius.circular(24)),
                      ),
                    ),
                    tooltip: 'Mais opções de build',
                    icon: Icon(ctl.isOpen ? Icons.expand_less : Icons.expand_more),
                    onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          physics: const NeverScrollableScrollPhysics(), // o arraste lateral é da paleta
          children: [
            _viewTab(),
            _eventsTab(),
            VarsPage(screen: s, onChanged: _save, embedded: true),
          ],
        ),
      ),
    );
  }
}

/// Blocos/ações de um evento em página cheia.
class EventBlocksPage extends StatefulWidget {
  const EventBlocksPage({
    super.key,
    required this.project,
    required this.screen,
    required this.title,
    required this.actions,
    required this.onChanged,
    this.inItem = false,
    this.args = const [],
  });
  final AppProject project;
  final AppScreen screen;
  final String title;
  final List<AppAction> actions;
  final VoidCallback onChanged;
  final bool inItem;
  final List<String> args;

  @override
  State<EventBlocksPage> createState() => _EventBlocksPageState();
}

class _EventBlocksPageState extends State<EventBlocksPage> {
  bool _palette = false;
  final _drag = BlockDragController();
  final _canvasKey = GlobalKey();
  final _tc = TransformationController();

  void _dragChanged() {
    if (mounted) setState(() {});
  }

  List<LooseStack> get _loose => widget.screen.looseBlocks.putIfAbsent(widget.title, () => []);

  @override
  void dispose() {
    _drag.dispose();
    _tc.dispose();
    if (widget.screen.looseBlocks[widget.title]?.isEmpty ?? false) widget.screen.looseBlocks.remove(widget.title);
    super.dispose();
  }

  final _undo = <String>[];
  final _redo = <String>[];
  late String _snap;

  @override
  void initState() {
    super.initState();
    _drag.addListener(_dragChanged);
    _snap = _json();
  }

  String _json() => jsonEncode({
    'a': [for (final a in widget.actions) a.toJson()],
    'l': [for (final l in widget.screen.looseBlocks[widget.title] ?? const <LooseStack>[]) l.toJson()],
  });

  void _changed() {
    _loose.removeWhere((l) => l.actions.isEmpty);
    final now = _json();
    if (now != _snap) {
      _undo.add(_snap);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
      _snap = now;
    }
    setState(() {});
    widget.onChanged();
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(_snap);
    _snap = from.removeLast();
    final j = jsonDecode(_snap) as Map;
    widget.actions
      ..clear()
      ..addAll([for (final m in (j['a'] as List)) AppAction.fromJson(Map<String, dynamic>.from(m as Map))]);
    _loose
      ..clear()
      ..addAll([for (final m in (j['l'] as List)) LooseStack.fromJson(Map<String, dynamic>.from(m as Map))]);
    setState(() {});
    widget.onChanged();
  }

  List<String> get _args => [...widget.args, if (widget.inItem && !widget.args.contains('position')) 'position'];

  Future<void> _collection() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlockCollectionPage(project: widget.project, screen: widget.screen),
      ),
    );
    if (mounted) setState(() {});
  }

  void _code() {
    var code = CodeGen.actionsJava(widget.project, widget.screen, widget.actions, args: _args, inItem: widget.inItem).trimRight();
    if (code.trim().isEmpty) code = '// nenhum bloco encaixado ainda';
    final lines = code.split('\n');
    // tira o recuo comum
    final ind = lines.where((l) => l.trim().isNotEmpty).map((l) => l.length - l.trimLeft().length).fold<int>(999, (m, v) => v < m ? v : m);
    showSourceCode(context, widget.title, {
      'java': [for (final l in lines) l.length >= ind ? l.substring(ind) : l.trimLeft()].join('\n'),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          SaveAction(project: widget.project),
          IconButton(tooltip: 'Ver código dos blocos', icon: const Icon(Icons.code), onPressed: _code),
          IconButton(tooltip: 'Desfazer', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : () => _restore(_undo, _redo)),
          IconButton(tooltip: 'Refazer', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : () => _restore(_redo, _undo)),
          IconButton(tooltip: 'Minha coleção de blocos', icon: const Icon(Icons.bookmark_border), onPressed: _collection),
        ],
      ),
      body: BlockDragScope(
        controller: _drag,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  _canvas(),
                  // botão da peça: abre/fecha a paleta embaixo (como no Sketchware)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton(
                      key: const ValueKey('paletteFab'),
                      heroTag: 'blocksPalette',
                      tooltip: _palette ? 'Fechar blocos' : 'Blocos',
                      onPressed: () => setState(() => _palette = !_palette),
                      child: Icon(_palette ? Icons.close : Icons.extension),
                    ),
                  ),
                ],
              ),
            ),
            if (_drag.active != null || _drag.reporter != null)
              _trash()
            else if (_palette)
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.4,
                child: BlockPalette(
                  screen: widget.screen,
                  project: widget.project,
                  args: _args,
                  docked: true,
                  onPick: (b) => addPicked(context, widget.project, widget.screen, widget.actions, b, _changed, args: _args),
                  onEditCollection: _collection,
                  onVarsChanged: _changed,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Área de blocos livre (como a do Sketchware Pro): rola para os lados, aceita peças soltas em qualquer lugar.
  Widget _canvas() {
    final loose = _loose;
    var w = 1400.0, h = 2400.0;
    for (final l in loose) {
      if (l.x + 900 > w) w = l.x + 900;
      if (l.y + 1200 > h) h = l.y + 1200;
    }
    return InteractiveViewer(
      transformationController: _tc,
      constrained: false,
      minScale: 0.5,
      maxScale: 1.6,
      boundaryMargin: const EdgeInsets.all(0),
      child: DragTarget<Object>(
        key: _canvasKey,
        onWillAcceptWithDetails: (d) => d.data is StackDrag || (d.data is Block && (d.data as Block).def?.isReporter != true),
        onMove: (d) => _drag.hoverAt(d.offset, d.data),
        onLeave: (_) => _drag.clearHover(),
        onAcceptWithDetails: (d) => _dropOnCanvas(d.data, d.offset),
        builder: (ctx, _, _) => SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 12,
                top: 12,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.inItem)
                        const Text('Use {item} nas ações fáceis, ou o argumento "position" nos blocos.', style: TextStyle(fontSize: 12)),
                      ActionListEditor(
                        project: widget.project,
                        screen: widget.screen,
                        actions: widget.actions,
                        inItem: widget.inItem,
                        args: widget.args,
                        eventName: widget.title,
                        onChanged: _changed,
                      ),
                    ],
                  ),
                ),
              ),
              for (final l in loose)
                Positioned(
                  key: ObjectKey(l),
                  left: l.x,
                  top: l.y,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: ActionListEditor(
                      project: widget.project,
                      screen: widget.screen,
                      actions: l.actions,
                      inItem: widget.inItem,
                      args: widget.args,
                      loose: true,
                      onChanged: _changed,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Soltou fora de qualquer encaixe: a peça fica parada ali (não entra no app), como no Sketchware Pro.
  void _dropOnCanvas(Object data, Offset global) {
    final hit = _drag.hover;
    _drag.clearHover();
    if (hit != null) {
      // perto de um encaixe: entra ali
      if (data is Block) {
        Storage.instance.tick();
        if (data.op == collectionGroupOp) {
          hit.list.insertAll(hit.index, [for (final a in data.sub1) a.copy()]);
        } else {
          hit.list.insert(hit.index, AppAction.ofBlock(data.copy()));
        }
        _changed();
      } else if (data is StackDrag && _drag.moved && moveStack(data, hit.list, hit.index)) {
        Storage.instance.tick();
        _changed();
      }
      return;
    }
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final at = box.globalToLocal(_drag.cornerOf(global, data));
    final x = at.dx.clamp(0, 20000).toDouble(), y = at.dy.clamp(0, 20000).toDouble();
    if (data is Block) {
      Storage.instance.tick();
      final acts = data.op == collectionGroupOp ? [for (final a in data.sub1) a.copy()] : [AppAction.ofBlock(data.copy())];
      _loose.add(LooseStack(x: x, y: y, actions: acts));
      _changed();
      return;
    }
    if (data is! StackDrag || !_drag.moved) return;
    final own = _loose.where((l) => identical(l.actions, data.from)).firstOrNull;
    if (own != null && data.index == 0) {
      // moveu a pilha solta inteira: só muda o lugar
      own
        ..x = x
        ..y = y;
    } else {
      final items = data.items;
      data.from.removeRange(data.index, data.from.length);
      _loose.add(LooseStack(x: x, y: y, actions: items));
    }
    Storage.instance.tick();
    _changed();
  }

  /// Lixeira que aparece no lugar da paleta enquanto arrasta uma peça.
  Widget _trash() => DragTarget<Object>(
    onWillAcceptWithDetails: (d) => d.data is StackDrag || d.data is ReporterDrag,
    onAcceptWithDetails: (d) {
      if (d.data case final ReporterDrag r) {
        // peça de valor tirada de um campo: o campo volta a ficar vazio
        _drag.end();
        r.take();
        Storage.instance.tick();
        _changed();
        return;
      }
      final x = d.data as StackDrag;
      if (!_drag.moved) return;
      x.from.removeRange(x.index, x.from.length);
      Storage.instance.tick();
      _changed();
    },
    builder: (ctx, cand, _) {
      final on = cand.isNotEmpty;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: on ? 96 : 80,
        width: double.infinity,
        color: on ? Colors.red.shade700 : Colors.red.shade400,
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(on ? Icons.delete_forever : Icons.delete_outline, color: Colors.white, size: 30),
            const SizedBox(width: 8),
            const Text(
              'Solte aqui para apagar',
              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    },
  );
}
