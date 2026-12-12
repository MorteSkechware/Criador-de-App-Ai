import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/ai_service.dart';
import '../services/sample_images.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/phone_preview.dart';
import 'ai_settings_screen.dart';

/// Descreve o app → a IA monta → você revisa → salva.
class AiCreateScreen extends StatefulWidget {
  const AiCreateScreen({super.key});

  @override
  State<AiCreateScreen> createState() => _AiCreateScreenState();
}

class _AiCreateScreenState extends State<AiCreateScreen> {
  final _desc = TextEditingController();
  bool _busy = false;
  String? _error;
  AppProject? _draft;
  String _summary = '';
  List<String> _notes = const [];

  static int _blockCount(AppProject p) =>
      p.screens.fold(0, (n, s) => n + CodeGen.actionsOf(s).where((a) => a.type == ActionType.block).length);
  int _page = 0;

  static const _ideas = [
    'Lista de compras com itens salvos e botão para limpar tudo',
    'Calculadora de IMC com peso e altura e resultado explicado',
    'Agenda de contatos simples com duas telas',
    'Contador de copos de água por dia com vibração',
  ];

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
    });
    try {
      final r = await AiService.instance.run(AiTask.createApp, _desc.text);
      final notes = <String>[];
      final draft = AiService.projectFrom(r, notes: notes);
      setState(() {
        _draft = draft;
        _summary = '${r['summary'] ?? ''}';
        _notes = notes;
        _page = 0;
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
      if (mounted) setState(() => _busy = false);
    }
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
          decoration: const InputDecoration(
            labelText: 'Descreva o app',
            hintText: 'Ex.: um app de receitas com uma tela de lista e outra de detalhes…',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final i in _ideas) ActionChip(label: Text(i, style: const TextStyle(fontSize: 12)), onPressed: () => _desc.text = i),
        ]),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.auto_awesome),
          label: Text(_busy ? 'A IA está criando…' : (d == null ? 'Criar' : 'Criar de novo')),
        ),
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
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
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
            onPressed: () async {
              await Storage.instance.save(d);
              if (!context.mounted) return;
              await openAiAssistant(context, d);
              if (mounted) setState(() {});
            },
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Pedir mais mudanças à IA'),
          ),
        ],
      ]),
    );
  }
}
