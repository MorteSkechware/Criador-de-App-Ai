import 'package:xml/xml.dart';

import '../models/app_project.dart';
import 'button_look_res.dart';
import 'codegen.dart';
import 'draw_pad_lite.dart';
import 'motion_java.dart';

/// Resultado de ler um layout XML editado à mão.
class XmlLayoutResult {
  XmlLayoutResult(this.components, this.notes);
  final List<AppComponent> components;
  final List<String> notes;
}

/// Lê o XML do "Editor XML direto" e devolve os componentes da tela.
/// Os eventos (blocos) de cada componente continuam ligados pelo id.
/// Lança [FormatException] com a linha do erro se o XML estiver quebrado.
class XmlLayout {
  XmlLayout(this.project, this.screen);
  final AppProject project;
  final AppScreen screen;

  final notes = <String>[];
  final _used = <String>{};
  final _ignored = <String>{};
  final _custom = <String>{};

  /// Atributos que o Criador escreve sozinho em cada peça de biblioteca (não são "personalizados").
  static const _ownAttrs = {
    CompType.codeView: {'typeface', 'textIsSelectable'},
    CompType.otp: {'minEms', 'maxLength', 'inputType', 'letterSpacing', 'gravity', 'hint'},
    CompType.cardView: {'cardCornerRadius', 'cardElevation', 'cardUseCompatPadding', 'cardBackgroundColor'},
    CompType.collapsingToolbar: {'contentScrim'},
    CompType.lottie: {'lottie_autoPlay', 'lottie_loop', 'lottie_url', 'lottie_fileName'},
    CompType.youtube: {'autoPlay', 'videoId'},
    CompType.drawPad: {'tag'},
    CompType.adView: {'adSize', 'adUnitId'},
  };

  static const _known = {
    'id', 'layout_width', 'layout_height', 'layout_weight', 'text', 'hint', 'textSize', 'textColor', 'textStyle',
    'background', 'backgroundTint', 'gravity', 'padding', 'orientation', 'max', 'progress', 'numStars', 'rating',
    'numColumns', 'src', 'layout_marginTop', 'layout_marginEnd', 'layout_marginStart', 'layout_marginBottom',
    'layout_margin', 'queryHint', 'iconifiedByDefault', 'completionThreshold', 'textAllCaps', 'paddingStart', 'paddingEnd',
    'inputType', 'adjustViewBounds', 'scaleType', 'stepSize', 'verticalSpacing', 'horizontalSpacing',
    'stretchMode', 'elevation', 'style', 'contentDescription', 'layout_gravity',
    'rotation', 'alpha', 'translationX', 'translationY', 'scaleX', 'scaleY', 'lines', 'layout',
  };

  XmlLayoutResult parse(String xml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xml);
    } on XmlException catch (e) {
      throw FormatException('XML com erro: ${e.message}');
    }
    project.link();
    final old = {for (final c in screen.all) c.id: c};
    final out = <AppComponent>[];
    for (final e in _rootChildren(doc.rootElement)) {
      final c = _comp(e, old);
      if (c != null) out.add(c);
    }
    if (_custom.isNotEmpty) {
      notes.add('Guardados em "Atributos personalizados": ${(_custom.toList()..sort()).join(', ')}.');
    }
    if (_ignored.isNotEmpty) {
      notes.add('Atributos que o editor visual não guarda (ignorados): ${(_ignored.toList()..sort()).join(', ')}.');
    }
    final gone = old.keys.where((id) => !_used.contains(id) && !old[id]!.isIncluded && old[id]!.events.values.any((l) => l.isNotEmpty)).toList();
    if (gone.isNotEmpty) notes.add('Sumiram do XML e tinham blocos nos eventos: ${gone.join(', ')} (os blocos deles serão perdidos).');
    return XmlLayoutResult(out, notes);
  }

  static String _local(XmlElement e) {
    final n = e.name.local;
    return n.contains('.') ? n.substring(n.lastIndexOf('.') + 1) : n;
  }

  String? _attr(XmlElement e, String name) {
    for (final a in e.attributes) {
      if (a.name.local == name) return a.value;
    }
    return null;
  }

  /// Desembrulha a raiz (FrameLayout do FAB, ScrollView da tela) e devolve os componentes da tela.
  Iterable<XmlElement> _rootChildren(XmlElement root) {
    var r = root;
    for (var guard = 0; guard < 4; guard++) {
      final tag = _local(r);
      final kids = r.childElements.where((k) => _id(k) != '_fab').toList();
      if (tag == 'FrameLayout' && kids.isNotEmpty) {
        if (kids.length > 1) notes.add('A raiz FrameLayout tinha ${kids.length} filhos: só o primeiro foi usado.');
        r = kids.first;
      } else if ((tag == 'ScrollView' || tag == 'NestedScrollView') && kids.length == 1) {
        r = kids.first;
      } else {
        if (tag != 'LinearLayout') notes.add('A raiz <$tag> vira a coluna da tela (LinearLayout vertical).');
        return kids;
      }
    }
    return r.childElements;
  }

  static String? _id(XmlElement e) {
    for (final a in e.attributes) {
      if (a.name.local == 'id') {
        final v = a.value;
        return v.contains('/') ? v.substring(v.indexOf('/') + 1) : v;
      }
    }
    return null;
  }

  CompType? _type(XmlElement e) {
    final tag = _local(e);
    return switch (tag) {
      'TextView' when _attr(e, 'typeface') == 'monospace' && _attr(e, 'textIsSelectable') == 'true' => CompType.codeView,
      'EditText' when _attr(e, 'letterSpacing') == '0.6' && _attr(e, 'maxLength') != null => CompType.otp,
      'CardView' when _attr(e, 'cardUseCompatPadding') != null => CompType.cardView,
      'CollapsingToolbarLayout' => CompType.collapsingToolbar,
      'LottieAnimationView' => CompType.lottie,
      'PatternLockView' => CompType.patternLock,
      'WaveSideBar' => CompType.waveSideBar,
      'DesenhoView' => CompType.drawPad,
      'AdView' => CompType.adView,
      'MapView' => CompType.mapView,
      'SignInButton' => CompType.signIn,
      'YouTubePlayerView' => CompType.youtube,
      'TextView' || 'AppCompatTextView' || 'MaterialTextView' => CompType.text,
      'MaterialButton' => CompType.materialButton,
      // o gerador escreve o Botão Material como <Button textAllCaps="false">
      'Button' || 'AppCompatButton' => _attr(e, 'textAllCaps') == 'false' ? CompType.materialButton : CompType.button,
      'EditText' || 'AppCompatEditText' || 'TextInputEditText' => CompType.input,
      'AutoCompleteTextView' || 'AppCompatAutoCompleteTextView' || 'MaterialAutoCompleteTextView' => CompType.autoComplete,
      'MultiAutoCompleteTextView' || 'AppCompatMultiAutoCompleteTextView' => CompType.multiAutoComplete,
      'RelativeLayout' => CompType.relative,
      'SearchView' => CompType.search,
      'VideoView' => CompType.video,
      'AnalogClock' => CompType.analogClock,
      'DigitalClock' || 'TextClock' => CompType.digitalClock,
      'TimePicker' => CompType.timePicker,
      'DatePicker' => CompType.datePicker,
      'CalendarView' => CompType.calendarView,
      'TabLayout' => CompType.tabLayout,
      'BottomNavigationView' => CompType.bottomNav,
      'SwipeRefreshLayout' => CompType.swipeRefresh,
      'TextInputLayout' => CompType.textInput,
      'CircleImageView' => CompType.circleImage,
      'CheckBox' || 'AppCompatCheckBox' || 'MaterialCheckBox' => CompType.checkbox,
      'Switch' || 'SwitchCompat' || 'SwitchMaterial' || 'MaterialSwitch' => CompType.toggle,
      'ListView' => CompType.list,
      'RecyclerView' => CompType.recycler,
      'ViewPager' => CompType.viewPager,
      'include' => CompType.include,
      'WebView' => CompType.web,
      'ScrollView' || 'NestedScrollView' => CompType.scrollV,
      'HorizontalScrollView' => CompType.scrollH,
      // imagem redonda: <ImageView scaleType="centerCrop"> (a comum usa fitCenter)
      'ImageView' || 'AppCompatImageView' || 'ShapeableImageView' =>
        _attr(e, 'scaleType') == 'centerCrop' ? CompType.circleImage : CompType.image,
      'ProgressBar' => CompType.progress,
      'SeekBar' || 'AppCompatSeekBar' => CompType.seek,
      'Spinner' || 'AppCompatSpinner' => CompType.spinner,
      'RadioButton' || 'AppCompatRadioButton' || 'MaterialRadioButton' => CompType.radio,
      'RadioGroup' => CompType.radioGroup,
      'CardView' || 'MaterialCardView' => CompType.card,
      'GridView' => CompType.grid,
      'RatingBar' || 'AppCompatRatingBar' => CompType.rating,
      'LinearLayout' => _attr(e, 'orientation') == 'horizontal'
          ? CompType.linearH
          : ((_attr(e, 'elevation') ?? '').isNotEmpty ? CompType.card : CompType.linearV),
      'View' || 'Space' => (_attr(e, 'layout_height') == '1dp' || _attr(e, 'layout_width') == '1dp') && tag == 'View'
          ? CompType.divider
          : CompType.space,
      _ => null,
    };
  }

  static double? _dp(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^(-?[0-9.]+)\s*(dp|dip|px|sp)?$').firstMatch(v.trim());
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  static int? _color(String? v) {
    if (v == null) return null;
    final s = v.trim();
    if (!s.startsWith('#')) return null;
    var h = s.substring(1);
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    if (h.length == 6) h = 'FF$h';
    if (h.length != 8) return null;
    return int.tryParse(h, radix: 16);
  }

  /// Desfaz os escapes de texto do Android (\n, \', \", \\, \@ no começo).
  static String _text(String v) => v.replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m.group(1)!) {
        'n' => '\n',
        't' => '\t',
        final c => c,
      });

  AppComponent? _comp(XmlElement e, Map<String, AppComponent> old, {bool inRow = false}) {
    if (_local(e) == 'TextInputLayout') {
      // Campo Material: posição/dica no TextInputLayout, id e texto no campo de dentro
      final inner = e.childElements.firstOrNull;
      e = XmlElement(XmlName('TextInputLayout'), [
        for (final a in e.attributes)
          if (a.name.local != 'id') a.copy(),
        if (inner != null)
          for (final a in inner.attributes)
            if (!a.name.local.startsWith('layout_') && !(a.name.local == 'hint' && _attr(e, 'hint') != null)) a.copy(),
      ]);
    }
    final t = _type(e);
    if (t == null) {
      notes.add('<${e.name.qualified}> não é suportado e ficou de fora.');
      return null;
    }
    var id = _id(e) ?? '';
    if (!AppComponent.validId.hasMatch(id) || _used.contains(id)) {
      final base = AppComponent.validId.hasMatch(id) ? id : t.name.toLowerCase();
      var n = 1;
      while (_used.contains('$base$n') || screen.all.any((c) => c.id == '$base$n' && !old.containsKey(id))) {
        n++;
      }
      if (id.isNotEmpty) notes.add('id "$id" inválido ou repetido: virou "$base$n".');
      id = '$base$n';
    }
    _used.add(id);
    final prev = old[id];
    final c = AppComponent(id: id, type: t);
    if (prev != null) {
      // o que não está no XML continua como estava
      c
        ..events = prev.events
        ..includeEvents = prev.includeEvents
        ..items = prev.items
        ..saveItems = prev.saveItems
        ..itemLayout = prev.itemLayout;
    }
    if (t == CompType.include) c.itemLayout = (_attr(e, 'layout') ?? '').replaceFirst('@layout/', '').trim();
    // o estilo do botão continua enquanto o fundo for o que ele gerou
    final look = prev != null && ButtonLookRes.has(prev) && t.isButton && _attr(e, 'background') == '@drawable/${ButtonLookRes.drawable(project, prev)}'
        ? prev.buttonLook
        : null;
    c.buttonLook = look;
    c.customAttrs = {};
    for (final a in e.attributes) {
      if (a.name.prefix == 'xmlns' || a.name.local == 'xmlns') continue;
      if (look != null && ButtonLookRes.ownAttrs.contains(a.name.qualified)) continue;
      if (_known.contains(a.name.local) || (_ownAttrs[t]?.contains(a.name.local) ?? false)) continue;
      if ((a.name.prefix == 'android' || a.name.prefix == 'app' || a.name.qualified == 'style') && AppComponent.validAttr.hasMatch(a.name.qualified)) {
        c.customAttrs[a.name.qualified] = a.value;
        _custom.add(a.name.qualified);
      } else {
        _ignored.add(a.name.qualified);
      }
    }
    double? num(String n) => double.tryParse((_attr(e, n) ?? '').replaceAll('dp', '').replaceAll('dip', ''));
    c
      ..rotation = num('rotation') ?? 0
      ..alpha = (num('alpha') ?? 1).clamp(0, 1).toDouble()
      ..translationX = num('translationX') ?? 0
      ..translationY = num('translationY') ?? 0
      ..scaleX = num('scaleX') ?? 1
      ..scaleY = num('scaleY') ?? 1
      ..lines = int.tryParse(_attr(e, 'lines') ?? '') ?? 0
      ..italic = (_attr(e, 'textStyle') ?? '').contains('italic');
    final allMargin = _dp(_attr(e, 'layout_margin'));
    c.margin = allMargin?.round() ?? -1;
    final bgRes = _attr(e, 'background') ?? '';
    if (bgRes.startsWith('@drawable/') && look == null) {
      final n = bgRes.substring(10);
      c.bgImage = project.images.keys.firstWhere((k) => CodeGen.drawableName(k) == n, orElse: () => n);
    }
    // a animação do Estúdio não aparece no XML: continua se ninguém escolheu outro fundo
    if (c.bgImage.isEmpty && prev != null && MotionJava.uses(project, prev)) c.bgImage = prev.bgImage;
    final text = _attr(e, 'text');
    if (text != null) c.text = _text(text);
    final hint = _attr(e, 'hint') ?? _attr(e, 'queryHint');
    if (hint != null) c.hint = _text(hint);
    c.textSize = _dp(_attr(e, 'textSize')) ?? 16;
    c.bold = (_attr(e, 'textStyle') ?? '').contains('bold');
    c.color = _color(_attr(e, 'textColor')) ?? 0;
    final bg = _color(_attr(e, t == CompType.button ? 'backgroundTint' : 'background')) ?? _color(_attr(e, 'background'));
    c.background = look != null ? prev!.background : bg ?? 0;
    if (t == CompType.card && c.background == 0xFFFFFFFF) c.background = 0;
    if (t == CompType.divider && c.background == 0x1F000000) c.background = 0;
    final g = _attr(e, 'gravity') ?? '';
    c.align = g.contains('center_horizontal') || g == 'center' || g.endsWith('|center') ? 'center' : (g.contains('end') || g.contains('right') ? 'end' : 'start');
    // no botão "start" quer dizer sem gravidade (centralizado): a escolhida no XML fica escrita por inteiro
    if (t.isButton && c.align == 'start' && RegExp(r'start|left').hasMatch(g)) c.align = g.contains('center_vertical') ? 'start|center_vertical' : 'start|top';
    final w = double.tryParse(_attr(e, 'layout_weight') ?? '');
    final h = _attr(e, 'layout_height');
    final hw = _attr(e, 'layout_width');
    if (w != null && w > 0) {
      c.weight = w;
    } else {
      final dim = inRow && (t == CompType.space || t == CompType.divider) ? hw : h;
      c.height = (dim == null || dim == 'wrap_content' || dim == 'match_parent' || dim == 'fill_parent') ? 0 : (_dp(dim) ?? 0);
      if (t.hasItemLayout || t == CompType.web) {
        if (c.height == 300) c.height = 0;
      }
      if (t == CompType.divider) c.height = 0;
    }
    if (t.hasItemLayout || t == CompType.web) {
      if (h == '0dp' && (w ?? 0) == 1) c.weight = 0; // ocupar o resto é automático
    }
    c.padding = _dp(_attr(e, 'padding'))?.round() ?? 8;
    if (c.weight <= 0 && hw != null && !(inRow && (t == CompType.space || t == CompType.divider))) {
      c.width = '';
      if (hw != CodeGen.defaultWidth(c, horizontal: inRow, free: project.freeLayout)) {
        c.width = switch (hw) {
          'match_parent' || 'fill_parent' => 'match',
          'wrap_content' => 'wrap',
          _ => '${_dp(hw)?.round() ?? ''}',
        };
        if (c.width.isEmpty) c.width = 'wrap';
      }
    }
    final lg = _attr(e, 'layout_gravity') ?? '';
    if (t == CompType.circleImage) {
      c.align = switch (lg) { 'center_horizontal' || 'center' => 'center', 'end' => 'end', _ => 'start' };
    } else {
      c.layoutGravity = lg;
    }
    switch (t) {
      case CompType.progress || CompType.seek:
        c.max = int.tryParse(_attr(e, 'max') ?? '') ?? 100;
        c.value = int.tryParse(_attr(e, 'progress') ?? '') ?? 0;
      case CompType.rating:
        c.max = int.tryParse(_attr(e, 'numStars') ?? '') ?? 5;
        c.value = double.tryParse(_attr(e, 'rating') ?? '')?.round() ?? 0;
      case CompType.grid:
        c.columns = int.tryParse(_attr(e, 'numColumns') ?? '') ?? 2;
      case CompType.image || CompType.circleImage:
        final src = _attr(e, 'src') ?? '';
        if (src.startsWith('@drawable/')) {
          final n = src.substring(10);
          c.text = project.images.keys.firstWhere((k) => CodeGen.drawableName(k) == n, orElse: () => n);
          if (!project.images.containsKey(c.text)) notes.add('Imagem "$n" não está em Imagens do projeto.');
        }
      case CompType.lottie:
        c.text = _attr(e, 'lottie_url') ?? _attr(e, 'lottie_fileName') ?? '';
      case CompType.youtube:
        c.text = _attr(e, 'videoId') ?? '';
      case CompType.adView:
        final size = _attr(e, 'adSize') ?? '', unit = _attr(e, 'adUnitId') ?? '';
        c
          ..hint = size == 'BANNER' ? '' : size
          ..text = unit == CodeGen.testAdmobBanner || unit == project.admobBanner ? '' : unit;
        if (lg == 'center_horizontal') c.layoutGravity = ''; // já é o padrão do anúncio
      case CompType.codeView:
        if (c.padding == 12) c.padding = 8; // 12dp já é o padrão dele
        if (c.color == 0xFFE6E6E6) c.color = 0;
        if (c.background == 0xFF263238) c.background = 0;
      case CompType.otp:
        c
          ..max = int.tryParse(_attr(e, 'maxLength') ?? '') ?? 4
          ..hint = '';
      case CompType.cardView:
        final cor = _color(_attr(e, 'cardBackgroundColor')) ?? 0;
        c.background = cor == 0xFFFFFFFF ? 0 : cor;
      case CompType.drawPad:
        final tag = _attr(e, 'tag') ?? '';
        c
          ..hint = DrawPadOptions.of(tag).encode()
          ..color = _color(RegExp(r'cor=(#[0-9A-Fa-f]+)').firstMatch(tag)?.group(1)) ?? 0;
        if (c.color == 0xFF000000) c.color = 0;
        if (c.background == 0xFFFFFFFF) c.background = 0;
        if (c.height == 280) c.height = 0; // o tamanho padrão dele
      case CompType.waveSideBar || CompType.mapView:
        // a cor e a posição do mapa vão no código Java, não no XML
        if (prev != null) {
          c
            ..color = prev.color
            ..text = prev.text
            ..hint = prev.hint;
        }
      default:
    }
    if (t.isContainer) {
      var kids = e.childElements.toList();
      // ScrollView: o LinearLayout de dentro só embrulha
      if (const {CompType.scrollV, CompType.scrollH, CompType.swipeRefresh, CompType.cardView, CompType.collapsingToolbar}.contains(t) && kids.length == 1 && _local(kids.first) == 'LinearLayout' && _id(kids.first) == null) {
        if (t == CompType.cardView || t == CompType.collapsingToolbar) {
          c.padding = _dp(_attr(kids.first, 'padding'))?.round() ?? c.padding;
          final gi = _attr(kids.first, 'gravity') ?? '';
          c.align = gi.contains('center_horizontal') || gi == 'center' ? 'center' : (gi.contains('end') || gi.contains('right') ? 'end' : 'start');
        }
        kids = kids.first.childElements.toList();
      }
      for (final k in kids) {
        final ch = _comp(k, old, inRow: t == CompType.linearH || t == CompType.scrollH);
        if (ch != null) c.children.add(ch);
      }
    } else if (e.childElements.isNotEmpty) {
      notes.add('<${e.name.qualified}> "$id" não pode ter elementos dentro: foram ignorados.');
    }
    return c;
  }
}
