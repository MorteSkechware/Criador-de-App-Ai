import '../models/app_project.dart';
import '../models/blocks.dart';
import 'codegen.dart';
import 'storage.dart';

/// Uma lição que a IA aprendeu neste aparelho.
class AiLesson {
  AiLesson({required this.kind, required this.text, this.count = 1, DateTime? at}) : at = at ?? DateTime.now();

  /// 'evite' (engano da IA que o Criador consertou), 'conserto' (erro do build que a IA resolveu) ou 'ok' (app que compilou).
  final String kind;
  final String text;
  int count;
  DateTime at;

  factory AiLesson.fromJson(Map<String, dynamic> j) => AiLesson(
    kind: '${j['k'] ?? 'evite'}',
    text: '${j['t'] ?? ''}',
    count: (j['n'] as num?)?.toInt() ?? 1,
    at: DateTime.tryParse('${j['at'] ?? ''}'),
  );

  Map<String, dynamic> toJson() => {'k': kind, 't': text, 'n': count, 'at': at.toIso8601String()};
}

/// Memória da IA: a cada app criado, conserto e build que dá certo, o Criador guarda uma lição curta
/// (só no aparelho) e manda as mais importantes junto com os próximos pedidos. Assim a IA para de repetir
/// os mesmos enganos e repete o que funcionou. Nunca guarda chaves, senhas ou endereços.
class AiMemory {
  AiMemory._();
  static final instance = AiMemory._();

  static const _key = 'aiMemory';
  static const maxLessons = 60;

  List<AiLesson> get lessons => [
    for (final m in (Storage.instance.settings[_key] as List? ?? const []))
      if (m is Map) AiLesson.fromJson(Map<String, dynamic>.from(m)),
  ];

  Future<void> _save(List<AiLesson> l) async {
    l.sort((a, b) => _score(b).compareTo(_score(a)));
    await Storage.instance.setSetting(_key, l.isEmpty ? null : [for (final x in l.take(maxLessons)) x.toJson()]);
  }

  /// Mais repetida e mais recente primeiro.
  static double _score(AiLesson l) => l.count * 10 + l.at.millisecondsSinceEpoch / 8.64e7 / 30;

  static final _secret = RegExp(r'(AIza[\w-]{10,}|sk-[\w-]{10,}|gsk_\w{10,}|\d{8,10}:[\w-]{30,}|https?://\S+|[\w.+-]+@[\w-]+\.[\w.]+)');

  /// Tira nomes do projeto (ids, telas) para a lição valer para qualquer app.
  static String _clean(String t) {
    var s = t.replaceAll(_secret, '…').replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceFirst(RegExp(r'^[a-z_][a-z0-9_]*: '), ''); // "tela: "
    if (s.length > 220) s = '${s.substring(0, 217)}…';
    return s;
  }

  Future<void> add(String kind, String text) async {
    final t = _clean(text);
    if (t.length < 8) return;
    final l = lessons;
    final key = _norm(t);
    final old = l.where((x) => x.kind == kind && _norm(x.text) == key).firstOrNull;
    if (old != null) {
      old
        ..count += 1
        ..at = DateTime.now();
    } else {
      l.add(AiLesson(kind: kind, text: t));
    }
    await _save(l);
  }

  /// Compara sem os nomes entre aspas (o mesmo engano em widgets diferentes conta como um só).
  static String _norm(String t) {
    var s = t.toLowerCase();
    // nomes que aparecem entre aspas (ids, telas) saem do texto todo
    final names = {for (final m in RegExp(r'"([^"]*)"').allMatches(s)) ...RegExp(r'[a-z_][a-z0-9_]*').allMatches(m[1]!).map((x) => x[0]!)};
    s = s.replaceAll(RegExp(r'"[^"]*"'), '""');
    for (final n in names.where((n) => n.length > 2)) {
      s = s.replaceAll(RegExp('\\b${RegExp.escape(n)}\\b'), '_');
    }
    return s.replaceAll(RegExp(r'\d+'), '0');
  }

  // avisos do AiAppBuilder que mostram um engano da IA (vale aprender)
  static final _mistake = RegExp(
    r'(virou "mudar texto|lista e posição trocadas|só confere o campo|ainda não faz nada|não está no projeto|não existe; .* usa|'
    r'biblioteca de fora|bloco ignorado|não existe nas variáveis)',
  );

  /// Depois que a IA cria ou muda um app: guarda os enganos que o Criador teve de consertar.
  Future<void> learnFromNotes(Iterable<String> notes) async {
    for (final n in notes) {
      if (_mistake.hasMatch(n)) await add('evite', n);
    }
  }

  /// A IA corrigiu um erro de build e a correção foi aplicada.
  Future<void> learnFix(String buildLog, String summary) async {
    final err = buildLog
        .split('\n')
        .map((l) => l.trim())
        .where((l) => RegExp(r'(error|erro|cannot find symbol|not found|incompatible|expected)', caseSensitive: false).hasMatch(l))
        .take(1)
        .join();
    if (err.isEmpty || summary.trim().isEmpty) return;
    await add('conserto', 'Erro "${_clean(err)}" → ${summary.trim()}');
  }

  /// O APK compilou: guarda como o app foi montado (telas, widgets e blocos mais usados).
  Future<void> learnSuccess(AppProject p) async {
    final kinds = <String, int>{}, ops = <String, int>{};
    for (final s in [...p.screens, ...p.customViews]) {
      for (final c in s.all) {
        kinds[c.type.androidClass] = (kinds[c.type.androidClass] ?? 0) + 1;
      }
      for (final a in CodeGen.actionsOf(s)) {
        void walk(Block b) {
          ops[b.op] = (ops[b.op] ?? 0) + 1;
          for (final x in b.params) {
            if (x is Block) walk(x);
          }
        }

        if (a.block != null) walk(a.block!);
      }
    }
    if (ops.isEmpty) return;
    List<String> top(Map<String, int> m, int n) => (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(n).map((e) => e.key).toList();
    final vars = {for (final s in p.screens) for (final v in s.vars) v.kind.name}.toList()..sort();
    await add(
      'ok',
      'Compilou sem erro: ${p.screens.length} tela(s), ${p.customViews.length} Custom View(s); widgets ${top(kinds, 5).join(', ')}; '
          '${vars.isEmpty ? '' : 'componentes ${vars.take(5).join(', ')}; '}blocos ${top(ops, 8).join(', ')}.',
    );
  }

  /// Texto para o prompt (as lições mais importantes).
  String get forPrompt {
    final l = lessons;
    if (l.isEmpty) return '';
    String part(String kind, String title, int n) {
      final x = l.where((e) => e.kind == kind).take(n).toList();
      return x.isEmpty ? '' : '$title\n${x.map((e) => '- ${e.text}${e.count > 1 ? ' (${e.count}x)' : ''}').join('\n')}\n';
    }

    return 'O QUE VOCÊ JÁ APRENDEU NESTE APARELHO (use para fazer melhor desta vez):\n'
        '${part('evite', 'Enganos seus que o Criador teve de consertar (NÃO repita):', 10)}'
        '${part('conserto', 'Erros de build que você já resolveu (faça certo desde o começo):', 6)}'
        '${part('ok', 'Apps que compilaram sem erro (siga a mesma organização):', 4)}';
  }

  Future<void> clear() => Storage.instance.setSetting(_key, null);
}
