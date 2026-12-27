import 'package:material_ui/material_ui.dart';

import '../services/draw_pad_lite.dart';
import '../services/theme_palette.dart';
import 'look_button.dart';
import '../models/app_project.dart';
import '../services/codegen.dart';
import '../models/widget_collection.dart';
import 'images_page.dart';
import 'motion_view.dart';
import '../services/storage.dart';

IconData compIcon(CompType t) => switch (t) {
  CompType.text => Icons.text_fields,
  CompType.button => Icons.smart_button,
  CompType.input => Icons.input,
  CompType.checkbox => Icons.check_box_outlined,
  CompType.toggle => Icons.toggle_on_outlined,
  CompType.list => Icons.list,
  CompType.web => Icons.public,
  CompType.divider => Icons.horizontal_rule,
  CompType.space => Icons.space_bar,
  CompType.linearH => Icons.view_column_outlined,
  CompType.linearV => Icons.view_agenda_outlined,
  CompType.scrollV => Icons.swap_vert,
  CompType.scrollH => Icons.swap_horiz,
  CompType.image => Icons.image_outlined,
  CompType.progress => Icons.linear_scale,
  CompType.seek => Icons.tune,
  CompType.spinner => Icons.arrow_drop_down_circle_outlined,
  CompType.radio => Icons.radio_button_checked,
  CompType.radioGroup => Icons.radio_button_checked_outlined,
  CompType.card => Icons.crop_square,
  CompType.grid => Icons.grid_view,
  CompType.rating => Icons.star_border,
  CompType.relative => Icons.picture_in_picture_alt_outlined,
  CompType.autoComplete => Icons.manage_search,
  CompType.multiAutoComplete => Icons.playlist_add,
  CompType.materialButton => Icons.smart_button_outlined,
  CompType.circleImage => Icons.account_circle_outlined,
  CompType.search => Icons.search,
  CompType.video => Icons.movie_outlined,
  CompType.analogClock => Icons.access_time,
  CompType.digitalClock => Icons.timer_outlined,
  CompType.timePicker => Icons.schedule,
  CompType.datePicker => Icons.date_range,
  CompType.calendarView => Icons.calendar_month,
  CompType.textInput => Icons.edit_note,
  CompType.tabLayout => Icons.tab_outlined,
  CompType.bottomNav => Icons.space_dashboard_outlined,
  CompType.swipeRefresh => Icons.refresh,
  CompType.recycler => Icons.view_list_outlined,
  CompType.viewPager => Icons.view_carousel_outlined,
  CompType.include => Icons.copy_all_outlined,
  CompType.cardView => Icons.crop_square,
  CompType.collapsingToolbar => Icons.unfold_less,
  CompType.lottie => Icons.animation,
  CompType.patternLock => Icons.pattern,
  CompType.waveSideBar => Icons.sort_by_alpha,
  CompType.drawPad => Icons.draw_outlined,
  CompType.codeView => Icons.code,
  CompType.otp => Icons.pin_outlined,
  CompType.adView => Icons.ad_units_outlined,
  CompType.mapView => Icons.map_outlined,
  CompType.signIn => Icons.login,
  CompType.youtube => Icons.smart_display_outlined,
};

/// Tamanhos de quando a peça sai da paleta (como no Sketchware Pro): largura toda / altura toda.
const proMatchWidth = {
  CompType.linearH, CompType.scrollH, CompType.radioGroup, CompType.relative, CompType.list, CompType.grid, CompType.progress,
  CompType.seek, CompType.spinner, CompType.search, CompType.web, CompType.calendarView, CompType.timePicker,
  CompType.datePicker, CompType.cardView, CompType.collapsingToolbar, CompType.lottie, CompType.patternLock,
  CompType.waveSideBar, CompType.drawPad, CompType.codeView, CompType.mapView, CompType.youtube,
};
const proFullHeight = {CompType.linearV, CompType.scrollV, CompType.web, CompType.calendarView};

/// Etiqueta que segue o dedo enquanto arrasta.
Widget dragChip(BuildContext context, IconData icon, String label) {
  final cs = Theme.of(context).colorScheme;
  return Transform.translate(
    offset: const Offset(-24, -44),
    child: Material(
      elevation: 6,
      color: cs.primary,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: cs.onPrimary),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: cs.onPrimary, fontSize: 14)),
          ],
        ),
      ),
    ),
  );
}

/// Desenha a tela como ela vai ficar no Android (aproximado).
/// Com [onMove]/[onDropNew], dá para segurar e arrastar os componentes na própria tela,
/// colocar dentro de Linear/Scroll e soltar componentes novos (dado [CompType]).
class PhonePreview extends StatefulWidget {
  /// Largura (dp) da tela desenhada no editor: a do aparelho, como no Sketchware Pro (360 se não souber).
  static double virtualWidth(double? device, double available) =>
      device == null || !device.isFinite || device <= 0 ? 360 : device.clamp(320.0, 1000.0);




  const PhonePreview({
    super.key,
    required this.project,
    required this.screen,
    this.selected,
    this.onTap,
    this.onMove,
    this.onDropNew,
    this.onDropTemplate,
    this.onDragging,
    this.dragGen = 0,
    this.frame = true,
  });
  final AppProject project;

  /// Com moldura de celular (prévias pequenas) ou a tela "chapada" ocupando a área, como no editor do Sketchware Pro.
  final bool frame;
  final AppScreen screen;
  final String? selected;
  final void Function(AppComponent c)? onTap;

  /// Mover [c] para a lista [into] (da tela ou de um layout), antes da posição [index].
  final void Function(AppComponent c, List<AppComponent> into, int index)? onMove;

  /// Um componente novo foi solto em [into] na posição [index].
  final void Function(CompType type, List<AppComponent> into, int index)? onDropNew;

  /// Widget da coleção solto na tela.
  final void Function(WidgetTemplate t, List<AppComponent> into, int index)? onDropTemplate;

  /// Avisa quando começa/termina de arrastar um componente da tela.
  final ValueChanged<bool>? onDragging;

  /// Muda a cada vez que o dedo solta (no editor): a sombra de "soltar aqui" é apagada.
  final int dragGen;

  @override
  State<PhonePreview> createState() => _PhonePreviewState();
}

class _PhonePreviewState extends State<PhonePreview> {
  List<AppComponent>? _hoverList; // onde a linha de "soltar aqui" aparece
  int? _hoverAt;
  Object? _dragging; // o que está sendo arrastado (a sombra tem o formato dele)
  final _keys = <AppComponent, GlobalKey>{};

  AppProject get project => widget.project;
  AppScreen get screen => widget.screen;
  String? get selected => widget.selected;
  bool get _editable => _inInclude == 0 && (widget.onMove != null || widget.onDropNew != null);

  /// Desenhando o conteúdo de um include (só para ver: não dá para soltar nem selecionar lá dentro).
  int _inInclude = 0;

  late Color _fg, _primary;
  late bool _dark;

  @override
  void didUpdateWidget(covariant PhonePreview old) {
    super.didUpdateWidget(old);
    if (old.dragGen != widget.dragGen) {
      _hoverList = null;
      _hoverAt = null;
      _dragging = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    _dark = project.darkTheme;
    // fundo da tela (ex.: app escuro vindo do Sketchware, onde o fundo era do linear1)
    final bg = screen.background != 0
        ? Color(screen.background)
        : project.material3 && project.themePalette
        ? Color(ThemePalette.roles(project, dark: _dark)['android:colorBackground']!)
        : (_dark ? const Color(0xFF121212) : Colors.white);
    _fg = _dark ? Colors.white : const Color(0xFF1C1B1F);
    _primary = Color(project.color);
    final free = project.freeLayout;
    final fills = (!free && screen.components.any((c) => _fill(c) || c.type == CompType.scrollV || CodeGen.pageWithFill(c))) ||
        screen.components.any(_fullHeight);
    final top = screen.components;
    final children = [
      for (var i = 0; i < top.length; i++)
        _target(top, i,
            expand: fills && (_fill(top[i]) || top[i].type == CompType.scrollV || _fullHeight(top[i]) || top[i].weight > 0)),
      if (_editable) _endTarget(top, false),
    ];
    final cv = project.isCustomView(screen);
    final showStatus = !cv && screen.statusBar, showBar = !cv && screen.toolbar;
    Widget body(double h, [double vw = 360]) => SizedBox(
      width: vw,
      height: h,
      child: Material(
        color: bg,
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: _fg, fontSize: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showStatus) Container(height: 24, color: Color.lerp(_primary, Colors.black, 0.2)),
              if (showBar)
                Container(
                  height: 56,
                  color: _dark ? const Color(0xFF212121) : _primary,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  // como o ViewEditor do Pro: sem título próprio a barra mostra só "Toolbar"
                  child: Text(
                    // projetos antigos guardavam o nome do app como título: também vira "Toolbar"
                    screen.title.isEmpty || screen.title == project.name ? 'Toolbar' : screen.title,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: LayoutBuilder(builder: (_, box) {
                        if (box.maxHeight.isFinite) _areaH = box.maxHeight;
                        return const SizedBox.shrink();
                      }),
                    ),
                    Positioned.fill(
                      // espaço vazio da tela também recebe (solta no fim), como no Sketchware Pro; os alvos de dentro têm prioridade
                      child: DragTarget<Object>(
                        key: const ValueKey('screenDrop'),
                        onWillAcceptWithDetails: (d) => _editable && _accepts(d.data, top),
                        onMove: (d) {
                          _dragging = d.data;
                          _hover(top, top.length);
                        },
                        onAcceptWithDetails: (d) => _drop(d.data, top, top.length),
                        builder: (_, _, _) => fills
                            ? Padding(
                                padding: _rootPadding,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                              )
                            : SingleChildScrollView(
                                padding: _rootPadding,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                              ),
                      ),
                    ),
                    if (screen.fab)
                      Positioned(
                        right: 16,
                        bottom: 16,
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: _primary,
                            shape: BoxShape.circle,
                            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 3))],
                          ),
                          child: const Icon(Icons.add, color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!widget.frame) {
      // como o ViewPane do Sketchware Pro: a tela ocupa a área toda, sem moldura
      return LayoutBuilder(
        builder: (ctx, box) {
          final w = box.maxWidth.isFinite ? box.maxWidth : 360.0;
          final h = box.maxHeight.isFinite ? box.maxHeight : 680.0;
          // como o ViewEditor do Pro: a tela tem a largura do aparelho (em dp) e é encolhida para caber;
          // antes era sempre 360 dp, e num aparelho mais largo tudo parecia com zoom
          final vw = PhonePreview.virtualWidth(MediaQuery.maybeSizeOf(ctx)?.width, w);
          final scale = w / vw, bh = (vw * h / w).clamp(300.0, 2400.0);
          // Transform (e não FittedBox): o toque cai sempre no widget que aparece embaixo do dedo
          return SizedBox(
            width: w,
            height: h,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: vw,
                maxWidth: vw,
                minHeight: bh,
                maxHeight: bh,
                child: Transform.scale(scale: scale, alignment: Alignment.topLeft, child: body(bh, vw)),
              ),
            ),
          );
        },
      );
    }
    return AspectRatio(
      aspectRatio: 9 / 17,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 4))],
        ),
        padding: const EdgeInsets.all(6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: FittedBox(fit: BoxFit.contain, alignment: Alignment.topCenter, child: body(680)),
        ),
      ),
    );
  }

  /// [c] contém a lista [l] (ele mesmo ou um layout de dentro)?
  static bool _owns(AppComponent c, List<AppComponent> l) {
    if (identical(c.children, l)) return true;
    return c.children.any((x) => _owns(x, l));
  }

  bool _accepts(Object? d, List<AppComponent> into) {
    if (d is CompType) return widget.onDropNew != null;
    if (d is WidgetTemplate) return widget.onDropTemplate != null;
    if (d is AppComponent) return widget.onMove != null && !_owns(d, into);
    return false;
  }

  void _drop(Object data, List<AppComponent> into, int at) {
    Storage.instance.tick();
    setState(() {
      _hoverList = null;
      _hoverAt = null;
    });
    if (data is AppComponent) {
      widget.onMove?.call(data, into, at);
    } else if (data is WidgetTemplate) {
      widget.onDropTemplate?.call(data, into, at);
    } else if (data is CompType) {
      widget.onDropNew?.call(data, into, at);
    }
  }

  void _hover(List<AppComponent>? l, int? at) {
    if (l == null) _dragging = null;
    if (identical(l, _hoverList) && at == _hoverAt) return;
    setState(() {
      _hoverList = l;
      _hoverAt = at;
    });
  }

  bool _isHover(List<AppComponent> l, int at) => identical(_hoverList, l) && _hoverAt == at;

  /// Onde a peça vai entrar: caixa cinza, como o "highlight" do ViewPane do Sketchware Pro.
  static const _hl = Color(0xFFDADADA); // cor do highlight.9.png do Pro

  (AppComponent, Size)? _grabbed;

  void _grab(AppComponent c) {
    _grabbed = null;
    final box = _keys[c]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height <= 0 || c.type == CompType.circleImage) return;
    var w = box.size.width;
    // numa coluna o alvo ocupa a largura toda; a sombra de um botão é do tamanho do botão
    if (c.width.trim() != 'match' && const {CompType.text, CompType.button, CompType.materialButton, CompType.checkbox, CompType.radio, CompType.toggle}.contains(c.type)) {
      final own = box.getMaxIntrinsicWidth(double.infinity);
      if (own > 0 && own < w) w = own;
    }
    _grabbed = (c, Size(w, box.size.height.clamp(16, 240).toDouble()));
  }

  /// Formato da sombra de "soltar aqui": o da peça arrastada, como o highlight do ViewEditor do Pro
  /// (peça da tela = o tamanho dela; Linear(H) = largura toda; Linear(V) = alta e estreita; o resto 50x30).
  Size dropSize() {
    final d = _dragging;
    if (d is AppComponent && d.type == CompType.circleImage) {
      final sz = d.height > 0 ? d.height : 80.0;
      return Size(sz, sz);
    }
    if (d is AppComponent) {
      // medida de quando a peça foi pega: durante o arraste o alvo dela inclui a própria sombra, que crescia sem parar
      if (identical(_grabbed?.$1, d)) return _grabbed!.$2;
      final box = _keys[d]?.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && box.size.height > 0) return Size(box.size.width, box.size.height.clamp(16, 240).toDouble());
    }
    var width = '';
    var height = 0.0;
    if (d is CompType) {
      width = proMatchWidth.contains(d) ? 'match' : 'wrap';
      height = proFullHeight.contains(d) ? -1 : 0;
    } else if (d is WidgetTemplate) {
      width = '${d.json['width'] ?? ''}';
      height = (d.json['height'] as num?)?.toDouble() ?? 0;
    } else if (d is AppComponent) {
      width = d.width;
      height = d.height;
    }
    final w = width.trim() == 'match' ? double.infinity : (double.tryParse(width.trim()) ?? 50);
    final h = height == -1 ? double.infinity : (height > 0 ? height.clamp(16, 240).toDouble() : 30.0);
    return Size(w, h);
  }

  /// Altura da área da tela (embaixo da barra), para a sombra "match_parent".
  double _areaH = 600;

  EdgeInsets get _rootPadding {
    if (!project.freeLayout) return const EdgeInsets.all(16);
    final r = screen.rootPadding;
    return r == null ? EdgeInsets.zero : EdgeInsets.fromLTRB(r[0].toDouble(), r[1].toDouble(), r[2].toDouble(), r[3].toDouble());
  }

  /// Linear(V)/Scroll(V) do Pro: o highlight tem altura MATCH_PARENT. Na tela, ocupa o que sobra até o fim;
  /// numa linha, a altura da linha; dentro de outro layout, a altura dele (mínimo 120).
  double _fullShadowHeight(List<AppComponent> list, bool horizontal) {
    double h(AppComponent c) {
      final b = _keys[c]?.currentContext?.findRenderObject() as RenderBox?;
      return b != null && b.hasSize ? b.size.height : 0;
    }
    if (horizontal) {
      final tallest = list.fold<double>(0, (m, c) => h(c) > m ? h(c) : m);
      return tallest < 30 ? 30 : tallest;
    }
    if (identical(list, screen.components)) {
      final used = list.fold<double>(0, (m, c) => m + h(c));
      final pad = _rootPadding.vertical;
      final rest = _areaH - pad - used;
      return rest < 120 ? 120 : rest;
    }
    AppComponent? parent;
    void find(List<AppComponent> l) {
      for (final c in l) {
        if (identical(c.children, list)) parent = c;
        if (parent == null) find(c.children);
      }
    }
    find(screen.components);
    final ph = parent == null ? 0.0 : h(parent!);
    final used = list.fold<double>(0, (m, c) => m + h(c));
    final rest = ph - used;
    return rest < 120 ? 120 : rest;
  }

  Widget _line(bool horizontal, List<AppComponent> list) {
    final s = dropSize();
    final box = Container(
      key: const ValueKey('dropShadow'),
      width: s.width.isFinite ? s.width : (horizontal ? 120 : null),
      height: s.height.isFinite ? s.height : _fullShadowHeight(list, horizontal),
      decoration: const BoxDecoration(
        color: _hl,
        boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 3, offset: Offset(1, 1))],
      ),
    );
    return horizontal || !s.width.isFinite ? box : Align(alignment: Alignment.centerLeft, child: box);
  }

  /// Componente [i] da lista [list]: alvo (metade de cima/esquerda = antes, de baixo/direita = depois).
  Widget _target(List<AppComponent> list, int i, {bool horizontal = false, bool expand = false}) {
    final c = list[i];
    final child = _comp(c, horizontal, filled: expand);
    if (!_editable) {
      // dentro de um Linear (H): igual ao modo de edição. Sem isso, um Card/Linear (V) dentro da linha
      // recebia largura infinita e a prévia quebrava (achado ao montar o "Painel" das Ideias de app).
      if (horizontal) return _rowChild(c, child);
      return expand ? Expanded(child: child) : child;
    }
    final key = _keys.putIfAbsent(c, GlobalKey.new);
    final draggable = widget.onMove == null
        ? child
        : LongPressDraggable<Object>(
            data: c,
            delay: proHoldDelay, // antes: 500 ms (padrão do Flutter); no Pro é metade do long press
            hapticFeedbackOnStart: false,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: dragChip(context, compIcon(c.type), c.id),
            childWhenDragging: Opacity(opacity: 0.3, child: child),
            onDragStarted: () {
              _grab(c);
              Storage.instance.grab(); // vibra ao segurar (como no Pro)
              widget.onDragging?.call(true);
            },
            onDragEnd: (_) {
              widget.onDragging?.call(false);
              if (mounted) _hover(null, null);
            },
            child: child,
          );
    final t = DragTarget<Object>(
      key: key,
      onWillAcceptWithDetails: (d) => _accepts(d.data, list),
      onMove: (d) {
        if (!_accepts(d.data, list)) return;
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        if (box == null) return;
        final pos = box.globalToLocal(d.offset);
        _dragging = d.data;
        final before = horizontal ? pos.dx < box.size.width / 2 : pos.dy < box.size.height / 2;
        _hover(list, before ? i : i + 1);
      },
      onLeave: (_) {
        if (identical(_hoverList, list)) _hover(null, null);
      },
      onAcceptWithDetails: (d) => _drop(d.data, list, identical(_hoverList, list) ? _hoverAt ?? i : i),
      builder: (context, cand, rej) {
        final parts = <Widget>[
          if (_isHover(list, i) && cand.isNotEmpty) _line(horizontal, list),
          if (horizontal) Flexible(fit: FlexFit.loose, child: draggable) else if (expand) Expanded(child: draggable) else draggable,
          if (_isHover(list, i + 1) && cand.isNotEmpty) _line(horizontal, list),
        ];
        return horizontal
            ? Row(mainAxisSize: MainAxisSize.min, children: parts)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                children: parts,
              );
      },
    );
    if (horizontal) return _rowChild(c, t);
    return expand ? Expanded(child: t) : t;
  }

  /// Fim da lista da tela: sem texto nem borda (como no Sketchware Pro). Só mostra a caixa cinza quando a peça vai para o fim;
  /// quem recebe é o espaço vazio da tela (screenDrop).
  Widget _endTarget(List<AppComponent> list, bool horizontal) => _isHover(list, list.length) ? _line(horizontal, list) : const SizedBox.shrink();

  /// O layout inteiro recebe a peça (entra no fim dele); os componentes de dentro têm prioridade e decidem antes/depois.
  Widget _layoutTarget(AppComponent c, Widget child) {
    if (!_editable) return child;
    final list = c.children;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) => _accepts(d.data, list),
      onMove: (d) {
        _dragging = d.data;
        if (!identical(_hoverList, list) || (_hoverAt ?? -1) > list.length) _hover(list, list.length);
      },
      onLeave: (_) {
        if (identical(_hoverList, list)) _hover(null, null);
      },
      onAcceptWithDetails: (d) => _drop(d.data, list, identical(_hoverList, list) ? (_hoverAt ?? list.length) : list.length),
      builder: (_, _, _) => child,
    );
  }

  static EdgeInsets _pads(AppComponent c) {
    final p = c.pads;
    return EdgeInsets.fromLTRB(p[0].toDouble(), p[1].toDouble(), p[2].toDouble(), p[3].toDouble());
  }

  /// Layout com altura "match_parent" (Linear(V)/Scroll(V) novos do Sketchware Pro).
  /// Na linha (Linear H): com peso, ou largura "match" (no Android ocupa o que sobra), estica.
  static bool _rowGrows(AppComponent c) => c.weight > 0 || c.width.trim() == 'match';

  /// Filho de uma linha. Antes todos eram "flexíveis" e dividiam o espaço com o que tem peso: o título
  /// do topo (peso 1) ficava com 1/3 da linha e quebrava em duas linhas, e o botão da direita ia para o meio.
  /// Agora o que tem largura fixa (ou é texto/botão/imagem) fica do próprio tamanho, como no Android.
  Widget _rowChild(AppComponent c, Widget child) {
    if (_rowGrows(c)) return Expanded(flex: c.weight > 0 ? c.weight.round().clamp(1, 20) : 1, child: child);
    final fixed = int.tryParse(c.width.trim()) != null ||
        const {CompType.text, CompType.button, CompType.materialButton, CompType.image, CompType.circleImage}.contains(c.type);
    return fixed ? child : Flexible(fit: FlexFit.loose, child: child);
  }

  static bool _fullHeight(AppComponent c) => c.height == -1 && c.type.isContainer;

  static bool _fill(AppComponent c) => ((c.type.hasItemLayout && c.type != CompType.spinner) || c.type == CompType.web) && c.height <= 0;

  /// ProgressBar/SeekBar/RatingBar com altura e cor de fundo (como no Pro, que mostra as duas para todos).
  static Widget _barBox(AppComponent c, Widget w) => c.background == 0 && c.height <= 0
      ? w
      : Container(
          height: c.height > 0 ? c.height : null,
          color: c.background == 0 ? null : Color(c.background),
          alignment: Alignment.centerLeft,
          child: w,
        );

  /// Onde fica um widget mais estreito que o Linear(V) de fora, como no Android:
  /// o layout_gravity dele manda; sem ele, vale o gravity do layout pai.
  AlignmentDirectional _place(AppComponent c) {
    String? h(String g) {
      final p = g.split('|');
      if (p.contains('center') || p.contains('center_horizontal')) return 'center';
      if (p.contains('end') || p.contains('right')) return 'end';
      if (p.contains('start') || p.contains('left')) return 'start';
      return null;
    }

    var side = h(c.layoutGravity);
    if (side == null) {
      final parent = screen.parentOf(c);
      if (parent != null && !parent.rowLayout) side = h(parent.align);
    }
    return switch (side) {
      'center' => AlignmentDirectional.center,
      'end' => AlignmentDirectional.centerEnd,
      _ => AlignmentDirectional.centerStart,
    };
  }

  Widget _comp(AppComponent c, bool inRow, {bool filled = false}) {
    final fg = _fg, primary = _primary, dark = _dark;
    final color = c.color == 0 ? fg : Color(c.color);
    final style = TextStyle(
      color: color,
      fontSize: c.textSize,
      fontWeight: c.bold ? FontWeight.bold : FontWeight.normal,
      fontStyle: c.italic ? FontStyle.italic : FontStyle.normal,
    );
    final align = switch (c.alignH) {
      'center' => TextAlign.center,
      'end' => TextAlign.end,
      _ => TextAlign.start,
    };
    final shown = c.text.replaceAllMapped(RegExp(r'\{[^}]+\}'), (m) => '«${m.group(0)!.substring(1, m.group(0)!.length - 1)}»');
    // imagem ou animação de fundo troca a cor de fundo (é o que o Android faz)
    final covered = widget.project.images.containsKey(c.bgImage) || widget.project.motions.containsKey(c.bgImage);
    final back = covered ? 0x00FFFFFF : c.background;
    Widget w;
    switch (c.type) {
      case CompType.text:
        w = Container(
          color: back == 0 ? null : Color(back),
          padding: c.background == 0 ? EdgeInsets.zero : const EdgeInsets.all(8),
          child: Text(shown.isEmpty ? ' ' : shown, style: style, textAlign: align),
        );
      case CompType.button || CompType.materialButton when c.buttonLook != null && !covered:
        w = LookButton(project: project, component: c, live: false);
      case CompType.button:
        // medidas do Button do Android (tema Material): 48 dp de altura com 6 dp de folga em cima e embaixo,
        // 36 dp de botão visível e 16 dp de texto até a borda
        w = Container(
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          constraints: const BoxConstraints(minHeight: 36, minWidth: 80),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          decoration: BoxDecoration(
            color: back == 0 ? primary : Color(back),
            borderRadius: BorderRadius.circular(4),
            boxShadow: covered ? null : const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
          ),
          // só a largura do texto (wrap_content, como no Sketchware Pro); com match_parent estica
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              shown.toUpperCase(),
              textAlign: TextAlign.center,
              style: style.copyWith(color: c.color == 0 ? Colors.white : color, fontWeight: FontWeight.w500, fontSize: 14),
            ),
          ),
        );
      case CompType.materialButton:
        w = Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
          decoration: BoxDecoration(color: back == 0 ? primary : Color(back), borderRadius: BorderRadius.circular(20)),
          child: Text(
            shown,
            textAlign: TextAlign.center,
            style: style.copyWith(color: c.color == 0 ? Colors.white : color, fontWeight: FontWeight.w500, fontSize: 14),
          ),
        );
      case CompType.autoComplete || CompType.multiAutoComplete:
        w = Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: primary, width: 2)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  shown.isNotEmpty ? shown : (c.hint.isEmpty ? ' ' : c.hint),
                  style: style.copyWith(color: shown.isEmpty ? fg.withValues(alpha: 0.45) : color),
                  textAlign: align,
                ),
              ),
              Icon(c.type == CompType.autoComplete ? Icons.manage_search : Icons.playlist_add, size: 18, color: fg.withValues(alpha: 0.4)),
            ],
          ),
        );
      case CompType.textInput:
        w = Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          decoration: BoxDecoration(
            color: c.background == 0 ? (covered ? null : fg.withValues(alpha: 0.06)) : Color(back),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            border: Border(bottom: BorderSide(color: primary, width: 2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.hint.isEmpty ? ' ' : c.hint, style: TextStyle(color: primary, fontSize: 12)),
              Text(shown.isEmpty ? ' ' : shown, style: style),
            ],
          ),
        );
      case CompType.tabLayout:
        final tabs = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        w = Container(
          color: c.background == 0 ? (dark ? const Color(0xFF212121) : primary) : Color(c.background),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      border: i == 0 ? const Border(bottom: BorderSide(color: Colors.white, width: 2)) : null,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      tabs[i].toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: i == 0 ? 1 : 0.7),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              if (tabs.isEmpty) const Expanded(child: SizedBox(height: 44)),
            ],
          ),
        );
      case CompType.bottomNav:
        const icons = [Icons.home_outlined, Icons.search, Icons.place_outlined, Icons.settings_outlined, Icons.info_outline];
        final its = c.items.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).take(5).toList();
        w = Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: c.background == 0 ? (dark ? const Color(0xFF212121) : Colors.white) : Color(c.background),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, -1))],
          ),
          child: Row(
            children: [
              for (var i = 0; i < its.length; i++)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icons[i], color: i == 0 ? primary : fg.withValues(alpha: 0.55)),
                      Text(
                        its[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: i == 0 ? primary : fg.withValues(alpha: 0.55)),
                      ),
                    ],
                  ),
                ),
              if (its.isEmpty) const Expanded(child: SizedBox(height: 44)),
            ],
          ),
        );
      case CompType.search:
        w = Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: c.background == 0 ? fg.withValues(alpha: 0.05) : Color(c.background),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              Icon(Icons.search, color: fg.withValues(alpha: 0.6)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(c.hint.isEmpty ? ' ' : c.hint, style: TextStyle(color: fg.withValues(alpha: 0.45), fontSize: 15)),
              ),
            ],
          ),
        );
      case CompType.lottie || CompType.mapView || CompType.youtube || CompType.adView:
        final (icon, label, h, bg) = switch (c.type) {
          CompType.lottie => (Icons.animation, c.text.trim().isEmpty ? 'Lottie' : c.text.trim(), 200.0, const Color(0x1400BFA5)),
          CompType.mapView => (Icons.map_outlined, 'Google Maps', 200.0, const Color(0xFFE5F0DC)),
          CompType.youtube => (Icons.play_circle_fill, 'YouTube', 0.0, Colors.black),
          _ => (Icons.ad_units_outlined, 'Anúncio de teste (${c.hint.trim().isEmpty ? 'BANNER' : c.hint.trim()})', 50.0, const Color(0xFFFFF8E1)),
        };
        final fgc = c.type == CompType.youtube ? Colors.white : (c.type == CompType.mapView ? const Color(0xFF2E7D32) : fg.withValues(alpha: 0.6));
        Widget inner = Container(
          color: c.background == 0 ? bg : Color(c.background),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: c.type == CompType.youtube ? Colors.red : fgc, size: c.type == CompType.adView ? 18 : 36),
            const SizedBox(width: 6),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: fgc, fontSize: 12))),
          ]),
        );
        w = c.type == CompType.youtube
            ? AspectRatio(aspectRatio: 16 / 9, child: inner)
            : SizedBox(height: c.height > 0 ? c.height : h, width: c.type == CompType.adView ? 320 : null, child: inner);
      case CompType.signIn:
        w = Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(2),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Text('G', style: TextStyle(color: Color(0xFF4285F4), fontWeight: FontWeight.bold, fontSize: 16)),
            SizedBox(width: 12),
            Text('Sign in', style: TextStyle(color: Color(0xFF757575), fontSize: 14, fontWeight: FontWeight.w500)),
          ]),
        );
      case CompType.patternLock:
        final side = c.height > 0 ? c.height : 280.0;
        w = SizedBox(
          height: side,
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: GridView.count(
                crossAxisCount: 3,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 9; i++)
                    Center(
                      child: Container(
                        width: side / 12,
                        height: side / 12,
                        decoration: const BoxDecoration(color: Color(0xFF9E9E9E), shape: BoxShape.circle),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      case CompType.drawPad:
        final o = DrawPadOptions.of(c.hint);
        w = SizedBox(
          height: c.height > 0 ? c.height : 280,
          width: double.infinity,
          child: CustomPaint(
            painter: _DrawPadPainter(o, Color(c.background == 0 ? 0xFFFFFFFF : c.background), Color(c.color == 0 ? 0xFF000000 : c.color)),
          ),
        );
      case CompType.waveSideBar:
        const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ#';
        w = SizedBox(
          height: c.height > 0 ? c.height : 360,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 28,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final l in letters.split(''))
                    Flexible(child: FittedBox(child: Text(l, style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.6))))),
                ],
              ),
            ),
          ),
        );
      case CompType.codeView:
        w = Container(
          color: c.background == 0 ? const Color(0xFF263238) : Color(c.background),
          padding: const EdgeInsets.all(12),
          child: Text(
            shown.isEmpty ? ' ' : shown,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: c.textSize,
              color: c.color == 0 ? const Color(0xFFE6E6E6) : Color(c.color),
            ),
          ),
        );
      case CompType.otp:
        final n = c.max <= 0 || c.max > 12 ? 4 : c.max;
        w = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < n; i++)
              Container(
                width: 34,
                height: 42,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.5), width: 2))),
                child: Text('•', style: TextStyle(fontSize: 22, color: fg.withValues(alpha: 0.4))),
              ),
          ],
        );
      case CompType.analogClock:
        w = Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: fg.withValues(alpha: 0.5), width: 2),
          ),
          child: Icon(Icons.access_time, size: 96, color: fg.withValues(alpha: 0.7)),
        );
      case CompType.digitalClock:
        w = Text('10:08:00', style: style);
      case CompType.timePicker || CompType.datePicker || CompType.calendarView:
        final cal = c.type != CompType.timePicker;
        w = Container(
          width: 300,
          height: cal ? 300 : 340,
          decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.15))),
          child: Column(
            children: [
              Container(
                height: c.type == CompType.calendarView ? 0 : 72,
                color: primary,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: c.type == CompType.calendarView
                    ? null
                    : Text(cal ? 'Dom, 13 de dez.' : '10:08', style: const TextStyle(color: Colors.white, fontSize: 28)),
              ),
              Expanded(
                child: Center(child: Icon(cal ? Icons.calendar_month : Icons.schedule, size: 96, color: fg.withValues(alpha: 0.35))),
              ),
            ],
          ),
        );
      case CompType.video:
        w = Container(
          height: c.height > 0 ? c.height : 180,
          color: Colors.black,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_circle_outline, size: 48, color: Colors.white70),
              Text(
                c.text.isEmpty ? 'VideoView' : c.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ],
          ),
        );
      case CompType.circleImage:
        final hasC = c.text.isNotEmpty && widget.project.images.containsKey(c.text);
        final sz = c.height > 0 ? c.height : 80.0;
        // só o círculo (a seleção e o toque ficam do tamanho dele, como no Pro); o alinhamento vem depois
        w = ClipOval(
          child: Container(
            width: sz,
            height: sz,
            color: c.background == 0 ? fg.withValues(alpha: 0.08) : Color(c.background),
            child: hasC
                ? projectImage(widget.project, c.text, fit: BoxFit.cover)
                : Icon(Icons.person, size: sz * 0.6, color: fg.withValues(alpha: 0.4)),
          ),
        );
      case CompType.input:
        // EditText do Android: no mínimo 48 dp de altura (área de toque)
        w = Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: primary, width: 2)),
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              shown.isNotEmpty
                  ? ((c.customAttrs['android:inputType'] ?? '').contains('Password') ? '•' * shown.length : shown)
                  : (c.hint.isEmpty ? ' ' : c.hint),
              style: style.copyWith(color: shown.isEmpty ? fg.withValues(alpha: 0.45) : color),
              textAlign: align,
            ),
          ),
        );
      case CompType.checkbox:
        w = Row(
          mainAxisSize: c.width == 'match' ? MainAxisSize.max : MainAxisSize.min,
          children: [
            c.customAttrs['android:checked'] == 'true'
                ? Icon(Icons.check_box, color: primary)
                : Icon(Icons.check_box_outline_blank, color: fg.withValues(alpha: 0.6)),
            const SizedBox(width: 8),
            Flexible(child: Text(shown, style: style)),
          ],
        );
      case CompType.radio:
        w = Row(
          mainAxisSize: c.width == 'match' ? MainAxisSize.max : MainAxisSize.min,
          children: [
            c.customAttrs['android:checked'] == 'true'
                ? Icon(Icons.radio_button_checked, color: primary)
                : Icon(Icons.radio_button_unchecked, color: fg.withValues(alpha: 0.6)),
            const SizedBox(width: 8),
            Flexible(child: Text(shown, style: style)),
          ],
        );
      case CompType.image:
        final has = c.text.isNotEmpty && widget.project.images.containsKey(c.text);
        w = Container(
          height: c.height > 0 ? c.height : (has ? null : 90),
          constraints: has ? null : const BoxConstraints(minWidth: 90),
          // ImageView largo: a imagem fica no meio (scaleType fitCenter do Android)
          alignment: Alignment.center,
          color: back == 0 ? null : Color(back),
          child: has
              ? projectImage(widget.project, c.text, fit: BoxFit.contain)
              : Align(
                  widthFactor: 1,
                  // imagem pequena (ex.: ícone de 30dp) sem a foto: o aviso encolhe em vez de estourar
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.image_outlined, size: 40, color: fg.withValues(alpha: 0.4)),
                        Text('ImageView', style: TextStyle(color: fg.withValues(alpha: 0.4), fontSize: 11)),
                      ],
                    ),
                  ),
                ),
        );
      case CompType.progress when c.customAttrs['style'] == '?android:attr/progressBarStyle':
        // estilo círculo (padrão do Pro)
        w = Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(value: 0.7, color: primary)),
        );
      case CompType.progress:
        w = Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(
            value: c.max <= 0 ? 0 : (c.value / c.max).clamp(0.0, 1.0),
            color: primary,
            backgroundColor: primary.withValues(alpha: 0.2),
          ),
        );
        w = _barBox(c, w);
      case CompType.seek:
        final v = c.max <= 0 ? 0.0 : (c.value / c.max).clamp(0.0, 1.0);
        w = SizedBox(
          height: 28,
          child: LayoutBuilder(
            builder: (_, box) {
              final wdt = box.maxWidth.isFinite ? box.maxWidth : 120.0;
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(height: 2, color: primary.withValues(alpha: 0.3)),
                  Container(height: 2, width: wdt * v, color: primary),
                  Positioned(
                    left: (wdt - 14) * v,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
                    ),
                  ),
                ],
              );
            },
          ),
        );
        w = _barBox(c, w);
      case CompType.spinner:
        final items = c.items.split('\n').where((e) => e.trim().isNotEmpty).toList();
        w = Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          color: c.background == 0 ? null : Color(c.background),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  items.isEmpty ? ' ' : items.first,
                  style: TextStyle(color: fg, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.arrow_drop_down, color: fg.withValues(alpha: 0.6)),
            ],
          ),
        );
      case CompType.rating:
        final stars = c.max <= 0 || c.max > 10 ? 5 : c.max;
        w = Row(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i < stars; i++) Icon(i < c.value ? Icons.star : Icons.star_border, color: primary, size: 30)],
        );
        w = _barBox(c, w);
      case CompType.grid:
        final items = c.items.split('\n').where((e) => e.trim().isNotEmpty).toList();
        final cols = c.columns.clamp(1, 12);
        final shownItems = items.isEmpty ? ['(grade vazia)'] : items;
        w = Container(
          height: c.height > 0 ? c.height : null,
          constraints: const BoxConstraints(minHeight: 60),
          decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.08))),
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < shownItems.length; r += cols)
                Row(
                  children: [
                    for (var k = r; k < r + cols; k++)
                      Expanded(
                        child: k < shownItems.length
                            ? Container(
                                margin: const EdgeInsets.all(4),
                                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                                color: fg.withValues(alpha: 0.05),
                                child: Text(
                                  shownItems[k],
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: items.isEmpty ? fg.withValues(alpha: 0.4) : fg, fontSize: 14),
                                ),
                              )
                            : const SizedBox(),
                      ),
                  ],
                ),
            ],
          ),
        );
      case CompType.toggle:
        w = Row(
          mainAxisSize: c.width == 'match' ? MainAxisSize.max : MainAxisSize.min,
          children: [
            c.width == 'match' ? Expanded(child: Text(shown, style: style)) : Flexible(child: Text(shown, style: style)),
            c.customAttrs['android:checked'] == 'true'
                ? Icon(Icons.toggle_on, size: 36, color: primary)
                : Icon(Icons.toggle_off, size: 36, color: fg.withValues(alpha: 0.5)),
          ],
        );
      case CompType.include:
        final v = widget.project.customView(c.itemLayout);
        if (v == null || _inInclude > 3) {
          w = Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.2))),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(8),
            child: Text(
              c.itemLayout.isEmpty ? 'include · escolha a Custom View' : 'include · ${c.itemLayout}.xml não existe',
              style: TextStyle(color: fg.withValues(alpha: 0.5), fontSize: 13),
            ),
          );
        } else {
          // desenha o layout incluído, como o Android Studio (cada cópia é igual; os widgets são editados na Custom View)
          _inInclude++;
          final kids = [for (final x in v.components) _comp(x, false)];
          _inInclude--;
          w = IgnorePointer(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: _primary.withValues(alpha: 0.35), width: 1)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: kids),
            ),
          );
        }
      case CompType.list || CompType.recycler || CompType.viewPager when widget.project.customView(c.itemLayout) != null && _inInclude <= 3:
        // lista com Custom View: mostra o item desenhado algumas vezes, como o Sketchware Pro
        final v = widget.project.customView(c.itemLayout)!;
        _inInclude++;
        Widget row() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [for (final x in v.components) _comp(x, false)],
        );
        final rows = [for (var i = 0; i < (c.type == CompType.viewPager ? 1 : 3); i++) row()];
        _inInclude--;
        w = IgnorePointer(
          child: Container(
            height: c.height > 0 ? c.height : null,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.08))),
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: rows),
            ),
          ),
        );
      case CompType.recycler || CompType.viewPager:
        final pager = c.type == CompType.viewPager;
        final what = c.itemLayout.isEmpty ? 'escolha a Custom View' : '${c.itemLayout}.xml';
        w = Container(
          height: c.height > 0 ? c.height : (pager ? 160 : null),
          constraints: const BoxConstraints(minHeight: 60),
          decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.08))),
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(pager ? Icons.view_carousel_outlined : Icons.view_list_outlined, color: fg.withValues(alpha: 0.4), size: 32),
              const SizedBox(height: 4),
              Text(
                '${pager ? 'ViewPager' : 'RecyclerView'} · $what',
                textAlign: TextAlign.center,
                style: TextStyle(color: fg.withValues(alpha: 0.5), fontSize: 13),
              ),
            ],
          ),
        );
      case CompType.list:
        final items = c.items.split('\n').where((e) => e.trim().isNotEmpty).toList();
        w = Container(
          height: c.height > 0 ? c.height : null,
          constraints: const BoxConstraints(minHeight: 60),
          decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.08))),
          child: ListView(
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            children: [
              for (final i in items.isEmpty ? const ['Item 1', 'Item 2', 'Item 3'] : items)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.08))),
                  ),
                  child: Text(i, style: TextStyle(color: items.isEmpty ? fg.withValues(alpha: 0.4) : fg, fontSize: 16)),
                ),
            ],
          ),
        );
      case CompType.web:
        w = Container(
          height: c.height > 0 ? c.height : null,
          constraints: const BoxConstraints(minHeight: 120),
          color: dark ? const Color(0xFF2A2A2A) : const Color(0xFFF1F3F4),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.public, size: 40, color: fg.withValues(alpha: 0.5)),
              const SizedBox(height: 6),
              Text(c.text.isEmpty ? 'Página web' : c.text, style: TextStyle(color: fg.withValues(alpha: 0.6), fontSize: 13)),
            ],
          ),
        );
      case CompType.divider:
        w = Container(
          height: inRow ? 32 : 1,
          width: inRow ? 1 : null,
          margin: const EdgeInsets.only(top: 4, bottom: 4),
          color: c.background == 0 ? fg.withValues(alpha: 0.12) : Color(c.background),
        );
      case CompType.space:
        w = inRow ? SizedBox(width: c.height <= 0 ? 16 : c.height, height: 1) : SizedBox(height: c.height <= 0 ? 16 : c.height);
      case CompType.linearH ||
          CompType.linearV ||
          CompType.scrollV ||
          CompType.scrollH ||
          CompType.radioGroup ||
          CompType.card ||
          CompType.cardView ||
          CompType.collapsingToolbar ||
          CompType.relative ||
          CompType.swipeRefresh:
        final h = c.rowLayout;
        // página cheia (altura "match"): a lista/rolagem de dentro ocupa o resto, como no APK
        final grow = filled && !h && CodeGen.fullPage(c) && c.children.any(CodeGen.growsInPage);
        final gp = c.align.split('|');
        final vPlace = grow
            ? MainAxisAlignment.start
            : gp.contains('center') || gp.contains('center_vertical')
            ? MainAxisAlignment.center
            : gp.contains('bottom')
            ? MainAxisAlignment.end
            : MainAxisAlignment.start;
        final tall = filled || c.height > 0;
        final kids = [
          for (var i = 0; i < c.children.length; i++)
            _target(c.children, i, horizontal: h, expand: grow && CodeGen.growsInPage(c.children[i])),
          if (_editable) _endTarget(c.children, h),
        ];
        Widget body = h
            ? Row(
                // gravity top/bottom do Linear(H) (sem parte vertical fica center_vertical, como o XML gerado)
                crossAxisAlignment: switch (c.align.split('|')) {
                  final g when g.contains('top') => CrossAxisAlignment.start,
                  final g when g.contains('bottom') => CrossAxisAlignment.end,
                  _ => CrossAxisAlignment.center,
                },
                mainAxisAlignment: switch (c.alignH) {
                  'center' => MainAxisAlignment.center,
                  'end' => MainAxisAlignment.end,
                  _ => MainAxisAlignment.start,
                },
                children: kids,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                // gravity center/bottom de um Linear(V) com altura (tela toda ou em dp) desce os filhos, como no Android
                mainAxisAlignment: vPlace,
                mainAxisSize: grow || (vPlace != MainAxisAlignment.start && tall) ? MainAxisSize.max : MainAxisSize.min,
                children: kids,
              );
        if (c.type == CompType.scrollV) {
          // altura em dp fica fixa (como no Pro); automática mostra até 260
          body = ConstrainedBox(
            constraints: c.height > 0 ? BoxConstraints.tightFor(height: c.height) : const BoxConstraints(maxHeight: 260),
            child: ClipRect(
              child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: body),
            ),
          );
        } else if (c.height > 0) {
          // altura fixa menor que o conteúdo: corta como o Android, sem a faixa de erro amarela
          body = SizedBox(
            height: c.height,
            child: ClipRect(child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: body)),
          );
        }
        final card = c.type == CompType.card || c.type == CompType.cardView;
        w = Container(
          padding: _pads(c),
          decoration: BoxDecoration(
            color: back == 0
                ? (card ? (dark ? const Color(0xFF2C2C2C) : Colors.white) : (c.type == CompType.collapsingToolbar ? Color(project.color) : null))
                : Color(back),
            borderRadius: card ? BorderRadius.circular(12) : null,
            boxShadow: card && !covered ? const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))] : null,
            // como o ItemLinearLayout/ItemScrollView do Pro: Linear com borda cinza, Scroll com borda vermelha
            border: _editable && !card
                ? (c.type == CompType.scrollV || c.type == CompType.scrollH
                    ? Border.all(color: const Color(0xAAD50000), width: c.type == CompType.scrollH ? 1.5 : 1)
                    : Border.all(color: const Color(0x60000000), width: 0.5))
                : null,
          ),
          // layout vazio fica só com o padding (como no Sketchware Pro), com um mínimo para dar para tocar
          constraints: _editable && c.children.isEmpty ? const BoxConstraints(minWidth: 16, minHeight: 16) : null,
          child: body,
        );
        w = _layoutTarget(c, w);
    }
    // propriedades do painel Básico: fundo com imagem, largura, transparência e transformações
    if (c.bgImage.isNotEmpty && widget.project.images.containsKey(c.bgImage)) {
      w = Stack(
        children: [
          Positioned.fill(child: projectImage(widget.project, c.bgImage, fit: BoxFit.cover)),
          w,
        ],
      );
    }
    final motion = widget.project.images.containsKey(c.bgImage) ? null : widget.project.motions[c.bgImage];
    if (motion != null) {
      w = Stack(
        children: [
          Positioned.fill(child: MotionView(motion: motion, project: widget.project, playing: !_editable)),
          w,
        ],
      );
    }
    if (!c.type.isContainer && (c.padding != 8 || c.paddingSides != null)) w = Padding(padding: _pads(c), child: w);
    // seleção e toque só no tamanho de verdade do widget (como no Sketchware Pro): um Linear "wrap_content"
    // não fica pintado na largura toda, e tocar ao lado dele cai no layout de fora
    final sel = selected == c.id;
    w = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap == null ? null : () => widget.onTap!(c),
      // selecionado: azul-claro por cima, a mesma cor do Sketchware Pro (0x9599d5d0)
      child: Container(
        foregroundDecoration: sel ? const BoxDecoration(color: Color(0x9599D5D0)) : null,
        child: w,
      ),
    );
    if (c.type == CompType.circleImage) {
      // CircleImageView: antes ficava uma faixa da largura toda (parecia um Linear horizontal)
      w = Align(
        alignment: switch (c.alignH) {
          'center' => AlignmentDirectional.center,
          'end' => AlignmentDirectional.centerEnd,
          _ => AlignmentDirectional.centerStart,
        },
        widthFactor: inRow || c.alignH.isEmpty || c.alignH == 'start' ? 1 : null,
        child: w,
      );
      if (!inRow && (c.alignH.isEmpty || c.alignH == 'start')) w = Align(alignment: _place(c), child: w);
    }
    final wd = int.tryParse(c.width);
    if (c.type != CompType.circleImage && wd != null && c.weight <= 0) {
      w = Align(
        alignment: inRow ? AlignmentDirectional.centerStart : _place(c),
        widthFactor: inRow ? 1 : null,
        child: SizedBox(width: wd.toDouble(), child: w),
      );
    } else if (c.width == 'wrap' && !inRow) {
      if (c.type.isContainer) {
        // layout "wrap_content" de verdade (só a largura do que tem dentro); com altura toda, estica para baixo
        w = filled
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [IntrinsicWidth(child: w)],
              )
            : Align(
                alignment: _place(c),
                child: IntrinsicWidth(child: w),
              );
      } else {
        w = Align(alignment: _place(c), child: w);
      }
    }
    if (c.alpha != 1) w = Opacity(opacity: c.alpha.clamp(0, 1).toDouble(), child: w);
    if (c.rotation != 0 || c.scaleX != 1 || c.scaleY != 1 || c.translationX != 0 || c.translationY != 0) {
      w = Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(c.translationX, c.translationY, 0, 1)
          ..rotateZ(c.rotation * 3.141592653589793 / 180)
          ..scaleByDouble(c.scaleX, c.scaleY, 1, 1),
        child: w,
      );
    }
    if (project.freeLayout && c.width.isEmpty && c.weight <= 0 && !inRow && CodeGen.freeWrap(c.type)) {
      w = Align(alignment: _place(c), child: w);
    }
    final m = c.margin >= 0 ? c.margin.toDouble() : (project.freeLayout ? 0.0 : null);
    return Container(
      margin: c.marginSides != null
          ? EdgeInsets.fromLTRB(
              c.marginSides![0].toDouble(),
              c.marginSides![1].toDouble(),
              c.marginSides![2].toDouble(),
              c.marginSides![3].toDouble(),
            )
          : m != null
          ? EdgeInsets.all(m)
          : inRow
          ? EdgeInsets.only(right: c.type == CompType.divider || c.type == CompType.space ? 0 : 8)
          : EdgeInsets.only(top: c.type == CompType.divider || c.type == CompType.space ? 0 : 8),
      child: w,
    );
  }
}

/// Área de desenho no editor: fundo, grade, linha da simetria e um traço de exemplo.
class _DrawPadPainter extends CustomPainter {
  _DrawPadPainter(this.o, this.bg, this.line);
  final DrawPadOptions o;
  final Color bg, line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final guide = Paint()
      ..color = const Color(0x33808080)
      ..strokeWidth = 1;
    if (o.grid) {
      for (var x = 24.0; x < size.width; x += 24) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), guide);
      }
      for (var y = 24.0; y < size.height; y += 24) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
      }
    }
    final h = size.height, w = size.width;
    final path = Path()
      ..moveTo(w * 0.12, h * 0.6)
      ..cubicTo(w * 0.2, h * 0.15, w * 0.3, h * 0.95, w * 0.42, h * 0.45);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void draw() {
      canvas.drawPath(path, pen..color = line..strokeWidth = o.width.toDouble());
    }

    draw();
    if (o.mirror) {
      canvas
        ..drawLine(Offset(w / 2, 0), Offset(w / 2, h), guide)
        ..save()
        ..translate(w, 0)
        ..scale(-1, 1);
      draw();
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DrawPadPainter old) => old.o.encode() != o.encode() || old.bg != bg || old.line != line;
}
