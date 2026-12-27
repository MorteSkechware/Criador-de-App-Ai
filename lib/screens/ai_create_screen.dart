import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_project.dart';
import '../services/ai_service.dart';
import '../services/ai_usage.dart';
import '../services/api_apps.dart';
import '../services/sample_images.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../services/local_materials.dart';
import '../services/ai_app_builder.dart';
import '../services/ai_assistant.dart';
import '../services/ai_project_check.dart';
import '../services/java_draft.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/phone_preview.dart';
import 'ai_settings_screen.dart';
import 'app_ideas_page.dart';

/// Descreve o app → a IA monta → você revisa → salva.
class AiCreateScreen extends StatefulWidget {
  const AiCreateScreen({super.key, this.initialText = ''});

  /// Texto inicial do pedido (ex.: vindo de "Ideias de app").
  final String initialText;

  @override
  State<AiCreateScreen> createState() => _AiCreateScreenState();
}

class _AiCreateScreenState extends State<AiCreateScreen> {
  late final _desc = TextEditingController(text: widget.initialText);
  bool _busy = false;

  /// Esperando a resposta da IA: mostra o tempo e o botão de cancelar.
  bool _asking = false;

  /// Conserto em andamento depois da primeira resposta.
  AiRun? _fixing;
  Stream<int>? _clock;
  String? _error;

  /// Tokens gastos para criar este app.
  AiUsage? _spent;
  AppProject? _draft;
  String _summary = '';
  List<String> _notes = const [];

  /// Usar arquivos do aparelho (Download, Documentos, Sketchware, .zip de código aberto) como material.
  bool _materials = Storage.instance.settings['aiMaterials'] == true;
  String? _status;

  /// Tipo de projeto (APK do Criador ou Sketchware Pro) e tema Material 3: o criador escolhe.
  AppTarget _target = AppTarget.from(Storage.instance.settings['aiTarget']);
  bool _material3 = Storage.instance.settings['aiMaterial3'] == true;

  /// Diagnóstico final do app criado (vazio = pronto para compilar/exportar).
  List<String> _check = const [];
  List<MaterialSuggestion> _suggested = const [];
  final _chosen = <MaterialSuggestion>{};

  static int _blockCount(AppProject p) =>
      p.screens.fold(0, (n, s) => n + CodeGen.actionsOf(s).where((a) => a.type == ActionType.block).length);
  int _page = 0;

  static const _ideas = [
    'Lista de compras com itens salvos e botão para limpar tudo',
    'Calculadora de IMC com peso e altura e resultado explicado',
    'Agenda de contatos simples com duas telas',
    'Contador de copos de água por dia com vibração',
  ];

  /// Descrição que gerou o app na tela.
  String _created = '';

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_desc.text.trim().isEmpty) return;
    if (!AiService.instance.isReady) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen()));
      if (!AiService.instance.isReady) return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
      _suggested = const [];
      _chosen.clear();
    });
    final before = AiUsageMeter.instance.session;
    try {
      var offered = const <LocalMaterial>[];
      if (_materials) {
        final all = await scanDeviceMaterials((t) {
          if (mounted) setState(() => _status = t);
        });
        if (all != null) offered = LocalMaterials.relevant(all, LocalMaterials.wantedForCreate(_desc.text), max: 25, projects: 6);
      }
      if (mounted) setState(() => _status = offered.isEmpty ? null : '${offered.length} arquivo(s) parecido(s) vão junto para a IA avaliar.');
      final ask = '${_desc.text}\n\n${AiService.targetRules(_target, material3: _material3)}';
      final materials = await LocalMaterials.describe(offered);
      if (mounted) {
        setState(() {
          _asking = true;
          _clock = Stream.periodic(const Duration(seconds: 1), (n) => n);
        });
      }
      final Map<String, dynamic> r;
      try {
        r = await AiService.instance.run(AiTask.createApp, ask, context: materials);
      } finally {
        if (mounted) setState(() => _asking = false);
      }
      final notes = <String>[];
      final suggested = LocalMaterials.suggestions(offered, r['materials']);
      // o que a IA já usou dos materiais sugeridos fica até você decidir
      var draft = AiService.projectFrom(r, notes: notes, keep: {for (final x in suggested) ...x.names})
        ..target = _target
        ..setMaterial3(_material3);
      var check = AiProjectCheck.run(draft);
      // a IA deixou código pela metade ("..."): um segundo pedido, só para terminar
      final holes = check.where(JavaDraft.isMissing).toList();
      if (holes.isNotEmpty) {
        if (mounted) {
          setState(() {
            _status = 'A IA está terminando ${holes.length} código(s) que ficaram pela metade…';
            _asking = true;
          });
        }
        final run = _fixing = AiRun();
        try {
          final r = await AiAssistant.ask(draft, 'Termine o código que ficou incompleto, sem mudar o resto:\n${holes.map((x) => '- $x').join('\n')}', AiPermissions(), run: run);
          final again = AiProjectCheck.run(r.project);
          if (again.length < check.length) {
            draft = r.project;
            check = again;
            notes.addAll(r.changes);
          }
        } on AiException {
          // sem cota ou cancelado: o app fica como está, com o aviso
        } finally {
          _fixing = null;
          if (mounted) setState(() => _asking = false);
        }
      }
      setState(() {
        _draft = draft;
        _created = _desc.text.trim();
        _check = check;
        _summary = '${r['summary'] ?? ''}';
        _notes = notes;
        _page = 0;
        _suggested = suggested;
      });
      // troca os desenhos de exemplo por fotos fictícias (precisa de internet; sem ela ficam os desenhos)
      final pics = SampleImage.listFrom(r['images']);
      if (pics.isNotEmpty) {
        final n = await SampleImages.fetchPhotos(draft, pics);
        if (mounted && n > 0 && _draft == draft) setState(() {});
      }
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) {
        final spent = AiUsageMeter.instance.session - before;
        setState(() {
          _busy = false;
          _spent = spent.calls == 0 ? null : spent;
        });
      }
    }
  }

  /// Mudança no app que já foi criado: vai para o assistente, que mexe só no pedido. Criar de novo faria outro app
  /// e perderia o que já estava pronto.
  Future<void> _change(AppProject d, String request) async {
    await _bringChosen(d);
    await Storage.instance.save(d);
    if (!mounted) return;
    final r = await openAiAssistant(context, d, request: request.isEmpty ? null : request, autoAsk: request.isNotEmpty);
    if (!mounted) return;
    setState(() {
      if (r != null) {
        _created = _desc.text.trim();
        _check = AiProjectCheck.run(d);
      }
    });
  }

  /// O que foi escrito depois que o app ficou pronto ('' = nada novo).
  String get _newRequest {
    final now = _desc.text.trim();
    if (now == _created) return '';
    return (_created.isNotEmpty && now.startsWith(_created) ? now.substring(_created.length) : now).replaceFirst(RegExp(r'^[\s.,;:]+'), '');
  }

  /// Põe no app os arquivos que o criador confirmou.
  Future<void> _bringChosen(AppProject d) async {
    final got = _chosen.isEmpty ? const <String>[] : await LocalMaterials.bringChosen(d, _chosen.toList());
    // o que você não marcou sai das telas (senão o APK procuraria um arquivo que não existe)
    final left = AiAppBuilder.dropMissingRefs(d, only: {for (final x in _suggested) ...x.names});
    // telas trazidas de outros projetos entram ligadas às outras (e as telas que elas abrem também)
    if (got.isNotEmpty) left.addAll(AiAppBuilder.complete(d, reportIdle: false));
    _chosen.clear();
    _suggested = const [];
    if (mounted) setState(() => _notes = [..._notes, for (final x in got) 'Do aparelho: $x', ...left]);
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    return Scaffold(
      appBar: AppBar(title: const Text('Criar app com IA')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _desc,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(
            labelText: d == null ? 'Descreva o app' : 'O que mudar neste app?',
            hintText: 'Ex.: um app de receitas com uma tela de lista e outra de detalhes…',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final i in _ideas) ActionChip(label: Text(i, style: const TextStyle(fontSize: 12)), onPressed: () => _desc.text = i),
          ActionChip(
            key: const ValueKey('openIdeas'),
            avatar: const Icon(Icons.lightbulb_outline, size: 16),
            label: const Text('Ideias por nicho…', style: TextStyle(fontSize: 12)),
            onPressed: _busy
                ? null
                : () async {
                    final p = await Navigator.push<AppProject>(context, MaterialPageRoute(builder: (_) => const AppIdeasPage()));
                    if (p != null && context.mounted) Navigator.pop(context, p);
                  },
          ),
        ]),
        SwitchListTile(
          key: const ValueKey('createMaterials'),
          contentPadding: EdgeInsets.zero,
          value: _materials,
          onChanged: _busy
              ? null
              : (v) {
                  setState(() => _materials = v);
                  Storage.instance.setSetting('aiMaterials', v ? true : null);
                },
          title: const Text('Sugestões de arquivos da IA'),
          subtitle: const Text('A IA procura em Download, Documentos, .swb e .zip telas, blocos e recursos que servem, diz por que usar e você confirma cada um.'),
        ),
        const SizedBox(height: 4),
        const Text('Tipo de projeto', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SegmentedButton<AppTarget>(
          key: const ValueKey('createTarget'),
          segments: [for (final t in AppTarget.values) ButtonSegment(value: t, label: Text(t.label, style: const TextStyle(fontSize: 12)))],
          selected: {_target},
          onSelectionChanged: _busy
              ? null
              : (v) {
                  setState(() => _target = v.first);
                  Storage.instance.setSetting('aiTarget', v.first == AppTarget.apk ? null : v.first.name);
                },
        ),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(_target.help, style: const TextStyle(fontSize: 12))),
        SwitchListTile(
          key: const ValueKey('createMaterial3'),
          contentPadding: EdgeInsets.zero,
          value: _material3,
          onChanged: _busy
              ? null
              : (v) {
                  setState(() => _material3 = v);
                  Storage.instance.setSetting('aiMaterial3', v ? true : null);
                },
          title: const Text('Material 3'),
          subtitle: const Text('Tema Material 3 (AppCompat ligado), igual ao do Sketchware Pro.'),
        ),
        if (_status != null) Text(_status!, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('createOrChange'),
          onPressed: _busy ? null : (d == null ? _create : () => _change(d, _newRequest)),
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.auto_awesome),
          label: Text(_busy ? 'A IA está criando…' : (d == null ? 'Criar' : 'Mudar este app (mantém o resto)')),
        ),
        if (d != null && !_busy)
          TextButton(key: const ValueKey('createAgain'), onPressed: _create, child: const Text('Criar outro app do zero')),
        if (_asking)
          Row(children: [
            Expanded(
              child: StreamBuilder<int>(
                stream: _clock,
                builder: (_, n) => Text(
                  'Esperando a IA há ${(n.data ?? -1) + 1} s. Um app completo pode levar alguns minutos.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            TextButton(onPressed: () => _fixing == null ? AiService.instance.cancel() : _fixing!.cancel(), child: const Text('Cancelar')),
          ]),
        if (_spent != null && !_busy) Text('Gasto: ${_spent!.label}', style: Theme.of(context).textTheme.bodySmall),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (d != null) ...[
          const Divider(height: 32),
          Text(d.name, style: Theme.of(context).textTheme.titleLarge),
          if (_summary.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_summary)),
          if (_notes.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('${_notes.length} ajuste(s) feitos para o app ficar completo', style: const TextStyle(fontSize: 13)),
              children: [for (final n in _notes) ListTile(dense: true, leading: const Icon(Icons.check, size: 16), title: Text(n))],
            ),
          Card(
            key: const ValueKey('createCheck'),
            color: (_check.isEmpty ? Colors.green : Colors.orange).withValues(alpha: 0.12),
            child: ExpansionTile(
              leading: Icon(_check.isEmpty ? Icons.verified_outlined : Icons.report_outlined),
              title: Text(
                _check.isEmpty
                    ? 'Diagnóstico: nenhum erro${d.target == AppTarget.sketchware ? ' (pronto para exportar ao Sketchware Pro)' : ' (pronto para gerar o APK)'}'
                    : 'Diagnóstico: ${_check.length} ponto(s) para arrumar',
                style: const TextStyle(fontSize: 13),
              ),
              subtitle: Text(
                '${d.target.label}${d.material3 ? ' · Material 3' : ''} · ${CodeGen.permissionsOf(d).length} permissão(ões) · '
                '${d.customViews.length} Custom View(s) · ${d.javaFiles.length} classe(s) Java',
                style: const TextStyle(fontSize: 12),
              ),
              children: [for (final n in _check) ListTile(dense: true, leading: const Icon(Icons.error_outline, size: 16), title: Text(n))],
            ),
          ),
          for (final k in ApiApps.keysOf(d)) ApiKeyField(key: ValueKey('apiKey:${d.id}:${k.name}'), slot: k),
          const SizedBox(height: 8),
          Text('${d.screens.length} tela(s) · ${_blockCount(d)} bloco(s) de lógica · revise antes de salvar', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          if (d.screens.length > 1)
            SegmentedButton<int>(
              segments: [
                for (var i = 0; i < d.screens.length; i++)
                  ButtonSegment(value: i, label: Text(d.screens[i].title.isEmpty ? d.screens[i].name : d.screens[i].title)),
              ],
              selected: {_page},
              onSelectionChanged: (s) => setState(() => _page = s.first),
            ),
          const SizedBox(height: 12),
          Center(
            child: SizedBox(width: 260, child: PhonePreview(project: d, screen: d.screens[_page.clamp(0, d.screens.length - 1)])),
          ),
          if (_suggested.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('A IA sugere usar estes arquivos (${_suggested.length})', style: Theme.of(context).textTheme.titleSmall),
            const Text('Marque os que você quer. Os que não marcar ficam de fora.', style: TextStyle(fontSize: 12)),
            for (final sg in _suggested)
              CheckboxListTile(
                key: ValueKey('mat:${sg.material.ref}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _chosen.contains(sg),
                onChanged: (v) => setState(() => v == true ? _chosen.add(sg) : _chosen.remove(sg)),
                title: Text(sg.material.label, style: const TextStyle(fontSize: 13)),
                subtitle: Text('${sg.why.isEmpty ? 'Combina com o pedido.' : sg.why}\nEntra como: ${sg.as}', style: const TextStyle(fontSize: 12)),
                isThreeLine: true,
              ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
              await _bringChosen(d);
              await Storage.instance.save(d);
              if (context.mounted) Navigator.pop(context, d);
            },
            icon: const Icon(Icons.check),
            label: const Text('Usar este app e editar'),
          ),
          const SizedBox(height: 8),
          // continuar conversando com a IA sobre este mesmo app (ela faz o diagnóstico antes de cada mudança)
          OutlinedButton.icon(
            key: const ValueKey('talkToAi'),
            onPressed: () => _change(d, ''),
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Pedir mais mudanças à IA'),
          ),
        ],
      ]),
    );
  }
}

/// Campo para o criador colar a chave da API que o app usa (fica só no projeto).
class ApiKeyField extends StatelessWidget {
  const ApiKeyField({super.key, required this.slot});
  final ApiKeySlot slot;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextFormField(
            initialValue: slot.value,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (v) => slot.value = v,
            decoration: InputDecoration(
              labelText: 'Chave da API ${slot.name}',
              helperText: 'Sem ela a busca não funciona. Fica guardada dentro do app e não vai para a IA.',
              helperMaxLines: 2,
            ),
          ),
          if (slot.site.isNotEmpty)
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(slot.site), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Pegar a chave grátis'),
            ),
        ]),
      );
}
