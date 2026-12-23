import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../screens/ai_settings_screen.dart';
import '../services/ai_app_builder.dart';
import '../services/ai_memory.dart';
import '../screens/ai_create_screen.dart' show ApiKeyField;
import '../services/ai_assistant.dart';
import '../services/ai_keep.dart';
import '../services/api_apps.dart';
import '../services/ai_service.dart';
import '../services/apk_builder.dart';
import '../services/codegen.dart';
import '../services/local_materials.dart';
import '../services/storage.dart';
import '../services/voice_input.dart';

List<LocalMaterial>? _matCache;
DateTime? _matCacheAt;

/// Lista os materiais do aparelho (Download, Documentos, Sketchware e .zip de código aberto);
/// guarda por 5 minutos para não procurar de novo a cada pedido. null = sem permissão de arquivos.
Future<List<LocalMaterial>?> scanDeviceMaterials(void Function(String) status) async {
  final b = ApkBuilder.instance;
  bool ok;
  try {
    ok = await b.storageStatus() || (await b.requestStorage() && await b.storageStatus());
  } catch (_) {
    ok = false;
  }
  if (!ok) {
    status('Sem permissão de arquivos: a IA segue sem os materiais do aparelho.');
    return null;
  }
  if (_matCache != null && _matCacheAt != null && DateTime.now().difference(_matCacheAt!) < const Duration(minutes: 5)) return _matCache;
  status('Procurando materiais em Download, Documentos, Sketchware e arquivos .zip…');
  _matCache = await LocalMaterials.scan();
  _matCacheAt = DateTime.now();
  return _matCache;
}

/// Resultado do assistente.
enum AiAssistantResult { applied, appliedAndTest }

/// Abre o assistente de IA do projeto. Nada muda sem o criador aprovar.
Future<AiAssistantResult?> openAiAssistant(BuildContext context, AppProject p, {String? buildLog, String? request, bool autoAsk = false, String only = ''}) =>
    Navigator.push<AiAssistantResult>(
      context,
      MaterialPageRoute(
        builder: (_) => AiAssistantPage(project: p, buildLog: buildLog, request: request, autoAsk: autoAsk, only: only),
      ),
    );

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key, required this.project, this.buildLog, this.request, this.autoAsk = false, this.only = ''});
  final AppProject project;

  /// Única tela que pode mudar ('' = o projeto todo).
  final String only;

  /// Já manda o pedido ao abrir (pedido vindo da IA flutuante ou do comando de voz).
  final bool autoAsk;
  final String? buildLog;
  final String? request;

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  late final _req = TextEditingController(
    text: widget.request ?? (widget.buildLog != null ? 'Corrija o erro do build para o APK gerar.' : ''),
  );
  final _perm = AiPermissions();
  bool _busy = false;
  String? _status;
  String? _error;

  /// Procurar materiais no aparelho (Download, Documentos, Sketchware). Ligado nas correções.
  late bool _materials = widget.buildLog != null || Storage.instance.settings['aiMaterials'] == true;
  AiProposal? _r;

  /// Materiais sugeridos que o criador marcou para usar.
  final _chosen = <MaterialSuggestion>{};

  /// Conversa: cada pedido já aplicado e o que a IA fez (vai junto nos próximos pedidos).
  final _history = <(String, String)>[];
  bool _appliedAny = false;

  static const _ideas = [
    'Corrija os erros do projeto',
    'Ajuste tamanhos, espaços e alinhamentos para ficar bonito',
    'Organize a tela com Linear (H/V) como no Sketchware',
    'Crie os blocos que faltam para o app funcionar',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.autoAsk && _req.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask();
      });
    }
  }

  bool _listening = false;

  Future<void> _voice() async {
    setState(() => _listening = true);
    try {
      final t = await VoiceInput.listen(prompt: 'Diga o que a IA deve fazer no app');
      if (t != null && mounted) setState(() => _req.text = _req.text.trim().isEmpty ? t : '${_req.text.trim()} $t');
    } on VoiceError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  void dispose() {
    _req.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_req.text.trim().isEmpty) {
      setState(() => _error = 'Escreva o que a IA deve fazer.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _r = null;
      _chosen.clear();
    });
    try {
      List<LocalMaterial>? mats;
      if (_materials) mats = await _scan();
      if (mounted) setState(() => _status = null);
      final talk = _history.isEmpty
          ? ''
          : 'Conversa até aqui (já aplicado no projeto; mantenha tudo isso funcionando):\n'
                '${_history.map((h) => '- pedido: ${h.$1}\n  feito: ${h.$2}').join('\n')}\n\nPedido novo: ';
      final r = await AiAssistant.ask(
        widget.project,
        '$talk${_req.text}',
        _perm,
        buildLog: _history.isEmpty ? widget.buildLog : null,
        materials: mats,
        only: widget.only,
        onStatus: (t) {
          if (mounted) setState(() => _status = t);
        },
      );
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<LocalMaterial>?> _scan() => scanDeviceMaterials((t) {
        if (mounted) setState(() => _status = t);
      });

  /// A IA aprende: conserto de erro de build aplicado vira lição.
  Future<void> _learn(AiProposal r) async {
    if (widget.buildLog != null) await AiMemory.instance.learnFix(widget.buildLog!, r.summary);
  }

  /// Traz os materiais marcados para a proposta antes de aplicar.
  Future<AiProposal> _withChosen() async {
    final r = _r!;
    // o que você não marcou sai das telas (senão o APK procuraria um arquivo que não existe)
    final refused = {for (final x in r.suggested.where((x) => !_chosen.contains(x))) ...x.names};
    if (refused.isNotEmpty) AiAppBuilder.dropMissingRefs(r.project, only: refused);
    if (_chosen.isEmpty) return r;
    final q = await AiAssistant.useMaterials(widget.project, r, _chosen.toList());
    _chosen.clear();
    return _r = q;
  }

  Future<void> _apply(AiAssistantResult how) async {
    await _withChosen();
    await _learn(_r!);
    AiAssistant.apply(widget.project, _r!);
    await Storage.instance.changed(widget.project);
    if (mounted) Navigator.pop(context, how);
  }

  /// Aplica e continua na conversa para pedir mais coisas ao mesmo app.
  Future<void> _applyAndContinue() async {
    final r = await _withChosen();
    await _learn(r);
    AiAssistant.apply(widget.project, r);
    await Storage.instance.changed(widget.project);
    if (!mounted) return;
    setState(() {
      _history.add((_req.text.trim(), r.summary.isEmpty ? r.diff.take(4).join('; ') : r.summary));
      _appliedAny = true;
      _r = null;
      _req.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aplicado. Peça a próxima mudança.')));
  }

  /// Diagnóstico do projeto antes do pedido (o mesmo que vai para a IA).
  Widget _diagnosis(ColorScheme cs) {
    final p = widget.project;
    final probs = CodeGen.problems(p);
    final blocks = [for (final s in p.screens) ...CodeGen.actionsOf(s)].length;
    return Card(
      key: const ValueKey('aiDiagnosis'),
      elevation: 0,
      color: probs.isEmpty ? cs.secondaryContainer : cs.errorContainer,
      child: ExpansionTile(
        leading: Icon(
          probs.isEmpty ? Icons.verified_outlined : Icons.troubleshoot,
          color: probs.isEmpty ? cs.onSecondaryContainer : cs.onErrorContainer,
        ),
        title: Text(
          probs.isEmpty ? 'Diagnóstico: projeto sem problemas' : 'Diagnóstico: ${probs.length} problema(s)',
          style: TextStyle(color: probs.isEmpty ? cs.onSecondaryContainer : cs.onErrorContainer, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${p.screens.length} tela(s) · ${p.customViews.length} Custom View(s) · $blocks bloco(s). '
          'A IA revisa tudo antes de mudar e reorganiza os blocos para nada faltar.',
          style: TextStyle(fontSize: 12, color: probs.isEmpty ? cs.onSecondaryContainer : cs.onErrorContainer),
        ),
        children: [
          for (final e in probs.take(30))
            ListTile(
              dense: true,
              leading: const Icon(Icons.error_outline, size: 18),
              title: Text(e, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ready = AiService.instance.isReady;
    final r = _r;
    return PopScope(
      canPop: !_appliedAny,
      onPopInvokedWithResult: (did, _) {
        if (!did) Navigator.pop(context, AiAssistantResult.applied);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.only.isEmpty ? 'Assistente IA do projeto' : 'Melhorar a tela ${widget.only}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _diagnosis(cs),
            for (final h in _history)
              Card(
                elevation: 0,
                color: cs.surfaceContainerHigh,
                child: ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(h.$1, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(h.$2, maxLines: 3, overflow: TextOverflow.ellipsis),
                ),
              ),
            const SizedBox(height: 8),
            if (!ready) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.wifi_off),
                  title: const Text('IA não configurada'),
                  subtitle: const Text(
                    'Você pode criar tudo à mão e gerar o APK sem internet. '
                    'Para a IA ajudar, coloque a chave de API em Configurar IA.',
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen()));
                      if (mounted) setState(() {});
                    },
                    child: const Text('Configurar'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (widget.buildLog != null)
              Card(
                color: cs.errorContainer,
                child: const ListTile(
                  leading: Icon(Icons.build_circle_outlined),
                  title: Text('O erro do último build vai junto'),
                  subtitle: Text('A IA lê o log para achar e corrigir o problema.'),
                ),
              ),
            TextField(
              controller: _req,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: _history.isEmpty ? 'O que a IA deve fazer?' : 'O que mais a IA deve mudar neste app?',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Falar (comando de voz)',
                  icon: Icon(_listening ? Icons.graphic_eq : Icons.mic),
                  onPressed: _listening || _busy ? null : _voice,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final i in _ideas)
                  ActionChip(
                    label: Text(i, style: const TextStyle(fontSize: 12)),
                    onPressed: () => setState(() => _req.text = i),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('O que a IA pode mudar', style: Theme.of(context).textTheme.titleSmall),
            SwitchListTile(
              dense: true,
              title: const Text('Componentes, layouts, tamanhos e cores'),
              value: _perm.layout,
              onChanged: (v) => setState(() => _perm.layout = v),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Ações, blocos e código Java'),
              value: _perm.logic,
              onChanged: (v) => setState(() => _perm.logic = v),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Criar blocos novos (Meus blocos)'),
              value: _perm.newBlocks,
              onChanged: (v) => setState(() => _perm.newBlocks = v),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Criar telas novas'),
              value: _perm.screens,
              onChanged: (v) => setState(() => _perm.screens = v),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Remover telas'),
              value: _perm.removeScreens,
              onChanged: (v) => setState(() => _perm.removeScreens = v),
            ),
            SwitchListTile(
              key: const ValueKey('aiMaterials'),
              dense: true,
              title: const Text('Sugestões de arquivos da IA'),
              subtitle: const Text(
                'A IA procura em Download, Documentos, .zip e backups (.swb) telas, blocos, imagens e classes que servem, '
                'diz por que usar e você confirma cada um. Arquivos de chave ficam de fora.',
              ),
              value: _materials,
              onChanged: (v) => setState(() {
                _materials = v;
                if (widget.buildLog == null) Storage.instance.setSetting('aiMaterials', v ? true : null);
              }),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy || !ready ? null : _ask,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(_busy ? 'A IA está trabalhando…' : 'Pedir à IA'),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              key: const ValueKey('autoFix'),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _error = null;
                        _chosen.clear();
                        _r = AiAssistant.autoFixOnly(widget.project, _perm);
                      }),
              icon: const Icon(Icons.build_circle_outlined),
              label: const Text('Consertar sem IA (o que o diagnóstico achou)'),
            ),
            const SizedBox(height: 6),
            Text(
              'Nada muda no projeto até você revisar e tocar em Aplicar. Chaves e dados de conta não são enviados.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_status!, style: const TextStyle(fontSize: 12)),
              ),
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: TextStyle(color: cs.error))],
            if (r != null) ..._review(r, cs),
          ],
        ),
      ),
    );
  }

  List<Widget> _review(AiProposal r, ColorScheme cs) {
    Widget section(String title, List<String> items, {Color? color, IconData icon = Icons.check}) => Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
            const SizedBox(height: 6),
            for (final i in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 16, color: color ?? cs.primary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(i, style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    return [
      const Divider(height: 32),
      Text('Revise antes de aplicar', style: Theme.of(context).textTheme.titleMedium),
      if (r.summary.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(r.summary)),
      if (r.diagnosis.isNotEmpty) section('Diagnóstico da IA (antes de mudar)', r.diagnosis, icon: Icons.troubleshoot),
      section(
        r.diff.isEmpty ? 'A IA não mudou nada' : 'O que vai mudar (${r.diff.length})',
        r.diff.isEmpty ? ['Nenhuma mudança encontrada.'] : r.diff,
      ),
      if (r.kept.isNotEmpty)
        section('A IA tinha tirado, e o Criador manteve (${r.kept.length})', r.kept, color: Colors.green.shade700, icon: Icons.shield_outlined),
      if (r.lost.isNotEmpty)
        section(
          'Confira: blocos trocados pela IA',
          [for (final (where, blocks) in r.lost) '$where: ${AiKeep.names(blocks)}'],
          color: Colors.orange.shade800,
          icon: Icons.swap_horiz,
        ),
      if (r.suggested.isNotEmpty) ..._suggestions(r),
      if (r.offered.isNotEmpty && r.suggested.isEmpty)
        section(
          'Materiais do aparelho',
          ['A IA viu ${r.offered.length} arquivo(s) parecido(s), mas nenhum serve para este pedido.'],
          icon: Icons.folder_open,
        ),
      if (r.blocked.isNotEmpty)
        section('Não será aplicado', r.blocked, color: Colors.orange.shade800, icon: Icons.block),
      if (r.problems.isNotEmpty)
        section('Ainda tem problema', r.problems, color: cs.error, icon: Icons.error_outline)
      else
        section('Verificação', ['O projeto passou na verificação.'], icon: Icons.verified_outlined),
      if (r.changes.isNotEmpty)
        ExpansionTile(
          title: const Text('O que a IA disse que fez', style: TextStyle(fontSize: 14)),
          children: [for (final c in r.changes) ListTile(dense: true, title: Text(c))],
        ),
      for (final k in ApiApps.keysOf(r.project)) ApiKeyField(key: ValueKey('apiKey:${k.name}'), slot: k),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        children: [
          TextButton(onPressed: () => setState(() => _r = null), child: const Text('Descartar')),
          OutlinedButton(onPressed: r.diff.isEmpty ? null : () => _apply(AiAssistantResult.applied), child: const Text('Aplicar')),
          OutlinedButton.icon(
            key: const ValueKey('applyContinue'),
            onPressed: r.diff.isEmpty ? null : _applyAndContinue,
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Aplicar e pedir mais'),
          ),
          FilledButton.icon(
            onPressed: r.diff.isEmpty ? null : () => _apply(AiAssistantResult.appliedAndTest),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Aplicar e testar (gerar APK)'),
          ),
        ],
      ),
      const SizedBox(height: 24),
    ];
  }

  /// Arquivos que a IA sugere usar, com o porquê. Só entram se o criador marcar.
  List<Widget> _suggestions(AiProposal r) => [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('A IA sugere usar estes arquivos (${r.suggested.length})', style: Theme.of(context).textTheme.titleSmall),
        ),
        const Text('Marque os que você quer. Os que não marcar ficam de fora.', style: TextStyle(fontSize: 12)),
        for (final sg in r.suggested)
          CheckboxListTile(
            key: ValueKey('mat:${sg.material.ref}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _chosen.contains(sg),
            onChanged: (v) => setState(() => v == true ? _chosen.add(sg) : _chosen.remove(sg)),
            secondary: Icon(switch (sg.material.kind) {
              'image' => Icons.image_outlined,
              'font' => Icons.font_download_outlined,
              'java' => Icons.code,
              _ => Icons.description_outlined,
            }),
            title: Text(sg.material.label, style: const TextStyle(fontSize: 13)),
            subtitle: Text('${sg.why.isEmpty ? 'Combina com o pedido.' : sg.why}\nEntra como: ${sg.as}', style: const TextStyle(fontSize: 12)),
            isThreeLine: true,
          ),
      ];
}
