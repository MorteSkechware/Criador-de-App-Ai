import '../models/app_project.dart';
import '../models/blocks.dart';
import 'block_java.dart';
import 'codegen.dart';

/// Deixa o app que a IA criou inteiro e funcionando: toda tela que um botão abre existe,
/// a variável Intent que os blocos de navegação usam existe, e cada tela nova tem como voltar.
class AiAppBuilder {
  AiAppBuilder._();

  static final _screenName = RegExp(r'^[a-z][a-z0-9_]{0,40}$');

  /// Nome de tela a partir do que a IA escreveu ("PerfilActivity", "perfil", "Perfil do usuário").
  static String screenNameOf(String v) {
    var t = v.trim();
    if (t.endsWith('Activity') && t.length > 8) t = t.substring(0, t.length - 8);
    t = t
        .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m[1]}')
        .toLowerCase()
        .replaceAll(RegExp(r'[áàâã]'), 'a')
        .replaceAll(RegExp(r'[éê]'), 'e')
        .replaceAll('í', 'i')
        .replaceAll(RegExp(r'[óôõ]'), 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    if (t.isEmpty) return '';
    if (!RegExp(r'^[a-z]').hasMatch(t)) t = 'tela_$t';
    return t;
  }

  static AppScreen? _find(AppProject p, String v) {
    final n = screenNameOf(v);
    return p.screen(v) ?? p.screen(n) ?? p.screens.where((s) => s.activity == v).firstOrNull;
  }

  /// Completa o projeto. Devolve o que foi acrescentado (para mostrar ao criador).
  static List<String> complete(AppProject p, {bool reportIdle = true}) {
    final notes = <String>[];
    // telas que alguém abre
    for (var i = 0; i < p.screens.length; i++) {
      final s = p.screens[i];
      final intents = <String>{};
      for (final a in CodeGen.actionsOf(s).toList()) {
        if (a.type == ActionType.goTo && a.screen.trim().isNotEmpty) {
          a.screen = _ensure(p, a.screen, s, notes).name;
        }
        final b = a.block;
        if (b == null) continue;
        _walk(b, (x) {
          if (x.op == 'intentSetScreen' && x.params.length >= 2 && x.params[1] is String && '${x.params[1]}'.trim().isNotEmpty) {
            x.params[1] = _ensure(p, '${x.params[1]}', s, notes).name;
          }
          if (const {'intentSetScreen', 'intentPutExtra', 'startActivity', 'intentSetFlags', 'intentSetAction', 'intentSetData'}.contains(x.op) &&
              x.params.isNotEmpty &&
              x.params[0] is String) {
            final v = '${x.params[0]}'.trim();
            intents.add(v.isEmpty ? 'intent' : v);
            if (v.isEmpty) x.params[0] = 'intent';
          }
        });
      }
      for (final n in intents) {
        if (!ScreenVar.validName.hasMatch(n) || s.vars.any((v) => v.name == n) || s.all.any((c) => c.id == n)) continue;
        s.vars.add(ScreenVar(kind: VarKind.intent, name: n));
        notes.add('${s.name}: variável Intent "$n" criada para abrir as telas.');
      }
    }
    // botões sem nada para fazer
    for (final s in reportIdle ? p.screens : const <AppScreen>[]) {
      for (final c in s.all) {
        if (const {CompType.button, CompType.materialButton}.contains(c.type) && (c.events[EventType.click]?.isEmpty ?? true)) {
          notes.add('${s.name}: o botão "${c.text.isEmpty ? c.id : c.text}" ainda não faz nada.');
        } else if (const {CompType.button, CompType.materialButton}.contains(c.type)) {
          var hollow = false;
          void look(List<AppAction> l) {
            for (final a in l) {
              final b = a.block;
              if (b != null) _walk(b, (x) => hollow |= (x.op == 'if' || x.op == 'ifElse') && x.sub1.isEmpty);
              look(a.then);
            }
          }

          look(c.events[EventType.click]!);
          if (hollow) notes.add('${s.name}: o botão "${c.text.isEmpty ? c.id : c.text}" só confere o campo; falta a ação no "então".');
        }
      }
    }
    return notes;
  }

  static void _walk(Block b, void Function(Block) f) {
    f(b);
    for (final x in b.params) {
      if (x is Block) _walk(x, f);
    }
    for (final a in [...b.sub1, ...b.sub2]) {
      if (a.block != null) _walk(a.block!, f);
    }
  }

  /// A tela [v] (cria uma simples, com título e botão voltar, se não existir).
  static AppScreen _ensure(AppProject p, String v, AppScreen from, List<String> notes) {
    final have = _find(p, v);
    if (have != null) return have;
    var name = screenNameOf(v);
    if (!_screenName.hasMatch(name)) name = 'tela${p.screens.length + 1}';
    final title = v.trim().endsWith('Activity')
        ? name.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ')
        : v.trim();
    final s = AppScreen(name: name, title: title.isEmpty ? name : title);
    s.components.addAll([
      AppComponent(id: 'titulo', type: CompType.text, text: s.title, textSize: 22, bold: true),
      AppComponent(id: 'conteudo', type: CompType.text, text: 'Conteúdo de ${s.title}.'),
      AppComponent(
        id: 'voltar',
        type: CompType.button,
        text: 'Voltar',
        events: {
          EventType.click: [AppAction.ofBlock(Block(op: 'finishActivity'))],
        },
      ),
    ]);
    p.screens.add(s);
    notes.add('Tela "${s.name}" criada: o ${from.name} abre ela.');
    return s;
  }

  static final _externalLib = RegExp(
      r'\b(com\.bumptech\.glide|Glide\.with|okhttp3|com\.squareup\.[a-z]+|Picasso\.|com\.google\.firebase|com\.google\.android\.gms|com\.airbnb\.lottie|de\.hdodenhof)');

  /// Tira do app da IA o que não existe no projeto e quebraria o APK: imagens que não foram
  /// adicionadas, Custom View que não existe e código Java com bibliotecas de fora.
  static List<String> sanitize(AppProject p) {
    final notes = <String>[];
    p.link();
    void fixComps(AppScreen s) {
      for (final c in s.all.where((c) => !c.isIncluded)) {
        if ((c.type == CompType.image || c.type == CompType.circleImage) && c.text.isNotEmpty && !p.images.containsKey(c.text)) {
          notes.add('${s.name}: imagem "${c.text}" não está no projeto; ${c.id} ficou sem imagem (adicione em Imagens).');
          c.text = '';
        }
        if (c.bgImage.isNotEmpty && !p.images.containsKey(c.bgImage)) {
          notes.add('${s.name}: imagem de fundo "${c.bgImage}" não está no projeto; ${c.id} ficou sem ela.');
          c.bgImage = '';
        }
        if (c.type.hasItemLayout && c.itemLayout.isNotEmpty && p.customView(c.itemLayout) == null) {
          notes.add('${s.name}: Custom View "${c.itemLayout}" não existe; ${c.id} usa o item padrão.');
          c.itemLayout = '';
        }
      }
      void clean(List<AppAction> l) {
        l.removeWhere((a) {
          final bad = a.type == ActionType.java && _externalLib.hasMatch(a.code);
          if (bad) notes.add('${s.name}: código Java com biblioteca de fora foi tirado (${_externalLib.firstMatch(a.code)![1]}).');
          return bad;
        });
        for (final a in l) {
          clean(a.then);
          clean(a.otherwise);
        }
      }

      clean(s.onOpen);
      for (final c in s.all) {
        for (final l in c.events.values) {
          clean(l);
        }
      }
    }

    for (final s in [...p.screens, ...p.customViews]) {
      fixComps(s);
    }
    p.link();
    notes.addAll(repairBlocks(p));
    return notes;
  }

  static const _textWidgets = {CompType.text, CompType.input, CompType.button};

  /// Conserta enganos comuns da IA nos blocos (também vale para projetos importados feitos por ela):
  /// "definir variável" num campo de texto vira setText, e lista e posição trocadas de lugar
  /// (ex.: remover posição [lista] de (pos)) voltam para a ordem certa.
  static List<String> repairBlocks(AppProject p) {
    final notes = <String>[];
    for (final s in [...p.screens, ...p.customViews]) {
      final vars = {for (final v in s.vars) v.name};
      final textIds = {for (final c in s.all) if (_textWidgets.contains(c.type)) c.id};
      final lists = BlockJava.options(p, s, 'list').toSet();
      // More Block vira o método _nome(): código direto que chama nome() sem o "_" não compila
      final funcNames = {for (final f in s.funcs) f.name};
      final callRe = funcNames.isEmpty
          ? null
          : RegExp(r'(?<![\w.$])(' + funcNames.map(RegExp.escape).join('|') + r')\s*\(');
      String fixCalls(String code, String where) {
        if (callRe == null) return code;
        final out = code.replaceAllMapped(callRe, (m) {
          // não mexe na declaração do próprio método (ex.: "void nome(")
          final before = code.substring(0, m.start).trimRight();
          if (RegExp(r'\b(void|int|String|boolean|double|long|float|Object|public|private|static)$').hasMatch(before)) return m.group(0)!;
          return '_${m.group(0)}';
        });
        if (out != code) notes.add('${s.name}: $where chamava More Block sem o "_" (ex.: nome() → _nome()), foi arrumado.');
        return out;
      }

      void fix(Block b) {
        if (b.op == 'addSourceDirectly' && b.params.isNotEmpty && b.params[0] is String) {
          b.params[0] = fixCalls(b.params[0] as String, 'código direto');
        }
        if (b.op == 'setVarString' && b.params.length == 2) {
          final t = b.params[0];
          if (t is String && !vars.contains(t) && textIds.contains(t)) {
            b.op = 'setText';
            notes.add('${s.name}: "definir $t" virou "mudar texto de $t" ($t é um widget, não variável).');
          }
        }
        final kinds = findBlockDef(b.op)?.params ?? const <String>[];
        if (kinds.length != b.params.length) return;
        for (var j = 0; j < kinds.length; j++) {
          if (!kinds[j].startsWith('m.list')) continue;
          final lv = b.params[j];
          if (lv is String && lists.contains(lv)) continue;
          for (var i = 0; i < kinds.length; i++) {
            final x = b.params[i];
            if (kinds[i] == 'd' && x is String && lists.contains(x)) {
              b.params[i] = lv;
              b.params[j] = x;
              notes.add('${s.name}: bloco ${b.op} com lista e posição trocadas foi arrumado.');
              break;
            }
          }
        }
      }

      void walkActions(List<AppAction> l) {
        for (final a in l) {
          if (a.type == ActionType.java) a.code = fixCalls(a.code, 'código Java');
          if (a.block != null) _walk(a.block!, fix);
          walkActions(a.then);
          walkActions(a.otherwise);
        }
      }

      walkActions(s.onOpen);
      walkActions(s.onFab);
      for (final f in s.funcs) {
        walkActions(f.actions);
      }
      for (final l in s.activityEvents.values) {
        walkActions(l);
      }
      for (final m in s.drawerEvents.values) {
        for (final l in m.values) {
          walkActions(l);
        }
      }
      for (final c in s.all) {
        for (final l in c.events.values) {
          walkActions(l);
        }
        for (final m in c.includeEvents.values) {
          for (final l in m.values) {
            walkActions(l);
          }
        }
      }
      for (final v in s.vars) {
        for (final l in v.events.values) {
          walkActions(l);
        }
      }
    }
    return notes;
  }
}
