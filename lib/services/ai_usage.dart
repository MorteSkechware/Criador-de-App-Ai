import 'package:shared_preferences/shared_preferences.dart';

/// Tokens que a IA gastou: enviados ([input]) e recebidos ([output], com o raciocínio).
/// Os números vêm da própria resposta da empresa; a que não informa conta só como pedido.
class AiUsage {
  const AiUsage({this.input = 0, this.output = 0, this.calls = 0});
  final int input;
  final int output;
  final int calls;

  int get total => input + output;

  AiUsage operator +(AiUsage o) => AiUsage(input: input + o.input, output: output + o.output, calls: calls + o.calls);
  AiUsage operator -(AiUsage o) => AiUsage(input: input - o.input, output: output - o.output, calls: calls - o.calls);

  /// Lê o "usage" de uma resposta: Claude, API "interactions" do Google ou compatíveis com a OpenAI.
  factory AiUsage.fromResponse(Object? body) {
    final u = body is Map ? body['usage'] : null;
    if (u is! Map) return const AiUsage(calls: 1);
    int n(String k) => (u[k] as Object?) is num ? (u[k] as num).toInt() : 0;
    if (u.containsKey('total_input_tokens') || u.containsKey('total_output_tokens')) {
      return AiUsage(
        input: n('total_input_tokens') + n('total_tool_use_tokens'),
        output: n('total_output_tokens') + n('total_thought_tokens'),
        calls: 1,
      );
    }
    if (u.containsKey('input_tokens')) {
      return AiUsage(
        input: n('input_tokens') + n('cache_creation_input_tokens') + n('cache_read_input_tokens'),
        output: n('output_tokens'),
        calls: 1,
      );
    }
    final input = n('prompt_tokens'), output = n('completion_tokens'), rest = n('total_tokens') - input;
    // o Gemini compatível deixa o raciocínio só no total
    return AiUsage(input: input, output: rest > output ? rest : output, calls: 1);
  }

  /// "12.345"
  static String number(int n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '.');

  /// Linha para mostrar ao criador.
  String get label {
    final c = '$calls ${calls == 1 ? 'pedido' : 'pedidos'} à IA';
    if (total == 0) return '$c. A empresa não informou os tokens.';
    return '${number(total)} tokens (${number(input)} enviados, ${number(output)} recebidos) em $c';
  }
}

/// Soma do que a IA gastou neste aparelho, desde a última vez que o criador zerou.
class AiUsageMeter {
  AiUsageMeter._();
  static final instance = AiUsageMeter._();

  /// Gasto desde que o app abriu. Para saber o de um pedido, compare antes e depois.
  AiUsage session = const AiUsage();
  AiUsage total = const AiUsage();

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    total = AiUsage(input: sp.getInt('ai_used_in') ?? 0, output: sp.getInt('ai_used_out') ?? 0, calls: sp.getInt('ai_used_calls') ?? 0);
  }

  Future<void> add(AiUsage u) {
    session += u;
    total += u;
    return _save();
  }

  Future<void> reset() {
    total = const AiUsage();
    return _save();
  }

  Future<void> _save() async {
    final t = total;
    final sp = await SharedPreferences.getInstance();
    await sp.setInt('ai_used_in', t.input);
    await sp.setInt('ai_used_out', t.output);
    await sp.setInt('ai_used_calls', t.calls);
  }
}
