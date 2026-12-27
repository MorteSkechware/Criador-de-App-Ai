import 'package:material_ui/material_ui.dart';

import '../services/ai_assistant.dart';
import '../services/ai_service.dart';
import '../services/ai_usage.dart';
import '../services/storage.dart';

class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  final ai = AiService.instance;
  final _key = TextEditingController();
  final _model = TextEditingController();
  final _base = TextEditingController();
  late String _effort = ai.effort;
  bool _busy = false;
  bool _testing = false;
  List<String>? _models;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  void _fill() {
    _model.text = ai.model;
    _base.text = ai.baseUrl;
    _models = null;
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _base.dispose();
    super.dispose();
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _save({bool quiet = false}) async {
    if (_key.text.trim().isNotEmpty) await ai.saveKey(_key.text);
    _key.clear();
    await ai.saveSettings(baseUrl: _base.text, model: _model.text, effort: _effort);
    if (mounted && !quiet) _msg('Salvo.');
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) _msg('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() => _run(() async {
        await _save(quiet: true);
        if (mounted) setState(() => _testing = true);
        final bool ok;
        try {
          ok = await ai.test();
        } finally {
          _testing = false; // _run redesenha a tela no fim
        }
        if (mounted) {
          _msg(!ok
              ? 'A IA respondeu, mas vazio.'
              : ai.searchSkipped
                  ? 'Conexão com a IA ok ✓\nSem a pesquisa na web: sua conta não tem cota para ela agora.'
                  : 'Conexão com a IA ok ✓');
        }
      });

  /// Testa os modelos da conta e escolhe o primeiro que responder.
  Future<void> _findModel() => _run(() async {
        await _save(quiet: true);
        final l = await ai.listModels();
        if (mounted) setState(() => _models = l);
        final m = await ai.findWorkingModel(l);
        if (!mounted) return;
        if (m == null) {
          _msg('Nenhum modelo respondeu com esta chave agora. Veja seus limites em ${ai.provider.site} ou use outra empresa.');
          return;
        }
        _model.text = m;
        await ai.saveSettings(model: m);
        if (mounted) _msg('$m respondeu e já está escolhido ✓');
      });

  Future<void> _fetchModels() => _run(() async {
        await _save(quiet: true);
        final l = await ai.listModels();
        if (!mounted) return;
        setState(() => _models = l);
        if (l.isEmpty) _msg('A empresa não devolveu nenhum modelo.');
      });

  @override
  Widget build(BuildContext context) {
    final p = ai.provider;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurar IA')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<AiProvider>(
          isExpanded: true,
          initialValue: p,
          decoration: const InputDecoration(labelText: 'Empresa / serviço de IA'),
          items: [for (final x in AiProvider.values) DropdownMenuItem(value: x, child: Text(x.label))],
          onChanged: _busy
              ? null
              : (x) async {
                  if (x == null) return;
                  await ai.setProvider(x);
                  setState(_fill);
                },
        ),
        const SizedBox(height: 8),
        Text(
          switch (p) {
            AiProvider.local => 'Rode o Ollama ou o LM Studio no computador, na mesma rede Wi-Fi, e coloque o IP do computador '
                'no endereço (Ollama: porta 11434; LM Studio: porta 1234). Não precisa de chave.',
            AiProvider.custom => 'Qualquer serviço compatível com a API da OpenAI (chat/completions). Coloque o endereço que termina em /v1.',
            AiProvider.openrouter => 'Uma chave do OpenRouter dá acesso a modelos de várias empresas (Claude, GPT, Gemini, Llama, Qwen...).',
            _ => 'Use a SUA chave de API (${p.site}). Ela fica guardada só neste aparelho, em armazenamento seguro, '
                'e nunca vai no texto dos pedidos.',
          },
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (p.needsKey || p == AiProvider.custom) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(ai.hasKey ? Icons.check_circle : Icons.key_off, color: ai.hasKey ? Colors.green : null),
            title: Text(ai.hasKey ? 'Chave configurada' : 'Nenhuma chave configurada'),
            trailing: ai.hasKey
                ? TextButton(
                    onPressed: () async {
                      await ai.clearKey();
                      setState(() {});
                    },
                    child: const Text('Remover'))
                : null,
          ),
          TextField(
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: ai.hasKey ? 'Trocar chave (opcional)' : 'Chave de API'),
          ),
          const SizedBox(height: 12),
        ],
        if (!p.needsKey || p == AiProvider.custom || ai.provider == AiProvider.claude) ...[
          TextField(
            controller: _base,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Endereço da API',
              helperText: p == AiProvider.claude ? 'Normalmente não precisa mudar.' : null,
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _model,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Modelo',
                hintText: p == AiProvider.claude ? 'claude-opus-5-5' : 'toque em "Buscar modelos"',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: OutlinedButton(onPressed: _busy ? null : _fetchModels, child: const Text('Buscar\nmodelos', textAlign: TextAlign.center)),
          ),
        ]),
        if (ai.isGoogleGemini) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('ai:findModel'),
            onPressed: _busy ? null : _findModel,
            icon: const Icon(Icons.search),
            label: Text(_busy && !_testing ? 'Aguarde, até 80 segundos…' : 'Achar um modelo que funciona'),
          ),
        ],
        if (p == AiProvider.claude && _models == null)
          Wrap(spacing: 6, children: [
            for (final m in const ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-fable-5-2'])
              ActionChip(label: Text(m), onPressed: () => setState(() => _model.text = m)),
          ]),
        if (_models != null && _models!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${_models!.length} modelos na sua conta — toque para escolher:', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListView(shrinkWrap: true, children: [
              for (final m in _models!)
                ListTile(
                  dense: true,
                  title: Text(m),
                  selected: m == _model.text,
                  trailing: m == _model.text ? const Icon(Icons.check) : null,
                  onTap: () => setState(() => _model.text = m),
                ),
            ]),
          ),
        ],
        if (p == AiProvider.claude || p == AiProvider.gemini) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: const ['low', 'medium', 'high'].contains(_effort) ? _effort : 'medium',
            decoration: InputDecoration(labelText: p == AiProvider.gemini ? 'Raciocínio' : 'Esforço'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('Rápido')),
              DropdownMenuItem(value: 'medium', child: Text('Equilibrado')),
              DropdownMenuItem(value: 'high', child: Text('Caprichado (mais lento)')),
            ],
            onChanged: (v) => _effort = v ?? 'medium',
          ),
        ],
        if (p == AiProvider.gemini) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey('ai:webSearch'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.travel_explore),
            title: const Text('Pesquisar na web (Google)'),
            subtitle: const Text('O Gemini pesquisa no Google antes de responder: bom para bibliotecas, APIs e versões novas. '
                'O plano grátis do Google não inclui a pesquisa: sem cota, a IA responde sem ela. Só no endereço oficial do Google.'),
            value: ai.webSearch,
            onChanged: (v) async {
              await ai.saveSettings(webSearch: v);
              setState(() {});
            },
          ),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.auto_fix_high),
          title: const Text('Completar o que faltar com a IA'),
          subtitle: const Text('Ao abrir um projeto com blocos que o app não conhece (ex.: vindos do Sketchware), '
              'a IA já cria esses blocos. Você revisa antes de aplicar.'),
          value: ai.autoFill,
          onChanged: (v) async {
            await ai.saveSettings(autoFill: v);
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: const ValueKey('ai:fixLimit'),
          isExpanded: true,
          initialValue: AiAssistant.fixLimit,
          decoration: const InputDecoration(
            labelText: 'Consertar até passar',
            helperText: 'Se sobrar problema, a IA volta sozinha para consertar. Cada volta gasta mais um pedido.',
            helperMaxLines: 2,
          ),
          items: [
            const DropdownMenuItem(value: 0, child: Text('Não voltar')),
            for (var n = 1; n <= 5; n++) DropdownMenuItem(value: n, child: Text('Até $n ${n == 1 ? 'vez' : 'vezes'}')),
          ],
          onChanged: (v) => Storage.instance.setSetting('aiFixLimit', v == 3 ? null : v),
        ),
        ListTile(
          key: const ValueKey('ai:usage'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.data_usage),
          title: const Text('Gasto da IA neste aparelho'),
          subtitle: Text(AiUsageMeter.instance.total.calls == 0 ? 'Nada ainda.' : AiUsageMeter.instance.total.label),
          trailing: AiUsageMeter.instance.total.calls == 0
              ? null
              : TextButton(
                  onPressed: () async {
                    await AiUsageMeter.instance.reset();
                    if (mounted) setState(() {});
                  },
                  child: const Text('Zerar')),
        ),
        const SizedBox(height: 12),
        Text(
          'Dica: "Criar app com IA" funciona melhor com modelos grandes. Modelos pequenos ou locais podem errar o formato; '
          'se isso acontecer, tente de novo ou troque de modelo.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _busy ? null : _save, child: const Text('Salvar'))),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _test,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Salvar e testar'),
            ),
          ),
        ]),
        if (_testing) ...[
          const SizedBox(height: 8),
          Row(children: [
            const Expanded(child: Text('Testando o modelo. Leva até 45 segundos.')),
            TextButton(onPressed: ai.cancel, child: const Text('Cancelar')),
          ]),
        ],
      ]),
    );
  }
}
