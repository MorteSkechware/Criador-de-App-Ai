import 'app_project.dart';
import 'blocks.dart';

/// Modelos para começar um app.
class AppTemplate {
  const AppTemplate(this.id, this.title, this.description, this.build);
  final String id;
  final String title;
  final String description;
  final AppProject Function(String name) build;
}

AppComponent _t(String id, String text, {double size = 16, bool bold = false, String align = 'start', int color = 0}) =>
    AppComponent(id: id, type: CompType.text, text: text, textSize: size, bold: bold, align: align, color: color);

AppComponent _btn(String id, String text, List<AppAction> onTap, {int bg = 0}) => AppComponent(
    id: id, type: CompType.button, text: text, color: 0xFFFFFFFF, background: bg, events: {EventType.click: onTap});

AppComponent _in(String id, String hint, {String text = ''}) =>
    AppComponent(id: id, type: CompType.input, hint: hint, text: text);

// Blocos (como no Sketchware): comando e valor.
AppAction _cmd(String op, List<Object?> params, {List<AppAction> sub1 = const [], List<AppAction> sub2 = const []}) =>
    AppAction.ofBlock(Block(op: op, params: [...params])
      ..sub1.addAll(sub1)
      ..sub2.addAll(sub2));
Block _val(String op, List<Object?> params) => Block(op: op, params: [...params]);
Block _num(String v) => Block.variable(v, 'd');
Block _txt(String id) => _val('getText', [id]);
Block _vazio(String id) => _val('stringEquals', [_val('trim', [_txt(id)]), '']);
Block _fmt(Object? n) => _val('toStringFormat', [n, '0.##']);
Block _join(List<Object?> parts) => parts.length == 1 ? (parts.first is Block ? parts.first as Block : _val('stringJoin', [parts.first, ''])) : _val('stringJoin', [parts.first, _join(parts.sublist(1))]);

final appTemplates = <AppTemplate>[
  // como no Sketchware Pro: projeto novo vem com a tela vazia (o nome só aparece na barra de cima)
  AppTemplate('blank', 'Em branco', 'Uma tela vazia, como no Sketchware Pro.', (name) => AppProject(id: AppProject.newId(), name: name, freeLayout: true)),
  AppTemplate('tarefas', 'Lista de tarefas', 'Adicione tarefas, toque para concluir. Fica salvo no aparelho.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF00897B);
    p.screens.first.components.addAll([
      _t('titulo', 'Minhas tarefas', size: 24, bold: true),
      _in('tarefa', 'Nova tarefa'),
      _btn('adicionar', 'ADICIONAR', [
        AppAction(type: ActionType.ifCond, cond: 'nao_vazio', text: '{tarefa}', then: [
          AppAction(type: ActionType.listAdd, target: 'lista', text: '{tarefa}'),
          AppAction(type: ActionType.clearField, target: 'tarefa'),
        ], otherwise: [
          AppAction(type: ActionType.toast, text: 'Escreva uma tarefa primeiro'),
        ]),
      ]),
      _t('dica', 'Toque numa tarefa para concluir.', size: 13, color: 0xFF757575),
      AppComponent(id: 'lista', type: CompType.list, saveItems: true, items: 'Beber água\nEstudar', events: {
        EventType.itemClick: [
          AppAction(type: ActionType.toast, text: 'Concluída: {item}'),
          AppAction(type: ActionType.listRemoveItem, target: 'lista'),
        ],
      }),
    ]);
    return p;
  }),
  AppTemplate('contador', 'Contador', 'Botões para somar, subtrair e zerar.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF5E35B1);
    p.screens.first.components.addAll([
      _t('titulo', 'Contador', size: 22, bold: true, align: 'center'),
      _t('valor', '0', size: 64, bold: true, align: 'center'),
      _btn('mais', '+1', [
        AppAction(type: ActionType.numAdd, key: 'contador', number: 1),
        AppAction(type: ActionType.setText, target: 'valor', text: '{num:contador}'),
      ]),
      _btn('menos', '-1', [
        AppAction(type: ActionType.numAdd, key: 'contador', number: -1),
        AppAction(type: ActionType.setText, target: 'valor', text: '{num:contador}'),
      ]),
      _btn('zerar', 'ZERAR', [
        AppAction(type: ActionType.numSet, key: 'contador', number: 0),
        AppAction(type: ActionType.setText, target: 'valor', text: '0'),
        AppAction(type: ActionType.vibrate, number: 80),
      ], bg: 0xFF757575),
    ]);
    return p;
  }),
  AppTemplate('gorjeta', 'Calculadora de gorjeta', 'Valor da conta + % de gorjeta = total (com um pouco de Java).', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFFEF6C00);
    p.screens.first.components.addAll([
      _t('titulo', 'Gorjeta', size: 24, bold: true),
      _in('conta', 'Valor da conta (ex.: 85,50)'),
      _in('porcento', 'Gorjeta em % (ex.: 10)', text: '10'),
      _btn('calcular', 'CALCULAR', [
        AppAction(type: ActionType.java, code: 'double v = _num(conta.getText().toString());\n'
            'double pc = _num(porcento.getText().toString());\n'
            'double g = v * pc / 100.0;\n'
            'resultado.setText(String.format(java.util.Locale.getDefault(), "Gorjeta: %.2f\\nTotal: %.2f", g, v + g));'),
      ]),
      _t('resultado', '', size: 20, bold: true),
    ]);
    return p;
  }),
  AppTemplate('cadastro', 'Cadastro (2 telas)', 'Formulário com validação que abre uma tela de confirmação.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF1E88E5);
    p.screens.first.components.addAll([
      _t('titulo', 'Cadastro', size: 24, bold: true),
      _in('nome', 'Seu nome'),
      _in('email', 'Seu e-mail'),
      AppComponent(id: 'aceito', type: CompType.checkbox, text: 'Aceito receber novidades'),
      _btn('enviar', 'ENVIAR', [
        AppAction(type: ActionType.ifCond, cond: 'vazio', text: '{nome}', then: [
          AppAction(type: ActionType.toast, text: 'Preencha o nome'),
        ], otherwise: [
          AppAction(type: ActionType.save, key: 'nome', text: '{nome}'),
          AppAction(type: ActionType.save, key: 'email', text: '{email}'),
          AppAction(type: ActionType.save, key: 'novidades', text: '{aceito}'),
          AppAction(type: ActionType.goTo, screen: 'obrigado'),
        ]),
      ]),
    ]);
    p.screens.add(AppScreen(name: 'obrigado', title: 'Pronto!', components: [
      _t('mensagem', '', size: 22, bold: true),
      _t('detalhes', '', size: 16),
      _btn('voltar', 'VOLTAR', [AppAction(type: ActionType.back)]),
    ], onOpen: [
      AppAction(type: ActionType.setText, target: 'mensagem', text: 'Obrigado, {salvo:nome}!'),
      AppAction(type: ActionType.setText, target: 'detalhes', text: 'E-mail: {salvo:email}\nNovidades: {salvo:novidades}'),
    ]));
    return p;
  }),
  AppTemplate('notas', 'Bloco de notas', 'Uma nota que fica salva e pode ser compartilhada.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFFF9A825);
    p.screens.first.components.addAll([
      _t('titulo', 'Minha nota', size: 22, bold: true),
      _in('nota', 'Escreva aqui…'),
      _btn('salvar', 'SALVAR', [
        AppAction(type: ActionType.save, key: 'nota', text: '{nota}'),
        AppAction(type: ActionType.toast, text: 'Nota salva'),
      ]),
      _btn('compartilhar', 'COMPARTILHAR', [AppAction(type: ActionType.shareText, text: '{nota}')], bg: 0xFF616161),
    ]);
    p.screens.first.onOpen.add(AppAction(type: ActionType.setText, target: 'nota', text: '{salvo:nota}'));
    return p;
  }),
  AppTemplate('site', 'Site em app', 'Abre um site dentro do app (precisa de internet).', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF212121);
    p.screens.first.components.add(AppComponent(id: 'pagina', type: CompType.web, text: 'https://www.wikipedia.org'));
    return p;
  }),
  AppTemplate('desconto', 'Calculadora de desconto (blocos)', 'Preço e % de desconto. Feito só com blocos, como no Sketchware.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF00897B);
    final s = p.screens.first;
    s.vars.addAll([ScreenVar(kind: VarKind.number, name: 'preco'), ScreenVar(kind: VarKind.number, name: 'desconto')]);
    s.components.addAll([
      _t('titulo', 'Calculadora de desconto', size: 22, bold: true),
      _in('campo_preco', 'Preço (ex.: 120,90)'),
      _in('campo_desconto', 'Desconto em % (ex.: 15)'),
      _btn('calcular', 'CALCULAR', [
        _cmd('ifElse', [_val('||', [_vazio('campo_preco'), _vazio('campo_desconto')])], sub1: [
          _cmd('doToast', ['Preencha o preço e o desconto']),
        ], sub2: [
          _cmd('setVarInt', ['preco', _val('toNumber', [_txt('campo_preco')])]),
          _cmd('setVarInt', ['desconto', _val('/', [_val('*', [_num('preco'), _val('toNumber', [_txt('campo_desconto')])]), '100'])]),
          _cmd('setText', ['resultado', _join(['Economia: R\$ ', _fmt(_num('desconto')), '\nPreço final: R\$ ', _fmt(_val('-', [_num('preco'), _num('desconto')]))])]),
        ]),
      ]),
      _t('resultado', '', size: 20, bold: true),
    ]);
    return p;
  }),
  AppTemplate('temperatura', 'Conversor de temperatura (blocos)', '°C ↔ °F com dois botões. Feito só com blocos.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFFE53935);
    final s = p.screens.first;
    s.vars.add(ScreenVar(kind: VarKind.number, name: 'graus'));
    List<AppAction> conv(Block formula, String unidade) => [
          _cmd('ifElse', [_vazio('campo_graus')], sub1: [
            _cmd('EditTextShowError', ['campo_graus', 'Digite a temperatura']),
          ], sub2: [
            _cmd('setVarInt', ['graus', _val('toNumber', [_txt('campo_graus')])]),
            _cmd('setText', ['resultado', _join([_fmt(formula), unidade])]),
          ]),
        ];
    s.components.addAll([
      _t('titulo', 'Conversor de temperatura', size: 22, bold: true),
      _in('campo_graus', 'Temperatura (ex.: 36,5)'),
      _btn('para_f', '°C → °F', conv(_val('+', [_val('/', [_val('*', [_num('graus'), '9']), '5']), '32']), ' °F')),
      _btn('para_c', '°F → °C', conv(_val('/', [_val('*', [_val('-', [_num('graus'), '32']), '5']), '9']), ' °C'), bg: 0xFF1E88E5),
      _t('resultado', '', size: 32, bold: true, align: 'center'),
    ]);
    return p;
  }),
  AppTemplate('media', 'Média de notas (blocos)', 'Três notas, média e aprovado/reprovado. Feito só com blocos.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF3949AB);
    final s = p.screens.first;
    s.vars.add(ScreenVar(kind: VarKind.number, name: 'media'));
    s.components.addAll([
      _t('titulo', 'Média de notas', size: 22, bold: true),
      _in('nota1', 'Nota 1'),
      _in('nota2', 'Nota 2'),
      _in('nota3', 'Nota 3'),
      _btn('calcular', 'CALCULAR MÉDIA', [
        _cmd('ifElse', [_val('||', [_vazio('nota1'), _val('||', [_vazio('nota2'), _vazio('nota3')])])], sub1: [
          _cmd('doToast', ['Preencha as três notas']),
        ], sub2: [
          _cmd('setVarInt', ['media', _val('/', [_val('+', [_val('+', [_val('toNumber', [_txt('nota1')]), _val('toNumber', [_txt('nota2')])]), _val('toNumber', [_txt('nota3')])]), '3'])]),
          _cmd('ifElse', [_val('<', [_num('media'), '7'])], sub1: [
            _cmd('setText', ['resultado', _join(['Média ', _fmt(_num('media')), ': reprovado'])]),
            _cmd('setTextColor', ['resultado', '0xFFE53935']),
          ], sub2: [
            _cmd('setText', ['resultado', _join(['Média ', _fmt(_num('media')), ': aprovado!'])]),
            _cmd('setTextColor', ['resultado', '0xFF43A047']),
          ]),
        ]),
      ]),
      _t('resultado', '', size: 22, bold: true, align: 'center'),
    ]);
    return p;
  }),
  AppTemplate('palavras', 'Contador de palavras (blocos)', 'Conta letras e palavras de um texto. Feito só com blocos.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF6D4C41);
    final s = p.screens.first;
    s.vars.addAll([ScreenVar(kind: VarKind.string, name: 'texto'), ScreenVar(kind: VarKind.number, name: 'palavras')]);
    final txt = Block.variable('texto', 's');
    s.components.addAll([
      _t('titulo', 'Contador de palavras', size: 22, bold: true),
      _in('campo', 'Cole ou escreva um texto'),
      _btn('contar', 'CONTAR', [
        _cmd('setVarString', ['texto', _val('trim', [_txt('campo')])]),
        _cmd('ifElse', [_val('stringEquals', [txt, ''])], sub1: [
          _cmd('setVarInt', ['palavras', '0']),
        ], sub2: [
          // junta os espaços repetidos; palavras = espaços + 1
          _cmd('setVarString', ['texto', _val('stringReplaceAll', [txt, r'\s+', ' '])]),
          _cmd('setVarInt', ['palavras', _val('+', [
            _val('-', [_val('stringLength', [txt]), _val('stringLength', [_val('stringReplace', [txt, ' ', ''])])]),
            '1',
          ])]),
        ]),
        _cmd('setText', ['resultado', _join([
          'Caracteres: ', _val('toString', [_val('stringLength', [_val('trim', [_txt('campo')])])]),
          '\nPalavras: ', _val('toString', [_num('palavras')]),
        ])]),
      ]),
      _t('resultado', '', size: 20, bold: true),
    ]);
    return p;
  }),

  // ---- modelos de tela (visual dos projetos do Sketchware que o Daniel mandou: grade de 8 dp, cartões, pílulas)
  AppTemplate('login', 'Tela de login', 'E-mail e senha com validação, lembrar e uma tela de boas-vindas.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF3949AB);
    p.screens.first.components.addAll([
      _t('titulo', 'Entrar', size: 28, bold: true),
      _t('subtitulo', 'Use seu e-mail e senha', size: 14, color: 0xFF757575),
      _in('email', 'E-mail'),
      _in('senha', 'Senha'),
      AppComponent(id: 'lembrar', type: CompType.checkbox, text: 'Lembrar de mim'),
      _btn('entrar', 'ENTRAR', [
        AppAction(type: ActionType.ifCond, cond: 'vazio', text: '{email}', then: [
          AppAction(type: ActionType.toast, text: 'Digite o e-mail'),
        ], otherwise: [
          AppAction(type: ActionType.ifCond, cond: 'contem', text: '{email}', text2: '@', then: [
            AppAction(type: ActionType.ifCond, cond: 'vazio', text: '{senha}', then: [
              AppAction(type: ActionType.toast, text: 'Digite a senha'),
            ], otherwise: [
              AppAction(type: ActionType.save, key: 'email', text: '{email}'),
              AppAction(type: ActionType.goTo, screen: 'inicio'),
            ]),
          ], otherwise: [
            AppAction(type: ActionType.toast, text: 'E-mail inválido'),
          ]),
        ]),
      ]),
      _t('esqueci', 'Esqueci minha senha', size: 14, align: 'center', color: 0xFF3949AB),
    ]);
    p.screens.first.onOpen.add(AppAction(type: ActionType.setText, target: 'email', text: '{salvo:email}'));
    p.screens.add(AppScreen(name: 'inicio', title: 'Início', components: [
      _t('bemvindo', '', size: 22, bold: true),
      _btn('sair', 'SAIR', [AppAction(type: ActionType.back)], bg: 0xFF757575),
    ], onOpen: [
      AppAction(type: ActionType.setText, target: 'bemvindo', text: 'Bem-vindo, {salvo:email}!'),
    ]));
    return p;
  }),
  AppTemplate('chat', 'Chat', 'Lista de mensagens com campo e botão de enviar (fica salvo no aparelho).', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF00796B);
    p.screens.first.components.addAll([
      AppComponent(id: 'mensagens', type: CompType.list, saveItems: true, weight: 1, items: 'Bot: Olá! Escreva uma mensagem.'),
      AppComponent(id: 'barra', type: CompType.linearH, children: [
        AppComponent(id: 'campo', type: CompType.input, hint: 'Mensagem', weight: 1),
        _btn('enviar', 'ENVIAR', [
          AppAction(type: ActionType.ifCond, cond: 'nao_vazio', text: '{campo}', then: [
            AppAction(type: ActionType.listAdd, target: 'mensagens', text: 'Você: {campo}'),
            AppAction(type: ActionType.listAdd, target: 'mensagens', text: 'Bot: Recebi "{campo}"'),
            AppAction(type: ActionType.clearField, target: 'campo'),
          ]),
        ]),
      ]),
    ]);
    return p;
  }),
  AppTemplate('config', 'Tela de configurações', 'Linhas com interruptor, caixa de seleção e barra deslizante em cartões.', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF455A64);
    p.screens.first.components.addAll([
      _t('geral', 'GERAL', size: 12, bold: true, color: 0xFF757575),
      AppComponent(id: 'cartao_geral', type: CompType.card, padding: 16, children: [
        AppComponent(id: 'notificacoes', type: CompType.toggle, text: 'Notificações'),
        AppComponent(id: 'sons', type: CompType.checkbox, text: 'Sons do app'),
      ]),
      _t('tela', 'TELA', size: 12, bold: true, color: 0xFF757575),
      AppComponent(id: 'cartao_tela', type: CompType.card, padding: 16, children: [
        _t('rotulo_fonte', 'Tamanho do texto', size: 14),
        AppComponent(id: 'fonte', type: CompType.seek, value: 50, max: 100),
      ]),
      _btn('salvar', 'SALVAR', [
        AppAction(type: ActionType.save, key: 'notificacoes', text: '{notificacoes}'),
        AppAction(type: ActionType.save, key: 'sons', text: '{sons}'),
        AppAction(type: ActionType.toast, text: 'Configurações salvas'),
      ]),
    ]);
    return p;
  }),
  AppTemplate('cartoes', 'Lista com cartões', 'Cartões com título, descrição e botão (canto arredondado e sombra).', (name) {
    final p = AppProject(id: AppProject.newId(), name: name, color: 0xFF6A1B9A);
    AppComponent card(String id, String t, String d) => AppComponent(id: 'cartao_$id', type: CompType.card, padding: 16, children: [
          _t('titulo_$id', t, size: 18, bold: true),
          _t('desc_$id', d, size: 14, color: 0xFF616161),
          _btn('abrir_$id', 'ABRIR', [AppAction(type: ActionType.dialog, text: t, text2: d)]),
        ]);
    p.screens.first.components.addAll([
      _t('titulo', 'Destaques', size: 22, bold: true),
      card('1', 'Primeiro cartão', 'Toque em ABRIR para ver os detalhes.'),
      card('2', 'Segundo cartão', 'Cada cartão tem canto de 12 dp e sombra.'),
      card('3', 'Terceiro cartão', 'Troque os textos ou copie um cartão para criar mais.'),
    ]);
    return p;
  }),
];
