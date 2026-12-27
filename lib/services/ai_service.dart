import 'ai_memory.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/motion.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import 'ai_app_builder.dart';
import 'ai_blueprint.dart';
import 'ai_examples.dart';
import 'ai_usage.dart';
import 'api_apps.dart';
import 'app_ideas.dart';
import 'sample_images.dart';
import 'ai_blocks.dart';
import 'block_java.dart';
import 'codegen.dart';
import 'prompt_sanitizer.dart';

enum AiTask {
  createApp('Criar um app completo'),
  javaCode('Escrever código Java para uma ação'),
  explainError('Explicar e corrigir erro de compilação'),
  newBlock('Criar um bloco novo'),
  blocks('Montar blocos para um evento'),
  assistant('Ajustar o projeto (assistente)'),
  missingBlocks('Criar os blocos que faltam no app'),
  translate('Traduzir os textos de um app'),
  apkPatch('Planejar mudanças num APK (Oficina de APK)'),
  appIdea('Criar uma ideia de app (nicho, público, telas)'),
  plan('Planejar a mudança no projeto, sem mudar nada ainda');

  const AiTask(this.label);
  final String label;
}

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// O criador tocou em Cancelar.
class AiCancelled extends AiException {
  AiCancelled() : super('Pedido cancelado.');
}

/// Empresas de IA aceitas. Claude usa a API própria; as outras usam o formato
/// "compatível com OpenAI" (chat/completions), que ChatGPT, Gemini, DeepSeek, Groq,
/// OpenRouter, Ollama e LM Studio entendem.
enum AiProvider {
  claude('Claude (Anthropic)', 'https://api.anthropic.com/v1', 'console.anthropic.com', true),
  openai('ChatGPT (OpenAI)', 'https://api.openai.com/v1', 'platform.openai.com', true),
  gemini('Gemini (Google)', 'https://generativelanguage.googleapis.com/v1beta/openai', 'aistudio.google.com', true),
  deepseek('DeepSeek', 'https://api.deepseek.com/v1', 'platform.deepseek.com', true),
  groq('Groq', 'https://api.groq.com/openai/v1', 'console.groq.com', true),
  openrouter('OpenRouter (vários modelos)', 'https://openrouter.ai/api/v1', 'openrouter.ai', true),
  local('IA no computador (Ollama / LM Studio)', 'http://192.168.0.10:11434/v1', 'ollama.com', false),
  custom('Outra (compatível com OpenAI)', 'https://', '', false);

  const AiProvider(this.label, this.baseUrl, this.site, this.needsKey);
  final String label;
  final String baseUrl;
  final String site;
  final bool needsKey;

  static AiProvider from(String? v) => AiProvider.values.firstWhere((p) => p.name == v, orElse: () => AiProvider.claude);
}

/// IA integrada. Você usa a SUA chave de API; ela fica guardada só neste aparelho
/// (armazenamento seguro) e nunca vai no texto dos pedidos.
class AiService extends ChangeNotifier {
  AiService._();
  static final AiService instance = AiService._();

  static const _version = '2026-10-21';
  final _secure = const FlutterSecureStorage();
  final _http = http.Client();

  AiProvider provider = AiProvider.claude;
  String baseUrl = AiProvider.claude.baseUrl;
  String model = 'claude-opus-5-5';
  String effort = 'medium';
  bool hasKey = false;

  /// Quando ligado, a IA já prepara sozinha o que faltar (blocos desconhecidos) ao abrir um projeto.
  /// Nada é aplicado sem o criador revisar.
  bool autoFill = true;

  /// Gemini: pesquisa no Google antes de responder (dados atuais, documentação nova).
  /// Usa a API "interactions" do Google com a ferramenta google_search.
  bool webSearch = false;

  /// A última resposta saiu sem a pesquisa na web porque a conta não tem cota para ela
  /// (o plano grátis do Google não inclui a pesquisa).
  bool searchSkipped = false;

  /// Endereço + modelo em que a pesquisa na web já deu limite: não repete o pedido que vai falhar.
  final _noSearch = <String>{};

  /// Chave de cada empresa guardada separada (a do Claude mantém o nome antigo).
  String _keyName(AiProvider p) => p == AiProvider.claude ? 'claude_api_key' : 'ai_key_${p.name}';
  String get _kKey => _keyName(provider);

  bool get isReady => hasKey || !provider.needsKey;
  bool get isClaude => provider == AiProvider.claude;

  /// Gemini pelo endereço oficial do Google (onde existem pesquisa na web e a API "interactions").
  bool get isGoogleGemini =>
      provider == AiProvider.gemini && (testAnyGeminiHost || Uri.tryParse(baseUrl)?.host == 'generativelanguage.googleapis.com');
  @visibleForTesting
  static bool testAnyGeminiHost = false;

  /// Limite de saída: o assistente e "Criar app" devolvem o projeto inteiro.
  /// No Gemini vai até 65536 (o máximo dos modelos atuais); no Claude, 32000.
  int _maxOut(AiTask task) {
    final big = task == AiTask.assistant || task == AiTask.createApp;
    if (provider == AiProvider.gemini) return big ? 65536 : 16384;
    return big ? 32000 : 16000;
  }

  /// Compatibilidade: endereço completo usado antes (Claude).
  String get endpoint => isClaude ? '$baseUrl/messages' : '$baseUrl/chat/completions';

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    provider = AiProvider.from(sp.getString('ai_provider'));
    final old = sp.getString('ai_endpoint'); // versão anterior guardava o endereço completo
    baseUrl = sp.getString('ai_base_${provider.name}') ??
        (old != null && isClaude ? old.replaceFirst(RegExp(r'/messages/?$'), '') : provider.baseUrl);
    model = sp.getString('ai_model_${provider.name}') ?? (isClaude ? sp.getString('ai_model') ?? model : '');
    effort = sp.getString('ai_effort') ?? effort;
    autoFill = sp.getBool('ai_auto_fill') ?? true;
    webSearch = sp.getBool('ai_web_search') ?? false;
    await AiUsageMeter.instance.load();
    await _loadKey();
  }

  Future<void> _loadKey() async {
    try {
      hasKey = ((await _secure.read(key: _kKey)) ?? '').isNotEmpty;
    } catch (_) {
      hasKey = false;
    }
    notifyListeners();
  }

  /// Troca de empresa: carrega o endereço, o modelo e a chave guardados para ela.
  Future<void> setProvider(AiProvider p) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('ai_provider', p.name);
    provider = p;
    baseUrl = sp.getString('ai_base_${p.name}') ?? p.baseUrl;
    model = sp.getString('ai_model_${p.name}') ?? (p == AiProvider.claude ? 'claude-opus-5-5' : '');
    await _loadKey();
  }

  Future<void> saveSettings({String? baseUrl, String? model, String? effort, bool? autoFill, bool? webSearch}) async {
    final sp = await SharedPreferences.getInstance();
    if (autoFill != null) await sp.setBool('ai_auto_fill', this.autoFill = autoFill);
    if (webSearch != null) _noSearch.clear();
    if (webSearch != null) await sp.setBool('ai_web_search', this.webSearch = webSearch);
    if (baseUrl != null) {
      await sp.setString('ai_base_${provider.name}', this.baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), ''));
    }
    if (model != null) await sp.setString('ai_model_${provider.name}', this.model = model.trim());
    if (effort != null) await sp.setString('ai_effort', this.effort = effort);
    notifyListeners();
  }

  /// Lista os modelos disponíveis na conta (GET /models).
  Future<List<String>> listModels() async {
    final key = (await _secure.read(key: _kKey)) ?? '';
    if (provider.needsKey && key.isEmpty) throw AiException('Coloque a chave primeiro.');
    final http.Response res;
    try {
      res = await _http.get(Uri.parse('$baseUrl/models'), headers: _headers(key)).timeout(const Duration(seconds: 30));
    } on SocketException {
      throw AiException(offlineMessage(baseUrl));
    } on HandshakeException {
      throw AiException(offlineMessage(baseUrl));
    } on http.ClientException {
      throw AiException(offlineMessage(baseUrl));
    } on TimeoutException {
      throw AiException('Demorou demais para responder.');
    } on FormatException {
      throw AiException('Endereço inválido.');
    }
    if (res.statusCode != 200) throw AiException(_httpError(res));
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    final data = j is Map ? (j['data'] ?? j['models']) : j;
    final out = <String>[
      for (final m in (data as List? ?? const []))
        if (m is Map) '${m['id'] ?? m['name'] ?? ''}'.replaceFirst('models/', '') else '$m',
    ]..removeWhere((e) => e.isEmpty);
    if (provider == AiProvider.gemini) out.removeWhere((m) => !geminiWritesText(m));
    out.sort();
    return out;
  }

  /// A lista do Google mistura modelos de imagem, voz, vídeo, música e busca, que não criam apps
  /// (dão erro 400 ou 404). Um modelo fora da lista ainda pode ser digitado no campo.
  @visibleForTesting
  static bool geminiWritesText(String model) => !RegExp(
          r'embedding|image|imagen|banana|veo|lyria|tts|audio|speech|live|transcribe|translate|aqa|computer-use|deep-research')
      .hasMatch(model.toLowerCase());

  Map<String, String> _headers(String key) => isClaude
      ? {
          'content-type': 'application/json',
          'x-api-key': key,
          'anthropic-version': _version,
          if (Uri.tryParse(baseUrl)?.host == 'api.anthropic.com') 'anthropic-beta': 'server-side-fallback-2026-07-01',
        }
      : {
          'content-type': 'application/json',
          if (key.isNotEmpty) 'authorization': 'Bearer $key',
          if (provider == AiProvider.openrouter) 'x-title': 'Criador de Apps IA Prime',
        };

  /// Mensagem de erro da empresa (formato OpenAI, Anthropic ou Google).
  static String? _apiMessage(http.Response res) {
    try {
      var j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is List && j.isNotEmpty) j = j.first;
      final e = j is Map ? (j['error'] ?? j['message']) : null;
      final m = e is Map ? (e['message'] ?? e['code']) : e;
      final t = m?.toString().trim();
      return t == null || t.isEmpty ? null : (t.length > 300 ? '${t.substring(0, 300)}…' : t);
    } catch (_) {
      return null;
    }
  }

  /// Tipo de "limite" num erro 429: sem crédito/cota, pedido grande demais para o plano, ou muitos pedidos seguidos.
  static String _limitKind(String? msg) {
    final m = (msg ?? '').toLowerCase();
    final lim = RegExp(r'limit:?\s*([0-9,]+).*?requested:?\s*([0-9,]+)').firstMatch(m);
    if (lim != null) {
      final l = int.tryParse(lim.group(1)!.replaceAll(',', '')) ?? 0, r = int.tryParse(lim.group(2)!.replaceAll(',', '')) ?? 0;
      if (l > 0 && r > l) return 'large';
    }
    if (RegExp(r'rate limit|try again in|too many requests|per minute|requests per').hasMatch(m) && !m.contains('exceeded your current quota')) return 'rate';
    if (RegExp(r'quota|credit|billing|insufficient|balance|payment|exceeded your current').hasMatch(m)) return 'quota';
    if (RegExp(r'too large|request size|context length|reduce the length').hasMatch(m)) return 'large';
    return 'rate';
  }

  /// Limite do Gemini: cada modelo tem a sua cota, e a do plano grátis pode ser zero.
  String _geminiQuota(http.Response res) {
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    final wait = RegExp(r'retry in ([0-9.]+)s|"retryDelay":\s*"([0-9.]+)s"').firstMatch(body);
    final secs = double.tryParse(wait?.group(1) ?? wait?.group(2) ?? '')?.ceil();
    if (RegExp(r'limit: 0\b').hasMatch(body)) {
      return 'O plano da sua chave não tem cota para o modelo $model. Escolha outro modelo em Configurar IA.';
    }
    return 'O Google recusou por limite de uso do modelo $model. No plano grátis, cada modelo tem um limite por minuto e por dia. '
        '${secs == null ? 'Espere alguns minutos' : 'Espere $secs segundos'} e tente de novo, ou escolha outro modelo em Configurar IA. '
        'Veja seus limites em ${provider.site}.';
  }

  String _httpError(http.Response res) {
    final msg = _apiMessage(res);
    final extra = msg == null ? '' : '\n\nMensagem de ${provider.label}: $msg';
    return switch (res.statusCode) {
      401 => 'Chave de API inválida.$extra',
      402 => 'Sua conta da API de ${provider.label} está sem crédito.$extra',
      403 => 'Sem permissão para este modelo.$extra',
      404 when provider == AiProvider.gemini => 'O modelo $model não existe ou não está liberado para a sua chave. '
          'Escolha outro em Configurar IA.$extra',
      404 => 'Endereço ou modelo não encontrado.$extra',
      413 => 'O pedido ficou grande demais para o plano deste modelo. Escolha outro modelo ou faça um pedido menor.$extra',
      429 => switch (_limitKind(msg)) {
          'quota' when provider == AiProvider.gemini => '${_geminiQuota(res)}$extra',
          'quota' => 'Sua conta da API de ${provider.label} está sem crédito ou sem cota. '
              'A assinatura do site/app (ex.: Claude Pro, ChatGPT Plus, Gemini) é cobrada à parte e não vale para a API: '
              'veja créditos e limites em ${provider.site}.$extra',
          'large' => 'O pedido é maior que o limite por minuto do seu plano neste modelo ($model). '
              'Escolha um modelo com limite maior (ou outra empresa) em Configurar IA.$extra',
          _ => 'Muitos pedidos em pouco tempo: é o limite por minuto da API de ${provider.label} (não o do site/app). '
              'Aguarde um minuto e tente de novo.$extra',
        },
      529 || 503 => 'O servidor de ${provider.label} está sobrecarregado neste modelo ($model). Tente de novo mais tarde ou escolha outro modelo.$extra',
      _ => 'Erro ${res.statusCode}: ${msg ?? 'falha na API'}',
    };
  }

  Future<void> saveKey(String key) async {
    await _secure.write(key: _kKey, value: key.trim());
    _noSearch.clear();
    hasKey = key.trim().isNotEmpty;
    notifyListeners();
  }

  Future<void> clearKey() async {
    await _secure.delete(key: _kKey);
    hasKey = false;
    notifyListeners();
  }

  // ===========================================================================
  /// Pedido em andamento que o criador pode cancelar.
  Completer<Map<String, dynamic>>? _cancel;

  /// Marca do pedido na zona dele: depois de cancelado, ele não manda mais nada (nem repete por limite).
  static final _stopKey = Object();

  /// Para de esperar a resposta (o servidor pode travar sem dar erro).
  void cancel() {
    final c = _cancel;
    if (c != null && !c.isCompleted) c.completeError(AiCancelled());
  }

  Future<Map<String, dynamic>> run(AiTask task, String request, {String? context}) async {
    final stop = _cancel = Completer<Map<String, dynamic>>();
    try {
      return await Future.any([stop.future, runZoned(() => _run(task, request, context: context), zoneValues: {_stopKey: stop})]);
    } finally {
      if (_cancel == stop) _cancel = null;
    }
  }

  Future<Map<String, dynamic>> _run(AiTask task, String request, {String? context}) async {
    final key = (await _secure.read(key: _kKey)) ?? '';
    if (provider.needsKey && key.isEmpty) throw AiException('Coloque a chave de API de ${provider.label} em Configurar IA.');

    final user = StringBuffer()
      ..writeln('Tarefa: ${task.label}.')
      ..writeln(_rules(task))
      ..writeln()
      ..writeln('Pedido do criador:')
      ..writeln(PromptSanitizer.redactText(request.trim()));
    if (context != null && context.trim().isNotEmpty) {
      user
        ..writeln()
        ..writeln('Contexto (projeto atual, sem dados de conta):')
        ..writeln('<<<')
        ..writeln(PromptSanitizer.redactText(context))
        ..writeln('>>>');
    }
    if (model.trim().isEmpty) throw AiException('Escolha o modelo em Configurar IA.');
    final system = 'Você é o assistente do "Criador de Apps IA Prime", que gera apps Android nativos (Java, sem bibliotecas extras) '
        'a partir de telas, componentes e ações visuais. O app gerado já traz, sem biblioteca extra: um Gson simplificado '
        '(com.google.gson.Gson com toJson/fromJson e com.google.gson.reflect.TypeToken, para listas e mapas), o FirebaseLite '
        '(FirebaseDatabase/FirebaseAuth) e os métodos _jsonMap, _jsonListMap e _listMapJson. Não diga que eles faltam. '
        'Responda só com o JSON pedido, em português do Brasil.';
    // as chaves de API que o criador pôs no projeto não vão para a IA: vira uma marca e volta na resposta
    final (text, marks) = ApiApps.hideKeys(user.toString());
    searchSkipped = false;
    final answer = isClaude
        ? await _runClaude(task, key, system, text)
        : isGoogleGemini
            ? await _runGemini(task, key, system, text)
            : await _runOpenAi(task, key, system, text);
    return ApiApps.restoreKeys(answer, marks) as Map<String, dynamic>;
  }

  /// Aviso quando a IA não alcança o servidor (sem internet, Wi-Fi sem sinal, servidor local desligado).
  static String offlineMessage(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    return 'Sem conexão com $host. A IA precisa de internet (ou do computador ligado, se for IA local). '
        'Criar, editar e gerar o APK continuam funcionando sem internet.';
  }

  Future<http.Response> _post(String url, String key, String body, {bool google = false}) async {
    if (PromptSanitizer.containsSecret(body)) {
      throw AiException('Envio bloqueado: o pedido parecia conter uma senha, token ou chave. Remova-a do texto.');
    }
    try {
      final stop = Zone.current[_stopKey] as Completer?;
      for (var tentativa = 0;; tentativa++) {
        if (stop?.isCompleted ?? false) throw AiCancelled();
        final headers = google ? {'content-type': 'application/json', 'x-goog-api-key': key} : _headers(key);
        final res = await _http.post(Uri.parse(url), headers: headers, body: body).timeout(const Duration(minutes: 8));
        // limite por minuto: espera o tempo pedido pela empresa e tenta de novo (até 2 vezes)
        if (res.statusCode == 429 && tentativa < 2 && _limitKind(_apiMessage(res)) == 'rate') {
          final inMsg = RegExp(r'try again in ([0-9.]+)s').firstMatch(_apiMessage(res) ?? '');
          final wait = int.tryParse(res.headers['retry-after'] ?? '') ??
              (inMsg == null ? (tentativa == 0 ? 8 : 20) : (double.tryParse(inMsg.group(1)!) ?? 8).ceil());
          if (wait <= 30) {
            await Future<void>.delayed(Duration(seconds: wait < 1 ? 1 : wait));
            continue;
          }
        }
        if (res.statusCode == 200) _count(res);
        return res;
      }
    } on SocketException {
      throw AiException(offlineMessage(url));
    } on HandshakeException {
      throw AiException(offlineMessage(url));
    } on http.ClientException {
      throw AiException(offlineMessage(url));
    } on TimeoutException {
      throw AiException('A IA demorou demais. Tente um pedido menor.');
    } on FormatException {
      throw AiException('Endereço da API inválido.');
    }
  }

  /// Soma os tokens da resposta. Resposta cortada ou cancelada também conta: a empresa cobra igual.
  void _count(http.Response res) {
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      // quem chamou avisa que a resposta veio quebrada
    }
    unawaited(AiUsageMeter.instance.add(AiUsage.fromResponse(body)));
  }

  Future<Map<String, dynamic>> _runClaude(AiTask task, String key, String system, String user) async {
    final isAnthropic = Uri.tryParse(baseUrl)?.host == 'api.anthropic.com';
    final body = jsonEncode({
      'model': model,
      // o assistente devolve o projeto inteiro: com 16000 projetos médios estouravam ("Resposta grande demais")
      'max_tokens': _maxOut(task),
      'system': system,
      'messages': [
        {'role': 'user', 'content': user},
      ],
      'output_config': {
        'effort': effort,
        'format': {'type': 'json_schema', 'schema': _schema(task)},
      },
      if (isAnthropic) 'fallbacks': 'default',
    });
    final res = await _post('$baseUrl/messages', key, body);
    if (res.statusCode != 200) throw AiException(_httpError(res));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (j['stop_reason'] == 'refusal') throw AiException('A IA recusou o pedido. Reformule.');
    if (j['stop_reason'] == 'max_tokens') throw AiException('Resposta grande demais. Peça algo menor.');
    final text = (j['content'] as List)
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => '${b['text']}')
        .join();
    return _json(text);
  }

  /// Formato de resposta que a empresa/modelo aceitou (índice em formats), para não repetir pedidos recusados.
  static final _formatOk = <String, int>{};

  /// ChatGPT, Gemini, DeepSeek, Groq, OpenRouter, Ollama, LM Studio...
  /// Tenta o formato JSON com esquema; se a empresa não aceitar, pede JSON simples
  /// (com o esquema no texto) e, por fim, sem nenhum formato.
  Future<Map<String, dynamic>> _runOpenAi(AiTask task, String key, String system, String user) async {
    final schema = _schema(task);
    final withSchema = '$user\n\nResponda SOMENTE com um objeto JSON neste esquema (JSON Schema):\n${jsonEncode(schema)}';
    final formats = <Map<String, dynamic>?>[
      {
        'type': 'json_schema',
        'json_schema': {'name': 'resposta', 'strict': true, 'schema': schema},
      },
      {'type': 'json_object'},
      null,
    ];
    String? lastError;
    final memo = '$baseUrl|$model';
    final gemini = provider == AiProvider.gemini;
    for (var i = (_formatOk[memo] ?? 0).clamp(0, formats.length - 1); i < formats.length; i++) {
      final f = formats[i];
      // Gemini: limite de saída maior e nível de raciocínio (o "Esforço" da tela Configurar IA)
      final thinking = gemini && !_noThinking.contains(memo);
      final body = jsonEncode({
        'model': model,
        'messages': [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': f != null && f['type'] == 'json_schema' ? user : withSchema},
        ],
        'response_format': ?f,
        if (gemini) 'max_tokens': _maxOut(task),
        if (thinking) 'reasoning_effort': effort,
      });
      final res = await _post('$baseUrl/chat/completions', key, body);
      if (thinking && res.statusCode == 400 && RegExp(r'reasoning|thinking', caseSensitive: false).hasMatch(_apiMessage(res) ?? '')) {
        _noThinking.add(memo); // modelo antigo sem raciocínio ajustável: repete sem ele
        i--;
        continue;
      }
      if (res.statusCode == 400 || res.statusCode == 422) {
        lastError = _httpError(res);
        _formatOk[memo] = formats.indexOf(f) + 1; // não tenta mais este formato (menos pedidos = menos limite)
        continue; // formato não aceito: tenta o próximo
      }
      if (res.statusCode != 200) throw AiException(_httpError(res));
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final choice = (j['choices'] as List?)?.firstOrNull as Map?;
      final msg = choice?['message'] as Map?;
      if (msg?['refusal'] != null) throw AiException('A IA recusou o pedido. Reformule.');
      if (choice?['finish_reason'] == 'length') throw AiException('Resposta grande demais. Peça algo menor.');
      final content = msg?['content'];
      final text = content is List ? content.whereType<Map>().map((c) => '${c['text'] ?? ''}').join() : '${content ?? ''}';
      return _fill(_json(text), schema);
    }
    throw AiException(lastError ?? 'A IA não aceitou o pedido.');
  }

  /// Modelos do Gemini que recusaram o nível de raciocínio.
  static final _noThinking = <String>{};

  String get _interactionsUrl => '${baseUrl.replaceFirst(RegExp(r'/openai/?$'), '')}/interactions';
  static String _bareModel(String m) => m.startsWith('models/') ? m.substring(7) : m;

  /// Gemini pelo endereço oficial: API "interactions", onde o Google lança os modelos novos, com ou sem
  /// a pesquisa na web (ferramenta google_search). Modelo que não aceita essa API vai pela compatível com OpenAI.
  /// O esquema vai no texto: alguns modelos não aceitam ferramenta junto com saída JSON forçada.
  Future<Map<String, dynamic>> _runGemini(AiTask task, String key, String system, String user) async {
    final memo = '$baseUrl|$model';
    final schema = _schema(task);
    Future<http.Response> ask(bool search) => _post(
        _interactionsUrl,
        key,
        jsonEncode({
          'model': _bareModel(model),
          'system_instruction': search
              ? '$system Pesquise na web quando precisar de dados atuais (versões, APIs, documentação) '
                  'e use o que encontrar, mas a resposta final continua sendo só o JSON.'
              : system,
          'input': '$user\n\nResponda SOMENTE com um objeto JSON neste esquema (JSON Schema):\n${jsonEncode(schema)}',
          if (search)
            'tools': [
              {'type': 'google_search'},
            ],
          'generation_config': {
            'max_output_tokens': _maxOut(task),
            'thinking_level': const ['low', 'medium', 'high'].contains(effort) ? effort : 'medium',
          },
          'store': false,
        }),
        google: true);

    final search = webSearch && !_noSearch.contains(memo);
    searchSkipped = webSearch && !search;
    var res = await ask(search);
    if (search && res.statusCode == 429) {
      // a pesquisa tem cota separada (pode não haver nenhuma no plano grátis): responde sem ela
      if (_limitKind(_apiMessage(res)) == 'quota') _noSearch.add(memo);
      searchSkipped = true;
      res = await ask(false);
    }
    if (res.statusCode == 400 || res.statusCode == 404) {
      searchSkipped = webSearch;
      return _runOpenAi(task, key, system, user);
    }
    if (res.statusCode != 200) throw AiException(_httpError(res));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final text = geminiInteractionText(j);
    if (j['status'] == 'incomplete' && text.trim().isEmpty) throw AiException('Resposta grande demais. Peça algo menor.');
    if (text.trim().isEmpty) throw AiException('A IA não respondeu (status: ${j['status'] ?? 'desconhecido'}). Tente de novo.');
    try {
      return _fill(_json(text), schema);
    } on AiException {
      if (j['status'] == 'incomplete') throw AiException('Resposta grande demais. Peça algo menor.');
      rethrow;
    }
  }

  /// Ordem para procurar um modelo que funcione: os Flash (que têm plano grátis) mais novos primeiro.
  @visibleForTesting
  static List<String> geminiCandidates(List<String> models) {
    int kind(String m) => m.contains('robotics') || m.contains('gemma')
        ? 3
        : m.contains('flash-lite')
            ? 1
            : m.contains('flash')
                ? 0
                : 2;
    double version(String m) => double.tryParse(RegExp(r'-(\d+(?:\.\d+)?)').firstMatch(m)?.group(1) ?? '') ?? 0;
    return [...models]..sort((a, b) {
        final k = kind(a).compareTo(kind(b));
        if (k != 0) return k;
        final v = version(b).compareTo(version(a));
        return v != 0 ? v : a.compareTo(b);
      });
  }

  /// Quanto esperar por cada modelo em [findWorkingModel].
  @visibleForTesting
  static Duration probeLimit = const Duration(seconds: 20);

  /// Gemini: a lista do Google traz modelos que a chave não pode usar (404) ou sem cota (429).
  /// Faz um pedido mínimo a cada um, 4 por vez, e devolve o primeiro que respondeu; null se nenhum respondeu.
  Future<String?> findWorkingModel(List<String> models) async {
    final key = (await _secure.read(key: _kKey)) ?? '';
    Future<bool> answers(String m) async {
      try {
        final res = await _http
            .post(Uri.parse(_interactionsUrl),
                headers: {'content-type': 'application/json', 'x-goog-api-key': key},
                body: jsonEncode({
                  'model': _bareModel(m),
                  'input': 'Responda só: ok',
                  'generation_config': {'max_output_tokens': 512},
                  'store': false,
                }))
            .timeout(probeLimit);
        return res.statusCode == 200;
      } on Exception {
        return false; // travou ou caiu: passa para o próximo
      }
    }

    final list = geminiCandidates(models).take(16).toList();
    for (var i = 0; i < list.length; i += 4) {
      final part = list.skip(i).take(4).toList();
      final ok = await Future.wait(part.map(answers));
      final n = ok.indexOf(true);
      if (n >= 0) return part[n];
    }
    return null;
  }

  /// Texto final de uma resposta da API "interactions" (passos model_output; formato antigo: outputs).
  @visibleForTesting
  static String geminiInteractionText(Map<String, dynamic> j) {
    final out = StringBuffer();
    final steps = j['steps'];
    if (steps is List) {
      // só o último passo de resposta do modelo (antes dele podem vir pesquisas e rascunhos)
      final last = steps.whereType<Map>().where((s) => s['type'] == 'model_output').lastOrNull;
      for (final c in (last?['content'] as List? ?? const [])) {
        if (c is Map && c['type'] == 'text') out.write(c['text'] ?? '');
      }
    }
    if (out.isEmpty && j['outputs'] is List) {
      for (final c in (j['outputs'] as List).whereType<Map>()) {
        if (c['type'] == 'text') out.write(c['text'] ?? '');
      }
    }
    return out.toString();
  }

  /// Aceita JSON puro ou dentro de ```json ... ```, e conserta o que os modelos erram com frequência
  /// (sobretudo com pesquisa na web, quando o esquema vai só no texto): quebra de linha crua dentro de
  /// texto (código Java), barra invertida inválida (\d, \s de regex), vírgula sobrando no fim, comentários //.
  /// Projeto grande de terceiros (.swb) caía sempre em "não veio em JSON válido".
  static Map<String, dynamic> _json(String text) => parseAiJson(text);

  /// Também usado pelo assistente para ler cada tela devolvida em "parts".
  static Map<String, dynamic> parseAiJson(String text) {
    final t = text.trim().replaceFirst('\uFEFF', '');
    final tries = <String>[];
    // blocos ```json``` (o maior primeiro: antes do JSON às vezes vem um exemplo pequeno)
    final fences = [for (final m in RegExp(r'```(?:json|JSON)?\s*([\s\S]*?)```').allMatches(t)) m.group(1)!.trim()]
      ..sort((a, b) => b.length.compareTo(a.length));
    tries.addAll(fences);
    final a = t.indexOf('{'), b = t.lastIndexOf('}');
    if (a >= 0 && b > a) tries.add(t.substring(a, b + 1));
    if (a >= 0) tries.add(t.substring(a)); // resposta cortada não tem o "}" final
    tries.add(t);
    var cut = false;
    for (final c in tries) {
      for (final fixed in [c, _repairJson(c)]) {
        try {
          final v = jsonDecode(fixed);
          if (v is Map<String, dynamic>) return v;
        } catch (_) {}
      }
      if (_looksCut(c)) cut = true;
    }
    if (cut) {
      throw AiException('A resposta da IA veio cortada no meio (o projeto é grande demais para uma resposta só). '
          'Peça uma tela ou uma coisa de cada vez, ou desligue a pesquisa na web em Configurar IA.');
    }
    throw AiException('A resposta não veio em JSON válido. Tente de novo ou use um modelo mais forte.');
  }

  /// JSON que termina com texto ou chave aberta: a IA parou no meio.
  static bool _looksCut(String s) {
    var depth = 0, inStr = false, esc = false;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (ch == '\\') {
          esc = true;
        } else if (ch == '"') {
          inStr = false;
        }
        continue;
      }
      if (ch == '"') inStr = true;
      if (ch == '{' || ch == '[') depth++;
      if (ch == '}' || ch == ']') depth--;
    }
    return s.trimLeft().startsWith('{') && (inStr || depth > 0);
  }

  /// Conserta texto quase-JSON, sem mexer no que está certo.
  static String _repairJson(String s) {
    const valid = '"\\/bfnrtu';
    final out = StringBuffer();
    var inStr = false;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (inStr) {
        if (ch == '\\') {
          final next = i + 1 < s.length ? s[i + 1] : '';
          if (next.isNotEmpty && valid.contains(next)) {
            out
              ..write(ch)
              ..write(next);
            i++;
          } else {
            out.write('\\\\'); // \d de regex vira \\d
          }
        } else if (ch == '"') {
          inStr = false;
          out.write(ch);
        } else if (ch == '\n') {
          out.write('\\n');
        } else if (ch == '\r') {
          out.write('\\r');
        } else if (ch == '\t') {
          out.write('\\t');
        } else if (ch.codeUnitAt(0) < 0x20) {
          out.write('\\u${ch.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}');
        } else {
          out.write(ch);
        }
        continue;
      }
      if (ch == '"') {
        inStr = true;
        out.write(ch);
      } else if (ch == '/' && i + 1 < s.length && s[i + 1] == '/') {
        while (i < s.length && s[i] != '\n') {
          i++; // comentário // fora de texto
        }
        out.write('\n');
      } else if (ch == ',') {
        var j = i + 1;
        while (j < s.length && ' \n\r\t'.contains(s[j])) {
          j++;
        }
        if (j < s.length && (s[j] == '}' || s[j] == ']')) continue; // vírgula sobrando
        out.write(ch);
      } else {
        out.write(ch);
      }
    }
    return out.toString();
  }

  /// Modelos sem esquema podem esquecer campos: completa com valores vazios.
  static Map<String, dynamic> _fill(Map<String, dynamic> m, Map<String, dynamic> schema) {
    final props = (schema['properties'] as Map?) ?? const {};
    for (final e in props.entries) {
      if (m.containsKey(e.key)) continue;
      m[e.key] = switch ((e.value as Map)['type']) {
        'string' => '',
        'number' => 0,
        'boolean' => false,
        'array' => <Object>[],
        _ => <String, dynamic>{},
      };
    }
    return m;
  }

  /// O teste não espera como um pedido normal: um modelo travado deixava a tela carregando por minutos.
  @visibleForTesting
  static Duration testLimit = const Duration(seconds: 45);

  Future<bool> test() async {
    final saved = effort;
    effort = 'low'; // resposta curta e rápida; a escolha do criador volta no fim
    try {
      final r = await run(AiTask.javaCode, 'Mostre um Toast dizendo "Conexão ok".').timeout(testLimit);
      return '${r['code']}'.isNotEmpty;
    } on TimeoutException {
      cancel();
      throw AiException('O modelo $model não respondeu em ${testLimit.inSeconds} segundos. '
          'O servidor de ${provider.label} pode estar lento ou cheio. Escolha outro modelo ou tente mais tarde.');
    } finally {
      effort = saved;
    }
  }

  // ===========================================================================
  // Regras e formatos
  // ===========================================================================
  static final _model = '''
Modelo do app:
- Telas: name (minúsculas, letras/números/_; a primeira é "main"), title, components, onOpen (ações ao abrir).
- Componentes (id único na tela, minúsculas/_ ex.: "nome", "botao_salvar"; não use "raiz"):
  ${CompType.values.map((t) => '"${t.name}" = ${t.label}').join('; ')}.
  Campos: text (texto; para "web" é a URL inicial), hint (dica do campo), textSize (sp), bold, color e background
  ("#RRGGBB" ou "" para padrão; botão usa background como cor), align (start|center|end, ou combinação com "|"
  de start/end/center/center_horizontal/top/bottom/center_vertical, ex.: "center_vertical|end"),
  items (lista: um item por linha), saveItems (lista guardada no aparelho), height (dp; 0 = automático/ocupar o resto;
  -1 = match_parent). paddingSides/marginSides (opcionais) = [esquerda, cima, direita, baixo] em dp, quando os lados diferem.
  buttonStyle (só em button e materialButton; "" = botão comum) = visual do botão, ex.:
  "cornerRadius=24; elevation=8; gradient=#EC4899; scaleOnPress=0.94". Chaves: cornerRadius 0 a 40, borderWidth, borderColor,
  elevation 0 a 24, gradient (segunda cor; a primeira é background), scaleOnPress 0.8 a 1. Prefira isto a drawable.
  drawPad (desenhar com o dedo, assinatura): color = cor do traço, hint = "espessura=8; grade; simetria" (só o que quiser);
  blocos drawPad… limpam, desfazem, abrem uma imagem para desenhar por cima (drawPadOpen com o caminho; editor de fotos), salvam
  em PNG e dizem se está vazio. No Java, id.canvas e id.bitmap são o Canvas e a imagem embaixo dos traços.
  youtube (YouTubePlayerView, toca vídeo do YouTube DENTRO do app): use sempre que o pedido falar em assistir vídeos do YouTube;
  não use web nem abra o navegador no lugar dele. text = link ou id de um vídeo fixo ("" quando o vídeo vem de fora); width match, height 0.
  O player só funciona se alguém disser o vídeo:
  · Lista -> tela do player: cada linha da lista guarda "id_video"; o toque faz intentPutExtra(intent, id_video, valor da linha),
    intentSetScreen e startActivity; na tela do player, ao abrir: YTPVLifecycle(player) e YTPVSetListenerAutoplay(player, intentGetString(id_video)).
  · Lista e player na mesma tela: o toque no item faz YTPVSetListenerAutoplay(player, id da linha), que troca o vídeo.
  · Link digitado: o botão faz YTPVSetListenerAutoplay(player, getText(campo)). Link ou id, os dois valem.
  Botões: ytPlay, ytPause, ytSeek (segundos), ytMute. ytOnEnd = quando acabar (tocar o próximo). ytOnError = avisar que não dá para tocar.
  Título e canal vão no mesmo intent e aparecem na tela. Capa do vídeo: setImageUrl(imagem, ytThumb(link ou id)). Nunca invente
  id de vídeo: sem vídeos do criador, deixe-o cadastrar o link (salve ytVideoId(getText(campo))) ou use a API "videos".
  Diga no summary que o app com YouTube é gerado em "Compilar na nuvem".
  Layouts linearH (lado a lado), linearV (um embaixo do outro) e scrollV (rolagem) guardam componentes em children;
  padding = espaço interno (dp); weight (dentro de linearH) divide a largura, ex.: 1. Sem layout: children [].
- Eventos: button/text -> "click"; checkbox/toggle -> "change"; list -> "itemClick".
- Ações (type) e campos usados:
${ActionType.values.where((t) => t != ActionType.block).map((t) => '  "${t.name}": ${t.label} (${t.fields.join(', ')})').join('\n')}
  target = id do componente; screen = nome da tela; key = nome do valor salvo/número; number = número.
  ifCond: cond em ${conditions.keys.join('|')}; compara text com text2; then/otherwise = ações (sem outro if dentro).
  java: Java 8 que compila dentro de um método da Activity (sem imports; use nomes completos ex. java.util.Locale).
  Pode usar os componentes pelo id (ex.: nome.getText().toString()) e os auxiliares _num(String), _fmt(double), _prefs.
  Não existem Firebase nem bibliotecas externas. RequestNetwork só existe se a tela tiver um componente (vars) kind
  "requestNetwork"; sem ele não use _x_request_listener. Para internet/API prefira o bloco httpRequest ("internet método … ao responder"; dentro dele httpResponse, httpCode,
  httpError, httpOk) e jsonValue para ler a resposta (caminho como "choices.0.message.content"). Nunca escreva chaves de API.
- Marcadores em textos: {id} = texto do campo/estado; {num:nome} = número; {salvo:chave} = valor salvo; {item} = item tocado.
- Prefira ações visuais; use "java" só quando não der com elas. Cores agradáveis, textos curtos em português.''';

  @visibleForTesting
  static String debugRules(AiTask t) => instance._rules(t);
  @visibleForTesting
  static Map<String, dynamic> debugSchema(AiTask t) => _schema(t);

  String _rules(AiTask t) => switch (t) {
        AiTask.createApp => '$_model\n$_blocksRules\n$_fullAppRules\n${ApiApps.forPrompt}\n${AiBlueprint.forPrompt}\n${AiExamples.forPrompt}\n${AiMemory.instance.forPrompt}',
        AiTask.javaCode => 'Escreva Java 8 para colar numa ação "Código Java" de uma Activity Android '
            '(android.app.Activity, sem AppCompat). Sem imports: use nomes completos fora de android.widget/view/os/content/app. '
            'Componentes da tela estão no contexto e podem ser usados pelo id. Código inteiro, sem "..."; variável é só o nome, sem chaves. '
            'code: só o código; explanation: curto.',
        AiTask.explainError => 'O contexto tem o log de compilação (ECJ/aapt2) e o código gerado. '
            'Explique em português simples o que está errado e como corrigir no editor (qual tela/componente/ação). '
            'summary curto; issues com where, message e fix; fixedCode: se o erro for numa ação Java, o código corrigido; senão "".',
        AiTask.newBlock => '$_newBlockRules\nCrie UM bloco novo que faça o pedido. explanation: como usar, curto.',
        AiTask.blocks => '$_blocksRules\n'
            'Monte os blocos (em ordem) que fazem o pedido no evento indicado no contexto. Prefira os blocos existentes; '
            'se faltar algum, crie em newBlocks (mesmas regras de bloco novo) e use pelo name. '
            'Variáveis/componentes não visuais que precisar e não existirem: crie em newVars. summary: o que os blocos fazem.',
        AiTask.assistant => '$_assistantRules\n${ApiApps.forPrompt}\n'
            'No Assistente: apis só quando o pedido precisa buscar dados na internet; senão []. Vale para telas que já existem (use os '
            'ids delas em input, button e list) e para telas novas de "parts". Tela que já tem a busca ligada (variável api_… e More '
            'Block buscar_…) não entra em apis: mude os blocos dela em "parts".\n${AiBlueprint.forPrompt}\n${AiExamples.forPrompt}\n${AiMemory.instance.forPrompt}',
        AiTask.translate => 'Traduza cada texto para o idioma pedido, natural e curto como num app de celular. '
            'Mantenha iguais: {marcações}, %s, %d, números, emojis, nomes próprios e quebras \\n. '
            'Responda os textos no idioma pedido (não em português, a menos que seja o pedido). '
            'items: um por texto, com o mesmo id da lista.',
        AiTask.missingBlocks => '$_newBlockRules\n'
            'O projeto usa blocos que este app ainda não conhece (vieram do Sketchware ou de outra versão). '
            'O contexto lista cada um: name (use EXATAMENTE este name), spec (use EXATAMENTE este texto, com os mesmos '
            'parâmetros na mesma ordem), type (mantenha) e onde aparece. Escreva o java de cada um para que faça o '
            'mesmo que no Sketchware. Parâmetros %m.xxx que não estão na lista acima chegam como texto cru '
            '(o id do componente ou o valor escolhido). Se não souber fazer algum, deixe-o fora da lista. '
            'blocks: os blocos criados, cada um com explanation curta; summary: o que foi criado.',
        AiTask.appIdea => AppIdeas.aiRules,
        AiTask.plan => 'O contexto tem o projeto de um app Android que JÁ FUNCIONA. NÃO mude nada agora e não escreva código nem JSON do projeto: '
            'só explique o que você faria para atender o pedido. O criador lê, tira passos e aprova antes. '
            'summary: em uma ou duas frases, o resultado para quem usa o app. '
            'steps: de 1 a 10 passos na ordem, cada um independente e pequeno; title = o que muda, curto e em palavras simples; '
            'where = telas (e ids) em que mexe, ou "novo: nome" para tela, bloco ou arquivo novo; detail = como vai funcionar, uma frase. '
            'Só passos que o pedido precisa: não proponha melhorias que ninguém pediu. Respeite as permissões dadas. '
            'questions: no máximo 3 dúvidas que mudariam o plano; [] se não houver.',
        AiTask.apkPatch => 'O contexto tem os arquivos de um APK já pronto (lista, manifesto só para ler e talvez um arquivo aberto). '
            'Monte um plano curto em passos para fazer o pedido mexendo SÓ em arquivos de texto (assets, json, html, js, css, txt, '
            'properties). Não dá para mudar: classes*.dex, XML compilado (manifesto e res/), resources.arsc, .so e META-INF '
            '(a assinatura é refeita sozinha). Se o pedido precisar disso, explique no summary e não crie o passo. '
            'Cada passo: action = overwrite (texto inteiro novo em content), create (arquivo novo, texto em content), '
            'replace_text (troca o trecho find, copiado exatamente do arquivo, por content) ou delete; path = caminho exato '
            'no APK; reason = por quê, curto. Prefira replace_text para mudanças pequenas. summary: o que o plano faz.',
      };

  /// App inteiro (tela principal + telas que os botões abrem + lógica em blocos).
  static final _fullAppRules = '''
APP COMPLETO (obrigatório):
- Crie o app INTEIRO, não só a tela principal: name, color ("#RRGGBB"), darkTheme e screens.
  A primeira tela é "main". Cada botão, cartão ou item que leva a outro lugar abre uma tela que VOCÊ cria em screens,
  já com o conteúdo dela (textos, campos, listas) e a lógica dela. Ex.: "crie um dashboard" = main com os cartões/botões
  + uma tela para cada um (relatorios, usuarios, configuracoes…) + o que cada uma faz.
- A lógica fica em BLOCOS (como no Sketchware), não em "actions": deixe events dos componentes e onOpen como [] e use
  logic: [{target: id do componente, event, blocks}] e onOpenBlocks (blocos ao abrir a tela).
- Navegação com Intent: em vars da tela crie {"kind":"intent","name":"intent","extra":""} e, no clique,
  intentSetScreen(args ["intent", "nome_da_tela"]) seguido de startActivity(args ["intent"]). Para mandar dados:
  intentPutExtra antes do startActivity e, na outra tela, intentGetString. Para voltar: finishActivity.
- Nenhum botão sem lógica. Use variáveis (vars: string/number/boolean/list…, sharedPreferences para salvar) e os blocos
  da lista para fazer o app funcionar de verdade (validar campos, somar, salvar, mostrar mensagens, preencher listas).
- Listas com visual próprio (cartões, foto + texto, chat…): desenhe o item em customViews [{name, components}] e, na
  lista (list, grid, recycler, viewPager ou spinner), ponha itemLayout = nome da Custom View. Preencha com uma variável
  listMap e listSetCustomViewData (args [id da lista, "nome_da_lista"]); no evento bindItem da lista use os ids da
  Custom View e getAtListMap(args [position, "chave", "nome_da_lista"]).
- IMAGENS DE EXEMPLO (obrigatório em apps com cartões, loja, filmes, receitas, perfis, notícias…): declare em "images"
  as fotos fictícias que o app usa: {name: nome_minusculo (ex.: filme_1, produto_tenis, banner_promo, avatar_ana),
  label: o que a foto mostra, curto (ex.: "Vingadores", "Tênis azul"), width/height em px (capa de filme 300x450,
  produto 400x400, banner 800x400, avatar 200x200)}. O Criador põe cada uma nas Imagens do projeto (drawable).
  Use o name em "text" de image/circleImage (ex.: {"type":"circleImage","text":"avatar_ana","height":56}) e, nas listas,
  numa chave do listMap (ex.: "capa": "filme_1") com setImageIdentifier(args [id da imagem no item, "=getAtListMap(position, capa, filmes)"])
  no bindItem. Cada item da lista tem a sua foto. Fora isso, nada de sons ou fontes que o projeto não tem,
  e nada de bibliotecas de fora (Glide, OkHttp, Picasso, Firebase do Google…). JSON: _jsonListMap/_listMapJson ou Gson.
- Online (só se o pedido pedir login, banco ou arquivos na nuvem): componentes "firebase" (banco, extra = caminho),
  "firebaseAuth" (login, verificação de e-mail, mudar nome/senha, apagar conta) e "firebaseStorage" (enviar/baixar
  arquivos, extra = pasta). Eles funcionam sem biblioteca; os eventos vão em logic com target = nome do componente
  (ex.: onSignInUserComplete, onUploadSuccess com =arg:downloadUrl, onFailure com =arg:message).
- VISUAL CAPRICHADO: cartões com "card" (fundo branco, cantos arredondados) contendo image (height 140 a 200) e textos
  (título bold 16, preço/subtítulo 13 com cor); fundo da tela levemente cinza (background "#F5F5F5"); espaçamento 8/16;
  foto de perfil com circleImage. Carrossel (banners, destaques, "em alta"): recycler com itemLayout de um card de
  largura fixa (width do card em dp como texto, ex.: "150"; width "" = padrão, "match" = tela toda) e, no onOpenBlocks, recyclerSetLayoutManagerHorizontal
  (args [id]) + recyclerSetCustomViewData (args [id, "lista"]); ou viewPager com itemLayout de banner + pagerSetCustomViewData.
  Tela inicial de loja/filmes: banner em carrossel no topo, seção "Destaques" (carrossel horizontal) e grade ou lista
  de cards embaixo, tudo dentro de scrollV.
- Em "ao clicar num item" (itemClick) o "position" é um NÚMERO (a posição), nunca uma lista: para pegar o item use o
  bloco da lista com a lista certa, ex.: getAtListStr(args [position, "produtos"]) ou getAtListMap(args [position, "nome", "produtos"]).
- TELAS LIGADAS: toda tela de screens precisa ser aberta por algum botão/cartão/item de outra tela (de preferência a main),
  e cada tela que não é a main tem um jeito de voltar (botão Voltar com finishActivity ou o voltar do Android).
  Nunca deixe uma tela sozinha, sem ninguém que abra.
- PARTE INTERNA FUNCIONANDO: cada list/grid/recycler/viewPager/spinner precisa de dados de verdade:
  uma variável listMap preenchida no onOpenBlocks (addListMap para o 1º campo e setListMap para os outros, ou um
  JSON com _jsonListMap), o bloco listSetCustomViewData/gridSetCustomViewData/recyclerSetCustomViewData/pagerSetCustomViewData
  e o evento bindItem preenchendo cada widget da Custom View (setText com getAtListMap). Sem itemLayout, use items ("Um\nDois").
  Campos com validação, botões com ação completa, contadores, salvar com sharedPreferences: nada pela metade.
- Painéis: "bottomSheet" (vars, extra = id de um linearV da tela com o conteúdo do painel; blocos bottomSheetShow,
  bottomSheetDismiss, evento onDismiss) e "floatingMenu" = menu flutuante tipo mod menu (vars, extra = id de um linearV da
  tela com os botões/chaves do menu; "id|apps" fica por cima de outros apps; blocos floatingMenuShow, floatingMenuExpand,
  floatingMenuCollapse, floatingMenuSetText, floatingMenuSetColor; eventos onOpen/onClose). O layout do painel fica na tela
  e os widgets dele têm eventos normais em logic (target = id do widget).
- TIPOS DE TELA (pelo final do nome): "x_fragment" = Fragment (aparece dentro de outra tela), "x_dialog_fragment" = janela,
  "x_bottomdialog_fragment" = painel de baixo; sem esses finais é uma tela normal. Só use quando fizer sentido. Janela e painel
  abrem com goTo ou dialogFragmentShow("nome da tela") e fecham com finishActivity. Fragment dentro de um layout: fragmentShow("id do
  layout", "nome da tela"). Páginas: viewPager + componente "fragmentAdapter" (vars), bloco pagerSetFragmentAdapter(viewpager,
  fragmentAdapter, quantidade) e os eventos onTabAdded (returnTitle) e onFragmentAdded (if position = n: returnFragment("nome")).
- VISUAL PERSONALIZADO: use blocos de estilo no onOpenBlocks (setGradientBackground, setCornerRadiusView,
  setRadiusAndStrokeView, setElevation) e, quando quiser um fundo pronto, desenhe em resFiles [{path:"drawable/fundo_x.xml",
  content:"<shape …><gradient android:startColor=… android:endColor=… android:angle=…/><corners android:radius=…/></shape>"}]
  e ponha bgImage: "fundo_x" no componente. Cores combinando com a cor do app.
- ANIMAÇÃO (opcional, com moderação): no onOpenBlocks, animarEfeito faz uma peça entrar com movimento, args [id, efeito, duração ms,
  atraso ms, curva, "true" para repetir sempre]. Efeitos: ${EntryEffect.presets.keys.join(', ')}. Curvas: ${MotionCurve.presets.keys.join(', ')}.
  Ex.: ["titulo","De baixo","600","0","Desacelera","false"]; atrasos de 100 em 100 ms nas peças seguintes. Só Pulsar e Flutuar
  repetem. Letreiro, capa ou banner animado pronto: um linearV sem filhos com bgImage "modelo:Título", ex. "letreiro:Loja da Ana".
  Modelos: ${AiAppBuilder.motionModels.keys.join(', ')} (o fundo_movimento serve de fundo para um linearV com filhos). textoDegrade põe degradê nas letras de um título: [id, cor inicial, cor final]. Visual limpo, sem brilho exagerado.
- Use todos os eventos que fizerem sentido (click, longClick, textChanged, checkedChange, itemClick, itemLongClick,
  bindItem, pageSelected, refresh…) e componentes (timer, requestNetwork, dialog, sharedPreferences, mediaPlayer,
  textToSpeech, filePicker, camera…) em vars. Ids claros em minúsculas (btn_entrar, campo_email, lista_produtos).
- BLOCOS: use primeiro os blocos da lista (os mesmos do Sketchware/Sketchware Pro). Se faltar uma função, crie em
  newBlocks [{name, spec (ex.: "formatar moeda %d.valor"), type (' ' ação | 'c' com encaixe | 's' texto | 'd' número | 'b' condição),
  java (Java 8 com {0}, {1}… no lugar de cada campo e {s1} para os blocos de dentro; comando termina com ";",
  valor é uma expressão só)}] e use {op: name} nos blocos. Eles vão para
  "Meus blocos" e exportam para o Sketchware Pro. Nada de biblioteca de fora no java.
- PROJETO INTEIRO, PRONTO PARA RODAR (como um projeto do Sketchware Pro completo):
  * More Blocks: lógica repetida vira "funcs" da tela [{name, spec (ex.: "salvarItem %s.nome"), returns, blocks}] e é chamada
    com definedFunc; dentro do corpo leia os parâmetros com "=arg:nome".
  * Eventos da tela em "activityEvents" [{event: onBackPressed|onResume|onPause|onDestroy|onActivityResult…, blocks}].
  * "imports" da tela: as classes que o Java da tela usa fora dos imports padrão (ex.: "java.util.concurrent.Executors",
    "android.provider.MediaStore"). O Criador confere e completa.
  * "javaFiles" [{name: "Nome.java", code}] para classes próprias (Service, BroadcastReceiver, utilitários); sem "package"
    usa o pacote do app. Activities/serviços/receivers delas entram sozinhos no manifesto.
  * "permissions": todas as permissões que o app usa (câmera, armazenamento, localização, notificação…), em
    android.permission.NOME; o Criador também acrescenta as que o código pedir.
  * "manifestApp": XML extra dentro de <application> (meta-data, provider, intent-filter de serviço), ou "".
  * "useAndroidx": true só quando usar widgets/temas do AndroidX/Material.
  * Custom Views (customViews) para TODO item de lista/grade/carrossel, menu lateral e painéis; cada uma ligada a quem usa.
  * Nada falso: nenhum bloco ou código de mentira (stub, TODO, "em breve", ação vazia). Se algo não puder funcionar de
    verdade, diga no summary em vez de fingir.
- Use campos vazios ("", 0, false, []) quando não se aplicarem.
- summary: o que o app faz e quais telas tem, em 2 ou 3 frases.''';

  /// Texto que vai junto do pedido do "Criar app com IA": tipo de projeto e tema escolhidos pelo criador.
  static String targetRules(AppTarget target, {bool material3 = false}) => [
        switch (target) {
          AppTarget.sketchware => 'TIPO DE PROJETO: Sketchware Pro (.swb). O projeto será exportado e aberto no Sketchware Pro, '
              'então use só o que o Sketchware Pro entende: componentes e blocos da lista (inclusive os do Pro), More Blocks, '
              'Custom Views, variáveis/componentes, javaFiles, resFiles, imports, permissions e manifestApp. '
              'Não use "manifestTop" nem bibliotecas que o Sketchware não tem.',
          AppTarget.apk => 'TIPO DE PROJETO: APK do Criador. Compila direto no Criador, sem as limitações do Sketchware: '
              'pode usar classes Java próprias (javaFiles), AndroidX/Material, recursos XML, manifestApp e o que mais precisar, '
              'desde que compile com o Android SDK e as bibliotecas que o Criador já leva.',
        },
        if (material3)
          'TEMA: Material 3 (Theme.Material3). Use visual Material 3: cantos arredondados 12-16, botões cheios, cartões com elevação baixa, '
              'cores da paleta do app; materialButton, textInputLayout e card combinam com esse tema.',
      ].join('\n');

  static String get _assistantRules => '''
$_model
- Layouts (como no Sketchware): "linearH" (Linear horizontal), "linearV" (Linear vertical) e "scrollV" (rolagem vertical)
  guardam outros componentes em "children". Campos deles: padding (dp), align, background, height (0 = automático).
  Dentro de linearH use "weight" (ex.: 1) para dividir a largura. Ids continuam únicos na tela toda.
- Ações podem ser blocos: {"type":"block","block":{"op":...,"p":[valores ou blocos],"s1":[ações dentro],"s2":[senão]}}.
  Um valor encaixado também é um objeto: {"op":"doToast","p":[{"op":"getText","p":["nome"]}]}; variável {"op":"getVar","spec":"nome","type":"s"};
  argumento do evento {"op":"getArg","spec":"position"}. Os exemplos mais abaixo usam args, inside e "=op(...)": aqui escreva p, s1 e objetos.
$_wiringRules
  Blocos existentes (op | texto | tipo):
${blockDefs.map((d) => '${d.op} | ${d.spec} | "${d.type}"').join('\n')}
- Blocos novos do projeto ficam em "customBlocks": {name, spec, type, java, color}. Regras:
$_newBlockRules
- Variáveis da tela ficam em "vars" (kind em ${VarKind.values.map((k) => k.name).join('|')}, name, extra).
- More Blocks da tela ficam em "funcs": {name, spec (ex.: "dobro %d.x"), returns ('' nada | b | d | s), actions}.
  Dentro do corpo, os parâmetros são lidos com {"op":"getArg","spec":"x"}; se returns não for vazio, termine com
  funcReturnNum / funcReturnStr / funcReturnBool (do mesmo tipo). Para chamar: {"op":"definedFunc","spec":"<spec igual>","type":"<returns ou espaço>","p":[valores]}.
- Recursos extras do projeto (como no Sketchware Pro), use quando faltar algo:
  "javaFiles": {"Nome.java": "código"} classes Java próprias (pacote do app se não declarar package);
  "resFiles": {"drawable/cartao.xml": "<shape …>"} recursos XML próprios (pasta/nome.xml, nome minúsculo):
     drawable (shape com corners/gradient/stroke, vector, selector, layer-list), color, anim, xml, menu, values (colors.xml…).
     Use-os em "bgImage" (fundo por drawable, só o nome) e em "text" de image (só o nome), ou em customAttrs ("@drawable/nome", "@color/nome").
     Se o log do build disser "resource drawable/X not found", crie o drawable X em resFiles ou troque a referência;
  "useAndroidx": true liga AppCompat/Material (necessário para TabLayout, BottomNavigationView, TextInputLayout, SwipeRefreshLayout e temas Material);
  customAttrs aceita android:…, app:… e style (app: e ?attr/… só com useAndroidx), ex.: {"style":"?attr/materialButtonOutlinedStyle"};
  Telas: "rootScroll": true faz a tela inteira rolar; "background": cor ARGB da tela; "imports": ["pacote.Classe"] = linhas import no Java da tela;
  "activityEvents": {"onBackPressed"|"onStart"|"onResume"|"onPause"|"onStop"|"onDestroy": [ações]} = eventos da tela
  (onBackPressed com ações substitui o voltar padrão; use finish() para fechar). Eventos de componente também: longClick (toque longo,
  botões/textos/imagens/layouts), textChange (campo de texto; argumento charSeq = texto atual). Layouts (linear/card) aceitam click.
  O Java da tela já tem showMessage(String), getDip(int), getLocationX/Y(View), getRandom(min,max), getDisplayWidthPixels()/HeightPixels().
  "permissions": ["android.permission.CAMERA", ...] permissões além das automáticas;
  "manifestApp": XML acrescentado dentro de <application> (service, receiver, meta-data…);
  "manifestTop": XML acrescentado dentro de <manifest> (uses-feature, queries…).
  Fontes e assets aparecem só pelo nome: use-as (fonte no bloco setTypeface; assets em getAssets().open("nome")).

Você é o assistente do projeto: corrige erros (o contexto pode ter o log do build), ajusta o visual, cria blocos, variáveis,
telas e código Java, conforme o pedido.
REGRA PRINCIPAL: o app do contexto já existe e funciona. Uma melhoria SOMA ao que existe; ela não refaz o app. Copie a tela do
contexto e mude só o que o pedido precisa. Todo componente, evento, bloco, variável, More Block, cor, texto e tamanho que o pedido
não cita volta igual, com o mesmo id. Não troque o estilo da tela se não foi pedido. Ao mexer num evento que já tem blocos,
mantenha os blocos dele e encaixe os novos no lugar certo.
Siga as permissões do pedido: o que não foi permitido, não mude.
Quando o pedido for um app ou uma parte nova (ex.: "crie um dashboard"), faça tudo: as telas que os botões abrem (em screens,
com conteúdo) e a lógica de cada evento em blocos (navegação: variável kind "intent" + intentSetScreen + startActivity;
voltar: finishActivity). Nenhum botão novo fica sem lógica.
Nada é aplicado sem o criador revisar e aprovar.
Blocos "javaOff" são blocos com erro que o Criador DESATIVOU sem apagar: o original está dentro deles ("s1").
Troque cada um por blocos certos com base no original (mesma intenção: componente/tela/variável que existe),
sem apagar o resto do projeto; se não der, deixe como está. Trabalhe por cima do projeto, sem quebrar o que funciona.
ANTES DE MUDAR (sempre): faça um diagnóstico do projeto inteiro: leia TODAS as telas, Custom Views, variáveis, More Blocks
e os blocos de cada evento (e os "Problemas encontrados" do contexto). No que VOCÊ criar ou mudar, nada fica faltando: cada
botão/item com a lógica dele, variáveis e listas que os blocos usam criadas, Custom Views ligadas às listas (itemLayout) com o
bindItem preenchendo cada widget, navegação com Intent funcionando, nenhum bloco órfão ou com campo vazio; layout centralizado
e alinhado (align/layoutGravity), espaçamentos 8/16. Problemas no que já existia: conserte os de "Problemas encontrados"; os
outros só conte em diagnosis. Mantenha TODAS as funções que o app já tinha e as que o criador pediu antes na conversa.
Fotos de exemplo para cards (capas, produtos, banners, avatares): declare em "images" {name, label, width, height}
(o Criador cria cada uma nas Imagens do projeto) e use o name no "text" de image/circleImage ou numa chave do listMap
com setImageIdentifier no bindItem. Carrossel: recycler com itemLayout de card de largura fixa + recyclerSetLayoutManagerHorizontal
+ recyclerSetCustomViewData, ou viewPager com pagerSetCustomViewData.
Resposta:
- diagnosis: o que você encontrou ANTES de mudar (problemas, blocos faltando, layout torto), um por item; [] se estava tudo certo.
- summary: o que você fez, em 1 a 3 frases.
- changes: lista curta das mudanças (uma por item, ex.: "main: botão salvar ficou maior").
- parts: SÓ as telas e Custom Views que você mudou ou criou: {"name": nome da tela, "json": a tela INTEIRA como texto JSON,
  no mesmo formato de um item de "screens"/"customViews" do contexto, já com as mudanças}. Tela que não mudou não entra.
- projectJson: texto JSON só com os campos GERAIS do projeto que mudaram (customBlocks, javaFiles, resFiles, permissions,
  useAndroidx, manifestApp…), sem "screens" nem "customViews"; "" se nenhum mudou. O que não vier fica como estava.
  Não mude id, packageName, versionName, versionCode nem icon. Nunca coloque chaves, senhas ou tokens.
- removed: só o que o PEDIDO mandou tirar ou trocar: "tela.id" (componente), "tela.id.evento" (blocos de um evento, ex.:
  "main.botao.click"), "tela.onOpen", "tela.nome" (variável ou More Block), "tela", "tela.*" (o criador pediu para refazer a tela
  do zero) ou o nome do arquivo. [] se nada. O que sumir sem estar aqui o Criador põe de volta.
- materials: lista (pode ser vazia) de materiais do aparelho para trazer ao projeto: {"ref": exatamente a ref da lista
  "Materiais achados no aparelho", "as": nome no projeto (imagem/fonte: nome_minusculo; XML: "drawable/nome.xml"; Java: "Nome.java")}.
  Quando faltar uma imagem, fonte, drawable ou classe e houver material que sirva, prefira trazê-lo em vez de criar do zero;
  adapte ao projeto (ids, pacote, blocos ou javaFiles). Se nada servir, crie você mesmo e deixe materials vazio.''';

  static final _newBlockRules = '''
Bloco novo (peça de encaixar, gera Java 8 dentro de um método da Activity android.app.Activity, sem imports;
use nomes completos fora de android.widget/view/os/content/app/java.util):
- name: identificador (letras, números, _; começa com letra; ex.: mostrarAlerta). Não repita nomes de blocos existentes.
- spec: texto do bloco em português com os parâmetros: %s texto, %d número, %b condição,
  %m.view componente, %m.textview componente com texto, %m.edittext campo, %m.listview lista, %m.varStr/%m.varInt/%m.varBool variável,
  %m.listStr lista de textos, %m.activity tela, %m.color cor. Ex.: "alerta título %s mensagem %s".
- type: " " comando; "c" comando com encaixe (blocos dentro); "s" valor texto; "d" valor número (double); "b" condição.
- java: código com {0}, {1}... no lugar de cada parâmetro (na ordem do spec) e {s1} onde entram os blocos de dentro (tipo "c").
  Os valores chegam como expressões Java já prontas (texto entre aspas, número double, componente pelo id).
  Comandos terminam com ";". Blocos de valor são UMA expressão (sem ";"). Para contexto use NomeDaTela.this ou getApplicationContext().''';

  static const _wiringRules = '''
BLOCOS LIGADOS (obrigatório):
- Todo campo %m de todo bloco vem preenchido com um nome que existe na tela. Campo %m vazio é erro.
- Antes de usar uma variável, lista ou componente (sharedPreferences, intent, timer, requestNetwork…), declare em "vars" da MESMA tela.
- strToListMap: 1º o texto JSON, 2º a lista. listMapToStr: a lista. addListMap: chave, valor, lista. setListMap: chave, valor, posição, lista.
- Lista vazia se confere com "==" entre lengthList(lista) e 0, nunca com isEmpty(listMapToStr(lista)).
- requestNetwork só funciona completo: startRequestNetwork + evento onResponse (lê a resposta e mostra) + onErrorResponse (avisa).
- timer, filePicker, camera, login e outros componentes com evento: escreva também o evento que usa o resultado.
- Dados salvos: quem salva numa chave precisa de quem leia a mesma chave ao abrir a tela.
- Todo código Java vai INTEIRO e compila: nunca escreva "..." nem "resto do código" no lugar de código. Variável no Java é só o
  nome (path), nunca {path}; em "newBlocks" cada campo do texto é {0}, {1}… e nunca o nome dele.
- Lista (listView, gridView, recycler, viewPager): nunca escreva Adapter em Java. Preencha a lista de mapas e use o bloco
  …SetCustomViewData + o evento bindItem. Nada de android.support.*: só androidx.''';

  static String get _blocksRules => '''
$_wiringRules
Blocos disponíveis (op | texto | tipo: " " comando, c/e com encaixe, f final, s texto, d número, b condição):
${blockDefs.map((d) => '${d.op} | ${d.spec} | "${d.type}"').join('\n')}
${customBlockDefs.isEmpty ? '' : 'Blocos do projeto ("Meus blocos"):\n${customBlockDefs.values.map((d) => '${d.op} | ${d.spec} | "${d.type}"').join('\n')}'}
Cada bloco da resposta: op e args (um valor por parâmetro do texto, na ordem; strings).
- Valor digitado: o texto puro (ex.: "Olá", "10", "true"; cor "#RRGGBB"; visibilidade VISIBLE/GONE).
- Escolhas %m: o nome do componente/variável/tela (sem "=").
- Bloco de valor encaixado: "=op(arg1, arg2)" (ex.: "=getText(nome)", "=stringJoin(Olá , =getText(nome))");
  use aspas em args com vírgula ou parênteses: "=stringJoin("a, b", c)".
- Variável: "=var:nome". Argumento do evento: "=arg:position" ou "=arg:isChecked".
- inside: blocos dentro do encaixe (tipos c/e: "então"); otherwise: "senão" (só ifElse). Use [] quando não tiver.
${_varKinds()}
$_newBlockRules''';

  static String _varKinds() =>
      'newVars: kind em ${VarKind.values.map((k) => '"${k.name}" (${k.label})').join(', ')}; name; extra ("" ou nome do arquivo de Dados salvos).';

  static Map<String, dynamic> _obj(Map<String, dynamic> props) =>
      {'type': 'object', 'properties': props, 'required': props.keys.toList(), 'additionalProperties': false};
  static Map<String, dynamic> _arr(Map<String, dynamic> items) => {'type': 'array', 'items': items};
  static const _s = {'type': 'string'};
  static const _n = {'type': 'number'};
  static const _b = {'type': 'boolean'};

  /// Buscas em APIs que a IA pede e o Criador monta (ApiApps.connect).
  static Map<String, dynamic> _apis() => _arr(_obj({
        'screen': _s,
        'api': {'type': 'string', 'enum': [for (final e in ApiApps.catalog) e.id, 'outra']},
        'input': _s,
        'button': _s,
        'list': _s,
        'first': _s,
        'detail': _s,
        'fields': _arr(_obj({'target': _s, 'value': _s})),
        'url': _s,
        'listPath': _s,
      }));

  static Map<String, dynamic> _action({required bool withBranches}) => _obj({
        'type': {'type': 'string', 'enum': ActionType.values.where((t) => t != ActionType.block).map((t) => t.name).toList()},
        'target': _s,
        'screen': _s,
        'text': _s,
        'text2': _s,
        'key': _s,
        'number': _n,
        'cond': {'type': 'string', 'enum': conditions.keys.toList()},
        'code': _s,
        if (withBranches) 'then': _arr(_action(withBranches: false)),
        if (withBranches) 'otherwise': _arr(_action(withBranches: false)),
      });

  static final _blockProps = <String, dynamic>{
    'name': _s,
    'spec': _s,
    'type': {'type': 'string', 'enum': [' ', 'c', 's', 'd', 'b']},
    'java': _s,
  };

  /// Bloco com até [depth] níveis de encaixe (esquema sem recursão).
  static Map<String, dynamic> _stmt(int depth) => _obj({
        'op': _s,
        'args': _arr(_s),
        if (depth > 0) 'inside': _arr(_stmt(depth - 1)),
        if (depth > 0) 'otherwise': _arr(_stmt(depth - 1)),
      });

  /// Componente; layouts (linearH/linearV/scrollV) têm [depth] níveis de children.
  static Map<String, dynamic> _comp(int depth) => _obj({
        'id': _s,
        'type': {'type': 'string', 'enum': CompType.values.map((t) => t.name).toList()},
        'text': _s,
        'hint': _s,
        'textSize': _n,
        'bold': _b,
        'color': _s,
        'background': _s,
        'align': {'type': 'string', 'enum': ['start', 'center', 'end']},
        'items': _s,
        'itemLayout': _s,
        'saveItems': _b,
        'height': _n,
        'width': _s,
        'padding': _n,
        'margin': _n,
        'bgImage': _s,
        'buttonStyle': _s,
        'weight': _n,
        'events': _arr(_obj({
          'event': {'type': 'string', 'enum': EventType.values.map((t) => t.name).toList()},
          'actions': _arr(_action(withBranches: true)),
        })),
        if (depth > 0) 'children': _arr(_comp(depth - 1)),
      });

  static Map<String, dynamic> _screen({bool logic = false}) => _obj({
        'name': _s,
        'title': _s,
        'components': _arr(_comp(2)),
        'onOpen': _arr(_action(withBranches: true)),
        if (logic) ..._screenLogic,
      });

  /// Lógica em blocos da tela (app completo): variáveis, blocos ao abrir e blocos de cada evento.
  static Map<String, dynamic> get _screenLogic => {
        'vars': _arr(_obj({
          'kind': {'type': 'string', 'enum': VarKind.values.map((k) => k.name).toList()},
          'name': _s,
          'extra': _s,
        })),
        'onOpenBlocks': _arr(_stmt(2)),
        'logic': _arr(_obj({
          'target': _s,
          'event': {'type': 'string', 'enum': _logicEvents},
          'blocks': _arr(_stmt(2)),
        })),
        // More Blocks da tela, eventos da Activity e imports: o projeto vai inteiro (como no Sketchware Pro)
        'funcs': _arr(_obj({
          'name': _s,
          'spec': _s,
          'returns': {'type': 'string', 'enum': ['', 'b', 'd', 's']},
          'blocks': _arr(_stmt(2)),
        })),
        'activityEvents': _arr(_obj({
          'event': {'type': 'string', 'enum': AppScreen.activityEventNames.keys.toList()},
          'blocks': _arr(_stmt(2)),
        })),
        'imports': _arr(_s),
      };

  /// Eventos dos widgets + eventos dos componentes (onResponse, onTimer…), sem repetir.
  static List<String> get _logicEvents => {
        ...EventType.values.map((t) => t.name),
        for (final k in VarKind.values) ...k.events.map((e) => e.name),
      }.toList();

  static Map<String, dynamic> _schema(AiTask t) => switch (t) {
        AiTask.createApp => _obj({
            'summary': _s,
            'name': _s,
            'color': _s,
            'darkTheme': _b,
            'screens': _arr(_screen(logic: true)),
            'customViews': _arr(_obj({'name': _s, 'components': _arr(_comp(2))})),
            'images': _arr(_obj({'name': _s, 'label': _s, 'width': _n, 'height': _n})),
            'newBlocks': _arr(_obj(_blockProps)),
            'resFiles': _arr(_obj({'path': _s, 'content': _s})),
            'javaFiles': _arr(_obj({'name': _s, 'code': _s})),
            'permissions': _arr(_s),
            'manifestApp': _s,
            'useAndroidx': _b,
            'apis': _apis(),
            'materials': _arr(_obj({'ref': _s, 'as': _s, 'why': _s})),
          }),
        AiTask.javaCode => _obj({'code': _s, 'explanation': _s}),
        AiTask.newBlock => _obj({..._blockProps, 'explanation': _s}),
        AiTask.blocks => _obj({
            'summary': _s,
            'blocks': _arr(_stmt(2)),
            'newBlocks': _arr(_obj(_blockProps)),
            'newVars': _arr(_obj({
              'kind': {'type': 'string', 'enum': VarKind.values.map((k) => k.name).toList()},
              'name': _s,
              'extra': _s,
            })),
          }),
        AiTask.assistant => _obj({
            'summary': _s,
            'diagnosis': _arr(_s),
            'changes': _arr(_s),
            'parts': _arr(_obj({'name': _s, 'json': _s})),
            'projectJson': _s,
            'removed': _arr(_s),
            'apis': _apis(),
            'materials': _arr(_obj({'ref': _s, 'as': _s, 'why': _s})),
            'images': _arr(_obj({'name': _s, 'label': _s, 'width': _n, 'height': _n})),
          }),
        AiTask.translate => _obj({'items': _arr(_obj({'id': _s, 'text': _s}))}),
        AiTask.missingBlocks => _obj({'summary': _s, 'blocks': _arr(_obj({..._blockProps, 'explanation': _s}))}),
        AiTask.explainError => _obj({
            'summary': _s,
            'issues': _arr(_obj({'where': _s, 'message': _s, 'fix': _s})),
            'fixedCode': _s,
          }),
        AiTask.appIdea => _obj({
            'name': _s,
            'tagline': _s,
            'niche': _s,
            'description': _s,
            'audience': _s,
            'style': _s,
            'monetization': _s,
            'monetizationDetail': _s,
            'features': _arr(_s),
            'screens': _arr(_obj({
              'title': _s,
              'subtitle': _s,
              'kind': {'type': 'string', 'enum': ['dashboard', 'feed', 'detail', 'profile']},
              'action': _s,
              'highlights': _arr(_s),
            })),
            'paletteId': {'type': 'string', 'enum': [for (final p in appPalettes) p.id]},
            'darkTheme': _b,
          }),
        AiTask.plan => _obj({
            'summary': _s,
            'steps': _arr(_obj({'title': _s, 'where': _s, 'detail': _s})),
            'questions': _arr(_s),
          }),
        AiTask.apkPatch => _obj({
            'summary': _s,
            'steps': _arr(_obj({
              'action': {'type': 'string', 'enum': ['overwrite', 'create', 'replace_text', 'delete']},
              'path': _s,
              'find': _s,
              'content': _s,
              'reason': _s,
            })),
          }),
      };

  // ===========================================================================
  // Conversão da resposta -> modelo (cores "" = padrão)
  // ===========================================================================
  static Map<String, dynamic> _cleanComp(Map c) {
    final m = Map<String, dynamic>.from(c);
    for (final k in ['color', 'background']) {
      if ('${m[k]}'.trim().isEmpty) m.remove(k);
    }
    m['id'] = '${m['id']}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    if (!RegExp(r'^[a-z]').hasMatch(m['id'] as String)) m['id'] = 'c_${m['id']}';
    if (m['type'] == 'button' && !m.containsKey('color')) m['color'] = 0xFFFFFFFF;
    if (m['padding'] is num && (m['padding'] as num) <= 0 && m['type'] != null && '${m['type']}'.contains(RegExp('linear|scroll'))) {
      m['padding'] = 8;
    }
    m['children'] = (m['children'] as List? ?? const []).whereType<Map>().map(_cleanComp).toList();
    return m;
  }

  static AppScreen screenFrom(Map raw) {
    final m = Map<String, dynamic>.from(raw);
    // More Blocks e eventos da tela vêm no formato da IA (listas com blocos): o projectFrom monta
    if (m['funcs'] is List) m.remove('funcs');
    if (m['activityEvents'] is List) m.remove('activityEvents');
    m['components'] = (m['components'] as List? ?? const []).whereType<Map>().map(_cleanComp).toList();
    return AppScreen.fromJson(m);
  }

  static AppProject projectFrom(Map<String, dynamic> d, {List<String>? notes, Set<String> keep = const {}}) {
    final name = '${d['name'] ?? 'Meu app'}'.trim();
    final raws = (d['screens'] as List? ?? const []).whereType<Map>().toList();
    final p = AppProject(
      id: AppProject.newId(),
      name: name.isEmpty ? 'Meu app' : name,
      color: parseColor(d['color'], 0xFF3F51B5),
      darkTheme: d['darkTheme'] == true,
      screens: raws.map(screenFrom).toList(),
    );
    // Custom Views (item de lista etc.) que a IA desenhou
    for (final raw in (d['customViews'] as List? ?? const []).whereType<Map>()) {
      final n = AiAppBuilder.screenNameOf('${raw['name'] ?? ''}');
      if (n.isEmpty || p.screen(n) != null || p.customView(n) != null) continue;
      final v = screenFrom({'name': n, 'title': n, 'components': raw['components'] ?? const []});
      if (v.components.isNotEmpty) p.customViews.add(v);
    }
    for (final c in p.screens.expand((s) => s.all)) {
      if (c.itemLayout.isNotEmpty) c.itemLayout = AiAppBuilder.screenNameOf(c.itemLayout);
    }
    p.link();
    if (p.screens.isEmpty) p.screens.add(AppScreen(name: 'main'));
    if (!p.screens.any((s) => s.name == 'main')) p.screens.first.name = 'main';
    final issues = notes ?? <String>[];
    // blocos novos ("Meus blocos") que a IA criou para o app: viram blocos do projeto, compatíveis com o .swb
    for (final m in (d['newBlocks'] as List? ?? const []).whereType<Map>()) {
      final c = AiBlocks.customFrom(m);
      if (c == null || blockDefByOp.containsKey(c.name) || p.customBlocks.any((x) => x.name == c.name)) continue;
      final w = c.problem;
      if (w != null) {
        issues.add('Bloco novo "${c.name}": $w');
        continue;
      }
      p.customBlocks.add(c);
    }
    // recursos XML (degradês, cantos, bordas) que a IA desenhou
    for (final m in (d['resFiles'] as List? ?? const []).whereType<Map>()) {
      final path = '${m['path'] ?? ''}'.trim().replaceFirst(RegExp(r'^res/'), '');
      final content = '${m['content'] ?? ''}'.trim();
      if (AppProject.validResFile.hasMatch(path) && content.startsWith('<')) p.resFiles[path] = content;
    }
    // classes Java, permissões e manifesto (Java/Permission/AndroidManifest Manager do Sketchware Pro)
    for (final m in (d['javaFiles'] as List? ?? const []).whereType<Map>()) {
      var n = '${m['name'] ?? ''}'.trim();
      if (n.isNotEmpty && !n.endsWith('.java')) n = '$n.java';
      final code = '${m['code'] ?? ''}'.trim();
      if (!AppProject.validJavaFile.hasMatch(n) || code.isEmpty) continue;
      if (AiAppBuilder.externalLib(code) case final String lib) {
        issues.add('Classe $n usa biblioteca de fora ($lib) e ficou de fora.');
        continue;
      }
      p.javaFiles[n] = code;
    }
    for (final x in (d['permissions'] as List? ?? const [])) {
      final v = BlockJava.fullPermission('$x'.trim());
      if (v != null && !p.permissions.contains(v)) p.permissions.add(v);
    }
    final man = '${d['manifestApp'] ?? ''}'.trim();
    if (man.isNotEmpty) {
      final bad = CodeGen.manifestXmlProblem(man);
      if (bad == null) {
        p.manifestApp = man;
      } else {
        issues.add('Trecho do manifesto da IA ignorado: $bad');
      }
    }
    if (d['useAndroidx'] == true) p.useAndroidx = true;
    final savedDefs = Map.of(customBlockDefs);
    for (final c in p.customBlocks) {
      customBlockDefs[c.name] = c.def;
    }
    // lógica em blocos de cada tela
    for (var i = 0; i < raws.length && i < p.screens.length; i++) {
      final s = p.screens[i];
      final raw = raws[i];
      s.vars.removeWhere((v) => !ScreenVar.validName.hasMatch(v.name) || s.all.any((c) => c.id == v.name));
      s.onOpen.addAll(AiBlocks.statements(raw['onOpenBlocks'], s, issues));
      for (final f in (raw['funcs'] as List? ?? const []).whereType<Map>()) {
        final fn = ScreenFunc(
          name: '${f['name'] ?? ''}'.trim(),
          spec: '${f['spec'] ?? ''}'.trim(),
          returns: const {'', 'b', 'd', 's'}.contains(f['returns']) ? '${f['returns']}' : '',
        );
        if (fn.spec.isEmpty) fn.spec = fn.name;
        final bad = fn.problem;
        if (bad != null || s.funcs.any((x) => x.name == fn.name)) {
          issues.add('${s.name}: More Block "${fn.name}" ignorado (${bad ?? 'nome repetido'}).');
          continue;
        }
        fn.actions.addAll(AiBlocks.statements(f['blocks'], s, issues));
        s.funcs.add(fn);
      }
      for (final e in (raw['activityEvents'] as List? ?? const []).whereType<Map>()) {
        final n = '${e['event'] ?? ''}';
        if (!AppScreen.activityEventNames.containsKey(n)) continue;
        final blocks = AiBlocks.statements(e['blocks'], s, issues);
        if (blocks.isNotEmpty) (s.activityEvents[n] ??= []).addAll(blocks);
      }
      for (final l in (raw['logic'] as List? ?? const []).whereType<Map>()) {
        final id = '${l['target'] ?? ''}'.trim().toLowerCase();
        final c = s.all.where((c) => c.id == id).firstOrNull;
        final ev = EventType.from(l['event']);
        // "ao montar cada item": os widgets da Custom View do item também valem
        final blocks = AiBlocks.statements(l['blocks'], c != null && ev == EventType.bindItem ? p.bindScreen(s, c) : s, issues);
        if (blocks.isEmpty) continue;
        if (c == null) {
          // evento de componente (RequestNetwork onResponse, Timer, FilePicker…): target = nome da variável
          final v = s.vars.where((v) => v.name == '${l['target'] ?? ''}'.trim()).firstOrNull;
          final ve = v?.kind.events.where((e) => e.name == '${l['event']}').firstOrNull;
          if (v != null && ve != null) {
            (v.events[ve.name] ??= []).addAll(blocks);
            continue;
          }
          if (id.isEmpty || id == s.name) {
            s.onOpen.addAll(blocks);
          } else {
            issues.add('${s.name}: componente "$id" não existe; blocos ignorados.');
          }
          continue;
        }
        (c.events[ev] ??= []).addAll(blocks);
      }
    }
    customBlockDefs
      ..clear()
      ..addAll(savedDefs);
    // fotos fictícias dos cards (capas, produtos, banners): entram nas Imagens do projeto
    final pics = SampleImage.listFrom(d['images']);
    if (SampleImages.addPlaceholders(p, pics) > 0) {
      issues.add('Imagens de exemplo: ${pics.map((x) => x.name).join(', ')} (troque em Imagens quando quiser).');
    }
    // buscas em APIs: a IA escolhe qual, o Criador monta os blocos
    ApiApps.connect(p, d['apis'], issues);
    issues.addAll(AiAppBuilder.complete(p));
    issues.addAll(AiAppBuilder.sanitize(p, keep: keep));
    issues.addAll(AiAppBuilder.completeManifest(p));
    // gabarito: confere (e, se ligado em Configurações, corrige) o que a IA montou
    issues.addAll(AiBlueprint.apply(p));
    // a IA aprende com os próprios enganos que o Criador consertou
    unawaited(AiMemory.instance.learnFromNotes(issues));
    return p;
  }

}
