import 'package:material_ui/material_ui.dart';

import '../services/code_check.dart';

/// Cores do código: palavras da linguagem, tipos, textos, números, comentários e tags.
class CodeColors {
  const CodeColors._(this.keyword, this.type, this.string, this.number, this.comment, this.annotation);
  final Color keyword, type, string, number, comment, annotation;

  static const light = CodeColors._(Color(0xFF6B21A8), Color(0xFF0F5C8A), Color(0xFF1B6B3A), Color(0xFFA63D00), Color(0xFF64707D), Color(0xFF8A5A00));
  static const dark = CodeColors._(Color(0xFFD0A6FF), Color(0xFF7FCBFF), Color(0xFF9BE3A8), Color(0xFFFFB787), Color(0xFF93A0AE), Color(0xFFF2CC6B));

  static CodeColors of(Brightness b) => b == Brightness.dark ? dark : light;
}

/// Pinta Java, Kotlin e XML. Arquivo muito grande fica sem cor, para o editor não travar.
class CodeHighlight {
  CodeHighlight._();

  static const maxLength = 60000;

  static final _code = RegExp(
    r'(//[^\n]*|/\*[\s\S]*?(?:\*/|$))'
    r'|("""[\s\S]*?(?:"""|$)|"(?:[^"\\\n]|\\.)*"?|'
    "'(?:[^'\\\\\\n]|\\\\.)*'?)"
    r'|(@[A-Za-z_]\w*)'
    r'|\b(abstract|assert|boolean|break|byte|case|catch|char|class|continue|data|default|do|double|else|enum|extends|false|final|finally|float|for|fun|if|implements|import|in|instanceof|int|interface|is|long|native|new|null|object|override|package|private|protected|public|return|short|static|super|switch|synchronized|this|throw|throws|true|try|val|var|void|volatile|when|while)\b'
    r'|\b(0[xX][0-9a-fA-F]+[lL]?|\d+(?:\.\d+)?(?:\.dp|\.sp|[fFdDlL])?)\b'
    r'|\b([A-Z]\w*)\b',
  );
  static final _xml = RegExp(
    r'(<!--[\s\S]*?(?:-->|$))'
    r'|("[^"]*"?)'
    r'|(<\?[^>]*>?)'
    r'|(</?[A-Za-z_][\w.:-]*|/?>)'
    r'|(#[0-9a-fA-F]{3,8}\b)'
    r'|\b([A-Za-z_][\w.:-]*)(?=\s*=)',
  );

  static List<TextSpan> spans(String text, CodeColors k) {
    if (text.length > maxLength) return [TextSpan(text: text)];
    final out = <TextSpan>[];
    var last = 0;
    final colors = [k.comment, k.string, k.annotation, k.keyword, k.number, k.type];
    for (final m in (CodeCheck.isXml(text) ? _xml : _code).allMatches(text)) {
      if (m.end == m.start) continue;
      if (m.start > last) out.add(TextSpan(text: text.substring(last, m.start)));
      var g = 1;
      while (m.group(g) == null) {
        g++;
      }
      out.add(TextSpan(text: m.group(0), style: TextStyle(color: colors[g - 1])));
      last = m.end;
    }
    if (last < text.length) out.add(TextSpan(text: text.substring(last)));
    return out;
  }
}

/// Controller de um campo de código: pinta enquanto se digita.
class CodeController extends TextEditingController {
  CodeController({super.text});

  String? _text;
  Brightness? _brightness;
  List<TextSpan> _spans = const [];

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final b = Theme.of(context).brightness;
    if (_text != text || _brightness != b) {
      _text = text;
      _brightness = b;
      _spans = CodeHighlight.spans(text, CodeColors.of(b));
    }
    return TextSpan(style: style, children: _spans);
  }

  /// Põe [s] no lugar do cursor (ou da seleção).
  void insert(String s) {
    final at = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    value = TextEditingValue(
      text: text.replaceRange(at.start, at.end, s),
      selection: TextSelection.collapsed(offset: at.start + s.length),
    );
  }
}

/// Barra embaixo do editor: símbolos difíceis de achar no teclado do celular e o aviso do que falta fechar.
class CodeBar extends StatelessWidget {
  const CodeBar({super.key, required this.controller});
  final CodeController controller;

  static const _java = ['{', '}', '(', ')', ';', '"', '=', '.', '<', '>', '[', ']', '&', '|', '!', '    '];
  static const _xml = ['<', '>', '/', '"', '=', 'android:', 'app:', '@', '?attr/', '#', 'dp', '    '];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) {
        final text = controller.text;
        final bad = text.trim().isEmpty || text.length > CodeHighlight.maxLength ? null : CodeCheck.check(text);
        return Material(
          color: cs.surfaceContainerHigh,
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (bad != null)
                Container(
                  key: const ValueKey('codeProblem'),
                  color: cs.errorContainer,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Text('$bad', style: TextStyle(fontSize: 12.5, color: cs.onErrorContainer)),
                ),
              SizedBox(
                height: 44,
                // fora do foco: tocar num símbolo não fecha o teclado
                child: ExcludeFocus(child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final s in CodeCheck.isXml(text) ? _xml : _java)
                    TextButton(
                      key: ValueKey('sym_${s.trim().isEmpty ? 'tab' : s}'),
                      style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 8)),
                      onPressed: () => controller.insert(s),
                      child: Text(s.trim().isEmpty ? 'Tab' : s, style: const TextStyle(fontFamily: 'monospace', fontSize: 15)),
                    ),
                ])),
              ),
            ]),
          ),
        );
      },
    );
  }
}
