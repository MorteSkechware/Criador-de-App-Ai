import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/github_service.dart';

/// "Equipe e novidades": colaboradores, commits (changelog) e builds do repositório no GitHub.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key, this.service});
  final GithubService? service;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  late final GithubService _gh = widget.service ?? GithubService();
  GhResult<GhContributor>? _team;
  GhResult<GhCommit>? _commits;
  GhResult<GhBuild>? _builds;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final r = await Future.wait([_gh.contributors(force: force), _gh.commits(force: force), _gh.builds(force: force)]);
    if (!mounted) return;
    setState(() {
      _team = r[0] as GhResult<GhContributor>;
      _commits = r[1] as GhResult<GhCommit>;
      _builds = r[2] as GhResult<GhBuild>;
    });
  }

  Future<void> _open(String url) async {
    if (url.isEmpty) return;
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (ok || !mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não deu para abrir o navegador. Link copiado.')));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Equipe e novidades'),
          actions: [
            IconButton(tooltip: 'Abrir no GitHub', icon: const Icon(Icons.open_in_new), onPressed: () => _open('https://github.com/$githubRepo')),
          ],
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.groups_outlined), text: 'Equipe'),
            Tab(icon: Icon(Icons.history), text: 'Changelog'),
            Tab(icon: Icon(Icons.android), text: 'Builds'),
          ]),
        ),
        body: TabBarView(children: [
          _tab(_team, _teamTile, 'Nenhum colaborador ainda.'),
          _tab(_commits, _commitTile, 'Nenhum commit ainda.'),
          _tab(_builds, _buildTile, 'Nenhum build ainda.'),
        ]),
      ),
    );
  }

  Widget _tab<T>(GhResult<T>? r, Widget Function(T) tile, String empty) {
    if (r == null) return const Center(child: CircularProgressIndicator());
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          if (r.error != null)
            Card(
              color: cs.errorContainer,
              child: ListTile(
                leading: Icon(Icons.cloud_off, color: cs.onErrorContainer),
                title: Text(r.error!, style: TextStyle(color: cs.onErrorContainer)),
                subtitle: r.fromCache
                    ? Text('Mostrando o que foi salvo em ${_date(r.savedAt)}.', style: TextStyle(color: cs.onErrorContainer))
                    : null,
                trailing: IconButton(
                  tooltip: 'Tentar de novo',
                  icon: Icon(Icons.refresh, color: cs.onErrorContainer),
                  onPressed: () {
                    setState(() => _team = _commits = _builds = null);
                    _load(force: true);
                  },
                ),
              ),
            ),
          if (r.data.isEmpty && r.error == null)
            Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(empty))),
          for (final x in r.data) tile(x),
          if (r.data.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Puxe para baixo para atualizar · dados de github.com/$githubRepo',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }

  Widget _avatar(String url, String name, {double r = 20}) {
    final cs = Theme.of(context).colorScheme;
    final letter = Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(color: cs.onPrimaryContainer));
    return CircleAvatar(
      radius: r,
      backgroundColor: cs.primaryContainer,
      child: url.isEmpty
          ? letter
          : ClipOval(
              child: Image.network('$url${url.contains('?') ? '&' : '?'}s=${(r * 4).round()}',
                  width: r * 2, height: r * 2, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter),
            ),
    );
  }

  Widget _teamTile(GhContributor c) => Card(
        child: ListTile(
          leading: _avatar(c.avatar, c.login),
          title: Text(c.login),
          subtitle: Text(c.bot ? 'Bot' : '${c.contributions} contribuição(ões)'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(c.url),
        ),
      );

  Widget _commitTile(GhCommit c) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        leading: _avatar(c.avatar, c.author, r: 18),
        title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (c.body.isNotEmpty) Text(c.body, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text('${c.author} · ${_date(c.date)} · ${c.short}', style: TextStyle(fontSize: 12, color: cs.primary)),
        ]),
        isThreeLine: c.body.isNotEmpty,
        onTap: () => _open(c.url),
      ),
    );
  }

  Widget _buildTile(GhBuild b) {
    final (icon, color, label) = b.running
        ? (Icons.autorenew, Colors.orange, 'Rodando')
        : b.ok
            ? (Icons.check_circle, Colors.green, 'Sucesso')
            : b.conclusion == 'cancelled'
                ? (Icons.cancel_outlined, Colors.grey, 'Cancelado')
                : (Icons.error, Colors.red, 'Falhou');
    return Card(
      child: ListTile(
        leading: Icon(icon, color: color, size: 32),
        title: Text(b.title.isEmpty ? b.name : b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text('#${b.number} · $label · ${_date(b.date)} · ${b.short}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(b.url),
      ),
    );
  }

  static String _date(DateTime? d) {
    if (d == null) return '?';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}
