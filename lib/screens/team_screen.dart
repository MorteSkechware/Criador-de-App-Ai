import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/apk_builder.dart';
import '../services/github_service.dart';

/// "Equipe e novidades": colaboradores, commits (changelog) e builds do repositório no GitHub.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key, this.service, this.installer, this.downloadDir, this.initialTab = 0});

  /// Aba que abre primeiro (0 Equipe, 1 Changelog, 2 Builds).
  final int initialTab;
  final GithubService? service;

  /// Abre o instalador do Android com o APK baixado (troca nos testes).
  final Future<String?> Function(File apk)? installer;

  /// Pasta onde o APK é baixado (padrão: cache do app, que o instalador consegue ler).
  final Future<Directory> Function()? downloadDir;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  late final GithubService _gh = widget.service ?? GithubService();
  GhResult<GhContributor>? _team;
  GhResult<GhCommit>? _commits;
  GhResult<GhBuild>? _builds;
  GhRelease? _release;
  double? _progress; // baixando a atualização (null = tamanho desconhecido)
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Um pedido de cada vez, do menor para o maior: antes os quatro iam juntos e, na internet lenta do celular,
  /// disputavam a banda e até a Equipe (2 KB) passava do tempo, por causa das Builds (400 KB).
  Future<void> _load({bool force = false}) async {
    final team = await _gh.contributors(force: force);
    if (!mounted) return;
    setState(() => _team = team);
    final rel = await _gh.latestApk(force: force);
    if (!mounted) return;
    setState(() => _release = rel);
    final commits = await _gh.commits(force: force);
    if (!mounted) return;
    setState(() => _commits = commits);
    final builds = await _gh.builds(force: force);
    if (!mounted) return;
    setState(() => _builds = builds);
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
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Equipe e novidades'),
          actions: [
            IconButton(
              tooltip: 'Abrir no GitHub',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => _open('https://github.com/$githubRepo'),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.groups_outlined), text: 'Equipe'),
              Tab(icon: Icon(Icons.history), text: 'Changelog'),
              Tab(icon: Icon(Icons.android), text: 'Builds'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _tab(_team, _teamTile, 'Nenhum colaborador ainda.', header: _credits()),
            _tab(_commits, _commitTile, 'Nenhum commit ainda.'),
            _tab(_builds, _buildTile, 'Nenhum build ainda.'),
          ],
        ),
      ),
    );
  }

  Widget _tab<T>(GhResult<T>? r, Widget Function(T) tile, String empty, {Widget? header}) {
    if (r == null) {
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [?header, const Center(child: CircularProgressIndicator())],
      );
    }
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          ?header,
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
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(empty)),
            ),
          for (final x in r.data) tile(x),
          if (r.data.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Puxe para baixo para atualizar · dados de github.com/$githubRepo',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  /// Créditos ao Sketchware Pro: o visual e a organização do Criador seguem o código dele (GPL v3.0).
  Widget _credits() {
    final cs = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('creditsSketchwarePro'),
      elevation: 0,
      color: cs.secondaryContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.favorite_outline, color: cs.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Créditos: Sketchware Pro',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: cs.onSecondaryContainer, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'O visual, as abas View / Evento / Componente, os blocos, as cores e a organização das telas do Criador '
              'seguem o Sketchware Pro, que é código aberto (GNU GPL v3.0). Obrigado à equipe e a todos os colaboradores do '
              'Sketchware Pro (Hilal Saif, Agus/JCoderz, Hey! Studios, Alucard, Bobur, JBK, Khaled, Pranav, Remaker, Tyron e muitos outros) '
              'e ao Sketchware original, da Besome.',
              style: TextStyle(color: cs.onSecondaryContainer),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _open('https://github.com/Sketchware-Pro/Sketchware-Pro'),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('github.com/Sketchware-Pro'),
              ),
            ),
          ],
        ),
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
              child: Image.network(
                '$url${url.contains('?') ? '&' : '?'}s=${(r * 4).round()}',
                width: r * 2,
                height: r * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => letter,
              ),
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
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c.body.isNotEmpty) Text(c.body, maxLines: 3, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text('${c.author} · ${_date(c.date)} · ${c.short}', style: TextStyle(fontSize: 12, color: cs.primary)),
          ],
        ),
        isThreeLine: c.body.isNotEmpty,
        onTap: () => _open(c.url),
      ),
    );
  }

  /// Baixa o APK da release "ultima-versao" e abre o instalador do Android, sem sair do app.
  Future<void> _update() async {
    final rel = _release;
    if (rel == null || _downloading) return;
    final msg = ScaffoldMessenger.of(context);
    setState(() {
      _downloading = true;
      _progress = 0;
    });
    try {
      final dir = await (widget.downloadDir ?? getTemporaryDirectory)();
      final apk = await _gh.download(
        rel.apkUrl,
        File('${dir.path}/atualizacao/CriadorDeAppsIA.apk'),
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      final r = await (widget.installer ?? ApkBuilder.instance.install)(apk);
      if (r == 'permission') {
        msg.showSnackBar(
          const SnackBar(content: Text('Permita "instalar apps desconhecidos" para o Criador e toque em Atualizar de novo.')),
        );
      }
    } catch (e) {
      msg.showSnackBar(SnackBar(content: Text('Não deu para baixar a atualização: $e')));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Widget _buildTile(GhBuild b) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color, label) = b.running
        ? (Icons.autorenew, Colors.orange, 'Rodando')
        : b.ok
        ? (Icons.check_circle, Colors.green, 'Sucesso')
        : b.conclusion == 'cancelled'
        ? (Icons.cancel_outlined, Colors.grey, 'Cancelado')
        : (Icons.error, Colors.red, 'Falhou');
    final rel = _release;
    final installable = b.ok && rel != null && rel.isFrom(b);
    Widget line(IconData i, String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(i, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(t)),
        ],
      ),
    );
    final d = b.duration;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey('build-${b.id}'),
        leading: Icon(icon, color: color, size: 32),
        title: Text(b.title.isEmpty ? b.name : b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text('#${b.number} · $label · ${_date(b.date)} · ${b.short}${installable ? ' · APK disponível' : ''}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (b.message.isNotEmpty) line(Icons.notes, b.message),
          line(
            Icons.commit,
            'Commit ${b.short}${b.author.isEmpty ? '' : ' de ${b.author}'}${b.branch.isEmpty ? '' : ' no ramo ${b.branch}'}',
          ),
          line(
            Icons.schedule,
            d == null ? 'Começou ${_date(b.date)}' : 'Levou ${d.inMinutes} min ${d.inSeconds % 60} s (terminou ${_date(b.updated)})',
          ),
          if (installable) ...[
            line(Icons.android, 'APK assinado: ${(rel.size / 1048576).toStringAsFixed(1)} MB'),
            if (_downloading) ...[LinearProgressIndicator(value: _progress), const SizedBox(height: 8)],
            FilledButton.icon(
              key: const ValueKey('updateApk'),
              onPressed: _downloading ? null : _update,
              icon: const Icon(Icons.system_update),
              label: Text(
                _downloading ? 'Baixando… ${_progress == null ? '' : '${(_progress! * 100).round()}%'}' : 'Baixar e instalar esta versão',
              ),
            ),
          ] else if (b.ok)
            line(Icons.info_outline, 'Só a versão mais nova do main fica disponível para instalar pelo app.'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: () => _open(b.url), icon: const Icon(Icons.open_in_new), label: const Text('Ver no GitHub')),
          ),
        ],
      ),
    );
  }

  static String _date(DateTime? d) {
    if (d == null) return '?';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}
