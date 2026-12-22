import 'dart:convert';

import '../models/app_project.dart';

/// Ideias de app por nicho, paletas prontas (claro/escuro) e modelos de tela.
///
/// Ideia tirada do AppGen AI (app do AI Studio que o Daniel mandou em 20/12): lá a "IA" só girava
/// 10 ideias fixas e ignorava o pedido. Aqui a ideia vem da IA configurada no Criador (ou, sem
/// internet, de um gerador local que usa o texto do pedido) e vira telas de verdade do Criador.

/// Os 4 jeitos de montar uma tela (mais a tela vazia).
enum ScreenKind {
  blank('Basic', 'Em branco, com StatusBar e Toolbar.'),
  empty('Empty', 'Em branco e em tela cheia, sem Toolbar.'),
  text('Text', 'Com Toolbar e 7 textos prontos.'),
  dashboard('Painel', 'Título, três números em cartões e um botão principal.'),
  feed('Lista', 'Título, campo de busca e uma lista de itens.'),
  detail('Detalhe com ação', 'Cartão com os detalhes, barra de progresso e botão de concluir.'),
  profile('Perfil e planos', 'Cartão do perfil, opções e um cartão de plano com botão.');

  const ScreenKind(this.label, this.help);
  final String label;
  final String help;

  static ScreenKind from(Object? v) {
    final s = '$v'.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    for (final k in values) {
      if (k.name.toLowerCase() == s) return k;
    }
    // nomes que a IA costuma usar
    if (s.contains('list') || s.contains('feed')) return feed;
    if (s.contains('detail') || s.contains('detalhe') || s.contains('action')) return detail;
    if (s.contains('profile') || s.contains('perfil') || s.contains('plan')) return profile;
    if (s.contains('dash') || s.contains('painel') || s.contains('home')) return dashboard;
    return dashboard;
  }
}

/// Paleta pronta: cor do app no tema claro e no escuro (no escuro a cor é mais clara, para ler bem).
class AppPalette {
  const AppPalette(this.id, this.name, this.light, this.dark);
  final String id;
  final String name;
  final int light;
  final int dark;

  int colorFor(bool darkTheme) => darkTheme ? dark : light;

  /// Põe a paleta no projeto (cor do app e tema claro/escuro). Com [followSystem], o app segue o modo
  /// escuro do celular: cor clara de dia e a cor escura da paleta à noite (res/values-night).
  void applyTo(AppProject p, {required bool darkTheme, bool followSystem = false}) {
    p.followSystemTheme = followSystem;
    p.darkTheme = darkTheme;
    p.color = followSystem ? light : colorFor(darkTheme);
    p.nightColor = followSystem ? dark : 0;
  }

  static AppPalette byId(Object? id) =>
      appPalettes.firstWhere((x) => x.id == '$id', orElse: () => appPalettes.first);
}

const appPalettes = <AppPalette>[
  AppPalette('indigo', 'Índigo', 0xFF3F51B5, 0xFF8C9EFF),
  AppPalette('verde', 'Verde', 0xFF00897B, 0xFF64FFDA),
  AppPalette('oceano', 'Oceano', 0xFF0277BD, 0xFF80D8FF),
  AppPalette('por_do_sol', 'Pôr do sol', 0xFFE64A19, 0xFFFF9E80),
  AppPalette('ambar', 'Âmbar', 0xFFF57F17, 0xFFFFD180),
  AppPalette('grafite', 'Grafite', 0xFF455A64, 0xFFB0BEC5),
];

/// Nicho de app com público, como ganhar dinheiro e o estilo sugerido.
class AppNiche {
  const AppNiche(this.id, this.name, this.category, this.description, this.audience, this.monetization, this.style,
      this.paletteId, this.keywords);
  final String id;
  final String name;
  final String category;
  final String description;
  final String audience;
  final String monetization;
  final String style;
  final String paletteId;

  /// Palavras do pedido que levam a este nicho (gerador sem internet).
  final List<String> keywords;
}

const appNiches = <AppNiche>[
  AppNiche('saude', 'Saúde e bem-estar', 'Saúde', 'Pausas, água, sono e humor do dia com lembretes leves.',
      'Adultos que trabalham muito sentados', 'Grátis + assinatura com relatórios', 'Calmo, cartões claros e cantos grandes',
      'verde', ['saude', 'saúde', 'agua', 'água', 'sono', 'humor', 'respira', 'medita', 'remedio', 'remédio']),
  AppNiche('financas', 'Finanças pessoais', 'Finanças', 'Gastos do mês, metas de economia e contas que vão vencer.',
      'Jovens que querem sair do vermelho', 'Assinatura com metas ilimitadas', 'Números grandes e alto contraste',
      'indigo', ['gasto', 'dinheiro', 'financ', 'conta', 'orcamento', 'orçamento', 'economia', 'salario', 'salário']),
  AppNiche('foco', 'Produtividade e foco', 'Produtividade', 'Três tarefas por dia, timer de foco e resumo da semana.',
      'Estudantes e quem trabalha em casa', 'Compra única do modo completo', 'Limpo, poucas cores e texto forte',
      'grafite', ['tarefa', 'foco', 'pomodoro', 'agenda', 'produtiv', 'estudo', 'lista de afazer', 'timer']),
  AppNiche('estudo', 'Aprender rápido', 'Educação', 'Lições curtas em cartões, revisão e meta diária.',
      'Quem estuda no ônibus ou no intervalo', 'Grátis + trilhas pagas', 'Colorido, progresso sempre à vista',
      'oceano', ['aula', 'curso', 'aprender', 'flashcard', 'quiz', 'prova', 'idioma', 'ingles', 'inglês', 'escola']),
  AppNiche('treino', 'Treino em casa', 'Saúde', 'Treinos curtos sem aparelho com timer e histórico.',
      'Iniciantes sem tempo para academia', 'Assinatura trimestral', 'Botões grandes e cores fortes',
      'por_do_sol', ['treino', 'academia', 'exercicio', 'exercício', 'fitness', 'corrida', 'musculação', 'musculacao']),
  AppNiche('receitas', 'Receitas e despensa', 'Estilo de vida', 'Receitas com o que tem em casa e lista de compras.',
      'Quem cozinha no dia a dia', 'Anúncios + plano sem anúncios', 'Quente e acolhedor, listas espaçadas',
      'ambar', ['receita', 'comida', 'cozinha', 'mercado', 'compras', 'despensa', 'lanche', 'restaurante', 'cardapio', 'cardápio']),
  AppNiche('pets', 'Cuidados com pets', 'Estilo de vida', 'Vacinas, remédios, peso e passeios do pet.',
      'Donos de cães e gatos', 'Grátis + plano família', 'Amigável, ícones e cantos redondos',
      'ambar', ['pet', 'cachorro', 'gato', 'vacina', 'veterin', 'animal']),
  AppNiche('viagem', 'Roteiros de viagem', 'Viagens', 'Roteiro por dia, gastos do grupo e checklist da mala.',
      'Quem viaja por conta própria', 'Compra por viagem', 'Linha do tempo e cartões em camadas',
      'oceano', ['viagem', 'roteiro', 'mala', 'passeio', 'hotel', 'turismo', 'voo']),
  AppNiche('verde', 'Hábitos verdes', 'Sustentabilidade', 'Metas pequenas de economia de água, luz e reciclagem.',
      'Famílias e jovens que querem consumir menos', 'Parcerias e cupons', 'Natural, tons de verde suaves',
      'verde', ['reciclagem', 'reciclar', 'sustent', 'planta', 'energia', 'lixo', 'ecolog']),
  AppNiche('bairro', 'Serviços do bairro', 'Comunidade', 'Profissionais do bairro indicados pelos vizinhos.',
      'Moradores e prestadores locais', 'Destaque pago para prestadores', 'Direto, selos de confiança e botões de contato',
      'indigo', ['servico', 'serviço', 'bairro', 'vizinho', 'loja', 'delivery', 'entrega', 'cliente', 'agendamento']),
];

/// Uma tela planejada da ideia.
class ScreenSketch {
  ScreenSketch({required this.title, this.subtitle = '', this.kind = ScreenKind.dashboard, this.action = '', List<String>? highlights})
      : highlights = highlights ?? [];

  String title;
  String subtitle;
  ScreenKind kind;
  String action;
  List<String> highlights;

  factory ScreenSketch.fromJson(Map m) => ScreenSketch(
        title: _str(m['title'], 'Tela'),
        subtitle: _str(m['subtitle']),
        kind: ScreenKind.from(m['kind'] ?? m['layout'] ?? m['layoutType']),
        action: _str(m['action'] ?? m['primaryAction']),
        highlights: _list(m['highlights']),
      );

  Map<String, dynamic> toJson() => {'title': title, 'subtitle': subtitle, 'kind': kind.name, 'action': action, 'highlights': highlights};
}

/// Ideia de app pronta para virar projeto (ou pedido para "Criar app com IA").
class AppIdea {
  AppIdea({
    required this.name,
    this.tagline = '',
    this.niche = '',
    this.description = '',
    this.audience = '',
    this.style = '',
    this.monetization = '',
    this.monetizationDetail = '',
    List<String>? features,
    List<ScreenSketch>? screens,
    this.paletteId = 'indigo',
    this.darkTheme = false,
    this.followSystem = false,
    this.offline = false,
  })  : features = features ?? [],
        screens = screens ?? [];

  String name;
  String tagline;
  String niche;
  String description;
  String audience;
  String style;
  String monetization;
  String monetizationDetail;
  List<String> features;
  List<ScreenSketch> screens;
  String paletteId;
  bool darkTheme;

  /// O app segue o tema do celular (claro/escuro).
  bool followSystem;

  /// true = feita pelo gerador do aparelho (sem IA).
  bool offline;

  AppPalette get palette => AppPalette.byId(paletteId);

  factory AppIdea.fromJson(Map m) {
    final screens = [
      for (final s in (m['screens'] is List ? m['screens'] as List : const []))
        if (s is Map) ScreenSketch.fromJson(s),
    ];
    final pal = _str(m['paletteId'] ?? m['palette']);
    return AppIdea(
      name: _str(m['name'], 'Meu app'),
      tagline: _str(m['tagline']),
      niche: _str(m['niche']),
      description: _str(m['description']),
      audience: _str(m['audience']),
      style: _str(m['style']),
      monetization: _str(m['monetization']),
      monetizationDetail: _str(m['monetizationDetail']),
      features: _list(m['features']),
      screens: screens.take(6).toList(),
      paletteId: appPalettes.any((x) => x.id == pal) ? pal : 'indigo',
      darkTheme: m['darkTheme'] == true,
      followSystem: m['followSystem'] == true,
      offline: m['offline'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'tagline': tagline,
        'niche': niche,
        'description': description,
        'audience': audience,
        'style': style,
        'monetization': monetization,
        'monetizationDetail': monetizationDetail,
        'features': features,
        'screens': [for (final s in screens) s.toJson()],
        'paletteId': paletteId,
        'darkTheme': darkTheme,
        if (followSystem) 'followSystem': true,
        if (offline) 'offline': true,
      };

  /// Pedido para "Criar app com IA": a IA monta o app inteiro (com blocos) a partir da ideia.
  String toPrompt() {
    final b = StringBuffer('App "$name"');
    if (tagline.isNotEmpty) b.write(': $tagline');
    b.writeln('.');
    if (description.isNotEmpty) b.writeln(description);
    if (audience.isNotEmpty) b.writeln('Público: $audience.');
    if (style.isNotEmpty) b.writeln('Visual: $style. ${followSystem ? 'Tema segue o do celular (claro/escuro)' : 'Tema ${darkTheme ? 'escuro' : 'claro'}'}, cor ${palette.name}.');
    if (features.isNotEmpty) b.writeln('Funções: ${features.join('; ')}.');
    if (screens.isNotEmpty) {
      b.writeln('Telas:');
      for (final s in screens) {
        b.write('- ${s.title} (${s.kind.label.toLowerCase()})');
        if (s.subtitle.isNotEmpty) b.write(': ${s.subtitle}');
        if (s.highlights.isNotEmpty) b.write('. Mostra: ${s.highlights.join(', ')}');
        if (s.action.isNotEmpty) b.write('. Botão: ${s.action}');
        b.writeln('.');
      }
    }
    return b.toString().trim();
  }

  /// Texto para copiar/compartilhar.
  String toText() {
    final b = StringBuffer(name);
    if (tagline.isNotEmpty) b.write(' — $tagline');
    b.writeln();
    for (final (t, v) in [
      ('Nicho', niche),
      ('Descrição', description),
      ('Público', audience),
      ('Estilo', style),
      ('Como ganha dinheiro', [monetization, monetizationDetail].where((x) => x.isNotEmpty).join('. ')),
    ]) {
      if (v.isNotEmpty) b.writeln('$t: $v');
    }
    if (features.isNotEmpty) {
      b.writeln('Funções:');
      for (final f in features) {
        b.writeln('• $f');
      }
    }
    if (screens.isNotEmpty) {
      b.writeln('Telas:');
      for (final s in screens) {
        b.writeln('• ${s.title} (${s.kind.label})${s.subtitle.isEmpty ? '' : ': ${s.subtitle}'}');
      }
    }
    return b.toString().trim();
  }
}

String _str(Object? v, [String fallback = '']) {
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? fallback : s;
}

List<String> _list(Object? v) => [
      for (final x in (v is List ? v : const []))
        if ('$x'.trim().isNotEmpty) '$x'.trim(),
    ].take(8).toList();

class AppIdeas {
  AppIdeas._();

  /// Nicho que mais combina com o texto (null = nenhum).
  static AppNiche? nicheFor(String text) {
    final t = text.toLowerCase();
    AppNiche? best;
    var score = 0;
    for (final n in appNiches) {
      final s = n.keywords.where(t.contains).length + (t.contains(n.name.toLowerCase()) ? 3 : 0);
      if (s > score) {
        score = s;
        best = n;
      }
    }
    return best;
  }

  /// Nicho pelo id ou nome.
  static AppNiche? niche(String idOrName) {
    final k = idOrName.trim().toLowerCase();
    for (final n in appNiches) {
      if (n.id == k || n.name.toLowerCase() == k) return n;
    }
    return null;
  }

  /// Ideia feita no aparelho, sem IA. Usa o texto do pedido (nome e funções) e o nicho que combina.
  static AppIdea offline(String request, {AppNiche? niche}) {
    final text = request.trim();
    final n = niche ?? nicheFor(text) ?? appNiches[text.length % appNiches.length];
    final parts = [
      for (final x in text.split(RegExp(r'[\n;,.]+|\be\b|\bcom\b')))
        if (x.trim().length > 3) _cap(x.trim()),
    ];
    final features = parts.isEmpty ? _defaultFeatures(n) : parts.take(5).toList();
    final name = _nameFrom(text, n);
    final s = _screensFor(n, features);
    return AppIdea(
      name: name,
      tagline: n.description.split(RegExp(r'[,.]')).first,
      niche: n.name,
      description: text.isEmpty ? n.description : _cap(text),
      audience: n.audience,
      style: n.style,
      monetization: n.monetization,
      features: features,
      screens: s,
      paletteId: n.paletteId,
      offline: true,
    );
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _nameFrom(String text, AppNiche n) {
    final quoted = RegExp(r'"([^"]{2,30})"').firstMatch(text)?.group(1);
    if (quoted != null) return quoted.trim();
    const stop = {'um', 'uma', 'app', 'aplicativo', 'de', 'do', 'da', 'para', 'que', 'com', 'meu', 'minha', 'o', 'a', 'e', 'os', 'as'};
    final words = [
      for (final w in text.toLowerCase().split(RegExp(r'[^a-zà-ú0-9]+')))
        if (w.length > 2 && !stop.contains(w)) w,
    ];
    if (words.isEmpty) return n.name.split(' ').first;
    return words.take(2).map(_cap).join('');
  }

  static List<String> _defaultFeatures(AppNiche n) => [
        n.description.split(',').first.trim(),
        'Lembretes no horário certo',
        'Resumo da semana',
        'Tema claro e escuro',
      ];

  static List<ScreenSketch> _screensFor(AppNiche n, List<String> features) => [
        ScreenSketch(title: 'Início', subtitle: n.description, kind: ScreenKind.dashboard, action: 'Começar',
            highlights: ['Hoje: 0', 'Semana: 0', 'Meta: 0%']),
        ScreenSketch(title: 'Lista', subtitle: 'Tudo em um lugar', kind: ScreenKind.feed, action: 'Adicionar',
            highlights: features.take(3).toList()),
        ScreenSketch(title: 'Detalhe', subtitle: features.first, kind: ScreenKind.detail, action: 'Concluir',
            highlights: features.skip(1).take(3).toList()),
        ScreenSketch(title: 'Perfil', subtitle: n.monetization, kind: ScreenKind.profile, action: 'Ver plano',
            highlights: ['Notificações', 'Tema escuro', 'Exportar dados']),
      ];

  // ===========================================================================
  // Ideia -> telas do Criador (componentes que o Criador já tem)
  // ===========================================================================

  static AppComponent _text(String id, String text, {double size = 16, bool bold = false, int color = 0, String align = 'start'}) =>
      AppComponent(id: id, type: CompType.text, text: text, textSize: size, bold: bold, color: color, align: align);

  static AppComponent _button(String id, String text, List<AppAction> onTap, {int bg = 0}) =>
      AppComponent(id: id, type: CompType.button, text: text, color: 0xFFFFFFFF, background: bg, events: {EventType.click: onTap});

  static const _muted = 0xFF757575;

  /// Monta a tela [kind]. [next] = tela aberta pelo botão principal ('' = mostra uma mensagem).
  /// 7 TextViews com 8 de espaço em volta: o modelo "Text" das telas e os da Custom View no Pro.
  static List<AppComponent> sampleTexts() =>
      [for (var i = 1; i <= 7; i++) AppComponent(id: 'textview$i', type: CompType.text, text: 'TextView', padding: 8)];

  static AppScreen buildScreen(
    ScreenKind kind, {
    required String name,
    required String title,
    String subtitle = '',
    String action = '',
    List<String> highlights = const [],
    String next = '',
  }) {
    final s = AppScreen(name: name, title: title);
    final h = highlights.where((x) => x.trim().isNotEmpty).toList();
    final act = action.trim().isEmpty ? 'CONTINUAR' : action.trim().toUpperCase();
    final onMain = next.isEmpty ? [AppAction(type: ActionType.toast, text: action.isEmpty ? 'Pronto!' : action)] : [AppAction(type: ActionType.goTo, screen: next)];
    final c = s.components;
    switch (kind) {
      case ScreenKind.blank:
        break;
      case ScreenKind.empty:
        s
          ..toolbar = false
          ..statusBar = false;
      case ScreenKind.text:
        c.addAll(sampleTexts());
      case ScreenKind.dashboard:
        c.add(_text('titulo', title, size: 24, bold: true));
        if (subtitle.isNotEmpty) c.add(_text('subtitulo', subtitle, size: 14, color: _muted));
        final stats = h.isEmpty ? ['Hoje: 0', 'Semana: 0', 'Meta: 0%'] : h.take(3).toList();
        c.add(AppComponent(id: 'numeros', type: CompType.linearH, children: [
          for (var i = 0; i < stats.length; i++) _statCard(i + 1, stats[i]),
        ]));
        c.add(_button('principal', act, onMain));
      case ScreenKind.feed:
        c.add(_text('titulo', title, size: 22, bold: true));
        if (subtitle.isNotEmpty) c.add(_text('subtitulo', subtitle, size: 14, color: _muted));
        c.add(AppComponent(id: 'busca', type: CompType.input, hint: 'Buscar'));
        c.add(AppComponent(id: 'lista', type: CompType.list, weight: 1, items: (h.isEmpty ? ['Primeiro item', 'Segundo item', 'Terceiro item'] : h).join('\n'), events: {
          EventType.itemClick: next.isEmpty ? [AppAction(type: ActionType.toast, text: '{item}')] : [AppAction(type: ActionType.goTo, screen: next)],
        }));
        c.add(_button('principal', act, onMain));
      case ScreenKind.detail:
        c.add(AppComponent(id: 'cartao', type: CompType.card, padding: 16, children: [
          _text('titulo', title, size: 22, bold: true),
          if (subtitle.isNotEmpty) _text('subtitulo', subtitle, size: 14, color: _muted),
          for (var i = 0; i < h.length && i < 4; i++) _text('item${i + 1}', '• ${h[i]}', size: 16),
        ]));
        c.add(AppComponent(id: 'progresso', type: CompType.progress, value: 40, max: 100));
        c.add(_button('principal', act, next.isEmpty ? [AppAction(type: ActionType.toast, text: 'Concluído!'), AppAction(type: ActionType.vibrate, number: 60)] : onMain));
      case ScreenKind.profile:
        c.add(AppComponent(id: 'cartao_perfil', type: CompType.card, padding: 16, children: [
          _text('nome', title, size: 22, bold: true, align: 'center'),
          if (subtitle.isNotEmpty) _text('subtitulo', subtitle, size: 14, color: _muted, align: 'center'),
        ]));
        final opts = h.isEmpty ? ['Notificações', 'Tema escuro', 'Exportar dados'] : h.take(4).toList();
        for (var i = 0; i < opts.length; i++) {
          c.add(AppComponent(id: 'opcao${i + 1}', type: CompType.toggle, text: opts[i]));
        }
        c.add(AppComponent(id: 'cartao_plano', type: CompType.card, padding: 16, children: [
          _text('plano_titulo', 'Plano completo', size: 18, bold: true),
          _text('plano_texto', 'Desbloqueie todas as funções do app.', size: 14, color: _muted),
          _button('principal', act, onMain),
        ]));
    }
    return s;
  }

  static AppComponent _statCard(int i, String text) {
    // "Água: 1,6 L" -> número grande embaixo, rótulo em cima
    final cut = text.indexOf(':');
    final label = cut > 0 ? text.substring(0, cut).trim() : text;
    final value = cut > 0 ? text.substring(cut + 1).trim() : '';
    return AppComponent(id: 'cartao$i', type: CompType.card, padding: 12, weight: 1, children: [
      _text('rotulo$i', label, size: 12, color: _muted),
      if (value.isNotEmpty) _text('valor$i', value, size: 20, bold: true),
    ]);
  }

  /// Projeto com uma tela para cada tela da ideia. O botão principal de cada tela abre a próxima;
  /// a primeira é a "main".
  static AppProject buildProject(AppIdea idea) {
    final p = AppProject(id: AppProject.newId(), name: idea.name);
    p.packageName = AppProject.defaultPackage(idea.name);
    idea.palette.applyTo(p, darkTheme: idea.darkTheme, followSystem: idea.followSystem);
    final sketches = idea.screens.isEmpty ? [ScreenSketch(title: idea.name, subtitle: idea.tagline)] : idea.screens;
    final names = <String>[];
    for (var i = 0; i < sketches.length; i++) {
      if (i == 0) {
        names.add('main');
        continue;
      }
      final base = AppProject.slug(sketches[i].title);
      var n = base.isEmpty || base == 'main' ? 'tela${i + 1}' : base, k = 2;
      while (names.contains(n)) {
        n = '$base$k';
        k++;
      }
      names.add(n);
    }
    p.screens.clear();
    for (var i = 0; i < sketches.length; i++) {
      final sk = sketches[i];
      p.screens.add(buildScreen(
        const {ScreenKind.blank, ScreenKind.empty, ScreenKind.text}.contains(sk.kind) ? ScreenKind.dashboard : sk.kind,
        name: names[i],
        title: sk.title,
        subtitle: sk.subtitle,
        action: sk.action,
        highlights: sk.highlights,
        next: i + 1 < names.length ? names[i + 1] : '',
      ));
    }
    p.link();
    return p;
  }

  // ===========================================================================
  // Ideias salvas (lista curta, no aparelho)
  // ===========================================================================

  static const maxSaved = 30;

  static List<AppIdea> decodeSaved(Object? raw) {
    if (raw is! String || raw.isEmpty) return [];
    try {
      final l = jsonDecode(raw);
      if (l is! List) return [];
      return [
        for (final x in l)
          if (x is Map) AppIdea.fromJson(x),
      ];
    } catch (_) {
      return [];
    }
  }

  static String encodeSaved(List<AppIdea> ideas) => jsonEncode([for (final i in ideas.take(maxSaved)) i.toJson()]);

  /// Regras para a IA (AiTask.appIdea).
  static String get aiRules => 'Crie UMA ideia de app Android a partir do pedido (e do nicho, se o pedido citar). '
      'Seja concreto e use o que o pedido diz (não troque o assunto). name: nome curto do app; tagline: uma frase; '
      'niche, description, audience (público), style (visual), monetization (modelo) e monetizationDetail (preços/planos, curto); '
      'features: 3 a 6 funções; screens: 3 a 5 telas, a primeira é a inicial. Cada tela: title, subtitle, '
      'kind = dashboard (painel com 3 números), feed (lista com busca), detail (detalhe com ação) ou profile (perfil e planos), '
      'action (texto do botão principal) e highlights (3 itens curtos; no dashboard use "Rótulo: valor"). '
      'paletteId: um de ${appPalettes.map((p) => p.id).join(', ')}; darkTheme: true para tema escuro.';
}
