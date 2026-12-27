import 'dart:math';

import 'blocks.dart';
import 'motion.dart';
import 'button_look.dart';

/// Tipos de componente: cada um vira uma View nativa do Android.
enum CompType {
  text('Texto', 'TextView'),
  button('Botão', 'Button'),
  input('Campo de texto', 'EditText'),
  checkbox('Caixa de seleção', 'CheckBox'),
  toggle('Interruptor', 'Switch'),
  list('Lista', 'ListView'),
  web('Página web', 'WebView'),
  divider('Divisor', 'View'),
  space('Espaço', 'View'),
  linearH('Linear (H)', 'LinearLayout'),
  linearV('Linear (V)', 'LinearLayout'),
  scrollV('Scroll (V)', 'ScrollView'),
  scrollH('Scroll (H)', 'HorizontalScrollView'),
  image('Imagem', 'ImageView'),
  progress('Barra de progresso', 'ProgressBar'),
  seek('Barra deslizante', 'SeekBar'),
  spinner('Lista suspensa', 'Spinner'),
  radio('Botão de opção', 'RadioButton'),
  radioGroup('Grupo de opções', 'RadioGroup'),
  card('Cartão', 'LinearLayout'),
  grid('Grade', 'GridView'),
  rating('Avaliação (estrelas)', 'RatingBar'),
  relative('Relativo', 'RelativeLayout'),
  autoComplete('Campo com sugestões', 'AutoCompleteTextView'),
  multiAutoComplete('Campo com várias sugestões', 'MultiAutoCompleteTextView'),
  materialButton('Botão Material', 'Button'),
  circleImage('Imagem redonda', 'ImageView'),
  search('Busca', 'SearchView'),
  video('Vídeo', 'VideoView'),
  // AndroidX / Material (o app gerado leva as bibliotecas junto)
  textInput('Campo Material', 'TextInputLayout'),
  tabLayout('Abas', 'TabLayout'),
  bottomNav('Navegação inferior', 'BottomNavigationView'),
  swipeRefresh('Puxar para atualizar', 'SwipeRefreshLayout'),
  recycler('Lista Recycler', 'RecyclerView'),
  viewPager('Páginas (ViewPager)', 'ViewPager'),
  // Date & Time do Sketchware Pro (widgets nativos do Android, sem biblioteca)
  analogClock('Relógio analógico', 'AnalogClock'),
  digitalClock('Relógio digital', 'DigitalClock'),
  timePicker('Escolher hora', 'TimePicker'),
  datePicker('Escolher data', 'DatePicker'),
  calendarView('Calendário', 'CalendarView'),
  // Reaproveita uma Custom View dentro da tela (<include>): cada cópia tem os seus próprios widgets nos blocos
  include('Incluir layout (include)', 'View'),
  // resto da paleta do Sketchware Pro
  cardView('CardView', 'CardView'),
  collapsingToolbar('CollapsingToolbar', 'CollapsingToolbarLayout'),
  // grupo Library do Pro. PatternLock e WaveSideBar são classes que o Criador escreve no app (sem biblioteca);
  // CodeView e OTPView viram widgets do Android; Lottie precisa da biblioteca (compilar na nuvem)
  lottie('Animação Lottie', 'LottieAnimationView'),
  patternLock('Desenho de senha (PatternLock)', 'PatternLockView'),
  waveSideBar('Barra de letras (WaveSideBar)', 'WaveSideBar'),
  // tela de desenhar com o dedo (classe que o Criador escreve no app, sem biblioteca)
  drawPad('Área de desenho', 'DesenhoView'),
  codeView('Código (CodeView)', 'TextView'),
  otp('Código OTP', 'EditText'),
  // grupo Google do Pro (bibliotecas do Google: compilar na nuvem)
  adView('Anúncio (AdView)', 'AdView'),
  mapView('Mapa (MapView)', 'MapView'),
  signIn('Entrar com Google', 'SignInButton'),
  youtube('YouTube', 'YouTubePlayerView');

  const CompType(this.label, this.androidClass);
  final String label;
  final String androidClass;

  static CompType from(Object? v) => CompType.values.firstWhere((t) => t.name == v, orElse: () => CompType.text);

  /// Precisa das bibliotecas AndroidX/Material no app gerado.
  bool get needsAndroidx => const {
    CompType.textInput,
    CompType.tabLayout,
    CompType.bottomNav,
    CompType.swipeRefresh,
    CompType.recycler,
    CompType.viewPager,
    CompType.cardView,
    CompType.collapsingToolbar,
    CompType.youtube,
  }.contains(this);

  /// Biblioteca do catálogo (LibraryCatalog) que o componente precisa: só compila na nuvem.
  String? get libModule => switch (this) {
    CompType.lottie => 'lottie',
    CompType.youtube => 'youtube',
    CompType.mapView => 'maps',
    CompType.signIn => 'gauth',
    CompType.adView => 'admob',
    _ => null,
  };

  /// Botões que aceitam estilo ([AppComponent.buttonLook]).
  bool get isButton => this == CompType.button || this == CompType.materialButton;

  /// Classe Java que o Criador escreve dentro do app (no pacote do app).
  bool get ownClass => this == CompType.patternLock || this == CompType.waveSideBar || this == CompType.drawPad;

  /// Classe Java do campo na Activity (o Campo Material é o EditText de dentro).
  String get javaClass => switch (this) {
    CompType.textInput => 'EditText',
    CompType.tabLayout => 'com.google.android.material.tabs.TabLayout',
    CompType.bottomNav => 'com.google.android.material.bottomnavigation.BottomNavigationView',
    CompType.swipeRefresh => 'androidx.swiperefreshlayout.widget.SwipeRefreshLayout',
    CompType.recycler => 'androidx.recyclerview.widget.RecyclerView',
    CompType.viewPager => 'androidx.viewpager.widget.ViewPager',
    CompType.cardView => 'androidx.cardview.widget.CardView',
    CompType.collapsingToolbar => 'com.google.android.material.appbar.CollapsingToolbarLayout',
    CompType.lottie => 'com.airbnb.lottie.LottieAnimationView',
    CompType.patternLock => 'criador.widget.PatternLockView',
    CompType.waveSideBar => 'criador.widget.WaveSideBar',
    CompType.adView => 'com.google.android.gms.ads.AdView',
    CompType.mapView => 'com.google.android.gms.maps.MapView',
    CompType.signIn => 'com.google.android.gms.common.SignInButton',
    CompType.youtube => 'com.pierfrancescosoffritti.androidyoutubeplayer.core.player.views.YouTubePlayerView',
    _ => androidClass,
  };

  /// Eventos que o componente aceita.
  List<EventType> get events => switch (this) {
    CompType.button ||
    CompType.text ||
    CompType.image ||
    CompType.materialButton ||
    CompType.circleImage => [EventType.click, EventType.longClick],
    // layouts também recebem toque (muito usado no Sketchware para "botões" feitos de LinearLayout)
    CompType.linearH || CompType.linearV || CompType.card || CompType.cardView || CompType.relative || CompType.include || CompType.signIn =>
      [EventType.click, EventType.longClick],
    CompType.otp => [EventType.textChange],
    CompType.patternLock => [EventType.patternDone, EventType.patternStart, EventType.patternProgress, EventType.patternClear],
    CompType.waveSideBar => [EventType.letterSelected],
    CompType.input || CompType.textInput || CompType.autoComplete || CompType.multiAutoComplete => [EventType.textChange],
    CompType.search => [EventType.querySubmit, EventType.queryChange],
    CompType.video => [EventType.videoEnd, EventType.videoPrepared, EventType.videoError],
    CompType.calendarView || CompType.datePicker => [EventType.dateChange],
    CompType.timePicker => [EventType.timeChange],
    CompType.tabLayout => [EventType.tabSelected],
    CompType.bottomNav => [EventType.navSelected],
    CompType.swipeRefresh => [EventType.refresh],
    CompType.checkbox || CompType.toggle || CompType.radio => [EventType.change],
    CompType.list || CompType.grid => [EventType.itemClick, EventType.itemLongClick, EventType.bindItem],
    CompType.recycler => [EventType.bindItem],
    CompType.viewPager => [EventType.bindItem, EventType.pageSelected],
    CompType.rating => [EventType.progress],
    CompType.seek => [EventType.progress, EventType.startTouch, EventType.stopTouch],
    CompType.spinner => [EventType.itemSelect, EventType.bindItem],
    _ => const [],
  };

  bool get hasText => const {
    CompType.text,
    CompType.button,
    CompType.input,
    CompType.checkbox,
    CompType.toggle,
    CompType.radio,
    CompType.autoComplete,
    CompType.multiAutoComplete,
    CompType.materialButton,
    CompType.textInput,
    CompType.codeView,
  }.contains(this);

  /// Campo de digitar (EditText e os com sugestões).
  bool get isInput =>
      this == CompType.input || this == CompType.autoComplete || this == CompType.multiAutoComplete || this == CompType.textInput;

  /// Campo com lista de sugestões (usa "items").
  bool get hasSuggestions => this == CompType.autoComplete || this == CompType.multiAutoComplete;

  /// Layouts que guardam outros componentes dentro (como no Sketchware).
  bool get isContainer =>
      this == CompType.linearH ||
      this == CompType.linearV ||
      this == CompType.scrollV ||
      this == CompType.scrollH ||
      this == CompType.radioGroup ||
      this == CompType.card ||
      this == CompType.relative ||
      this == CompType.swipeRefresh ||
      this == CompType.cardView ||
      this == CompType.collapsingToolbar;

  /// Lista com itens (ListView ou GridView).
  bool get isList => this == CompType.list || this == CompType.grid;

  /// Usa uma Custom View para cada item (ListView, GridView, RecyclerView e ViewPager, como no Sketchware).
  /// O Spinner também aceita Custom View (como o spnSetCustomViewData do Sketchware Pro).
  bool get hasItemLayout => isList || this == CompType.recycler || this == CompType.viewPager || this == CompType.spinner;

  /// Layout que põe os filhos lado a lado.
  bool get isRow => this == CompType.linearH || this == CompType.scrollH;

  /// Barra com valor e máximo.
  bool get hasValue => this == CompType.progress || this == CompType.seek || this == CompType.rating;
}

enum EventType {
  click('Ao tocar'),
  change('Ao marcar/desmarcar'),
  itemClick('Ao tocar num item'),
  progress('Ao mudar o valor'),
  itemSelect('Ao escolher um item'),
  bindItem('Ao montar cada item (Custom View)'),
  querySubmit('Ao confirmar a busca'),
  queryChange('Ao digitar na busca'),
  videoEnd('Ao terminar o vídeo'),
  tabSelected('Ao escolher uma aba'),
  navSelected('Ao escolher um item da navegação'),
  refresh('Ao puxar para atualizar'),
  longClick('Ao tocar e segurar'),
  textChange('Ao digitar'),
  pageSelected('Ao mudar de página'),
  itemLongClick('Ao tocar e segurar num item'),
  // eventos extras do Sketchware Pro (ManageEvent)
  startTouch('Ao começar a arrastar'),
  stopTouch('Ao soltar'),
  videoPrepared('Ao ficar pronto o vídeo'),
  videoError('Ao dar erro no vídeo'),
  dateChange('Ao mudar a data'),
  timeChange('Ao mudar a hora'),
  patternDone('Ao terminar o desenho'),
  letterSelected('Ao escolher uma letra'),
  patternStart('Ao começar o desenho'),
  patternProgress('Durante o desenho'),
  patternClear('Ao limpar o desenho');

  const EventType(this.label);
  final String label;
  static EventType from(Object? v) => EventType.values.firstWhere((t) => t.name == v, orElse: () => EventType.click);
}

/// Ações visuais (cada uma vira código Java).
/// Nos textos dá para usar: {id_do_campo} (texto/estado do componente), {num:nome} (número),
/// {salvo:chave} (valor salvo no aparelho) e {item} (item tocado na lista).
enum ActionType {
  toast('Mostrar mensagem rápida', ['text']),
  setText('Mudar texto de um componente', ['target', 'text']),
  clearField('Limpar campo', ['target']),
  show('Mostrar componente', ['target']),
  hide('Esconder componente', ['target']),
  goTo('Ir para outra tela', ['screen']),
  back('Voltar / fechar tela', []),
  dialog('Mostrar caixa de diálogo', ['text', 'text2']),
  openUrl('Abrir link no navegador', ['text']),
  shareText('Compartilhar texto', ['text']),
  vibrate('Vibrar', ['number']),
  save('Salvar valor no aparelho', ['key', 'text']),
  numSet('Definir número', ['key', 'number']),
  numAdd('Somar ao número', ['key', 'number']),
  listAdd('Adicionar item na lista', ['target', 'text']),
  listRemoveItem('Remover item tocado da lista', ['target']),
  listClear('Limpar lista', ['target']),
  webLoad('Carregar página na Página web', ['target', 'text']),
  ifCond('Se… então… senão…', ['cond', 'text', 'text2']),
  java('Código Java', ['code']),
  block('Bloco', []);

  const ActionType(this.label, this.fields);
  final String label;
  final List<String> fields;
  static ActionType from(Object? v) => ActionType.values.firstWhere((t) => t.name == v, orElse: () => ActionType.toast);
}

/// Condições do "Se".
const conditions = {
  'vazio': 'texto está vazio',
  'nao_vazio': 'texto não está vazio',
  'igual': 'texto é igual a',
  'diferente': 'texto é diferente de',
  'contem': 'texto contém',
  'maior': 'número é maior que',
  'menor': 'número é menor que',
  'marcado': 'componente está marcado',
};

class AppAction {
  AppAction({
    required this.type,
    this.target = '',
    this.screen = '',
    this.text = '',
    this.text2 = '',
    this.key = '',
    this.number = 0,
    this.cond = 'nao_vazio',
    this.code = '',
    List<AppAction>? then,
    List<AppAction>? otherwise,
    this.block,
  }) : then = then ?? [],
       otherwise = otherwise ?? [];

  /// Só para type == block.
  Block? block;

  factory AppAction.ofBlock(Block b) => AppAction(type: ActionType.block, block: b);

  ActionType type;
  String target;
  String screen;
  String text;
  String text2;
  String key;
  double number;
  String cond;
  String code;
  List<AppAction> then;
  List<AppAction> otherwise;

  factory AppAction.fromJson(Map<String, dynamic> j) => AppAction(
    type: ActionType.from(j['type']),
    target: '${j['target'] ?? ''}',
    screen: '${j['screen'] ?? ''}',
    text: '${j['text'] ?? ''}',
    text2: '${j['text2'] ?? ''}',
    key: '${j['key'] ?? ''}',
    number: (j['number'] as num?)?.toDouble() ?? 0,
    cond: '${j['cond'] ?? 'nao_vazio'}',
    code: '${j['code'] ?? ''}',
    then: _actions(j['then']),
    otherwise: _actions(j['otherwise'] ?? j['else']),
    block: j['block'] is Map ? Block.fromJson(Map<String, dynamic>.from(j['block'] as Map)) : null,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    if (target.isNotEmpty) 'target': target,
    if (screen.isNotEmpty) 'screen': screen,
    if (text.isNotEmpty) 'text': text,
    if (text2.isNotEmpty) 'text2': text2,
    if (key.isNotEmpty) 'key': key,
    if (number != 0) 'number': number,
    if (type == ActionType.ifCond) 'cond': cond,
    if (code.isNotEmpty) 'code': code,
    if (then.isNotEmpty) 'then': then.map((a) => a.toJson()).toList(),
    if (otherwise.isNotEmpty) 'otherwise': otherwise.map((a) => a.toJson()).toList(),
    if (block != null) 'block': block!.toJson(),
  };

  AppAction copy() => AppAction.fromJson(toJson());

  /// Resumo em uma linha (para a lista de ações).
  String get summary {
    String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';
    return switch (type) {
      ActionType.toast => 'Mensagem: "$text"',
      ActionType.setText => '$target ← "$text"',
      ActionType.clearField => 'Limpar $target',
      ActionType.show => 'Mostrar $target',
      ActionType.hide => 'Esconder $target',
      ActionType.goTo => 'Ir para a tela "$screen"',
      ActionType.back => 'Voltar',
      ActionType.dialog => 'Diálogo "$text"',
      ActionType.openUrl => 'Abrir $text',
      ActionType.shareText => 'Compartilhar "$text"',
      ActionType.vibrate => 'Vibrar ${n(number)} ms',
      ActionType.save => 'Salvar "$key" = "$text"',
      ActionType.numSet => '$key = ${n(number)}',
      ActionType.numAdd => '$key += ${n(number)}',
      ActionType.listAdd => '$target + "$text"',
      ActionType.listRemoveItem => 'Remover item de $target',
      ActionType.listClear => 'Limpar $target',
      ActionType.webLoad => '$target abre $text',
      ActionType.ifCond =>
        'Se "$text" ${conditions[cond] ?? cond}${const {'vazio', 'nao_vazio', 'marcado'}.contains(cond) ? '' : ' "$text2"'}',
      ActionType.java => 'Java: ${code.split('\n').first}',
      ActionType.block => block?.render() ?? 'Bloco',
    };
  }
}

List<AppAction> _actions(Object? v) =>
    (v as List? ?? const []).whereType<Map>().map((m) => AppAction.fromJson(Map<String, dynamic>.from(m))).toList();

class AppComponent {
  AppComponent({
    required this.id,
    required this.type,
    this.text = '',
    this.hint = '',
    this.textSize = 16,
    this.bold = false,
    this.color = 0,
    this.background = 0,
    this.align = 'start',
    this.items = '',
    this.saveItems = false,
    this.height = 0,
    this.padding = 8,
    this.weight = 0,
    this.value = 0,
    this.max = 100,
    this.itemLayout = '',
    this.columns = 2,
    this.width = '',
    this.margin = -1,
    this.layoutGravity = '',
    this.lines = 0,
    this.italic = false,
    this.bgImage = '',
    this.rotation = 0,
    this.alpha = 1,
    this.translationX = 0,
    this.translationY = 0,
    this.scaleX = 1,
    this.scaleY = 1,
    this.paddingSides,
    this.marginSides,
    Map<String, String>? customAttrs,
    this.buttonLook,
    Map<EventType, List<AppAction>>? events,
    List<AppComponent>? children,
  }) : customAttrs = customAttrs ?? {},
       events = events ?? {},
       children = children ?? [];

  String id;
  CompType type;
  String text;
  String hint;
  double textSize;
  bool bold;
  int color; // ARGB; 0 = cor do tema
  int background; // 0 = padrão
  String align; // start | center | end, ou combinação com "|" (ex.: center_vertical|end, top|start)
  String items; // lista: um item por linha
  bool saveItems; // lista: guarda os itens no aparelho
  double height; // web/espaço/lista/layouts (dp); 0 = automático; -1 = match_parent
  int padding; // layouts: espaço interno (dp)
  double weight; // peso dentro de um Linear (0 = tamanho do conteúdo)
  int value; // barra de progresso/deslizante: valor atual
  int max; // barra de progresso/deslizante: máximo
  int columns; // grade: colunas
  String itemLayout; // lista: Custom View usada em cada item ('' = texto simples)
  // propriedades do painel "Básico" (como no Sketchware Pro)
  String width; // '' = padrão | match | wrap | número (dp)
  int margin; // -1 = padrão (8dp em cima); senão margem em todos os lados (dp)
  String layoutGravity; // '' | start | center | end | top | bottom | center_horizontal | center_vertical
  int lines; // 0 = livre
  bool italic;
  String bgImage; // imagem do projeto usada como fundo ('' = nenhuma)
  double rotation, alpha, translationX, translationY, scaleX, scaleY;

  /// Padding/margem diferentes em cada lado: [esquerda, cima, direita, baixo] em dp (null = igual em todos).
  List<int>? paddingSides, marginSides;

  /// Partes aceitas em [align] (gravidade do conteúdo).
  static const gravityParts = ['start', 'end', 'center', 'center_horizontal', 'top', 'bottom', 'center_vertical'];

  /// Gravidade do conteúdo válida para o XML (as partes desconhecidas são ignoradas).
  String get gravityXml {
    final parts = align.split('|').where(gravityParts.contains).toSet().toList();
    return parts.isEmpty ? 'start' : parts.join('|');
  }

  /// Só a parte horizontal da gravidade: start | center | end.
  String get alignH {
    final parts = align.split('|');
    if (parts.contains('center') || parts.contains('center_horizontal')) return 'center';
    if (parts.contains('end')) return 'end';
    return 'start';
  }

  /// Tem parte vertical (top/bottom/center_vertical ou center)?
  /// Filhos lado a lado: Linear(H), Scroll(H) e RadioGroup horizontal (o padrão do Pro).
  bool get rowLayout => type.isRow || (type == CompType.radioGroup && customAttrs['android:orientation'] == 'horizontal');

  bool get alignHasVertical => align.split('|').any((x) => x == 'top' || x == 'bottom' || x == 'center_vertical' || x == 'center');

  /// Padding efetivo de cada lado (esquerda, cima, direita, baixo).
  List<int> get pads => paddingSides ?? [padding, padding, padding, padding];

  /// Atributos XML extras (ex.: android:letterSpacing → 0.1).
  Map<String, String> customAttrs;

  /// Estilo do botão (cantos, borda, sombra, degradê, toque); null = o botão comum.
  ButtonLook? buttonLook;
  Map<EventType, List<AppAction>> events;

  /// Include: eventos dos widgets da Custom View incluída, por id de dentro (ex.: "titulo" -> Ao tocar...).
  Map<String, Map<EventType, List<AppAction>>> includeEvents = {};

  /// Widget de dentro de um include (não é salvo): id do include e id original na Custom View.
  String includeOf = '', innerId = '';
  bool get isIncluded => includeOf.isNotEmpty;

  /// Nome de atributo aceito em "Atributos personalizados".
  static final validAttr = RegExp(r'^(?:(?:android|app):[A-Za-z][A-Za-z0-9_]{0,60}|style)$');

  /// Componentes dentro (só Linear/Scroll).
  List<AppComponent> children;

  static final validId = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,59}$');

  factory AppComponent.fromJson(Map<String, dynamic> j) {
    final ev = <EventType, List<AppAction>>{};
    final raw = j['events'];
    if (raw is Map) {
      raw.forEach((k, v) => ev[EventType.from(k)] = _actions(v));
    } else if (raw is List) {
      for (final e in raw.whereType<Map>()) {
        ev[EventType.from(e['event'])] = _actions(e['actions']);
      }
    }
    return AppComponent(
      id: '${j['id'] ?? 'comp'}',
      type: CompType.from(j['type']),
      text: '${j['text'] ?? ''}',
      hint: '${j['hint'] ?? ''}',
      textSize: (j['textSize'] as num?)?.toDouble() ?? 16,
      bold: j['bold'] == true,
      color: _color(j['color'], 0),
      background: _color(j['background'], 0),
      align: '${j['align'] ?? 'start'}',
      items: '${j['items'] ?? ''}',
      saveItems: j['saveItems'] == true,
      height: (j['height'] as num?)?.toDouble() ?? 0,
      padding: (j['padding'] as num?)?.toInt() ?? 8,
      weight: (j['weight'] as num?)?.toDouble() ?? 0,
      value: (j['value'] as num?)?.toInt() ?? 0,
      max: (j['max'] as num?)?.toInt() ?? 100,
      itemLayout: '${j['itemLayout'] ?? ''}',
      columns: ((j['columns'] as num?)?.toInt() ?? 2).clamp(1, 12),
      width: '${j['width'] ?? ''}',
      margin: (j['margin'] as num?)?.toInt() ?? -1,
      layoutGravity: '${j['layoutGravity'] ?? ''}',
      lines: (j['lines'] as num?)?.toInt() ?? 0,
      italic: j['italic'] == true,
      bgImage: '${j['bgImage'] ?? ''}',
      rotation: (j['rotation'] as num?)?.toDouble() ?? 0,
      alpha: ((j['alpha'] as num?)?.toDouble() ?? 1).clamp(0, 1),
      translationX: (j['translationX'] as num?)?.toDouble() ?? 0,
      translationY: (j['translationY'] as num?)?.toDouble() ?? 0,
      scaleX: (j['scaleX'] as num?)?.toDouble() ?? 1,
      scaleY: (j['scaleY'] as num?)?.toDouble() ?? 1,
      paddingSides: _sides(j['paddingSides']),
      marginSides: _sides(j['marginSides']),
      customAttrs: {
        for (final e in (j['customAttrs'] as Map? ?? const {}).entries)
          if (validAttr.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      buttonLook: CompType.from(j['type']).isButton ? ButtonLook.decode(j['buttonStyle']) : null,
      events: ev,
      children: (j['children'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => AppComponent.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    )..includeEvents = {
        for (final e in ((j['includeEvents'] as Map?) ?? const {}).entries)
          if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) EventType.from(x.key): _actions(x.value)},
      };
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'text': text,
    if (hint.isNotEmpty) 'hint': hint,
    'textSize': textSize,
    if (bold) 'bold': true,
    'color': color,
    if (background != 0) 'background': background,
    'align': align,
    if (items.isNotEmpty) 'items': items,
    if (saveItems) 'saveItems': true,
    if (height != 0) 'height': height,
    if (type.isContainer) 'padding': padding,
    if (weight != 0) 'weight': weight,
    if (type.hasValue) 'value': value,
    if (type.hasValue) 'max': max,
    if (itemLayout.isNotEmpty) 'itemLayout': itemLayout,
    if (type == CompType.grid) 'columns': columns,
    if (width.isNotEmpty) 'width': width,
    if (margin >= 0) 'margin': margin,
    if (!type.isContainer && padding != 8) 'padding': padding,
    if (layoutGravity.isNotEmpty) 'layoutGravity': layoutGravity,
    if (lines > 0) 'lines': lines,
    if (italic) 'italic': true,
    if (bgImage.isNotEmpty) 'bgImage': bgImage,
    if (rotation != 0) 'rotation': rotation,
    if (alpha != 1) 'alpha': alpha,
    if (translationX != 0) 'translationX': translationX,
    if (translationY != 0) 'translationY': translationY,
    if (scaleX != 1) 'scaleX': scaleX,
    if (scaleY != 1) 'scaleY': scaleY,
    if (paddingSides != null) 'paddingSides': paddingSides,
    if (marginSides != null) 'marginSides': marginSides,
    if (customAttrs.isNotEmpty) 'customAttrs': customAttrs,
    if (buttonLook != null) 'buttonStyle': buttonLook!.encode(),
    if (children.isNotEmpty) 'children': children.map((c) => c.toJson()).toList(),
    if (events.isNotEmpty) 'events': {for (final e in events.entries) e.key.name: e.value.map((a) => a.toJson()).toList()},
    if (includeEvents.values.any((m) => m.values.any((l) => l.isNotEmpty)))
      'includeEvents': {
        for (final e in includeEvents.entries)
          if (e.value.values.any((l) => l.isNotEmpty))
            e.key: {for (final x in e.value.entries) if (x.value.isNotEmpty) x.key.name: x.value.map((a) => a.toJson()).toList()},
      },
  };

  AppComponent copy() => AppComponent.fromJson(toJson());
}

/// Lista de 4 lados (esquerda, cima, direita, baixo), cada um de 0 a 500 dp; null se inválida.
List<int>? _sides(Object? v) {
  if (v is! List || v.length != 4) return null;
  final r = [for (final x in v) x is num ? x.toInt().clamp(0, 500) : -1];
  return r.contains(-1) ? null : r;
}

/// Cor em int ARGB ou texto "#RRGGBB"/"#AARRGGBB".
int _color(Object? v, int fallback) {
  if (v is num) return v.toInt();
  if (v is String && v.startsWith('#')) {
    var h = v.substring(1);
    if (h.length == 6) h = 'FF$h';
    return int.tryParse(h, radix: 16) ?? fallback;
  }
  return fallback;
}

int parseColor(Object? v, int fallback) => _color(v, fallback);

/// "More Block" (como no Sketchware): um bloco criado na tela, com parâmetros.
/// spec ex.: "mostrar %s.texto vezes %d.n" -> método `_mostrar(final String _texto, final double _n)`.
class ScreenFunc {
  ScreenFunc({required this.name, required this.spec, List<AppAction>? actions, this.returns = ''}) : actions = actions ?? [];

  String name;
  String spec;
  List<AppAction> actions;

  /// O que o bloco devolve (como os tipos de More Block do Sketchware Pro):
  /// '' = nada (executa ações), 'b' = verdadeiro/falso, 'd' = número, 's' = texto.
  String returns;

  static const returnTypes = {'': 'Nada (executa ações)', 'b': 'Boolean (verdadeiro/falso)', 'd': 'Número', 's': 'Texto (String)'};

  /// Tipo Java do retorno.
  String get javaReturn => switch (returns) {
    'b' => 'boolean',
    'd' => 'double',
    's' => 'String',
    _ => 'void',
  };

  /// Valor devolvido se o corpo terminar sem "devolver".
  String get defaultReturn => switch (returns) {
    'b' => 'false',
    'd' => '0',
    's' => '""',
    _ => '',
  };

  static final validName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,40}$');

  /// Parâmetros: (tipo do token sem %, nome). Tipos: s, d, b, m.view, m.listStr...
  List<(String, String)> get params => [for (final m in moreBlockParam.allMatches(spec)) (m.group(1)!, m.group(2)!)];

  /// Problema na definição (null = ok).
  String? get problem {
    if (!validName.hasMatch(name)) return 'nome inválido "$name"';
    final seen = <String>{};
    for (final (k, n) in params) {
      if (!seen.add(n)) return 'parâmetro repetido "$n"';
      if (javaParamType(k) == null) return 'tipo de parâmetro "%$k" ainda não é suportado';
    }
    return null;
  }

  /// Tipo Java de um parâmetro.
  static String? javaParamType(String k) => switch (k) {
    's' => 'String',
    'd' => 'double',
    'b' => 'boolean',
    'm.view' => 'View',
    'm.textview' => 'TextView',
    'm.edittext' => 'EditText',
    'm.imageview' => 'ImageView',
    'm.listview' => 'AbsListView',
    'm.spinner' => 'Spinner',
    'm.checkbox' || 'm.compoundButton' => 'CompoundButton',
    'm.switch' => 'Switch',
    'm.seekbar' => 'SeekBar',
    'm.progressbar' => 'ProgressBar',
    'm.webview' => 'WebView',
    'm.varStr' => 'String',
    'm.varInt' => 'double',
    'm.varBool' => 'boolean',
    'm.varMap' => 'HashMap<String, Object>',
    'm.listStr' => 'ArrayList<String>',
    'm.listInt' => 'ArrayList<Double>',
    'm.listMap' => 'ArrayList<HashMap<String, Object>>',
    // demais tipos do Sketchware Pro (a/a/a/mq.java b() e e()), com as classes que o Criador gera
    'm.intent' => 'Intent',
    'm.file' => 'SharedPreferences',
    'm.calendar' => 'Calendar',
    'm.vibrator' => 'Vibrator',
    'm.timer' => 'TimerTask',
    'm.dialog' => 'AlertDialog.Builder',
    'm.mediaplayer' => 'MediaPlayer',
    'm.soundpool' => 'SoundPool',
    'm.objectanimator' => 'ObjectAnimator',
    'm.firebase' => 'DatabaseReference',
    'm.firebaseauth' => 'FirebaseAuth',
    'm.firebasestorage' => 'StorageReference',
    'm.gyroscope' => 'android.hardware.SensorManager',
    'm.camera' || 'm.filepicker' => 'Intent',
    'm.requestnetwork' => 'RequestNetwork',
    'm.tts' || 'm.texttospeech' => 'TextToSpeech',
    'm.stt' || 'm.speechtotext' => 'SpeechRecognizer',
    'm.bluetoothconnect' => 'BluetoothConnect',
    'm.locationmanager' => 'android.location.LocationManager',
    'm.progressdialog' => 'ProgressDialog',
    'm.timepickerdialog' => 'TimePickerDialog',
    'm.list' => 'ArrayList',
    'm.menuitem' || 'm.MenuItem' => 'MenuItem',
    'm.listSpn' => 'AdapterView',
    'm.calendarview' => 'CalendarView',
    'm.radiobutton' => 'RadioButton',
    'm.ratingbar' => 'RatingBar',
    'm.videoview' => 'VideoView',
    'm.searchview' => 'SearchView',
    'm.gridview' => 'GridView',
    'm.actv' => 'AutoCompleteTextView',
    'm.mactv' => 'MultiAutoCompleteTextView',
    'm.radiogroup' => 'RadioGroup',
    'm.cardview' => 'View',
    'm.circleimageview' => 'ImageView',
    'm.recyclerview' => 'androidx.recyclerview.widget.RecyclerView',
    'm.viewpager' => 'androidx.viewpager.widget.ViewPager',
    'm.color' || 'm.ResString' || 'm.ResColor' || 'm.ResStyle' || 'm.ResDimen' || 'm.ResArray' || 'm.ResBool' || 'm.ResInteger' => 'int',
    _ => null,
  };

  /// Tipo do valor ao ler o parâmetro (s, d, b ou '' para objetos).
  static String argType(String k) => switch (k) {
    's' || 'm.varStr' => 's',
    'd' || 'm.varInt' => 'd',
    'b' || 'm.varBool' => 'b',
    _ => '',
  };

  factory ScreenFunc.fromJson(Map<String, dynamic> j) => ScreenFunc(
    name: '${j['name'] ?? 'bloco'}',
    spec: '${j['spec'] ?? j['name'] ?? ''}',
    actions: _actions(j['actions']),
    returns: const {'b', 'd', 's'}.contains(j['returns']) ? '${j['returns']}' : '',
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'spec': spec,
    if (returns.isNotEmpty) 'returns': returns,
    if (actions.isNotEmpty) 'actions': actions.map((a) => a.toJson()).toList(),
  };
}

/// Pilha de blocos solta na área de blocos (posição em pixels da área).
class LooseStack {
  LooseStack({this.x = 0, this.y = 0, List<AppAction>? actions}) : actions = actions ?? [];
  double x, y;
  List<AppAction> actions;

  factory LooseStack.fromJson(Map<String, dynamic> j) => LooseStack(
    x: ((j['x'] as num?)?.toDouble() ?? 0).clamp(0, 20000).toDouble(),
    y: ((j['y'] as num?)?.toDouble() ?? 0).clamp(0, 20000).toDouble(),
    actions: _actions(j['actions']),
  );

  Map<String, dynamic> toJson() => {'x': x.roundToDouble(), 'y': y.roundToDouble(), 'actions': actions.map((a) => a.toJson()).toList()};
}

/// Tipos de tela do Sketchware Pro. O final do nome diz o tipo ("home_fragment" é um Fragment).
enum ScreenType {
  activity('Activity', '', 'Tela inteira do app'),
  fragment('Fragment', '_fragment', 'Pedaço de tela: aparece dentro de outra tela (abas, ViewPager)'),
  dialogFragment('DialogFragment', '_dialog_fragment', 'Janela que abre por cima da tela'),
  bottomSheet('BottomSheet', '_bottomdialog_fragment', 'Painel que sobe de baixo da tela');

  const ScreenType(this.label, this.suffix, this.hint);
  final String label;
  final String suffix;
  final String hint;

  /// Abre por cima da tela com show().
  bool get isDialog => this == dialogFragment || this == bottomSheet;

  static ScreenType of(String name) => switch (name) {
    _ when name.endsWith('_bottomdialog_fragment') => bottomSheet,
    _ when name.endsWith('_dialog_fragment') => dialogFragment,
    _ when name.endsWith('_fragment') => fragment,
    _ => activity,
  };

  /// Nome sem o final do tipo ("home_fragment" -> "home").
  String shortName(String name) =>
      suffix.isNotEmpty && name.endsWith(suffix) ? name.substring(0, name.length - suffix.length) : name;
}

class AppScreen {
  AppScreen({
    required this.name,
    this.title = '',
    List<AppComponent>? components,
    List<AppAction>? onOpen,
    List<ScreenVar>? vars,
    List<ScreenFunc>? funcs,
    this.fab = false,
    this.toolbar = true,
    this.statusBar = true,
    this.orientation = 2,
    this.keyboard = 0,
    this.rootScroll = false,
    this.background = 0,
    this.rootId = '',
    this.rootPadding,
    List<AppAction>? onFab,
    List<String>? imports,
    Map<String, List<AppAction>>? activityEvents,
    Map<String, List<LooseStack>>? looseBlocks,
    this.drawer = '',
    Map<String, Map<EventType, List<AppAction>>>? drawerEvents,
  }) : onFab = onFab ?? [],
       drawerEvents = drawerEvents ?? {},
       looseBlocks = looseBlocks ?? {},
       activityEvents = activityEvents ?? {},
       imports = imports ?? [],
       components = components ?? [],
       onOpen = onOpen ?? [],
       vars = vars ?? [],
       funcs = funcs ?? [];

  String name; // main, cadastro...
  String title;
  List<AppComponent> components;
  List<AppAction> onOpen;

  /// Variáveis, listas e componentes não visuais (usados pelos blocos).
  List<ScreenVar> vars;

  /// "More Blocks": blocos que você cria nesta tela (viram métodos Java).
  List<ScreenFunc> funcs;

  /// Botão flutuante redondo (FAB) no canto da tela, como no Sketchware.
  bool fab;

  /// Barra do app no topo (Toolbar) e barra de status do Android (desligada = tela cheia), como em "Edit main" do Pro.
  bool toolbar;
  bool statusBar;

  /// Orientação da tela (como no Sketchware): 0 retrato, 1 paisagem, 2 as duas.
  int orientation;

  /// Teclado ao abrir a tela: 0 sem definir, 1 visível, 2 escondido.
  int keyboard;

  /// A tela inteira rola (raiz ScrollView, como o "view_root" do Sketchware Pro), mesmo no layout livre.
  bool rootScroll;

  /// Menu lateral (Drawer, como no Sketchware Pro): nome da Custom View que aparece ao deslizar da esquerda
  /// ('' = sem menu lateral). Os widgets dela entram na tela como "_drawer_" + id, como no Sketchware Pro.
  String drawer;

  /// Eventos dos widgets do menu lateral (id do widget -> eventos).
  Map<String, Map<EventType, List<AppAction>>> drawerEvents;

  /// Id do container do menu lateral no layout gerado (o mesmo do Sketchware Pro).
  static const navViewId = '_nav_view';

  /// Os widgets do menu lateral aparecem na tela como "_drawer_" + id (igual ao Java do Sketchware Pro).
  static const drawerPrefix = '_drawer_';

  /// Cor de fundo da tela (0 = a do tema).
  int background;

  /// Ações ao tocar no FAB.
  List<AppAction> onFab;

  /// Nome do layout principal de um projeto importado (ex.: "linear1"), que vira a raiz da tela.
  /// O código Java pode citá-lo; o gerador cria um campo com esse nome apontando para a raiz.
  String rootId;

  /// Espaço interno do layout principal (esquerda, cima, direita, baixo) no layout livre; null = nenhum.
  List<int>? rootPadding;

  static List<int>? _padding(Object? v) =>
      v is List && v.length == 4 && v.every((x) => x is num) ? [for (final x in v) (x as num).toInt().clamp(0, 500)] : null;

  /// Eventos da tela (como os "Activity events" do Sketchware): onBackPressed, onStart, onResume…
  Map<String, List<AppAction>> activityEvents;
  static const activityEventNames = {
    'onBackPressed': 'Ao apertar voltar',
    'onStart': 'Ao começar (onStart)',
    'onResume': 'Ao voltar para a tela (onResume)',
    'onPause': 'Ao sair da tela (onPause)',
    'onStop': 'Ao parar (onStop)',
    'onDestroy': 'Ao fechar a tela (onDestroy)',
    'onCreateOptionsMenu': 'Ao criar o menu (onCreateOptionsMenu)',
    'onOptionsItemSelected': 'Ao escolher um item do menu (onOptionsItemSelected)',
    'onPostCreate': 'Depois de criar a tela (onPostCreate)',
    'onActivityResult': 'Ao voltar de outra tela com resultado (onActivityResult)',
  };

  /// Argumentos dos eventos da tela (nome -> variável Java). Os com "@" não viram bloco, só liberam blocos (ex.: menu).
  static Map<String, String> activityEventArgs(String n) => switch (n) {
    'onCreateOptionsMenu' => const {'@menu': 'menu'},
    'onOptionsItemSelected' => const {'id': '_id', 'title': '_title'},
    _ => const {},
  };

  /// Blocos soltos no editor de cada evento (chave = título do evento), como no Sketchware Pro:
  /// ficam parados na área de blocos e não entram no app até serem encaixados.
  Map<String, List<LooseStack>> looseBlocks;

  /// Linhas "import" extras no Java da tela (o evento "Import" do Sketchware Pro), ex.: com.google.android.material.dialog.MaterialAlertDialogBuilder.
  List<String> imports;
  static final validImport = RegExp(r'^(static\s+)?[A-Za-z_]\w*(\.[A-Za-z_]\w*)+(\.\*)?$');

  ScreenFunc? func(String name) => funcs.where((f) => f.name == name).firstOrNull;

  static final validName = RegExp(r'^[a-z][a-z0-9_]{0,59}$');
  String get activity => '${name.split('_').map((s) => s.isEmpty ? '' : '${s[0].toUpperCase()}${s.substring(1)}').join()}Activity';

  /// Tipo da tela (Activity, Fragment, DialogFragment, BottomSheet). Como no Sketchware Pro, vem do final do nome.
  ScreenType get type => ScreenType.of(name);

  /// Não é uma Activity: aparece dentro de outra tela ou por cima dela.
  bool get isFragment => type != ScreenType.activity;

  factory AppScreen.fromJson(Map<String, dynamic> j) => AppScreen(
    name: '${j['name'] ?? 'main'}',
    title: '${j['title'] ?? ''}',
    components: (j['components'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => AppComponent.fromJson(Map<String, dynamic>.from(m)))
        .toList(),
    onOpen: _actions(j['onOpen']),
    vars: (j['vars'] as List? ?? const []).whereType<Map>().map((m) => ScreenVar.fromJson(Map<String, dynamic>.from(m))).toList(),
    funcs: (j['funcs'] as List? ?? const []).whereType<Map>().map((m) => ScreenFunc.fromJson(Map<String, dynamic>.from(m))).toList(),
    fab: j['fab'] == true,
    toolbar: j['toolbar'] != false,
    statusBar: j['statusBar'] != false,
    orientation: ((j['orientation'] as num?)?.toInt() ?? 2).clamp(0, 2),
    keyboard: ((j['keyboard'] as num?)?.toInt() ?? 0).clamp(0, 2),
    rootScroll: j['rootScroll'] == true,
    background: (j['background'] as num?)?.toInt() ?? 0,
    rootId: RegExp(r'^[A-Za-z_]\w{0,60}$').hasMatch('${j['rootId'] ?? ''}') ? '${j['rootId']}' : '',
    rootPadding: _padding(j['rootPadding']),
    onFab: _actions(j['onFab']),
    imports: [
      for (final x in (j['imports'] as List? ?? const []))
        if (validImport.hasMatch('$x'.trim())) '$x'.trim(),
    ],
    activityEvents: {
      for (final e in ((j['activityEvents'] as Map?) ?? const {}).entries)
        if (activityEventNames.containsKey('${e.key}')) '${e.key}': _actions(e.value),
    },
    looseBlocks: {
      for (final e in ((j['looseBlocks'] as Map?) ?? const {}).entries)
        '${e.key}': [for (final m in (e.value as List? ?? const []).whereType<Map>()) LooseStack.fromJson(Map<String, dynamic>.from(m))]
          ..removeWhere((l) => l.actions.isEmpty),
    }..removeWhere((k, v) => v.isEmpty),
    drawer: RegExp(r'^[a-z_][a-z0-9_]{0,60}$').hasMatch('${j['drawer'] ?? ''}') ? '${j['drawer']}' : '',
    drawerEvents: {
      for (final e in ((j['drawerEvents'] as Map?) ?? const {}).entries)
        if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) EventType.from(x.key): _actions(x.value)},
    },
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'title': title,
    'components': components.map((c) => c.toJson()).toList(),
    if (onOpen.isNotEmpty) 'onOpen': onOpen.map((a) => a.toJson()).toList(),
    if (vars.isNotEmpty) 'vars': vars.map((v) => v.toJson()).toList(),
    if (funcs.isNotEmpty) 'funcs': funcs.map((f) => f.toJson()).toList(),
    if (fab) 'fab': true,
    if (!toolbar) 'toolbar': false,
    if (!statusBar) 'statusBar': false,
    if (orientation != 2) 'orientation': orientation,
    if (keyboard != 0) 'keyboard': keyboard,
    if (rootScroll) 'rootScroll': true,
    if (background != 0) 'background': background,
    if (rootId.isNotEmpty) 'rootId': rootId,
    if (rootPadding != null) 'rootPadding': rootPadding,
    if (onFab.isNotEmpty) 'onFab': onFab.map((a) => a.toJson()).toList(),
    if (imports.isNotEmpty) 'imports': imports,
    if (drawer.isNotEmpty) 'drawer': drawer,
    if (drawerEvents.values.any((m) => m.values.any((l) => l.isNotEmpty)))
      'drawerEvents': {
        for (final e in drawerEvents.entries)
          if (e.value.values.any((l) => l.isNotEmpty))
            e.key: {for (final x in e.value.entries) if (x.value.isNotEmpty) x.key.name: x.value.map((a) => a.toJson()).toList()},
      },
    if (activityEvents.values.any((l) => l.isNotEmpty))
      'activityEvents': {
        for (final e in activityEvents.entries)
          if (e.value.isNotEmpty) e.key: e.value.map((a) => a.toJson()).toList(),
      },
    if (looseBlocks.values.any((l) => l.isNotEmpty))
      'looseBlocks': {
        for (final e in looseBlocks.entries)
          if (e.value.isNotEmpty) e.key: e.value.map((l) => l.toJson()).toList(),
      },
  };

  /// Todos os componentes, inclusive os de dentro dos layouts (ordem da tela).
  /// Projeto dono da tela (não é salvo): usado para achar a Custom View de um include.
  AppProject? owner;

  /// Todos os componentes, inclusive os de dentro dos layouts e os widgets de cada include
  /// (com id "include_widget", como no Sketchware-IA: cada cópia tem os seus).
  List<AppComponent> get all {
    final out = <AppComponent>[];
    void walk(List<AppComponent> l) {
      for (final c in l) {
        out.add(c);
        walk(c.children);
        if (c.type == CompType.include) out.addAll(includedOf(c));
      }
    }

    walk(components);
    out.addAll(drawerWidgets());
    return out;
  }

  /// Widgets do menu lateral (cópias com o id original; os eventos ficam em [drawerEvents]).
  List<AppComponent> drawerWidgets() {
    if (drawer.isEmpty) return const [];
    final v = owner?.customView(drawer);
    if (v == null || identical(v, this)) return const [];
    final out = <AppComponent>[];
    void walk(List<AppComponent> l) {
      for (final c in l) {
        final x = c.copy()
          ..children = []
          ..id = '$drawerPrefix${c.id}'
          ..includeOf = navViewId
          ..innerId = c.id;
        x.events = drawerEvents.putIfAbsent(c.id, () => {});
        out.add(x);
        walk(c.children);
      }
    }

    v.owner ??= owner;
    walk(v.components);
    return out;
  }

  /// Widgets de um include (cópias com id prefixado; os eventos ficam guardados no próprio include).
  List<AppComponent> includedOf(AppComponent inc, [int depth = 0]) {
    final v = owner?.customView(inc.itemLayout);
    if (v == null || identical(v, this) || depth > 3) return const [];
    final out = <AppComponent>[];
    void walk(List<AppComponent> l) {
      for (final c in l) {
        final x = c.copy()
          ..children = []
          ..id = '${inc.id}_${c.id}'
          ..includeOf = inc.id
          ..innerId = c.id;
        x.events = inc.includeEvents.putIfAbsent(c.id, () => {});
        out.add(x);
        walk(c.children);
        if (c.type == CompType.include) {
          for (final y in v.includedOf(c, depth + 1)) {
            out.add(y
              ..id = '${inc.id}_${y.id}'
              ..includeOf = inc.id);
          }
        }
      }
    }

    v.owner ??= owner;
    walk(v.components);
    return out;
  }

  AppComponent? find(String id) => all.where((c) => c.id == id).firstOrNull;

  /// A lista (da tela ou de um layout) que contém [c].
  List<AppComponent>? listOf(AppComponent c) {
    if (components.contains(c)) return components;
    for (final x in all) {
      if (x.children.contains(c)) return x.children;
    }
    return null;
  }

  /// O layout que contém [c] (null = está direto na tela).
  AppComponent? parentOf(AppComponent c) => all.where((x) => x.children.contains(c)).firstOrNull;

  /// Um id livre do tipo "botao2".
  String freeId(String base) {
    final ids = all.map((c) => c.id).toSet();
    var n = 1;
    while (ids.contains('$base$n')) {
      n++;
    }
    return '$base$n';
  }
}

/// Tipo de projeto: o que a IA e o diagnóstico levam em conta.
enum AppTarget {
  /// APK gerado pelo próprio Criador: pode usar tudo que o Criador compila (classes Java, AndroidX, Material 3…).
  apk('APK do Criador', 'Sem as limitações do Sketchware: compila direto no Criador.'),

  /// Projeto para abrir no Sketchware Pro (.swb): a IA só usa o que o Sketchware Pro entende.
  sketchware('Sketchware Pro (.swb)', 'Tudo no formato do Sketchware Pro, para exportar e rodar lá sem erro.');

  const AppTarget(this.label, this.help);
  final String label;
  final String help;

  static AppTarget from(Object? v) => values.where((t) => t.name == '$v').firstOrNull ?? apk;
}

class AppProject {
  AppProject({
    required this.id,
    required this.name,
    String? packageName,
    this.versionName = '1.0',
    this.versionCode = 1,
    this.color = 0xFF3F51B5,
    this.darkTheme = false,
    this.followSystemTheme = false,
    this.nightColor = 0,
    this.freeLayout = false,
    this.useAndroidx = false,
    this.material3 = false,
    this.themePalette = false,
    this.secondaryColor = 0,
    this.tertiaryColor = 0,
    this.highContrast = false,
    this.dynamicColors = false,
    this.target = AppTarget.apk,
    this.crashScreen = true,
    this.number = 0,
    List<AppScreen>? screens,
    DateTime? updatedAt,
    this.icon = '',
    List<CustomBlock>? customBlocks,
    Map<String, String>? images,
    Map<String, String>? sounds,
    List<AppScreen>? customViews,
    Map<String, String>? fonts,
    Map<String, String>? assets,
    Map<String, Motion>? motions,
    Map<String, String>? javaFiles,
    Map<String, String>? resFiles,
    List<String>? permissions,
    this.manifestTop = '',
    this.manifestApp = '',
    List<Map<String, String>>? manifestAttrs,
    Map<String, String>? activityXml,
    this.launcher = '',
    this.firebaseUrl = '',
    this.firebaseApiKey = '',
    this.firebaseBucket = '',
    this.firebaseAppId = '',
    this.firebaseOff = false,
    this.admobOn = false,
    this.admobAppId = '',
    this.admobBanner = '',
    this.admobInterstitial = '',
    this.admobRewarded = '',
    this.mapsOn = false,
    this.mapsApiKey = '',
    List<String>? localLibs,
    Map<String, String>? nativeLibs,
    Map<String, String>? kotlinFiles,
    Map<String, String>? jars,
    Map<String, String>? proguard,
    this.proguardRules = '',
  }) : manifestAttrs = manifestAttrs ?? [],
       activityXml = activityXml ?? {},
       localLibs = localLibs ?? [],
       nativeLibs = nativeLibs ?? {},
       kotlinFiles = kotlinFiles ?? {},
       jars = jars ?? {},
       proguard = proguard ?? {},
       customBlocks = customBlocks ?? [],
       fonts = fonts ?? {},
       assets = assets ?? {},
       motions = motions ?? {},
       javaFiles = javaFiles ?? {},
       resFiles = resFiles ?? {},
       permissions = permissions ?? [],
       sounds = sounds ?? {},
       customViews = customViews ?? [],
       images = images ?? {},
       packageName = packageName ?? defaultPackage(name),
       screens = screens ?? [AppScreen(name: 'main')],
       updatedAt = updatedAt ?? DateTime.now() {
    link();
  }

  /// Liga cada tela/Custom View ao projeto (para os includes acharem o layout incluído).
  void link() {
    for (final s in [...screens, ...customViews]) {
      s.owner = this;
    }
  }

  String id;
  String name;
  String packageName;
  String versionName;
  int versionCode;
  int color;
  bool darkTheme;

  /// O app segue o tema do celular (claro de dia, escuro com o modo escuro ligado): gera res/values-night.
  /// [darkTheme] fica sendo só o que o editor mostra.
  bool followSystemTheme;

  /// Cor do app no modo escuro do celular (0 = a mesma [color]). Só vale com [followSystemTheme].
  int nightColor;

  int get colorAtNight => nightColor == 0 ? color : nightColor;

  /// Layout livre (como no Sketchware Pro): a tela não ganha ScrollView, padding nem margens automáticas,
  /// e os widgets ficam do tamanho do conteúdo. O usuário arrasta Linear/ScrollView se quiser.
  bool freeLayout;

  /// Usa AppCompat e Material (bibliotecas AndroidX) mesmo sem widgets que precisem.
  bool useAndroidx;

  /// Tema Material 3 (Theme.Material3, como o "Material 3" do Library Manager do Sketchware Pro).
  /// Liga o AppCompat/Material junto.
  bool material3;

  /// Material 3 com a paleta completa (três cores, fundos e textos com contraste). Projetos antigos ficam
  /// desligados, para não mudarem de cara sozinhos; ligar o Material 3 liga junto.
  bool themePalette;

  /// Segunda e terceira cor da paleta (0 = tirada da cor do app).
  int secondaryColor, tertiaryColor;

  /// Paleta com contraste alto entre fundo e texto.
  bool highContrast;

  /// Usa as cores do papel de parede do celular (Material You, Android 12+); antes disso vale a cor do app.
  bool dynamicColors;

  bool get dynamicOn => material3 && dynamicColors;

  /// Liga ou desliga o Material 3 (ligado leva o AppCompat e a paleta completa).
  void setMaterial3(bool on) {
    if (on && !material3) themePalette = true;
    material3 = on;
    if (on) useAndroidx = true;
  }

  /// Para onde o projeto vai: APK direto pelo Criador (sem as limitações do Sketchware)
  /// ou projeto compatível com o Sketchware Pro (.swb).
  AppTarget target;

  /// Tela de erro amigável: se o app gerado travar, abre uma tela que explica o erro (em vez de fechar).
  bool crashScreen;

  /// Número do projeto, como no Sketchware (601, 602, 603…). 0 = ainda não recebeu (ganha ao salvar).
  int number;

  /// Firebase (como o Library Manager do Sketchware): URL do Realtime Database (ex.: meuapp-default-rtdb.firebaseio.com)
  /// e a chave da web (Web API Key) para o login. Vão dentro do APK, como no Sketchware.
  String firebaseUrl;
  String firebaseApiKey;

  /// Bucket do Firebase Storage (ex.: meuapp.appspot.com); vazio = o padrão do projeto.
  String firebaseBucket;

  /// App ID do Firebase (reserved1 no Library Manager do Pro). Só guardado e levado ao .swb.
  String firebaseAppId;

  /// Firebase desligado no Gerenciador de bibliotecas (os dados ficam guardados, como no Pro).
  bool firebaseOff;

  /// Firebase valendo: ligado e com a URL do banco.
  bool get firebaseOn => !firebaseOff && firebaseUrl.isNotEmpty;

  /// AdMob do Library Manager do Pro: ligado, App ID e os ids de anúncio (banner, intersticial, premiado).
  /// Vazios = os ids de teste do Google.
  bool admobOn;
  String admobAppId;
  String admobBanner;
  String admobInterstitial;
  String admobRewarded;

  /// Google Maps do Library Manager do Pro: ligado e a chave da API (vai no manifesto).
  bool mapsOn;
  String mapsApiKey;

  /// Bibliotecas locais ligadas neste projeto (nomes das pastas, como o local_library do Sketchware Pro).
  List<String> localLibs;

  /// Bibliotecas nativas (Native Library Manager do Sketchware Pro): "abi/libnome.so" -> base64.
  /// Viram lib/`abi`/libnome.so dentro do APK (System.loadLibrary("nome")).
  Map<String, String> nativeLibs;

  /// Classes Kotlin do projeto (nome.kt -> código). Só compilam na nuvem: o celular não tem o compilador Kotlin.
  Map<String, String> kotlinFiles;
  static final validKotlinFile = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,60}\.kt$');

  /// Bibliotecas .jar guardadas dentro do projeto (files/library/jar do Sketchware Pro): nome.jar -> base64.
  Map<String, String> jars;
  static final validJar = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.\-]{0,80}\.jar$');

  /// ProGuard do Sketchware Pro: opções ("enabled", "shrink", "obfuscate"…, com "true"/"false") e as regras.
  /// Encolhe e embaralha o código ao compilar na nuvem.
  Map<String, String> proguard;
  String proguardRules;
  bool get proguardOn => proguard['enabled'] == 'true';

  /// Arquiteturas aceitas para as bibliotecas nativas.
  static const nativeAbis = ['arm64-v8a', 'armeabi-v7a', 'armeabi', 'x86', 'x86_64'];
  static final validNativeLib = RegExp(r'^(arm64-v8a|armeabi-v7a|armeabi|x86|x86_64)/[A-Za-z0-9_][A-Za-z0-9_.\-]{0,80}\.so$');

  /// Primeiro número dado a um projeto (igual ao Sketchware).
  static const firstNumber = 601;
  List<AppScreen> screens;
  DateTime updatedAt;

  /// Logo do app: PNG em base64 ('' = ícone gerado com a inicial).
  String icon;

  /// Blocos novos criados por você ou pela IA ("Meus blocos").
  List<CustomBlock> customBlocks;

  /// Imagens do projeto (como o Image Manager do Sketchware): nome -> PNG/JPG em base64.
  /// Viram res/drawable/`nome` no APK.
  Map<String, String> images;

  /// Sons do projeto (como o Sound Manager do Sketchware): nome -> MP3/OGG/WAV em base64.
  /// Viram res/raw/`nome` no APK (MediaPlayer e SoundPool).
  Map<String, String> sounds;

  /// Custom Views (layouts extras, ex.: item de lista), como no Sketchware Pro.
  /// Viram res/layout/`nome`.xml; não têm tela (Activity) própria.
  List<AppScreen> customViews;

  /// Fontes (como o Font Manager do Sketchware): nome -> TTF/OTF em base64. Viram assets/fonts/`nome`.ttf.
  Map<String, String> fonts;

  /// Arquivos extras do app (Assets Manager): caminho (ex.: dados/lista.json) -> base64. Viram assets/`caminho`.
  Map<String, String> assets;

  /// Animações do Estúdio: nome -> camadas. Uma peça usa a animação pelo nome, em [AppComponent.bgImage].
  Map<String, Motion> motions;

  /// Classes Java extras (Java Manager): Nome.java -> código. Sem "package", usa o pacote do app.
  Map<String, String> javaFiles;

  /// Recursos XML próprios (como data/files/resource do Sketchware Pro): "pasta/nome.xml" -> XML.
  /// Ex.: drawable/cartao.xml (forma com cantos/gradiente), drawable/ic_seta.xml (vetor), values/cores.xml.
  /// Viram res/`pasta`/`nome`.xml no APK.
  Map<String, String> resFiles;

  /// Permissões escolhidas à mão (Permission Manager), além das que o app já põe sozinho.
  List<String> permissions;

  /// Trechos XML acrescentados ao AndroidManifest (AndroidManifest Manager):
  /// [manifestTop] dentro de `<manifest>` e [manifestApp] dentro de `<application>`.
  String manifestTop;
  String manifestApp;

  /// AndroidManifest Manager do Sketchware Pro (`data/Injection/androidmanifest/attributes.json`), como lá:
  /// {name, value}. name = classe da Activity (ex. "MainActivity"), "_apply_for_all_activities",
  /// "_application_attrs" (atributos do `<application>`) ou "_application_permissions" (`<uses-permission>`).
  List<Map<String, String>> manifestAttrs;

  /// XML dentro de cada `<activity>` (activities_components.json do Pro): classe da Activity → XML.
  Map<String, String> activityXml;

  /// Tela que abre primeiro (activity_launcher.txt do Pro). Vazio = main.
  String launcher;

  static final validFont = RegExp(r'^[a-z][a-z0-9_]{0,40}$');
  static final validAsset = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.\-]*(/[A-Za-z0-9_][A-Za-z0-9_.\-]*)*$');
  static final validResFile = RegExp(
    r'^(drawable|anim|animator|color|xml|menu|values|font|layout|mipmap|interpolator|transition)(-[a-z0-9]+)*/[a-z][a-z0-9_]{0,60}\.xml$',
  );

  /// Nomes de "drawable" vindos de [resFiles] (para @drawable/nome).
  Set<String> get xmlDrawables => {
    for (final k in resFiles.keys)
      if (k.startsWith('drawable') && validResFile.hasMatch(k)) k.substring(k.indexOf('/') + 1, k.length - 4),
  };
  static final validJavaFile = RegExp(r'^[A-Z][A-Za-z0-9_]{0,60}\.java$');
  static final validPermission = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$');

  bool isCustomView(AppScreen s) => customViews.contains(s);

  AppScreen? customView(String name) => customViews.where((v) => v.name == name).firstOrNull;

  /// Para o evento "ao montar cada item": a tela + os componentes da Custom View do item
  /// (as mesmas listas de variáveis e More Blocks da tela).
  AppScreen bindScreen(AppScreen s, AppComponent list) {
    final v = customView(list.itemLayout);
    if (v == null) return s;
    return AppScreen(
      name: s.name,
      title: s.title,
      components: [...v.components, ...s.components],
      onOpen: s.onOpen,
      vars: s.vars,
      funcs: s.funcs,
      fab: s.fab,
    );
  }

  /// Nome livre para uma tela ou Custom View nova.
  String freeLayoutName(String title) {
    final base = slug(title);
    var n = base, i = 2;
    while (screen(n) != null || customViews.any((v) => v.name == n) || n == 'main') {
      n = '$base$i';
      i++;
    }
    return n;
  }

  static final validImage = RegExp(r'^[a-z][a-z0-9_]{0,40}$');

  static final validPackage = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');

  static String slug(String s) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
    const to = 'aaaaaeeeeiiiiooooouuuucn';
    var out = s.toLowerCase();
    for (var i = 0; i < from.length; i++) {
      out = out.replaceAll(from[i], to[i]);
    }
    out = out.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (out.isEmpty || !RegExp(r'^[a-z]').hasMatch(out)) out = 'app$out';
    return out.length > 30 ? out.substring(0, 30) : out;
  }

  static String defaultPackage(String name) => 'com.meusapps.${slug(name)}';

  static String newId() => 'a${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(999)}';

  AppScreen? screen(String name) => screens.where((s) => s.name == name).firstOrNull;

  factory AppProject.fromJson(Map<String, dynamic> j) {
    final p = AppProject(
      id: '${j['id'] ?? newId()}',
      name: '${j['name'] ?? 'Meu app'}',
      packageName: j['packageName'] as String?,
      versionName: '${j['versionName'] ?? '1.0'}',
      versionCode: (j['versionCode'] as num?)?.toInt() ?? 1,
      color: _color(j['color'], 0xFF3F51B5),
      darkTheme: j['darkTheme'] == true,
      followSystemTheme: j['followSystemTheme'] == true,
      nightColor: j['nightColor'] == null ? 0 : _color(j['nightColor'], 0),
      freeLayout: j['freeLayout'] == true,
      useAndroidx: j['useAndroidx'] == true,
      material3: j['material3'] == true,
      themePalette: j['themePalette'] == true,
      secondaryColor: j['secondaryColor'] == null ? 0 : _color(j['secondaryColor'], 0),
      tertiaryColor: j['tertiaryColor'] == null ? 0 : _color(j['tertiaryColor'], 0),
      highContrast: j['highContrast'] == true,
      dynamicColors: j['dynamicColors'] == true,
      target: AppTarget.from(j['target']),
      crashScreen: j['crashScreen'] != false,
      number: (j['number'] as num?)?.toInt() ?? 0,
      screens: (j['screens'] as List? ?? const []).whereType<Map>().map((m) => AppScreen.fromJson(Map<String, dynamic>.from(m))).toList(),
      updatedAt: DateTime.tryParse('${j['updatedAt']}'),
      icon: '${j['icon'] ?? ''}',
      images: {
        for (final e in ((j['images'] as Map?) ?? const {}).entries)
          if (validImage.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      sounds: {
        for (final e in ((j['sounds'] as Map?) ?? const {}).entries)
          if (validImage.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      customViews: (j['customViews'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => AppScreen.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      customBlocks: (j['customBlocks'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => CustomBlock.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      fonts: {
        for (final e in ((j['fonts'] as Map?) ?? const {}).entries)
          if (validFont.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      assets: {
        for (final e in ((j['assets'] as Map?) ?? const {}).entries)
          if (validAsset.hasMatch('${e.key}') && !'${e.key}'.contains('..')) '${e.key}': '${e.value}',
      },
      motions: {
        for (final e in ((j['motions'] as Map?) ?? const {}).entries)
          if (Motion.validName.hasMatch('${e.key}') && e.value is Map) '${e.key}': Motion.fromJson(e.value as Map),
      },
      javaFiles: {
        for (final e in ((j['javaFiles'] as Map?) ?? const {}).entries)
          if (validJavaFile.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      resFiles: {
        for (final e in ((j['resFiles'] as Map?) ?? const {}).entries)
          if (validResFile.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      permissions: [
        for (final x in (j['permissions'] as List? ?? const []))
          if (validPermission.hasMatch('$x')) '$x',
      ],
      manifestTop: '${j['manifestTop'] ?? ''}',
      manifestApp: '${j['manifestApp'] ?? ''}',
      manifestAttrs: [
        for (final x in (j['manifestAttrs'] as List? ?? const []))
          if (x is Map && x['name'] is String && x['value'] is String) {'name': '${x['name']}', 'value': '${x['value']}'},
      ],
      activityXml: {for (final e in ((j['activityXml'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      launcher: '${j['launcher'] ?? ''}',
      firebaseUrl: '${j['firebaseUrl'] ?? ''}'.trim(),
      firebaseApiKey: '${j['firebaseApiKey'] ?? ''}'.trim(),
      firebaseBucket: '${j['firebaseBucket'] ?? ''}'.trim(),
      firebaseAppId: '${j['firebaseAppId'] ?? ''}'.trim(),
      firebaseOff: j['firebaseOff'] == true,
      admobOn: j['admobOn'] == true,
      admobAppId: '${j['admobAppId'] ?? ''}'.trim(),
      admobBanner: '${j['admobBanner'] ?? ''}'.trim(),
      admobInterstitial: '${j['admobInterstitial'] ?? ''}'.trim(),
      admobRewarded: '${j['admobRewarded'] ?? ''}'.trim(),
      mapsOn: j['mapsOn'] == true,
      mapsApiKey: '${j['mapsApiKey'] ?? ''}'.trim(),
      localLibs: [for (final x in (j['localLibs'] as List? ?? const [])) '$x'],
      nativeLibs: {
        for (final e in ((j['nativeLibs'] as Map?) ?? const {}).entries)
          if (validNativeLib.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      kotlinFiles: {
        for (final e in ((j['kotlinFiles'] as Map?) ?? const {}).entries)
          if (validKotlinFile.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      jars: {
        for (final e in ((j['jars'] as Map?) ?? const {}).entries)
          if (validJar.hasMatch('${e.key}')) '${e.key}': '${e.value}',
      },
      proguard: {for (final e in ((j['proguard'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      proguardRules: '${j['proguardRules'] ?? ''}',
    );
    if (!p.screens.any((s) => s.name == 'main')) {
      p.screens.insert(0, AppScreen(name: 'main'));
    }
    if (!validPackage.hasMatch(p.packageName)) p.packageName = defaultPackage(p.name);
    return p;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (number > 0) 'number': number,
    'name': name,
    'packageName': packageName,
    'versionName': versionName,
    'versionCode': versionCode,
    'color': color,
    'darkTheme': darkTheme,
    if (followSystemTheme) 'followSystemTheme': true,
    if (nightColor != 0) 'nightColor': nightColor,
    if (freeLayout) 'freeLayout': true,
    if (useAndroidx) 'useAndroidx': true,
    if (material3) 'material3': true,
    if (themePalette) 'themePalette': true,
    if (secondaryColor != 0) 'secondaryColor': secondaryColor,
    if (tertiaryColor != 0) 'tertiaryColor': tertiaryColor,
    if (highContrast) 'highContrast': true,
    if (dynamicColors) 'dynamicColors': true,
    if (target != AppTarget.apk) 'target': target.name,
    if (!crashScreen) 'crashScreen': false,
    'screens': screens.map((s) => s.toJson()).toList(),
    'updatedAt': updatedAt.toIso8601String(),
    if (icon.isNotEmpty) 'icon': icon,
    if (images.isNotEmpty) 'images': images,
    if (sounds.isNotEmpty) 'sounds': sounds,
    if (customViews.isNotEmpty) 'customViews': customViews.map((s) => s.toJson()).toList(),
    if (customBlocks.isNotEmpty) 'customBlocks': customBlocks.map((c) => c.toJson()).toList(),
    if (fonts.isNotEmpty) 'fonts': fonts,
    if (assets.isNotEmpty) 'assets': assets,
    if (motions.isNotEmpty) 'motions': {for (final e in motions.entries) e.key: e.value.toJson()},
    if (javaFiles.isNotEmpty) 'javaFiles': javaFiles,
    if (resFiles.isNotEmpty) 'resFiles': resFiles,
    if (permissions.isNotEmpty) 'permissions': permissions,
    if (manifestTop.trim().isNotEmpty) 'manifestTop': manifestTop,
    if (manifestApp.trim().isNotEmpty) 'manifestApp': manifestApp,
    if (manifestAttrs.isNotEmpty) 'manifestAttrs': manifestAttrs,
    if (activityXml.isNotEmpty) 'activityXml': activityXml,
    if (launcher.isNotEmpty) 'launcher': launcher,
    if (firebaseUrl.isNotEmpty) 'firebaseUrl': firebaseUrl,
    if (firebaseApiKey.isNotEmpty) 'firebaseApiKey': firebaseApiKey,
    if (firebaseBucket.isNotEmpty) 'firebaseBucket': firebaseBucket,
    if (firebaseAppId.isNotEmpty) 'firebaseAppId': firebaseAppId,
    if (firebaseOff) 'firebaseOff': true,
    if (admobOn) 'admobOn': true,
    if (admobAppId.isNotEmpty) 'admobAppId': admobAppId,
    if (admobBanner.isNotEmpty) 'admobBanner': admobBanner,
    if (admobInterstitial.isNotEmpty) 'admobInterstitial': admobInterstitial,
    if (admobRewarded.isNotEmpty) 'admobRewarded': admobRewarded,
    if (mapsOn) 'mapsOn': true,
    if (mapsApiKey.isNotEmpty) 'mapsApiKey': mapsApiKey,
    if (localLibs.isNotEmpty) 'localLibs': localLibs,
    if (nativeLibs.isNotEmpty) 'nativeLibs': nativeLibs,
    if (kotlinFiles.isNotEmpty) 'kotlinFiles': kotlinFiles,
    if (jars.isNotEmpty) 'jars': jars,
    if (proguard.isNotEmpty) 'proguard': proguard,
    if (proguardRules.trim().isNotEmpty) 'proguardRules': proguardRules,
  };

  /// Guarda uma animação com um nome livre (letreiro, letreiro_2…) e devolve o nome.
  String addMotion(String base, Motion m) {
    // palavra por palavra, para o espaço virar _
    var b = base.split(RegExp(r'[\s_-]+')).map((w) => slug('x$w').substring(1)).where((w) => w.isNotEmpty).join('_');
    if (!RegExp(r'^[a-z]').hasMatch(b)) b = 'animacao_$b';
    if (b.length > 34) b = b.substring(0, 34);
    b = b.replaceAll(RegExp(r'_+$'), '');
    if (!Motion.validName.hasMatch(b)) b = 'animacao';
    var n = b;
    for (var i = 2; motions.keys.any((k) => k.replaceAll('_', '') == n.replaceAll('_', '')) || images.containsKey(n) || resFiles.containsKey('drawable/$n.xml'); i++) {
      n = '${b}_$i';
    }
    motions[n] = m;
    return n;
  }

  AppProject duplicate() => AppProject.fromJson({...toJson(), 'id': newId(), 'name': '$name (cópia)', 'packageName': '$packageName.copia'});
}
