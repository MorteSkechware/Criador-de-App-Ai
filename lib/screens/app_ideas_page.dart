import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/ai_service.dart';
import '../services/app_ideas.dart';
import '../services/storage.dart';
import '../widgets/phone_preview.dart';
import 'ai_create_screen.dart';

/// Ideias de app por nicho: a IA (ou o aparelho, sem internet) monta a ideia com público,
/// como ganhar dinheiro e telas; você escolhe a paleta (claro/escuro), vê as telas e cria o projeto.
/// Devolve o projeto criado (Navigator.pop) para quem abriu.
class AppIdeasPage extends StatefulWidget {
  const AppIdeasPage({super.key});

  @override
  State<AppIdeasPage> createState() => _AppIdeasPageState();
}

class _AppIdeasPageState extends State<AppIdeasPage> {
  final _ask = TextEditingController();
  final _ideaKey = GlobalKey();
  String _category = '';
  AppNiche? _niche;
  AppIdea? _idea;
  AppProject? _preview;
  int _page = 0;
  bool _busy = false;
  String? _error;
  List<AppIdea> _saved = AppIdeas.decodeSaved(Storage.instance.settings['appIdeasSaved']);

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  List<String> get _categories => {for (final n in appNiches) n.category}.toList();

  void _show(AppIdea idea) {
    setState(() {
      _idea = idea;
      _preview = AppIdeas.buildProject(idea);
      _page = 0;
      _error = null;
    });
    // a ideia sai embaixo da lista de nichos: leva a tela até ela
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _ideaKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  Future<void> _generate({required bool ai}) async {
    final text = _ask.text.trim();
    final niche = _niche;
    final ask = [
      if (niche != null) 'Nicho: ${niche.name} (${niche.description} Público: ${niche.audience}.)',
      if (text.isNotEmpty) text,
    ].join('\n');
    if (!ai) {
      _show(AppIdeas.offline(text.isEmpty ? (niche?.description ?? '') : text, niche: niche));
      return;
    }
    if (!AiService.instance.isReady) {
      setState(() => _error = 'Configure a IA primeiro (Configurações > IA) ou use "Sem internet".');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await AiService.instance.run(AiTask.appIdea, ask.isEmpty ? 'Uma ideia de app útil e simples.' : ask);
      if (mounted) _show(AppIdea.fromJson(r));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(AppIdea idea) async {
    final list = [idea, ..._saved.where((x) => x.name != idea.name)].take(AppIdeas.maxSaved).toList();
    await Storage.instance.setSetting('appIdeasSaved', AppIdeas.encodeSaved(list));
    if (!mounted) return;
    setState(() => _saved = list);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ideia "${idea.name}" salva.')));
  }

  Future<void> _remove(AppIdea idea) async {
    final list = _saved.where((x) => x != idea).toList();
    await Storage.instance.setSetting('appIdeasSaved', list.isEmpty ? null : AppIdeas.encodeSaved(list));
    if (mounted) setState(() => _saved = list);
  }

  void _setPalette({String? id, bool? dark, bool? follow}) {
    final i = _idea;
    if (i == null) return;
    if (id != null) i.paletteId = id;
    if (dark != null) i.darkTheme = dark;
    if (follow != null) i.followSystem = follow;
    i.palette.applyTo(_preview!, darkTheme: i.darkTheme, followSystem: i.followSystem);
    setState(() {});
  }

  Future<void> _createProject(AppIdea idea) async {
    final p = AppIdeas.buildProject(idea);
    await Storage.instance.save(p);
    if (mounted) Navigator.pop(context, p);
  }

  Future<void> _sendToAi(AppIdea idea) async {
    final p = await Navigator.push<AppProject>(
      context,
      MaterialPageRoute(builder: (_) => AiCreateScreen(initialText: idea.toPrompt())),
    );
    if (p != null && mounted) Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    final niches = appNiches.where((n) => _category.isEmpty || n.category == _category).toList();
    final idea = _idea;
    return Scaffold(
      appBar: AppBar(title: const Text('Ideias de app')),
      body: Column(children: [
        Expanded(child: _list(niches, idea)),
        _generateBar(),
      ]),
    );
  }

  /// Fica sempre à vista: escolher o nicho lá em cima e gerar não pede rolar até o fim da lista.
  Widget _generateBar() {
    final cs = Theme.of(context).colorScheme;
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_error!, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.error)),
              ),
            if (_niche != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Nicho: ${_niche!.name}', key: const ValueKey('ideaNiche'), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('ideaAi'),
                  onPressed: _busy ? null : () => _generate(ai: true),
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome),
                  label: Text(_busy ? 'Pensando…' : 'Gerar com IA'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('ideaOffline'),
                onPressed: _busy ? null : () => _generate(ai: false),
                child: const Text('Sem internet'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  // Column (e não ListView): a ideia precisa existir fora da tela para dar para rolar até ela.
  Widget _list(List<AppNiche> niches, AppIdea? idea) => SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Escolha um nicho (ou escreva sua ideia) e gere uma ideia com público, telas e cores. '
            'Depois crie o projeto com as telas prontas ou mande para a IA montar o app inteiro.'),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('ideaAsk'),
          controller: _ask,
          minLines: 1,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Sua ideia (opcional)', hintText: 'Ex.: controle de vacinas do meu cachorro com lembretes'),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(label: const Text('Todos'), selected: _category.isEmpty, onSelected: (_) => setState(() => _category = '')),
          for (final c in _categories)
            ChoiceChip(label: Text(c), selected: _category == c, onSelected: (_) => setState(() => _category = c)),
        ]),
        const SizedBox(height: 8),
        for (final n in niches)
          Card(
            key: ValueKey('niche:${n.id}'),
            color: _niche == n ? Theme.of(context).colorScheme.primaryContainer : null,
            child: ListTile(
              leading: CircleAvatar(backgroundColor: Color(AppPalette.byId(n.paletteId).light), radius: 10),
              title: Text(n.name),
              subtitle: Text('${n.description}\nPúblico: ${n.audience}', style: const TextStyle(fontSize: 12)),
              isThreeLine: true,
              onTap: () => setState(() => _niche = _niche == n ? null : n),
            ),
          ),
        if (idea != null) ..._ideaView(idea),
        if (_saved.isNotEmpty) ...[
          const Divider(height: 32),
          Text('Ideias salvas (${_saved.length})', style: Theme.of(context).textTheme.titleSmall),
          for (final s in _saved)
            ListTile(
              key: ValueKey('saved:${s.name}'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.name),
              subtitle: Text(s.tagline.isEmpty ? s.niche : s.tagline, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _show(s),
              trailing: IconButton(tooltip: 'Apagar', icon: const Icon(Icons.delete_outline), onPressed: () => _remove(s)),
            ),
        ],
      ]));

  List<Widget> _ideaView(AppIdea idea) {
    final p = _preview!;
    final tt = Theme.of(context).textTheme;
    Widget row(String t, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(TextSpan(children: [TextSpan(text: '$t: ', style: const TextStyle(fontWeight: FontWeight.w600)), TextSpan(text: v)])),
          );
    return [
      Divider(key: _ideaKey, height: 32),
      Text(idea.name, key: const ValueKey('ideaName'), style: tt.titleLarge),
      if (idea.tagline.isNotEmpty) Text(idea.tagline, style: tt.bodyMedium),
      if (idea.offline)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Feita no aparelho, sem IA. Para uma ideia mais rica, use "Gerar com IA".', style: TextStyle(fontSize: 12)),
        ),
      row('Nicho', idea.niche),
      row('Descrição', idea.description),
      row('Público', idea.audience),
      row('Visual', idea.style),
      row('Como ganha dinheiro', [idea.monetization, idea.monetizationDetail].where((x) => x.isNotEmpty).join('. ')),
      if (idea.features.isNotEmpty) ...[
        const SizedBox(height: 8),
        const Text('Funções', style: TextStyle(fontWeight: FontWeight.w600)),
        for (final f in idea.features) Text('• $f'),
      ],
      const SizedBox(height: 12),
      const Text('Cores', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final pal in appPalettes)
          ChoiceChip(
            key: ValueKey('pal:${pal.id}'),
            avatar: CircleAvatar(backgroundColor: Color(pal.colorFor(idea.darkTheme))),
            label: Text(pal.name),
            selected: idea.paletteId == pal.id,
            onSelected: (_) => _setPalette(id: pal.id),
          ),
      ]),
      SwitchListTile(
        key: const ValueKey('ideaDark'),
        contentPadding: EdgeInsets.zero,
        value: idea.darkTheme,
        onChanged: (v) => _setPalette(dark: v),
        title: Text(idea.followSystem ? 'Ver a prévia no escuro' : 'Tema escuro'),
      ),
      SwitchListTile(
        key: const ValueKey('ideaFollow'),
        contentPadding: EdgeInsets.zero,
        value: idea.followSystem,
        onChanged: (v) => _setPalette(follow: v),
        title: const Text('Seguir o tema do celular'),
        subtitle: const Text('O app fica claro ou escuro junto com o celular (cor clara de dia, cor escura da paleta à noite).'),
      ),
      Text('${p.screens.length} tela(s)', style: tt.bodySmall),
      const SizedBox(height: 6),
      if (p.screens.length > 1)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<int>(
            segments: [
              for (var i = 0; i < p.screens.length; i++)
                ButtonSegment(value: i, label: Text('${p.screens[i].title} · ${idea.screens.length > i ? idea.screens[i].kind.label : ''}')),
            ],
            selected: {_page.clamp(0, p.screens.length - 1)},
            onSelectionChanged: (s) => setState(() => _page = s.first),
          ),
        ),
      const SizedBox(height: 12),
      Center(child: SizedBox(width: 260, child: PhonePreview(project: p, screen: p.screens[_page.clamp(0, p.screens.length - 1)]))),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const ValueKey('ideaCreate'),
        onPressed: () => _createProject(idea),
        icon: const Icon(Icons.check),
        label: const Text('Criar projeto com estas telas'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const ValueKey('ideaToAi'),
        onPressed: () => _sendToAi(idea),
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Mandar para "Criar app com IA" (app inteiro com blocos)'),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('ideaSave'),
            onPressed: () => _save(idea),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Salvar ideia'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: idea.toText()));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ideia copiada.')));
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copiar'),
          ),
        ),
      ]),
    ];
  }
}
