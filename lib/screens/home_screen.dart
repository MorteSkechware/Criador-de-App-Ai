import 'team_screen.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/github_service.dart' show githubRepo;

import '../models/app_project.dart';
import '../models/templates.dart';
import '../services/apk_builder.dart';
import '../services/storage.dart';
import 'ai_create_screen.dart';
import 'app_ideas_page.dart';
import 'ai_settings_screen.dart';
import 'apk_workbench_page.dart';
import 'package_splitter_page.dart';
import 'api_lab_page.dart';
import 'build_screen.dart';
import 'project_screen.dart';
import 'screen_editor.dart';
import 'signing_screen.dart';
import 'sketchware_screen.dart';
import '../widgets/ai_assistant.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<AppProject>? _projects;

  @override
  void initState() {
    super.initState();
    Storage.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Storage.instance.revision.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await Storage.instance.list();
    if (mounted) setState(() => _projects = l);
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Como no Sketchware Pro: tocar no projeto abre direto o editor (View / Evento / Componente) na main.xml.
  Future<void> _open(AppProject p) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          p.screens.isEmpty ? ProjectScreen(project: p) : ScreenEditor(project: p, screen: p.screen('main') ?? p.screens.first, root: true),
    ),
  );

  Future<void> _newApp() async {
    final r = await showModalBottomSheet<AppProject>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _NewAppSheet(),
    );
    if (r == null) return;
    await Storage.instance.save(r);
    if (mounted) await _open(r);
  }

  Future<void> _import() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any);
      final path = res?.files.single.path;
      if (path == null) return;
      if (RegExp(r'\.(swb|backup)$').hasMatch(path.toLowerCase())) {
        _sketchware();
        _msg('Para .swb ou .backup, use "Escolher um arquivo .swb" nesta tela.');
        return;
      }
      final p = await Storage.instance.importFile(path);
      _msg('Importado: ${p.name}');
    } catch (e) {
      _msg('Não foi possível importar: arquivo inválido.');
    }
  }

  /// Faixa "Prime" do topo: nome do app e os atalhos principais.
  Widget _primeBanner(ColorScheme cs) => Container(
        key: const ValueKey('primeBanner'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(colors: [cs.primary, Color.lerp(cs.primary, cs.tertiary, 0.7)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.workspace_premium, color: cs.onPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Criador de Apps IA Prime',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 4),
            Text('Apps Android nativos com blocos, telas e IA, direto no celular.',
                style: TextStyle(color: cs.onPrimary.withValues(alpha: 0.9), fontSize: 13)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(onPressed: _aiCreate, icon: const Icon(Icons.auto_awesome, size: 18), label: const Text('Criar com IA')),
              FilledButton.tonalIcon(onPressed: _sketchware, icon: const Icon(Icons.download, size: 18), label: const Text('Importar .swb')),
            ]),
          ],
        ),
      );

  Future<void> _sketchware() async {
    final p = await Navigator.push<AppProject>(context, MaterialPageRoute(builder: (_) => const SketchwareScreen()));
    if (p != null && mounted) await _open(p);
  }

  Future<void> _menu(AppProject p, String v) async {
    switch (v) {
      case 'dup':
        await Storage.instance.save(p.duplicate());
      case 'share':
        final f = await Storage.instance.exportFile(p);
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'Projeto ${p.name} (Criador de Apps IA Prime)'));
      case 'del':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Excluir "${p.name}"?'),
            content: const Text('O projeto será apagado deste aparelho. Exporte antes se quiser um backup.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
            ],
          ),
        );
        if (ok == true) await Storage.instance.delete(p.id);
    }
  }

  Future<void> _about() async {
    Map<String, dynamic> key = const {};
    try {
      key = await ApkBuilder.instance.keyInfo();
    } catch (_) {}
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Criador de Apps IA Prime'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Crie apps Android nativos com telas, componentes e ações, com ajuda da IA, '
                'e gere o APK direto no celular.\n\n'
                'Os apps que você cria são seus. Guardar e fazer backup dos projetos é com você '
                '(use "Exportar/compartilhar").',
              ),
              const SizedBox(height: 12),
              const Text('Assinatura dos APKs', style: TextStyle(fontWeight: FontWeight.bold)),
              Text(
                key['sha256'] == null
                    ? 'Uma chave própria deste aparelho é criada no primeiro APK. '
                          'Ela fica só aqui; se você desinstalar o Criador, apps já instalados precisarão ser desinstalados para atualizar.'
                    : 'Chave própria deste aparelho (SHA-256 do certificado):\n${key['sha256']}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Text('Créditos', style: TextStyle(fontWeight: FontWeight.bold)),
              const Text(
                'Visual, abas View / Evento / Componente, blocos e cores baseados no Sketchware Pro '
                '(GPL v3.0, github.com/Sketchware-Pro/Sketchware-Pro). Obrigado à equipe e aos colaboradores do Sketchware Pro '
                'e ao Sketchware original, da Besome.',
              ),
              const SizedBox(height: 12),
              const Text('Componentes de terceiros', style: TextStyle(fontWeight: FontWeight.bold)),
              const Text(
                'Compilador Java ECJ (Eclipse, EPL-2.0) · D8/R8 e apksig (Android, Apache-2.0) · '
                'aapt2 e android.jar (AOSP, Apache-2.0).',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => showLicensePage(
              context: ctx,
              applicationName: 'Criador de Apps IA Prime',
              applicationLegalese:
                  '© 2026 Daniel (MorteSkechware). Licença GNU GPL v3.0.\nOs apps que você cria pertencem a você.\n'
                  'Visual, abas, blocos, cores e organização das telas baseados no Sketchware Pro (GPL v3.0, github.com/Sketchware-Pro/Sketchware-Pro), da equipe e colaboradores do Sketchware Pro e do Sketchware original (Besome).',
            ),
            child: const Text('Licenças'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  final _scaffold = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  bool _az = false; // false = mais recentes primeiro

  Future<void> _aiCreate() async {
    final p = await Navigator.push<AppProject>(context, MaterialPageRoute(builder: (_) => const AiCreateScreen()));
    if (p != null && mounted) await _open(p);
  }

  Future<void> _ideas() async {
    final p = await Navigator.push<AppProject>(context, MaterialPageRoute(builder: (_) => const AppIdeasPage()));
    if (p != null && mounted) await _open(p);
  }

  Future<void> _assistant(AppProject p) async {
    final r = await openAiAssistant(context, p);
    if (r == AiAssistantResult.appliedAndTest && mounted) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p, autoStart: true)));
    }
    _load();
  }

  /// Folha de opções do projeto (como "Project Settings" do Sketchware Pro).
  Future<void> _options(AppProject p) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        Widget item(String value, IconData icon, String title, {Color? color}) => ListTile(
          leading: Icon(icon, color: color),
          title: Text(title, style: TextStyle(color: color)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.pop(ctx, value),
        );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('Configurações do projeto', style: Theme.of(ctx).textTheme.titleLarge),
                ),
                item('open', Icons.tune, 'Abrir e editar o projeto'),
                item('build', Icons.android, 'Gerar APK'),
                item('ai', Icons.auto_fix_high, 'Assistente IA (arrumar, ajustar, testar)'),
                item('share', Icons.history, 'Backup do projeto (.json)'),
                item('dup', Icons.copy, 'Duplicar projeto'),
                item('del', Icons.delete_outline, 'Excluir projeto', color: Theme.of(ctx).colorScheme.error),
              ],
            ),
          ),
        );
      },
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'open':
        await _open(p);
      case 'build':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p)));
      case 'ai':
        await _assistant(p);
      default:
        await _menu(p, v);
    }
  }

  /// Menu ☰ igual ao MainDrawer do Sketchware Pro (NavigationView do Material 3). A equipe fica num item só
  /// ("Sobre a equipe" abre Equipe, Changelog e Builds em abas).
  Widget _drawer() {
    final cs = Theme.of(context).colorScheme;
    final actions = <VoidCallback>[
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeamScreen())),
      _about,
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SigningScreen())),
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
      _aiCreate,
      _ideas,
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen())),
      _sketchware,
      _import,
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ApkWorkbenchPage())),
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PackageSplitterPage())),
      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ApiLabPage())),
      () => launchUrl(Uri.parse('https://github.com/$githubRepo'), mode: LaunchMode.externalApplication),
    ];
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 16, 10),
      child: Text(t, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: cs.onSurfaceVariant)),
    );
    var n = 0;
    // item no formato do NavigationView do Material 3 (pílula de 56 dp, ícone e texto)
    Widget d(IconData icon, String label) {
      final i = n++;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ListTile(
          minTileHeight: 56,
          shape: const StadiumBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: Icon(icon, color: cs.onSurfaceVariant),
          title: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant),
          ),
          onTap: () {
            Navigator.pop(context);
            actions[i]();
          },
        ),
      );
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 16, 16),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/icon.png',
                      width: 48,
                      height: 48,
                      errorBuilder: (_, _, _) => Icon(Icons.apps, color: cs.primary, size: 48),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text('Criador de Apps IA Prime', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: cs.primary)),
                  ),
                ],
              ),
            ),
            // mesma ordem do menu do Sketchware Pro
            d(Icons.groups_outlined, 'Sobre a equipe'),
            d(Icons.info_outline, 'Informações do app'),
            d(Icons.key_outlined, 'Criar chave de assinatura'),
            d(Icons.settings_outlined, 'Configurações'),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 28), child: Divider()),
            section('Apps'),
            d(Icons.auto_awesome_outlined, 'Criar app com IA'),
            d(Icons.lightbulb_outline, 'Ideias de app (nichos)'),
            d(Icons.vpn_key_outlined, 'Configurar IA (chave de API)'),
            d(Icons.settings_backup_restore, 'Restaurar projetos do Sketchware'),
            d(Icons.file_open_outlined, 'Importar projeto (.json)'),
            d(Icons.handyman_outlined, 'Oficina de APK'),
            d(Icons.call_split, 'Dividir e juntar arquivos'),
            d(Icons.api, 'Laboratório de API'),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 28), child: Divider()),
            section('Links relacionados'),
            d(Icons.code, 'GitHub'),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _search.text.trim().toLowerCase();
    final list = _projects == null
        ? null
        : (_projects!
              .where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || '${p.number}' == q || p.packageName.toLowerCase().contains(q))
              .toList()
            ..sort((a, b) => _az ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : b.updatedAt.compareTo(a.updatedAt)));
    return Scaffold(
      key: _scaffold,
      drawer: _drawer(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newApp,
        icon: const Icon(Icons.add),
        label: const Text('Novo projeto'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            // barra de busca arredondada (como no Sketchware Pro)
            Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(32),
              child: Row(
                children: [
                  IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: () => _scaffold.currentState?.openDrawer()),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Buscar projetos…',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  if (_search.text.isNotEmpty)
                    IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _search.clear()))
                  else ...[
                    IconButton(tooltip: 'Criar app com IA', icon: const Icon(Icons.auto_awesome), onPressed: _aiCreate),
                    IconButton(
                      tooltip: 'Restaurar projetos do Sketchware',
                      icon: const Icon(Icons.settings_backup_restore),
                      onPressed: _sketchware,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_search.text.isEmpty) _primeBanner(cs),
            Row(
              children: [
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    _projects == null ? 'Projetos' : 'Projetos (${_projects!.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: _az ? 'Ordem: A-Z' : 'Ordem: mais recentes',
                  icon: Icon(_az ? Icons.sort_by_alpha : Icons.schedule),
                  onPressed: () => setState(() => _az = !_az),
                ),
              ],
            ),
            if (list == null)
              const Center(
                child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  q.isNotEmpty ? 'Nenhum projeto com "$q".' : 'Nenhum app ainda. Toque em "Novo projeto" ou em "Criar app com IA".',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final p in list)
                // linha de projeto como na lista do Sketchware Pro: ícone com o número embaixo, nome, app (versão) e pacote
                _ProjectRow(project: p, onTap: () => _open(p), onOptions: () => _options(p)),
          ],
        ),
      ),
    );
  }
}

/// Linha de projeto no mesmo molde do myprojects_item.xml do Sketchware Pro:
/// altura fixa, ícone 60dp com o número por cima (embaixo, em branco sobre sombra),
/// nome, app (versão) e pacote com 4dp entre as linhas, e a seta no fim.
class _ProjectRow extends StatelessWidget {
  const _ProjectRow({required this.project, required this.onTap, required this.onOptions});

  final AppProject project;
  final VoidCallback onTap;
  final VoidCallback onOptions;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final cs = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12.5, height: 1.2, color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onOptions,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: cs.outlineVariant, width: 0.5),
                ),
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      appLogo(p),
                      if (p.number > 0) ...[
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.center,
                              colors: [Color(0x99000000), Color(0x00000000)],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 4,
                          child: Text(
                            '${p.number}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${p.name} (${p.versionName}) · ${p.screens.length} tela(s)',
                      style: small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(p.packageName, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 36,
                height: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Opções do projeto',
                  icon: const Icon(Icons.expand_more),
                  onPressed: onOptions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewAppSheet extends StatefulWidget {
  const _NewAppSheet();

  @override
  State<_NewAppSheet> createState() => _NewAppSheetState();
}

class _NewAppSheetState extends State<_NewAppSheet> {
  final _name = TextEditingController(text: 'Meu app');
  final _pkg = TextEditingController(text: AppProject.defaultPackage('Meu app'));
  final _verName = TextEditingController(text: '1.0');
  final _verCode = TextEditingController(text: '1');
  bool _pkgEdited = false;
  int _color = 0xFF3F51B5;
  // sempre em branco, como no Sketchware Pro
  final AppTemplate _tpl = appTemplates.first;
  String? _err;

  static const _colors = [
    0xFF3F51B5,
    0xFF2196F3,
    0xFF009688,
    0xFF4CAF50,
    0xFFFF9800,
    0xFFF44336,
    0xFFE91E63,
    0xFF9C27B0,
    0xFF795548,
    0xFF212121,
  ];

  @override
  void dispose() {
    _name.dispose();
    _pkg.dispose();
    _verName.dispose();
    _verCode.dispose();
    super.dispose();
  }

  void _create() {
    final n = _name.text.trim().isEmpty ? 'Meu app' : _name.text.trim();
    final pkg = _pkg.text.trim();
    final code = int.tryParse(_verCode.text.trim());
    if (!AppProject.validPackage.hasMatch(pkg)) {
      setState(() => _err = 'Pacote inválido. Use minúsculas e pontos, ex.: com.meusapps.app');
      return;
    }
    if (code == null || code < 1) {
      setState(() => _err = 'Código da versão precisa ser um número (1, 2, 3…).');
      return;
    }
    final p = _tpl.build(n)
      ..packageName = pkg
      ..versionName = _verName.text.trim().isEmpty ? '1.0' : _verName.text.trim()
      ..versionCode = code
      ..color = _color;
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Novo projeto', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    TextField(
                      key: const ValueKey('novoNome'),
                      controller: _name,
                      decoration: const InputDecoration(labelText: 'Nome do app'),
                      onChanged: (v) {
                        if (!_pkgEdited) _pkg.text = AppProject.defaultPackage(v.trim().isEmpty ? 'Meu app' : v.trim());
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('novoPacote'),
                      controller: _pkg,
                      decoration: const InputDecoration(
                        labelText: 'Pacote (package)',
                        helperText: 'Identifica o app no celular. Não mude depois de publicar.',
                      ),
                      onChanged: (_) => _pkgEdited = true,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _verName,
                            decoration: const InputDecoration(labelText: 'Versão (nome)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _verCode,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Versão (código)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Cor do app:'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in _colors)
                          InkWell(
                            onTap: () => setState(() => _color = c),
                            customBorder: const CircleBorder(),
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: Color(c),
                              child: c == _color ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                            ),
                          ),
                      ],
                    ),
                    // sem apps prontos: o projeto começa em branco (você monta ou pede à IA)
                  ],
                ),
              ),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: _create, child: const Text('Criar')),
            ],
          ),
        ),
      ),
    );
  }
}
