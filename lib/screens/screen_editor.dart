import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../services/draw_pad_lite.dart';
import 'button_look_page.dart';
import '../services/app_ideas.dart';
import '../widgets/new_screen_dialog.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/pro_view_props.dart';
import '../models/widget_collection.dart';
import 'collection_manager_page.dart';
import '../services/project_translator.dart';
import '../services/ai_blueprint.dart';
import '../services/ai_service.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/res_files_page.dart';
import '../widgets/save_action.dart';
import '../widgets/action_list.dart';
import '../widgets/block_drag.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/ai_floating.dart';
import '../widgets/block_collection_page.dart';
import '../widgets/blocks_ui.dart';
import '../widgets/code_pages.dart';
import '../widgets/images_page.dart';
import '../widgets/sounds_page.dart';
import '../widgets/sw_design.dart';
import '../widgets/project_resources.dart';
import '../widgets/more_block_page.dart';
import '../widgets/my_blocks.dart';
import '../widgets/phone_preview.dart';
import 'screen_settings_page.dart';
import 'ai_settings_screen.dart';
import 'build_screen.dart';
import 'component_editor.dart';
import 'library_manager_page.dart';
import 'project_screen.dart' show editAppSettings, ProjectScreen;
import '../widgets/prop_dialogs.dart';
import '../widgets/color_picker_pro.dart';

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
  CompType.analogClock => 'relogio',
  CompType.digitalClock => 'relogio_digital',
  CompType.timePicker => 'hora',
  CompType.datePicker => 'data',
  CompType.calendarView => 'calendario',
  CompType.textInput => 'campo',
  CompType.cardView => 'cardview',
  CompType.collapsingToolbar => 'collapsing',
  CompType.lottie => 'lottie',
  CompType.patternLock => 'pattern',
  CompType.waveSideBar => 'wavesidebar',
  CompType.drawPad => 'desenho',
  CompType.codeView => 'codeview',
  CompType.otp => 'otp',
  CompType.adView => 'adview',
  CompType.mapView => 'mapview',
  CompType.signIn => 'signin',
  CompType.youtube => 'youtube',
  CompType.tabLayout => 'abas',
  CompType.bottomNav => 'navegacao',
  CompType.swipeRefresh => 'atualizar',
};

class ScreenEditor extends StatefulWidget {
  const ScreenEditor({super.key, required this.project, required this.screen, this.root = false});
  final AppProject project;
  final AppScreen screen;

  /// Aberto direto da lista de projetos (como o DesignActivity do Sketchware Pro): ao voltar, pergunta se salva.
  final bool root;

  @override
  State<ScreenEditor> createState() => _ScreenEditorState();
}

class _ScreenEditorState extends State<ScreenEditor> with SingleTickerProviderStateMixin {
  /// Abas View / Evento / Componente (o ViewPager do DesignActivity).
  late final TabController _tabs = TabController(length: 3, vsync: this);

  AppProject get p => widget.project;
  AppScreen get s => widget.screen;
  String? _selected;

  /// Só para testes: seleciona um componente pelo id.
  @visibleForTesting
  void selectForTest(String id) => setState(() => _selected = id);

  @visibleForTesting
  String? get selectedForTest => _selected;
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
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await Storage.instance.changed(p);
    if (mounted) setState(() {});
  }

  /// Cria um componente do tipo [t] em [into] na posição [at].
  Future<void> _create(CompType t, List<AppComponent> into, int at, {bool open = false}) async {
    // como o Pro: AdView e MapView só entram com a biblioteca ligada no Gerenciador de bibliotecas
    final needs = switch (t) {
      CompType.adView when !p.admobOn => 'AdMob',
      CompType.mapView when !p.mapsOn => 'Google Maps',
      _ => null,
    };
    if (needs != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          key: const ValueKey('libraryFirst'),
          content: Text('Para usar este componente, ligue o $needs no Gerenciador de bibliotecas primeiro.'),
          action: SnackBarAction(
            label: 'Abrir',
            onPressed: () => _push(t == CompType.adView ? AdmobSettingsPage(project: p) : MapsSettingsPage(project: p)),
          ),
        ));
      return;
    }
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
        CompType.codeView => 'public class Main {\n    // seu código\n}',
        CompType.youtube => 'https://youtu.be/aqz-KE-bpKQ',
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
      max: t == CompType.rating ? 5 : (t == CompType.otp ? 4 : 100),
      textSize: t == CompType.codeView ? 13 : 16,
      hint: t == CompType.textInput ? 'Nome' : (t.isInput ? 'Digite aqui' : (t == CompType.search ? 'Buscar…' : '')),
      color: t == CompType.button || t == CompType.materialButton ? 0xFFFFFFFF : 0,
      // tamanhos de quando sai da paleta, como no Sketchware Pro (IconLinearVertical etc.):
      // Linear(V)/Scroll(V) = largura do conteúdo e altura toda; Linear(H)/Scroll(H)/Relative = largura toda
      height: t == CompType.space ? 16 : (_proFullHeight.contains(t) ? -1 : 0),
      width: _proMatchWidth.contains(t) ? 'match' : (t == CompType.space || t == CompType.divider ? '' : 'wrap'),
      align: 'start',
    );
    // RadioGroup vem vazio e horizontal, como o IconRadioGroup do Pro: os RadioButton entram e saem um por um
    if (t == CompType.radioGroup) c.customAttrs['android:orientation'] = 'horizontal';
    into.insert(at.clamp(0, into.length), c);
    _selected = c.id;
    await _save();
    if (open && mounted) await _edit(c);
  }

  bool _dragging = false;

  /// Tamanhos de quando o widget sai da paleta, iguais aos Icon*.getBean() do Sketchware Pro:
  /// o padrão é wrap_content; estes vêm com largura match_parent...
  static const _proMatchWidth = proMatchWidth;

  /// Linear(V)/Scroll(V), WebView e CalendarView saem com a altura toda (match_parent).
  static const _proFullHeight = proFullHeight;

  /// Sobe (-1) ou desce (+1) o widget dentro do mesmo layout (setinhas do painel, como no Sketchware Pro).
  void _shift(AppComponent c, int delta) {
    final list = s.listOf(c);
    if (list == null) return;
    final i = list.indexOf(c);
    final j = i + delta;
    if (j < 0 || j >= list.length) return;
    setState(() {
      list
        ..removeAt(i)
        ..insert(j, c);
      _selected = c.id;
    });
    _save();
  }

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
  // mesma ordem e grupos da paleta do Sketchware Pro (Layouts, AndroidX, Widgets, List) + extras do Criador
  static const _paletteGroups = <(String, List<CompType>)>[
    ('Layouts', [CompType.linearH, CompType.linearV, CompType.scrollH, CompType.scrollV, CompType.radioGroup, CompType.relative]),
    ('AndroidX', [CompType.tabLayout, CompType.bottomNav, CompType.collapsingToolbar, CompType.cardView, CompType.textInput, CompType.swipeRefresh]),
    (
      'Widgets',
      [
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
      ],
    ),
    ('List', [CompType.list, CompType.grid, CompType.recycler, CompType.spinner, CompType.viewPager]),
    ('Library', [CompType.waveSideBar, CompType.patternLock, CompType.codeView, CompType.lottie, CompType.otp]),
    ('Google', [CompType.adView, CompType.mapView, CompType.signIn, CompType.youtube]),
    ('Date & Time', [CompType.analogClock, CompType.digitalClock, CompType.timePicker, CompType.datePicker, CompType.calendarView]),
    ('Outros', [CompType.drawPad, CompType.card, CompType.include, CompType.space, CompType.divider]),
  ];
  static final _layouts = [for (final g in _paletteGroups.take(2)) ...g.$2, ..._paletteGroups.last.$2];
  static final _widgets = [for (final g in _paletteGroups.skip(2).take(4)) ...g.$2];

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
    CompType.card => 'Cartão',
    CompType.cardView => 'CardView',
    CompType.collapsingToolbar => 'CollapsingToolbar',
    CompType.lottie => 'LottieAnimation',
    CompType.patternLock => 'PatternLockView',
    CompType.waveSideBar => 'WaveSideBar',
    CompType.drawPad => 'Área de desenho',
    CompType.codeView => 'CodeView',
    CompType.otp => 'OTPView',
    CompType.adView => 'AdView',
    CompType.mapView => 'MapView',
    CompType.signIn => 'SignInButton',
    CompType.youtube => 'YoutubePlayer',
    CompType.grid => 'GridView',
    CompType.rating => 'RatingBar',
    CompType.relative => 'RelativeLayout',
    CompType.autoComplete => 'AutoCompleteTextView',
    CompType.multiAutoComplete => 'MultiAutoCompleteTextView',
    CompType.materialButton => 'MaterialButton',
    CompType.circleImage => 'CircleImageView',
    CompType.search => 'SearchView',
    CompType.video => 'VideoView',
    CompType.analogClock => 'AnalogClock',
    CompType.digitalClock => 'DigitalClock',
    CompType.timePicker => 'TimePicker',
    CompType.datePicker => 'DatePicker',
    CompType.calendarView => 'CalendarView',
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
    // como o PaletteWidget do Sketchware Pro: título em azul 12sp e peças baixas (ícone 14dp, texto 11sp)
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 4, 4),
      child: Text(t, style: TextStyle(fontSize: 12, color: cs.primary)),
    );
    Widget item(CompType t) {
      final tile = Container(
        margin: const EdgeInsets.fromLTRB(4, 2, 4, 2),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(4)),
        child: Row(
          children: [
            Icon(compIcon(t), size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 4),
            Expanded(
              child: Text(_paletteName(t), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            ),
          ],
        ),
      );
      return LongPressDraggable<Object>(
        data: t,
        delay: proHoldDelay, // segurar 200 ms e arrastar, como no Sketchware Pro; mexer antes rola a lista
        hapticFeedbackOnStart: false,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: dragChip(context, compIcon(t), _paletteName(t)),
        onDragStarted: _grabFromPalette, // vibra ao pegar e desmarca a peça selecionada (como no Pro)
        child: tile, // só arrastar e soltar (como no Sketchware)
      );
    }

    Widget tabBtn(int i, IconData icon, String tip) => Expanded(
      child: Tooltip(
        message: tip,
        child: InkWell(
          key: ValueKey('paletteTab$i'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _paletteTab = i),
          child: Container(
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(color: _paletteTab == i ? cs.secondaryContainer : null, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 16, color: _paletteTab == i ? cs.onSecondaryContainer : cs.onSurfaceVariant),
          ),
        ),
      ),
    );

    final top = Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
      child: Column(
        children: [
          Row(children: [tabBtn(0, Icons.widgets_outlined, 'Widgets'), tabBtn(1, Icons.bookmark_outline, 'Coleção')]),
          Card(
            elevation: 0,
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            color: cs.surfaceContainerHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: InkWell(
              key: const ValueKey('createWidget'),
              onTap: _createWidget,
              child: const Padding(
                padding: EdgeInsets.all(5),
                child: Column(
                  children: [
                    Icon(Icons.add, size: 28),
                    SizedBox(height: 3),
                    Text('Criar novo widget', style: TextStyle(fontSize: 12)),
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
        width: 120,
        color: cs.surface,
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
              LongPressDraggable<Object>(
                data: w,
                delay: proHoldDelay,
                hapticFeedbackOnStart: false,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: dragChip(context, compIcon(w.type), w.name),
                onDragStarted: _grabFromPalette,
                child: GestureDetector(
                  // segurar agora arrasta (como no Pro); tocar pergunta se quer tirar da coleção
                  onTap: () async {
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
      width: 120,
      color: cs.surface,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          top,
          for (final g in _paletteGroups) ...[header(g.$1), for (final t in g.$2) item(t)],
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
        Storage.instance.tick();
        _delete(d.data as AppComponent);
      },
      builder: (_, cand, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 64,
        decoration: BoxDecoration(
          color: cand.isNotEmpty ? cs.error : cs.errorContainer,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete, color: cand.isNotEmpty ? cs.onError : cs.onErrorContainer),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Solte aqui para excluir',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cand.isNotEmpty ? cs.onError : cs.onErrorContainer, fontWeight: FontWeight.w500),
              ),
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
    String colorName(int v) => v == 0 ? 'NONE' : (v == proTransparent ? 'TRANSPARENT' : CodeGen.hex(v));
    final family = _families.where((f) => f.contains(t)).firstOrNull;
    final inLinear = const {CompType.linearH, CompType.linearV}.contains(s.parentOf(c)?.type);
    final noHeight = const {CompType.divider};
    return [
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
      // como o Pro: largura e altura primeiro (Linear, Scroll e todos)
      (Icons.code, 'Atributos personalizados', '${c.customAttrs.length}', () => _customAttrs(c)),
      if (s.parentOf(c)?.type == CompType.relative)
        (Icons.dashboard_customize_outlined, 'Regras do Relativo', ProViewProps.rulesOf(c), () => _relativeRules(c)),
      if (family != null) (Icons.swap_horiz, 'Converter', t.androidClass, () => _convert(c, family)),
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
      if (t == CompType.lottie)
        (
          Icons.animation,
          'Animação',
          c.text.isEmpty ? '—' : c.text,
          () => _propText(c, 'Animação Lottie (link .json ou arquivo em assets)', c.text, _set((v) => c.text = v)),
        ),
      if (t == CompType.youtube)
        (Icons.smart_display_outlined, 'Vídeo', c.text.isEmpty ? '—' : c.text,
            () => _propText(c, 'Link ou id do vídeo do YouTube', c.text, _set((v) => c.text = v))),
      if (t == CompType.adView) ...[
        (Icons.ad_units_outlined, 'Id do anúncio', c.text.isEmpty ? 'teste' : c.text,
            () => _propText(c, 'adUnitId (vazio = anúncio de teste)', c.text, _set((v) => c.text = v))),
        (Icons.aspect_ratio, 'adSize', c.hint.isEmpty ? 'BANNER' : c.hint,
            () => _propText(c, 'adSize (BANNER, LARGE_BANNER, MEDIUM_RECTANGLE, FULL_BANNER, SMART_BANNER)', c.hint, _set((v) => c.hint = v))),
      ],
      if (t == CompType.otp)
        (Icons.pin_outlined, 'Dígitos', '${c.max <= 0 || c.max > 12 ? 4 : c.max}',
            () => _propNum(c, 'Quantos dígitos', c.max.toDouble().clamp(1, 12), 4, (v) => c.max = v.round().clamp(1, 12), min: 1, max: 12)),
      if (t.isButton)
        (
          Icons.style_outlined,
          'Estilo do botão',
          c.buttonLook == null ? 'comum' : 'cantos ${c.buttonLook!.radius.round()}dp',
          () async {
            final r = await Navigator.push<AppComponent>(context, MaterialPageRoute(builder: (_) => ButtonLookPage(project: p, component: c)));
            if (r == null) return;
            c
              ..buttonLook = r.buttonLook
              ..background = r.background
              ..color = r.color
              ..text = r.text
              ..textSize = r.textSize;
          },
        ),
      if (t == CompType.drawPad) ..._drawPadTiles(c),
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
      if (t == CompType.drawPad)
        (Icons.format_color_text, 'Cor do traço', colorName(c.color), () => _propColor(c, 'Cor do traço', c.color, (v) => c.color = v)),
      if (t.hasText || t == CompType.waveSideBar)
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
      if (!const {CompType.space, CompType.web}.contains(t))
        (
          Icons.format_color_fill,
          'Cor de fundo',
          colorName(c.background),
          () => _propColor(c, 'Cor de fundo', c.background, (v) => c.background = v),
        ),
      // propriedades que o Pro tem como campo próprio (tipo de entrada, marcado, escala da imagem...)
      for (final pp in ProViewProps.of(t))
        (
          _proPropIcon(pp.attr),
          pp.label,
          pp.shown(c),
          () async {
            if (pp.color) {
              final cur = int.tryParse(pp.valueOf(c).replaceFirst('#', ''), radix: 16) ?? 0;
              await _propColor(c, pp.label, cur, (v) => pp.set(c, v == 0 ? '' : CodeGen.hex(v)));
            } else if (pp.number) {
              final cur = double.tryParse(pp.valueOf(c).replaceAll('dp', '')) ?? 0;
              await _propNum(c, pp.label, cur, 0, (v) => pp.set(c, v <= 0 ? '' : '${v.round()}${pp.unit}'), min: 0, max: 50, hardMax: 1000, unit: pp.unit, emptyLabel: 'padrão');
            } else {
              final v = await _choose(pp.label, pp.options, pp.valueOf(c));
              if (v != null) pp.set(c, v);
            }
          },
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

  /// Opções da Área de desenho (ficam no campo "hint").
  List<(IconData, String, String, Future<void> Function())> _drawPadTiles(AppComponent c) {
    final o = DrawPadOptions.of(c.hint);
    (IconData, String, String, Future<void> Function()) onOff(IconData i, String label, bool v, DrawPadOptions Function(bool) set) =>
        (i, label, v ? 'sim' : 'não', () async => c.hint = set(!v).encode());
    return [
      (
        Icons.line_weight,
        'Espessura',
        '${o.width}dp',
        () => _propNum(c, 'Espessura do traço', o.width.toDouble(), 8, (v) => c.hint = o.copyWith(width: v.round()).encode(),
            min: 1, max: 40, hardMin: 1, hardMax: 80, unit: 'dp'),
      ),
      onOff(Icons.grid_on, 'Grade', o.grid, (v) => o.copyWith(grid: v)),
      onOff(Icons.flip, 'Simetria', o.mirror, (v) => o.copyWith(mirror: v)),
      onOff(Icons.auto_awesome_outlined, 'Brilho', o.glow, (v) => o.copyWith(glow: v)),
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
  /// Regras do RelativeLayout (below, alignParentEnd...), como o "parent_attr" do Sketchware Pro.
  Future<void> _relativeRules(AppComponent c) async {
    final siblings = [for (final x in s.parentOf(c)?.children ?? const <AppComponent>[]) if (!identical(x, c)) x.id];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text('Regras do Relativo · ${c.id}', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Onde o widget fica dentro do RelativeLayout. Sem regras ele fica no canto de cima.',
                  style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                for (final r in ProViewProps.relativeFlags)
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(ProViewProps.ruleName(r)),
                    value: c.customAttrs[r] == 'true',
                    onChanged: (on) {
                      set(() => on ? c.customAttrs[r] = 'true' : c.customAttrs.remove(r));
                      _save();
                    },
                  ),
                for (final r in ProViewProps.relativeIds)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(ProViewProps.ruleName(r)),
                    trailing: DropdownButton<String>(
                      value: siblings.contains(c.customAttrs[r]?.replaceFirst('@id/', '')) ? c.customAttrs[r]!.replaceFirst('@id/', '') : '',
                      items: [
                        const DropdownMenuItem(value: '', child: Text('nenhum')),
                        for (final id in siblings) DropdownMenuItem(value: id, child: Text(id)),
                      ],
                      onChanged: (id) {
                        set(() => (id == null || id.isEmpty) ? c.customAttrs.remove(r) : c.customAttrs[r] = '@id/$id');
                        _save();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// @string/…, @color/…, @dimen/…, @drawable/… que existem no projeto (para o valor de um atributo).
  List<String> get _resRefs => [for (final r in CodeGen.drawables(p)) if (r.startsWith('@')) r]..sort();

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
                'Vão direto no XML do componente (ex.: android:letterSpacing = 0.1). Toque num atalho para escolher o atributo; ☆ salva o seu.',
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              // atalhos de atributos (como no Pro): os salvos primeiro, depois os do tipo do widget
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final a in {...Storage.instance.attrShortcuts, ...ProViewProps.attrSuggestions(c.type)})
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onLongPress: Storage.instance.attrShortcuts.contains(a)
                              ? () async {
                                  await Storage.instance.setSetting('attrShortcuts', [...Storage.instance.attrShortcuts]..remove(a));
                                  set(() {});
                                }
                              : null,
                          child: ActionChip(
                            avatar: Storage.instance.attrShortcuts.contains(a) ? const Icon(Icons.star, size: 16) : null,
                            label: Text(a.replaceFirst('android:', ''), style: const TextStyle(fontSize: 12)),
                            onPressed: () => set(() {
                              name.text = a;
                              value.text = c.customAttrs[a] ?? '';
                            }),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // recursos do projeto (@string, @color, @dimen, @drawable...) para o valor
              if (_resRefs.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final r in _resRefs)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            avatar: const Icon(Icons.link, size: 16),
                            label: Text(r, style: const TextStyle(fontSize: 12)),
                            onPressed: () => set(() => value.text = r),
                          ),
                        ),
                    ],
                  ),
                ),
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
                  IconButton(
                    tooltip: 'Salvar como atalho',
                    icon: const Icon(Icons.star_outline),
                    onPressed: () async {
                      final n = name.text.trim();
                      if (!AppComponent.validAttr.hasMatch(n) || Storage.instance.attrShortcuts.contains(n)) return;
                      await Storage.instance.setSetting('attrShortcuts', [...Storage.instance.attrShortcuts, n]);
                      set(() {});
                    },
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

  /// Cartão de propriedade igual ao property_grid_item do Sketchware Pro (80×80, ícone 24, título 11 sp).
  Widget _propCard(IconData icon, String label, String value, VoidCallback onTap, {bool accent = false, Key? key}) {
    final cs = Theme.of(context).colorScheme;
    final fg = accent ? cs.onPrimaryContainer : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Material(
        color: accent ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 80,
            height: 80,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 24, color: fg),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: value.isEmpty ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, height: 1.15, color: fg),
                  ),
                ),
                if (value.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      value.split('\n').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "Ver tudo": todas as propriedades em lista, como a tela de propriedades do Sketchware Pro
  /// (property_input_item: ícone à esquerda, nome 16 sp e valor 14 sp).
  Future<void> _seeAll(AppComponent c) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, sc) => StatefulBuilder(
          builder: (ctx, set) {
            final cs = Theme.of(ctx).colorScheme;
            final tiles = _propTiles(c);
            return SingleChildScrollView(
              key: const ValueKey('seeAllList'),
              controller: sc,
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text('${c.id} · ${c.type.androidClass}', style: Theme.of(ctx).textTheme.titleMedium),
                  ),
                  for (final (icon, label, value, onTap) in tiles)
                    InkWell(
                      onTap: () async {
                        await _runProp(label, onTap, icon);
                        set(() {});
                      },
                      child: SizedBox(
                        height: 60,
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Icon(icon, size: 24, color: cs.onSurfaceVariant),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 16, color: cs.onSurface),
                                  ),
                                  if (value.isNotEmpty)
                                    Text(
                                      value.split('\n').first,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _props() {
    final c = _sel;
    final cs = Theme.of(context).colorScheme;
    // como o ViewProperty do Sketchware Pro: o painel só aparece com um widget escolhido
    if (c == null) return const SizedBox.shrink();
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
        if (_propTab == 0) _propCard(Icons.copy, 'Duplicar', '', () => _duplicate(c), key: const ValueKey('propDuplicate')),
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
                // como no Sketchware Pro: subir, descer, excluir e salvar
                IconButton(
                  key: const ValueKey('propUp'),
                  tooltip: 'Subir',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_upward, size: 20),
                  onPressed: () => _shift(c, -1),
                ),
                IconButton(
                  key: const ValueKey('propDown'),
                  tooltip: 'Descer',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_downward, size: 20),
                  onPressed: () => _shift(c, 1),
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
            height: 96,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    key: const ValueKey('propList'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(5, 2, 0, 6),
                    children: cards,
                  ),
                ),
                if (_propTab != 2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 2, 5, 6),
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
      EventType.dateChange => const ['year', 'month', 'day'],
      EventType.timeChange => const ['hour', 'minute'],
      EventType.videoError => const ['what', 'extra'],
      EventType.querySubmit || EventType.queryChange || EventType.textChange => const ['charSeq:s'],
      EventType.patternDone || EventType.patternProgress => const ['pattern:s'],
      EventType.letterSelected => const ['letter:s'],
      _ => const [],
    },
  );

  static String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  static IconData _proPropIcon(String attr) => switch (attr) {
    'android:inputType' => Icons.keyboard_outlined,
    'android:imeOptions' => Icons.keyboard_return,
    'android:singleLine' => Icons.short_text,
    'android:textColorHint' => Icons.format_color_text,
    'android:checked' => Icons.check_box_outlined,
    'android:scaleType' => Icons.aspect_ratio,
    'android:spinnerMode' => Icons.arrow_drop_down_circle_outlined,
    'android:dividerHeight' => Icons.horizontal_rule,
    'style' => Icons.style_outlined,
    'android:indeterminate' => Icons.autorenew,
    'android:firstDayOfWeek' => Icons.calendar_today_outlined,
    'android:weightSum' => Icons.functions,
    'android:enabled' => Icons.power_settings_new,
    'android:clickable' => Icons.touch_app_outlined,
    _ => Icons.tune,
  };

  static String? Function(String) _set(void Function(String) f) => (v) {
    f(v);
    return null;
  };

  String? _renameId(AppComponent c, String v) {
    final n = v.trim();
    if (n == c.id) return null;
    if (!AppComponent.validId.hasMatch(n)) return 'Use letras, números e _ (começando com letra)';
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


  /// Cor de uma propriedade: o seletor de tela inteira igual ao ColorPickerDialog do Sketchware Pro.
  Future<void> _propColor(AppComponent c, String label, int value, void Function(int) apply) async {
    final r = await showProColorPicker(context, value: value, project: p);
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
  /// Projeto pego em outra língua: a IA passa os textos que aparecem na tela para o idioma escolhido.
  Future<void> _translate() async {
    final items = ProjectTranslator.collect(p);
    var lang = ProjectTranslator.deviceLanguage();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Traduzir projeto'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(items.isEmpty
                ? 'Não achei textos para traduzir.'
                : '${{for (final i in items) i.text}.length} texto(s) da tela (títulos, botões, dicas, mensagens). '
                    'Nomes de widgets, variáveis e código não mudam.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('translateLang'),
              initialValue: lang,
              decoration: const InputDecoration(labelText: 'Para o idioma'),
              items: [
                for (final e in ProjectTranslator.languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => set(() => lang = v ?? lang),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: items.isEmpty ? null : () => Navigator.pop(ctx, true), child: const Text('Traduzir')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final progress = ValueNotifier<String>('Traduzindo…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 16),
          Expanded(child: ValueListenableBuilder(valueListenable: progress, builder: (_, v, _) => Text(v))),
        ]),
      ),
    );
    String msg;
    try {
      final n = await ProjectTranslator.translate(p, lang, onProgress: (d, t) => progress.value = 'Traduzindo… $d de $t');
      await _save();
      msg = '$n texto(s) traduzido(s) para ${ProjectTranslator.languages[lang]}.';
    } catch (e) {
      msg = 'Não deu para traduzir: $e';
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _assistant({String? request}) async {
    final nav = Navigator.of(context);
    final r = await openAiAssistant(context, p, request: request, autoAsk: request != null);
    if (!mounted || r == null) return;
    // as telas agora são a versão aprovada: reabre o editor nesta tela
    final target = p.screen(s.name) ?? p.screens.first;
    nav.pushReplacement(
      MaterialPageRoute(
        builder: (_) => ScreenEditor(project: p, screen: target, root: widget.root),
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
      // gabarito: confere (e corrige, se ligado em Configurações) a tela que a IA devolveu
      final checked = AiBlueprint.applyScreen(draft);
      if (!mounted) return;
      final ok = await _review(draft, [
        '${r['summary'] ?? ''}',
        if (checked.isNotEmpty) '${AiBlueprint.autoFix ? 'Corrigido pelo gabarito' : 'Fora do gabarito'}:\n${checked.map((x) => '• $x').join('\n')}',
      ].where((x) => x.trim().isNotEmpty).join('\n\n'));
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
    dragGen: _dragGen,
    frame: false,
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
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Container(
                          color: Color.lerp(cs.surfaceContainerHighest, Colors.grey, 0.15),
                          padding: const EdgeInsets.fromLTRB(0, 4, 4, 0),
                          child: _preview(),
                        ),
                      ),
                      // lixeira por cima, como o delete_view do Sketchware Pro (não empurra o celular)
                      if (_dragging) Positioned(left: 16, right: 16, bottom: 12, child: _trash()),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _props(),
        ],
      ),
    );
  }

  /// Ao soltar o dedo, a lixeira sempre fecha — mesmo quando o componente arrastado
  /// foi excluído/movido e o Draggable dele não existe mais para avisar o fim do arraste.
  void _endDrag() {
    // a sombra de "soltar aqui" sempre some ao soltar o dedo (antes ficava na tela quando a peça
    // ia para a lixeira ou era solta fora, até colocar outra coisa)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _dragging = false;
          _dragGen++;
        });
      }
    });
  }

  int _dragGen = 0;

  void _grabFromPalette() {
    Storage.instance.grab();
    if (_selected != null) setState(() => _selected = null);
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

  /// Categoria escolhida na lateral da aba Evento (Activity, View, Componente, Drawer, More Block).
  int _eventCat = 0;

  static String _eventJava(EventType e) => switch (e) {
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
    EventType.bindItem => 'onBindCustomView',
    EventType.startTouch => 'onStartTrackingTouch',
    EventType.stopTouch => 'onStopTrackingTouch',
    EventType.videoPrepared => 'onPrepared',
    EventType.videoError => 'onError',
    EventType.dateChange => 'onDateChange',
    EventType.timeChange => 'onTimeChanged',
    EventType.patternDone => 'onPatternLockComplete',
    EventType.patternStart => 'onPatternLockStarted',
    EventType.patternProgress => 'onPatternLockProgress',
    EventType.patternClear => 'onPatternLockCleared',
    EventType.letterSelected => 'onLetterSelected',
  };

  /// Eventos que aparecem para um widget: o principal sempre, os outros depois de adicionados (botão +).
  List<EventType> _shownEvents(AppComponent c) => [
    for (final (i, e) in c.type.events.indexed)
      if (c.events.containsKey(e) || (i == 0 && (e != EventType.bindItem || c.itemLayout.isNotEmpty))) e,
  ];

  bool _isDrawerWidget(AppComponent c) => c.id.startsWith(AppScreen.drawerPrefix);

  Future<void> _confirmClear(String what, VoidCallback clear) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(what),
        content: const Text('Os blocos deste evento serão apagados.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(clear);
    _save();
  }

  Widget _widgetEventCard(AppComponent c, EventType e) {
    final l = c.events[e] ?? const <AppAction>[];
    final main = c.type.events.isNotEmpty && c.type.events.first == e;
    return SwEventCard(
      icon: compIcon(c.type),
      targetType: _paletteName(c.type),
      targetId: _isDrawerWidget(c) ? c.id.substring(AppScreen.drawerPrefix.length) : c.id,
      eventName: e == EventType.bindItem && c.itemLayout.isNotEmpty ? '${_eventJava(e)} · ${c.itemLayout}.xml' : _eventJava(e),
      eventIcon: swEventIcon(_eventJava(e)),
      blocks: l.length,
      onTap: () => _openCompEvent(c, e).then((_) => _save()),
      onReset: () => _confirmClear('Limpar ${c.id} · ${_eventJava(e)}?', () => c.events[e]?.clear()),
      onDelete: main ? null : () => _confirmClear('Remover ${c.id} · ${_eventJava(e)}?', () => c.events.remove(e)),
    );
  }

  /// Botão + da aba Evento: adiciona um evento da categoria aberta (como o "Add event" do Sketchware Pro).
  Future<void> _addEvent() async {
    if (_eventCat == 4) return _newMoreBlock();
    final cs = Theme.of(context).colorScheme;
    final options = <(IconData, String, String, VoidCallback)>[];
    if (_eventCat == 0) {
      for (final e in AppScreen.activityEventNames.entries) {
        if (!s.activityEvents.containsKey(e.key)) {
          options.add((Icons.code, e.key, e.value, () => _openEvent(e.value, s.activityEvents.putIfAbsent(e.key, () => []))));
        }
      }
    } else if (_eventCat == 1 || _eventCat == 3) {
      for (final c in s.all.where((c) => _isDrawerWidget(c) == (_eventCat == 3))) {
        for (final e in c.type.events) {
          if (_shownEvents(c).contains(e)) continue;
          if (e == EventType.bindItem && c.itemLayout.isEmpty) continue;
          options.add((compIcon(c.type), '${c.id} · ${_eventJava(e)}', e.label, () => _openCompEvent(c, e).then((_) => _save())));
        }
      }
    } else {
      final v = await showSwAddComponent(context, s);
      if (v == null || !mounted) return;
      setState(() => s.vars.add(v));
      _save();
      return;
    }
    final pick = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text('Adicionar evento', style: Theme.of(ctx).textTheme.titleLarge),
              ),
              const Divider(),
              if (options.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Todos os eventos já foram adicionados.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final (i, o) in options.indexed)
                      ListTile(leading: Icon(o.$1), title: Text(o.$2), subtitle: Text(o.$3), onTap: () => Navigator.pop(ctx, i)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    options[pick].$4();
    setState(() {});
  }

  /// Aba "Evento": igual ao fr_logic_list do Sketchware Pro, com as categorias na lateral
  /// (Activity, View, Componente, Drawer, More Block) e os cartões dos eventos ao lado.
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
            'Custom View é só o desenho (layout extra, ex.: item de lista). Adicione e arrume componentes na aba View. '
            'Eventos e blocos ficam nas telas (View).',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(onPressed: _screens, icon: const Icon(Icons.swap_horiz), label: const Text('Ir para uma tela')),
        ],
      );
    }
    final cards = <Widget>[];
    switch (_eventCat) {
      case 0:
        cards.add(
          SwEventCard(
            icon: Icons.code,
            targetType: 'Activity',
            targetId: s.activity,
            eventName: 'onCreate',
            eventIcon: Icons.play_circle_outline,
            blocks: s.onOpen.length,
            onTap: () => _openEvent('Ao abrir a tela', s.onOpen),
            onReset: () => _confirmClear('Limpar onCreate?', s.onOpen.clear),
          ),
        );
        cards.addAll([
          for (final e in AppScreen.activityEventNames.entries)
            if (s.activityEvents.containsKey(e.key))
              SwEventCard(
                icon: Icons.code,
                targetType: 'Activity',
                targetId: s.activity,
                eventName: e.key,
                eventIcon: swEventIcon(e.key),
                blocks: s.activityEvents[e.key]!.length,
                onTap: () => _openEvent(e.value, s.activityEvents[e.key]!),
                onReset: () => _confirmClear('Limpar ${e.key}?', () => s.activityEvents[e.key]?.clear()),
                onDelete: () => _confirmClear('Remover ${e.key}?', () => s.activityEvents.remove(e.key)),
              ),
        ]);
      case 1:
        if (s.fab) {
          cards.add(
            SwEventCard(
              icon: Icons.add_circle_outline,
              targetType: 'FloatingActionButton',
              targetId: '_fab',
              eventName: 'onClick',
              blocks: s.onFab.length,
              onTap: () => _openEvent('Ao tocar no FAB', s.onFab),
              onReset: () => _confirmClear('Limpar _fab · onClick?', s.onFab.clear),
            ),
          );
        }
        cards.addAll([
          for (final c in s.all)
            if (!_isDrawerWidget(c)) ...[for (final e in _shownEvents(c)) _widgetEventCard(c, e)],
        ]);
      case 2:
        cards.addAll([
          for (final v in s.vars)
            for (final e in v.kind.events)
              SwEventCard(
                icon: swCompIcon(v.kind),
                targetType: swCompName(v.kind),
                targetId: v.name,
                eventName: e.name,
                eventIcon: swEventIcon(e.name),
                blocks: v.events[e.name]?.length ?? 0,
                onTap: () => _openVarEvent(v, e),
                onReset: () => _confirmClear('Limpar ${v.name} · ${e.name}?', () => v.events[e.name]?.clear()),
              ),
        ]);
      case 3:
        cards.addAll([
          for (final c in s.all)
            if (_isDrawerWidget(c)) ...[for (final e in _shownEvents(c)) _widgetEventCard(c, e)],
        ]);
      case 4:
        cards.addAll([
          for (final f in s.funcs)
            SwEventCard(
              icon: Icons.extension,
              targetType: 'More Block',
              targetId: f.name,
              eventName: f.problem ?? f.spec,
              eventIcon: f.problem == null ? Icons.extension_outlined : Icons.error_outline,
              error: f.problem != null,
              blocks: f.actions.length,
              onTap: () => _openEvent('More Block · ${f.name}', f.actions, args: moreBlockArgs(f)),
              extraMenu: [('Editar nome e variáveis', () => _editMoreBlock(f))],
              onDelete: () => _deleteMoreBlock(f),
            ),
        ]);
    }
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 420),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    key: const ValueKey('eventRail'),
                    backgroundColor: Colors.transparent,
                    labelType: NavigationRailLabelType.all,
                    minWidth: 72,
                    groupAlignment: -1,
                    selectedIndex: _eventCat,
                    onDestinationSelected: (i) => setState(() => _eventCat = i),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.change_circle_outlined),
                        selectedIcon: Icon(Icons.change_circle),
                        label: Text('Activity'),
                        padding: EdgeInsets.only(bottom: 20),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.view_agenda_outlined),
                        selectedIcon: Icon(Icons.view_agenda),
                        label: Text('View'),
                        padding: EdgeInsets.only(bottom: 20),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.category_outlined),
                        selectedIcon: Icon(Icons.category),
                        label: Text('Componente'),
                        padding: EdgeInsets.only(bottom: 20),
                      ),
                      NavigationRailDestination(icon: Icon(Icons.menu_open), label: Text('Drawer'), padding: EdgeInsets.only(bottom: 20)),
                      NavigationRailDestination(
                        icon: Icon(Icons.extension_outlined),
                        selectedIcon: Icon(Icons.extension),
                        label: Text('More Block'),
                        padding: EdgeInsets.only(bottom: 20),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 88),
                children: [
                  if (_eventCat == 4)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                      child: ElevatedButton(onPressed: _importMoreBlock, child: const Text('Importar da coleção')),
                    ),
                  if (cards.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 120),
                      child: Text(
                        switch (_eventCat) {
                          2 => 'Nenhum evento para mostrar.\nAdicione componentes (Intent, Timer, RequestNetwork…) na aba Componente.',
                          3 =>
                            s.drawer.isEmpty
                                ? 'Nenhum evento para mostrar.\nLigue o Drawer da tela no Gerenciador de telas (menu lateral).'
                                : 'Nenhum evento para mostrar.',
                          4 => 'Nenhum More Block.\nToque em + para criar um bloco seu.',
                          _ => 'Nenhum evento para mostrar.',
                        },
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ...cards,
                ],
              ),
            ),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton(
            key: const ValueKey('addEvent'),
            heroTag: 'addEvent',
            tooltip: _eventCat == 4 ? 'Novo More Block' : 'Adicionar evento',
            onPressed: _addEvent,
            child: const Icon(Icons.add, size: 32),
          ),
        ),
      ],
    );
  }

  Future<void> _openVarEvent(ScreenVar v, VarEvent e) => _openEvent(
    '${v.name} · ${e.label}',
    v.events.putIfAbsent(e.name, () => []),
    args: [for (final a in e.args.entries) '${a.key}:${a.value.$2}'],
  );

  /// "Importar da coleção": abre a coleção de blocos salvos (More Blocks e pedaços) do Sketchware Pro.
  Future<void> _importMoreBlock() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlockCollectionPage(project: p, screen: s),
      ),
    );
    if (mounted) setState(() {});
    _save();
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
                              leading: _screenThumb(x, custom, () => Navigator.pop(ctx, ('edit', x)), () => Navigator.pop(ctx, x)),
                              title: Text('${x.name}.xml'),
                              subtitle: custom ? Text('${x.all.length} componente(s)') : Text('${x.activity}.java'),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Opções',
                                onSelected: (v) => Navigator.pop(ctx, (v, x)),
                                itemBuilder: (_) => [
                                  const PopupMenuItem(value: 'open', child: Text('Abrir e editar')),
                                  if (!custom) const PopupMenuItem(value: 'edit', child: Text('Editar tela (barras, orientação…)')),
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
      case ('edit', AppScreen x):
        if (p.isCustomView(x)) {
          _switchScreen(x);
        } else {
          await _editScreen(x);
        }
      case ('del', AppScreen x):
        await _deleteLayout(x);
      case 'new':
        await _editScreen(null);
      case 'newCustom':
        await _newScreen(custom: true);
    }
  }

  /// Miniatura da tela no seletor (como no Pro): barra de status, Toolbar e um lápis para editar a tela.
  /// Prévia real da tela (como no Sketchware Pro). Tocar nela abre "Editar" da tela; Custom View abre direto.
  Widget _screenThumb(AppScreen x, bool custom, VoidCallback onEdit, VoidCallback onOpen) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      key: ValueKey('screenThumb:${x.name}'),
      borderRadius: BorderRadius.circular(8),
      onTap: custom ? onOpen : onEdit,
      child: SizedBox(
        width: 58,
        height: 96,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 2,
              bottom: 2,
              width: 50,
              child: IgnorePointer(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(width: 112, height: 215, child: PhonePreview(project: p, screen: x)),
                ),
              ),
            ),
            if (!custom)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  key: ValueKey('editScreen:${x.name}'),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
                  child: Icon(Icons.edit, size: 12, color: cs.onPrimaryContainer),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// "Edit main" / "Create new view" do Sketchware Pro.
  Future<void> _editScreen(AppScreen? x) async {
    final r = await Navigator.push<AppScreen>(context, MaterialPageRoute(builder: (_) => ScreenSettingsPage(project: p, screen: x)));
    if (r == null || !mounted) return;
    await _save();
    if (!mounted) return;
    if (x == null) {
      _switchScreen(r);
    } else {
      setState(() {});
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
    final r = await askNewScreen(context, custom: custom);
    final name = r?.title;
    if (name == null || name.isEmpty || !mounted) return;
    final ns = AppIdeas.buildScreen(r!.kind, name: custom ? p.freeLayoutName(name) : newScreenName(p, name, r.type), title: name)..title = ''; // toolbar vazia como no Pro
    if (!custom) applyScreenFeatures(p, ns, r.features);
    if (custom && r.preset != CustomPreset.none) ns.components = r.preset.build();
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
        builder: (_) => ScreenEditor(project: p, screen: other, root: widget.root),
      ),
    );
  }

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  Future<void> _push(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  /// Menu lateral do editor (DesignDrawer do Sketchware Pro), com os gerenciadores do projeto.
  Widget _designDrawer() {
    final cs = Theme.of(context).colorScheme;
    Widget item(IconData icon, String title, String sub, Future<void> Function() onTap, {Key? key}) => SwDrawerItem(
      key: key,
      icon: icon,
      title: title,
      subtitle: sub,
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Text(
        t,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: cs.primary),
      ),
    );
    return Drawer(
      key: const ValueKey('designDrawer'),
      width: 320,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            header('Configuração'),
            item(Icons.category_outlined, 'Gerenciador de bibliotecas', 'AppCompat, Material 3, Firebase, AdMob e Google Maps',
                () => _push(LibraryManagerPage(project: p)), key: const ValueKey('drawerLibraryManager')),
            item(Icons.tune, 'Configurações do app', 'Nome, pacote, versão, cores e tipo de projeto', () async {
              await editAppSettings(context, p, libraries: false);
              if (mounted) setState(() {});
            }),
            item(Icons.devices_outlined, 'Gerenciador de telas', 'Gerenciar várias telas', _screens),
            item(Icons.image_outlined, 'Gerenciador de imagens', 'Importar fotos e ícones', () => _push(ImagesPage(project: p))),
            item(
              Icons.music_note_outlined,
              'Gerenciador de sons',
              'Importar músicas e efeitos sonoros',
              () => _push(SoundsPage(project: p)),
            ),
            item(Icons.font_download_outlined, 'Gerenciador de fontes', 'Importar fontes diferentes', () => _push(FontsPage(project: p))),
            item(Icons.coffee_outlined, 'Gerenciador Java', 'Classes Java e Kotlin', () => _push(JavaFilesPage(project: p))),
            item(Icons.folder_outlined, 'Gerenciador de recursos', 'Arquivos XML de res/ (drawable, anim, menu…)', () => _push(ResFilesPage(project: p)),
                key: const ValueKey('drawerRes')),
            item(Icons.folder_special_outlined, 'Editor de recursos', 'strings, cores e estilos (values/)', () => _push(ResFilesPage(project: p, valuesOnly: true))),
            item(Icons.folder_zip_outlined, 'Gerenciador de assets', 'Arquivos extras do app', () => _push(AssetsPage(project: p))),
            item(Icons.verified_user_outlined, 'Gerenciador de permissões', 'Permissões do app', () => _push(PermissionsPage(project: p))),
            item(Icons.description_outlined, 'AndroidManifest', 'Editar o AndroidManifest', () => _push(ManifestPage(project: p))),
            item(
              Icons.extension_outlined,
              'Blocos personalizados',
              'Meus blocos e os criados pela IA',
              () => _push(MyBlocksPage(project: p)),
            ),
            item(Icons.code, 'Mostrar código-fonte', 'Ver os arquivos Java e XML', () async => showScreenSource(context, p, s)),
            item(Icons.data_object, 'Editor XML direto', 'Editar o layout desta tela em XML', _xmlEditor),
            item(Icons.error_outline, 'Último erro de compilação', 'Ver o erro do último build', () async => _lastError()),
            item(Icons.bookmark_outline, 'Collection Manager', 'Imagens, sons, fontes, widgets, blocos e More Blocks guardados',
                () => _push(CollectionManagerPage(project: p, screen: s)), key: const ValueKey('drawerCollection')),
            header('Criador de Apps IA Prime'),
            item(Icons.auto_fix_high, 'Assistente IA do projeto', 'Arrumar, ajustar, criar blocos, testar', () async => _assistant()),
            item(Icons.auto_awesome, 'Melhorar esta tela com IA', 'A IA refaz só esta tela', () async => _ai()),
            item(Icons.translate, 'Traduzir projeto', 'Textos do app no idioma do seu celular (com IA)', () async => _translate()),
            item(Icons.title, 'Título da tela', 'Nome que aparece na barra do app', () async => _rename()),
            item(Icons.apps_outlined, 'Logo, exportar e backup', 'Ícone do app, exportar para o Sketchware Pro', () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectScreen(project: p)));
              if (mounted) setState(() {});
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = _editorScaffold(context);
    // como o Pro: "voltar" do celular primeiro desmarca a peça selecionada (o painel de baixo some);
    // só com nada selecionado ele sai da tela
    if (!widget.root) {
      return PopScope(
        canPop: _selected == null,
        onPopInvokedWithResult: (did, _) {
          if (!did) setState(() => _selected = null);
        },
        child: scaffold,
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (_scaffoldKey.currentState?.isEndDrawerOpen ?? false) {
          _scaffoldKey.currentState!.closeEndDrawer();
          return;
        }
        if (_selected != null) {
          setState(() => _selected = null);
          return;
        }
        if (await confirmLeaveProject(context, p) && context.mounted) Navigator.pop(context);
      },
      child: scaffold,
    );
  }

  Widget _editorScaffold(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: _designDrawer(),
      appBar: AppBar(
        titleSpacing: 0,
        // como no Sketchware Pro: nome do app e, embaixo, o número do projeto
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(p.name, style: const TextStyle(fontSize: 20), overflow: TextOverflow.ellipsis),
            if (p.number > 0 || p.isCustomView(s))
              Text(
                [if (p.number > 0) '${p.number}', if (p.isCustomView(s)) 'Custom View'].join(' · '),
                style: TextStyle(fontSize: 13, color: cs.secondary),
              ),
          ],
        ),
        actions: [
          if (_aiBusy)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          SaveAction(project: p),
          IconButton(
            key: const ValueKey('openDesignDrawer'),
            tooltip: 'Menu do projeto',
            icon: const Icon(Icons.more_vert),
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(49),
          child: Column(
            children: [
              TabBar(
                controller: _tabs,
                dividerHeight: 0,
                tabs: const [
                  Tab(text: 'View'),
                  Tab(text: 'Evento'),
                  Tab(text: 'Componente'),
                ],
              ),
              Divider(height: 1, color: cs.surfaceContainerHighest),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 1, color: cs.surfaceContainerHighest),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              color: cs.surfaceContainer,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(
                    child: Card(
                      margin: const EdgeInsets.only(right: 8),
                      color: cs.surfaceContainerLowest,
                      elevation: 0,
                      child: InkWell(
                        key: const ValueKey('fileName'),
                        onTap: _screens,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              const SizedBox(width: 4),
                              Icon(Icons.stay_current_portrait, size: 20, color: cs.onSurfaceVariant),
                              const SizedBox(width: 16),
                              Expanded(child: Text('${s.name}.xml', overflow: TextOverflow.ellipsis)),
                              Icon(Icons.arrow_drop_down, size: 20, color: cs.onSurfaceVariant),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.horizontal(left: Radius.circular(22), right: Radius.circular(4)),
                      ),
                    ),
                    onPressed: () async {
                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p)));
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Executar'),
                  ),
                  const SizedBox(width: 2),
                  MenuAnchor(
                    alignmentOffset: const Offset(-200, 0),
                    menuChildren: [
                      MenuItemButton(
                        leadingIcon: const Icon(Icons.settings_outlined),
                        onPressed: () async {
                          await editAppSettings(context, p, libraries: false);
                          if (mounted) setState(() {});
                        },
                        child: const Text('Configurações de build'),
                      ),
                      MenuItemButton(
                        leadingIcon: const Icon(Icons.error_outline),
                        onPressed: _lastError,
                        child: const Text('Mostrar último erro de compilação'),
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
                        minimumSize: const Size(44, 44),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.horizontal(left: Radius.circular(4), right: Radius.circular(22)),
                        ),
                      ),
                      tooltip: 'Mais opções de build',
                      icon: Icon(ctl.isOpen ? Icons.expand_less : Icons.expand_more),
                      onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ],
        ),
      ),
      // arrastar a tela para o lado troca entre View, Evento e Componente (ViewPager do Sketchware Pro);
      // na paleta, arrastar para o lado pega o widget.
      // IA flutuante (mod menu): arrasta para qualquer canto, escreve ou fala o pedido
      body: AiFloating(
        onRequest: (t) => _assistant(request: t),
        onOpenFull: () => _assistant(),
        child: TabBarView(
          controller: _tabs,
          children: [
            _viewTab(),
            _eventsTab(),
            SwComponentsTab(screen: s, onChanged: _save, onOpenEvent: _openVarEvent),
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
  bool _side = false; // painel "Minha coleção" à direita (o 🔖 do LogicEditor do Pro)
  bool _sideDrag = false;
  int _sideIndex = -1; // item da coleção sendo arrastado do painel
  bool _palette = true; // como no Sketchware Pro: em pé a paleta fica embaixo, deitado à direita
  final _listKey = GlobalKey<ActionListEditorState>();
  final _drag = BlockDragController();
  final _canvasKey = GlobalKey();
  /// Largura máxima de uma linha de blocos na área (dá para arrastar a área para o lado, como no Pro).
  static const _lineMax = 4000.0;

  /// Zoom inicial menor, para caber mais blocos na tela como no Sketchware Pro (pinça para aumentar).
  final _tc = TransformationController(Matrix4.diagonal3Values(0.85, 0.85, 1));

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
        // como no Sketchware Pro: título pequeno (a tela) e o evento embaixo
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.screen.activity, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
          Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
        actions: [
          SaveAction(project: widget.project),
          IconButton(tooltip: 'Ver código dos blocos', icon: const Icon(Icons.code), onPressed: _code),
          IconButton(tooltip: 'Desfazer', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : () => _restore(_undo, _redo)),
          IconButton(tooltip: 'Refazer', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : () => _restore(_redo, _undo)),
          IconButton(
            key: const ValueKey('sideCollection'),
            tooltip: 'Minha coleção de blocos',
            icon: Icon(_side ? Icons.bookmark : Icons.bookmark_border),
            onPressed: () => setState(() => _side = !_side),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('blocksMenu'),
            tooltip: 'Mais',
            onSelected: (v) => v == 'add' ? _listKey.currentState?.add() : _listKey.currentState?.generateAi(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'add', child: ListTile(leading: Icon(Icons.add), title: Text('Adicionar ação ou bloco'))),
              PopupMenuItem(value: 'ai', child: ListTile(leading: Icon(Icons.auto_awesome), title: Text('Gerar blocos com IA'))),
            ],
          ),
        ],
      ),
      body: BlockDragScope(
        controller: _drag,
        child: LayoutBuilder(
          builder: (ctx, box) {
            // como no LogicEditor do Sketchware Pro: em pé a paleta fica embaixo (240 dp, largura toda);
            // deitado fica à direita (320 dp, altura toda). O botão abre e fecha.
            final portrait = box.maxHeight >= box.maxWidth;
            final palette = Material(
              elevation: 16,
              color: Theme.of(ctx).colorScheme.surfaceContainer,
              child: BlockPalette(
                screen: widget.screen,
                project: widget.project,
                args: _args,
                docked: true,
                side: true,
                onPick: (b) => addPicked(context, widget.project, widget.screen, widget.actions, b, _changed, args: _args),
                onEditCollection: _collection,
                onVarsChanged: _changed,
              ),
            );
            final fab = FloatingActionButton.small(
              key: const ValueKey('paletteFab'),
              heroTag: 'blocksPalette',
              tooltip: _palette ? 'Fechar blocos' : 'Blocos',
              onPressed: () => setState(() => _palette = !_palette),
              child: Icon(_palette ? (portrait ? Icons.expand_more : Icons.chevron_right) : Icons.extension),
            );
            final canvas = Stack(children: [_canvas(), Positioned(right: 12, bottom: 12, child: fab)]);
            final body = Column(
              children: [
                Expanded(
                  child: portrait
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: canvas),
                            if (_palette) SizedBox(height: 240.0.clamp(0.0, box.maxHeight * 0.5), child: palette),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: canvas),
                            if (_palette) SizedBox(width: 320.0.clamp(0.0, box.maxWidth * 0.6), child: palette),
                          ],
                        ),
                ),
              ],
            );
            // ao arrastar uma peça, desce o menu de cima do Sketchware Pro: Excluir, Duplicar, Coleção, Detalhe
            return Stack(children: [
              Positioned.fill(child: body),
              if (_side) Positioned(right: 0, top: 0, bottom: 0, width: 120, child: _sidePanel()),
              // arrastando da coleção: como no Pro, em cima aparece Excluir (tira da coleção) e Detalhe
              if (_sideDrag) Positioned(left: 0, right: 0, top: 0, child: _collectionMenu()),
              if (_drag.active != null || _drag.reporter != null) Positioned(left: 0, right: 0, top: 0, child: _topMenu()),
            ]);
          },
        ),
      ),
    );
  }

  Widget _collectionMenu() {
    Widget target(String key, IconData icon, String label, void Function() onDrop) => Expanded(
      child: DragTarget<Block>(
        key: ValueKey('collectionMenu:$key'),
        onWillAcceptWithDetails: (_) => true,
        onAcceptWithDetails: (_) => onDrop(),
        builder: (ctx, cand, _) {
          final on = cand.isNotEmpty;
          final cs = Theme.of(ctx).colorScheme;
          final del = key == 'delete';
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 64,
            color: on ? (del ? Colors.red.shade700 : cs.primary) : cs.surfaceContainerHighest,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: on ? Colors.white : (del ? Colors.red.shade400 : cs.onSurfaceVariant)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 12, color: on ? Colors.white : cs.onSurfaceVariant)),
            ]),
          );
        },
      ),
    );
    final i = _sideIndex;
    return Material(
      elevation: 6,
      child: Row(children: [
        target('delete', Icons.delete_outline, 'Excluir da coleção', () async {
          final name = i >= 0 && i < Storage.instance.collection.length ? '${Storage.instance.collection[i]['name'] ?? ''}' : '';
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Excluir da coleção?'),
              content: Text('"$name" sai da Minha coleção (de todos os projetos). Os blocos já colocados ficam.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
              ],
            ),
          );
          if (ok == true && i >= 0) await Storage.instance.removeFromCollection(i);
          if (mounted) setState(() {});
        }),
        target('detail', Icons.info_outline, 'Detalhe', () {
          final items = Storage.instance.collectionActions(i);
          final code = CodeGen.actionsJava(widget.project, widget.screen, items, args: _args, inItem: widget.inItem).trimRight();
          final name = i >= 0 && i < Storage.instance.collection.length ? '${Storage.instance.collection[i]['name'] ?? ''}' : 'Coleção';
          showSourceCode(context, name, {'java': code.isEmpty ? '// vazio' : code});
        }),
      ]),
    );
  }

  /// Painel "Minha coleção" do LogicEditor do Pro: Configurações em cima e os blocos guardados embaixo;
  /// segure e arraste um deles para a área. Ao soltar, o painel fecha.
  Widget _sidePanel() {
    final cs = Theme.of(context).colorScheme;
    final coll = Storage.instance.collection;
    return IgnorePointer(
      ignoring: _sideDrag,
      child: Opacity(
        opacity: _sideDrag ? 0 : 1,
        child: Material(
          key: const ValueKey('sidePanel'),
          elevation: 12,
          color: cs.surfaceContainer,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Material(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    setState(() => _side = false);
                    await _collection();
                    if (mounted) setState(() {});
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Column(children: [Icon(Icons.settings_outlined, size: 20), SizedBox(height: 2), Text('Configurações', style: TextStyle(fontSize: 11))]),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Text('Minha coleção', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
            Expanded(
              child: coll.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('Vazia. Arraste blocos até "Coleção" no topo para guardar.', style: TextStyle(fontSize: 11)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 24),
                      itemCount: coll.length,
                      itemBuilder: (_, i) {
                        final b = collectionGroup(i);
                        final view = SizedBox(
                          width: 108,
                          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: CollectionPreview(block: b)),
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: LongPressDraggable<Block>(
                            key: ValueKey('sideItem:$i'),
                            delay: proHoldDelay,
                            hapticFeedbackOnStart: false,
                            data: b,
                            dragAnchorStrategy: pointerDragAnchorStrategy,
                            onDragStarted: () {
                              Storage.instance.grab();
                              setState(() {
                                _sideDrag = true;
                                _sideIndex = i;
                              });
                            },
                            onDragEnd: (_) {
                              if (mounted) setState(() => _sideDrag = _side = false);
                            },
                            feedback: Material(
                              color: Colors.transparent,
                              child: Opacity(opacity: 0.85, child: Transform.translate(offset: const Offset(-20, -20), child: CollectionPreview(block: b))),
                            ),
                            child: view,
                          ),
                        );
                      },
                    ),
            ),
          ]),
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
                // como no Sketchware Pro: cada bloco numa linha só (antes quebrava em 420 e virava várias linhas)
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _lineMax),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.inItem)
                        const Text('Use {item} nas ações fáceis, ou o argumento "position" nos blocos.', style: TextStyle(fontSize: 12)),
                      ActionListEditor(
                        key: _listKey,
                        project: widget.project,
                        screen: widget.screen,
                        actions: widget.actions,
                        inItem: widget.inItem,
                        args: widget.args,
                        eventName: widget.title,
                        onChanged: _changed,
                        clean: true,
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
                    constraints: const BoxConstraints(maxWidth: _lineMax),
                    child: ActionListEditor(
                      project: widget.project,
                      screen: widget.screen,
                      actions: l.actions,
                      inItem: widget.inItem,
                      args: widget.args,
                      loose: true,
                      clean: true,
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
  /// Menu de cima do LogicEditor do Sketchware Pro (LogicTopMenu): solte a peça num dos quatro.
  Widget _topMenu() {
    Widget target(String key, IconData icon, String label, {required bool reporterToo, required void Function(Object) onDrop}) =>
        Expanded(
          child: DragTarget<Object>(
            key: ValueKey('topMenu:$key'),
            onWillAcceptWithDetails: (d) => d.data is StackDrag || (reporterToo && d.data is ReporterDrag),
            onAcceptWithDetails: (d) => onDrop(d.data),
            builder: (ctx, cand, _) {
              final on = cand.isNotEmpty;
              final cs = Theme.of(ctx).colorScheme;
              final del = key == 'delete';
              return AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: 64,
                // cores do Pro ao passar por cima: Excluir vermelho, Duplicar verde-água, o resto azul
                color: on ? (del ? Colors.red.shade700 : (key == 'copy' ? Colors.teal.shade600 : cs.primary)) : cs.surfaceContainerHighest,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: on ? Colors.white : (del ? Colors.red.shade400 : cs.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text(label, style: TextStyle(fontSize: 12, color: on ? Colors.white : cs.onSurfaceVariant)),
                ]),
              );
            },
          ),
        );

    return Material(
      elevation: 6,
      child: Row(children: [
        target('delete', Icons.delete_outline, 'Excluir', reporterToo: true, onDrop: (d) {
          if (d case final ReporterDrag r) {
            // peça de valor tirada de um campo: o campo volta a ficar vazio
            _drag.end();
            r.take();
          } else if (d case final StackDrag x) {
            _drag.end();
            x.from.removeRange(x.index, x.from.length);
          }
          Storage.instance.tick();
          _changed();
        }),
        target('copy', Icons.content_copy, 'Duplicar', reporterToo: true, onDrop: (d) {
          // como o Pro: a cópia aparece ao lado da original (um pouco para a direita e para baixo);
          // peça de valor também duplica (vira uma peça solta)
          final List<AppAction> copy;
          LooseStack? own;
          if (d case final ReporterDrag r) {
            final b = r.block;
            _drag.end();
            if (b == null) return;
            copy = [AppAction.ofBlock(b.copy())];
          } else {
            final x = d as StackDrag;
            _drag.end();
            copy = [for (final a in x.items) a.copy()];
            own = _loose.where((l) => identical(l.actions, x.from)).firstOrNull;
          }
          final at = own != null ? Offset(own.x + 24, own.y + 24) : _tc.toScene(const Offset(32, 80));
          _loose.add(LooseStack(x: at.dx.clamp(0, 20000).toDouble(), y: at.dy.clamp(0, 20000).toDouble(), actions: copy));
          Storage.instance.tick();
          _changed();
        }),
        target('collection', Icons.bookmark_outline, 'Coleção', reporterToo: true, onDrop: (d) async {
          final List<AppAction> items;
          if (d case final ReporterDrag r) {
            final b = r.block;
            items = b == null ? [] : [AppAction.ofBlock(b.copy())];
          } else {
            items = [for (final a in (d as StackDrag).items) a.copy()];
          }
          _drag.end();
          setState(() {});
          if (items.isEmpty) return;
          final name = await askCollectionName(context);
          if (name == null) return;
          await Storage.instance.addToCollection(name, items);
        }),
        target('detail', Icons.extension_outlined, 'Detalhe', reporterToo: false, onDrop: (d) {
          final items = (d as StackDrag).items;
          _drag.end();
          setState(() {});
          final code = CodeGen.actionsJava(widget.project, widget.screen, items, args: _args, inItem: widget.inItem).trimRight();
          final lines = code.split('\n');
          final ind = lines.where((l) => l.trim().isNotEmpty).map((l) => l.length - l.trimLeft().length).fold<int>(999, (m, v) => v < m ? v : m);
          showSourceCode(context, items.first.block?.def?.spec ?? widget.title, {
            'java': [for (final l in lines) l.length >= ind ? l.substring(ind) : l.trimLeft()].join('\n'),
          });
        }),
      ]),
    );
  }
}

