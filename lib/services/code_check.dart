/// Problema de digitação num código (linha a partir de 1).
class CodeProblem {
  const CodeProblem(this.line, this.message);
  final int line;
  final String message;

  @override
  String toString() => 'Linha $line: $message';
}

/// Confere chaves, parênteses, colchetes e aspas de Java/Kotlin, e tags de XML, sem compilar.
/// Só avisa: nunca impede de salvar.
class CodeCheck {
  CodeCheck._();

  static bool isXml(String code) => code.trimLeft().startsWith('<');

  /// Primeiro problema achado (null = tudo certo).
  static CodeProblem? check(String code, {bool? xml}) => (xml ?? isXml(code)) ? _xml(code) : _braces(code);

  static CodeProblem? _braces(String code) {
    const close = {'(': ')', '[': ']', '{': '}'};
    final open = <(String, int)>[];
    var line = 1, i = 0;
    while (i < code.length) {
      final c = code[i];
      if (c == '\n') {
        line++;
      } else if (code.startsWith('//', i)) {
        final e = code.indexOf('\n', i);
        if (e < 0) break;
        i = e;
        continue;
      } else if (code.startsWith('/*', i)) {
        final e = code.indexOf('*/', i + 2);
        if (e < 0) return CodeProblem(line, 'comentário /* sem o */ no fim');
        line += '\n'.allMatches(code.substring(i, e)).length;
        i = e + 2;
        continue;
      } else if (code.startsWith('"""', i)) {
        final e = code.indexOf('"""', i + 3);
        if (e < 0) return CodeProblem(line, 'texto """ sem fechar');
        line += '\n'.allMatches(code.substring(i, e)).length;
        i = e + 3;
        continue;
      } else if (c == '"' || c == "'") {
        var j = i + 1;
        while (j < code.length && code[j] != c && code[j] != '\n') {
          j += code[j] == r'\' ? 2 : 1;
        }
        if (j >= code.length || code[j] != c) return CodeProblem(line, 'aspas $c sem fechar');
        i = j + 1;
        continue;
      } else if (close.containsKey(c)) {
        open.add((c, line));
      } else if (close.containsValue(c)) {
        if (open.isEmpty) return CodeProblem(line, '"$c" sobrando');
        final (o, at) = open.removeLast();
        // o fechamento é de um que abriu antes: o esquecido é o de dentro
        if (close[o] != c && open.any((x) => close[x.$1] == c)) return CodeProblem(at, 'falta fechar o "$o"');
        if (close[o] != c) return CodeProblem(line, '"$c" no lugar de "${close[o]}" (o "$o" abriu na linha $at)');
      }
      i++;
    }
    if (open.isEmpty) return null;
    final (o, at) = open.last;
    return CodeProblem(at, 'falta fechar o "$o"');
  }

  static final _tag = RegExp(r'<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<(/?)([A-Za-z_][\w.:-]*)((?:[^<>"'
      "'"
      r']|"[^"]*"|'
      "'[^']*'"
      r')*?)(/?)>|<');

  static CodeProblem? _xml(String code) {
    int lineOf(int at) => '\n'.allMatches(code.substring(0, at)).length + 1;
    final open = <(String, int)>[];
    for (final m in _tag.allMatches(code)) {
      final name = m.group(2);
      if (name == null) {
        if (m.group(0) == '<') return CodeProblem(lineOf(m.start), 'tag sem fechar (falta ">" ou aspas)');
        continue;
      }
      if (m.group(1) == '/') {
        if (open.isEmpty) return CodeProblem(lineOf(m.start), '</$name> sobrando');
        final (o, at) = open.removeLast();
        if (o != name) return CodeProblem(lineOf(m.start), '</$name> no lugar de </$o> (aberta na linha ${lineOf(at)})');
      } else if (m.group(4) != '/') {
        open.add((name, m.start));
      }
    }
    if (open.isEmpty) return null;
    final (o, at) = open.last;
    return CodeProblem(lineOf(at), 'falta fechar <$o>');
  }
}
