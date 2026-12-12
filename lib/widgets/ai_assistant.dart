import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../screens/ai_settings_screen.dart';
import '../services/ai_assistant.dart';
import '../services/ai_service.dart';
import '../services/apk_builder.dart';
import '../services/local_materials.dart';
import '../services/storage.dart';

/// Resultado do assistente.
enum AiAssistantResult { applied, appliedAndTest }

/// Abre o assistente de IA do projeto. Nada muda sem o criador aprovar.
Future<AiAssistantResult?> openAiAssistant(BuildContext context, AppProject p, {String? buildLog, String? request}) =>
    Navigator.push<AiAssistantResult>(
      context,
      MaterialPageRoute(builder: (_) => AiAssistantPage(project: p, buildLog: buildLog, request: request)),
    );

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key, required this.project, this.buildLog, this.request});
  final AppProject project;
  final String? buildLog;
  final String? request;

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  late final _req = TextEditingController(
      text: widget.request ?? (widget.buildLog != null ? 'Corrija o erro do build para o APK gerar.' : ''));
  final _perm = AiPermissions();
  bool _busy = false;
  String? _status;
  String? _error;
  /// Procurar materiais no aparelho (Download, Documentos, Sketchware). Ligado nas correções.
  late bool _materials = widget.buildLog != null || Storage.instance.settings['aiMaterials'] == true;
  static List<LocalMaterial>? _cache;
  static DateTime? _cacheAt;
  AiProposal? _r;

  static const _ideas = [
    'Corrija os erros do projeto',
    'Ajuste tamanhos, espaços e alinhamentos para ficar bonito',
    'Organize a tela com Linear (H/V) como no Sketchware',
    'Crie os blocos que faltam para o app funcionar',
  ];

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
    });
    try {
      List<LocalMaterial>? mats;
      if (_materials) mats = await _scan();
      if (mounted) setState(() => _status = null);
      final r = await AiAssistant.ask(widget.project, _req.text, _perm, buildLog: widget.buildLog, materials: mats);
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Lista os materiais do aparelho (guarda por 5 minutos para não procurar de novo a cada pedido).
  Future<List<LocalMaterial>?> _scan() async {
    final b = ApkBuilder.instance;
    bool ok;
    try {
      ok = await b.storageStatus() || (await b.requestStorage() && await b.storageStatus());
    } catch (_) {
      ok = false;
    }
    {
      if (!ok) {
        if (mounted) setState(() => _status = 'Sem permissão de arquivos: a IA segue sem os materiais do aparelho.');
        return null;
      }
    }
    if (_cache != null && _cacheAt != null && DateTime.now().difference(_cacheAt!) < const Duration(minutes: 5)) return _cache;
    if (mounted) setState(() => _status = 'Procurando materiais em Download, Documentos e Sketchware…');
    _cache = await LocalMaterials.scan();
    _cacheAt = DateTime.now();
    return _cache;
  }

  Future<void> _apply(AiAssistantResult how) async {
    AiAssistant.apply(widget.project, _r!);
    await Storage.instance.changed(widget.project);
    if (mounted) Navigator.pop(context, how);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ready = AiService.instance.isReady;
    final r = _r;
    return Scaffold(
      appBar: AppBar(title: const Text('Assistente IA do projeto')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!ready) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.wifi_off),
              title: const Text('IA não configurada'),
              subtitle: const Text('Você pode criar tudo à mão e gerar o APK sem internet. '
                  'Para a IA ajudar, coloque a chave de API em Configurar IA.'),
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
          decoration: const InputDecoration(labelText: 'O que a IA deve fazer?', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final i in _ideas) ActionChip(label: Text(i, style: const TextStyle(fontSize: 12)), onPressed: () => setState(() => _req.text = i)),
        ]),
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
          title: const Text('Procurar materiais no aparelho'),
          subtitle: const Text('Se faltar imagem, fonte, drawable ou classe Java, a IA procura em Download, Documentos e '
              'nas pastas e backups (.swb) do Sketchware e adapta ao projeto. Arquivos de chave ficam de fora.'),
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
        Text('Nada muda no projeto até você revisar e tocar em Aplicar. Chaves e dados de conta não são enviados.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        if (_status != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_status!, style: const TextStyle(fontSize: 12))),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: cs.error)),
        ],
        if (r != null) ..._review(r, cs),
      ]),
    );
  }

  List<Widget> _review(AiProposal r, ColorScheme cs) {
    Widget section(String title, List<String> items, {Color? color, IconData icon = Icons.check}) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
              const SizedBox(height: 6),
              for (final i in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 16, color: color ?? cs.primary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(i, style: const TextStyle(fontSize: 13))),
                  ]),
                ),
            ]),
          ),
        );
    return [
      const Divider(height: 32),
      Text('Revise antes de aplicar', style: Theme.of(context).textTheme.titleMedium),
      if (r.summary.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(r.summary)),
      section(r.diff.isEmpty ? 'A IA não mudou nada' : 'O que vai mudar (${r.diff.length})', r.diff.isEmpty ? ['Nenhuma mudança encontrada.'] : r.diff),
      if (r.offered.isNotEmpty)
        section(
          'Materiais do aparelho (${r.brought.length} de ${r.offered.length} usados)',
          r.brought.isNotEmpty ? r.brought : ['A IA viu ${r.offered.length} material(is) parecido(s), mas não precisou trazer nenhum.'],
          icon: Icons.folder_open,
        ),
      if (r.blocked.isNotEmpty) section('Fora das permissões (não será aplicado)', r.blocked, color: Colors.orange.shade800, icon: Icons.block),
      if (r.problems.isNotEmpty)
        section('Ainda tem problema', r.problems, color: cs.error, icon: Icons.error_outline)
      else
        section('Verificação', ['O projeto passou na verificação.'], icon: Icons.verified_outlined),
      if (r.changes.isNotEmpty)
        ExpansionTile(
          title: const Text('O que a IA disse que fez', style: TextStyle(fontSize: 14)),
          children: [for (final c in r.changes) ListTile(dense: true, title: Text(c))],
        ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
        TextButton(onPressed: () => setState(() => _r = null), child: const Text('Descartar')),
        OutlinedButton(onPressed: r.diff.isEmpty ? null : () => _apply(AiAssistantResult.applied), child: const Text('Aplicar')),
        FilledButton.icon(
          onPressed: r.diff.isEmpty ? null : () => _apply(AiAssistantResult.appliedAndTest),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Aplicar e testar (gerar APK)'),
        ),
      ]),
      const SizedBox(height: 24),
    ];
  }
}
