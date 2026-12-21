import 'package:material_ui/material_ui.dart';

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_ideas.dart';
import '../widgets/new_screen_dialog.dart';
import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/ai_service.dart';
import '../services/apk_builder.dart';
import '../services/cloud_build.dart';
import '../services/missing_blocks.dart';
import '../services/logo.dart';
import '../services/sketchware_export.dart';
import '../services/storage.dart';
import '../services/ai_assistant.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/my_blocks.dart';
import '../widgets/phone_preview.dart';
import '../widgets/project_resources.dart';
import '../widgets/save_action.dart';
import 'build_screen.dart';
import 'apk_workbench_page.dart';
import 'package_analyzer_page.dart';
import 'package_splitter_page.dart';
import 'api_lab_page.dart';
import 'screen_editor.dart';

const appColors = [
  0xFF3F51B5,
  0xFF1E88E5,
  0xFF00897B,
  0xFF43A047,
  0xFFF4511E,
  0xFFE53935,
  0xFFD81B60,
  0xFF8E24AA,
  0xFF6D4C41,
  0xFF546E7A,
  0xFF212121,
];

/// Logo escolhida ou círculo com a inicial.
Widget appLogo(AppProject p) {
  final b = Logo.bytes(p.icon);
  if (b != null) return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
  return Container(
    color: Color(p.color),
    alignment: Alignment.center,
    child: Text(
      p.name.isEmpty ? 'A' : p.name[0].toUpperCase(),
      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
    ),
  );
}

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.project});
  final AppProject project;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  AppProject get p => widget.project;

  @override
  void initState() {
    super.initState();
    useProjectBlocks(p.customBlocks);
    _missing = MissingBlocks.of(p);
    // IA ligada + "completar sozinha": já prepara os blocos que faltam (uma vez por projeto; revisão antes de aplicar)
    if (_missing.isNotEmpty && AiService.instance.isReady && AiService.instance.autoFill && _autoAsked.add(p.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fill());
    }
  }

  static final _autoAsked = <String>{};
  List<MissingBlock> _missing = const [];

  Future<void> _fill() async {
    if (!mounted) return;
    await aiFillMissing(context, p, missing: _missing);
    if (!mounted) return;
    useProjectBlocks(p.customBlocks);
    setState(() => _missing = MissingBlocks.of(p));
  }

  Widget _missingCard() {
    final cs = Theme.of(context).colorScheme;
    final n = _missing.fold<int>(0, (a, m) => a + m.count);
    return Card(
      color: cs.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.extension_off_outlined, color: cs.onTertiaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${_missing.length} tipo(s) de bloco que o app ainda não conhece ($n uso(s))',
                    style: TextStyle(fontWeight: FontWeight.w600, color: cs.onTertiaryContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _missing.take(6).map((m) => m.op).join(', ') + (_missing.length > 6 ? '…' : ''),
              style: TextStyle(fontSize: 12, color: cs.onTertiaryContainer),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: _fill,
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Criar com IA'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _storage() async {
    if (await ApkBuilder.instance.storageStatus()) return true;
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Liberar acesso às pastas'),
        content: const Text(
          'Para gravar nas pastas do Sketchware Pro e em Download, permita o acesso a todos os arquivos. '
          'Depois volte para o app e toque de novo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Agora não')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Liberar acesso')),
        ],
      ),
    );
    if (ok == true) await ApkBuilder.instance.requestStorage();
    return false;
  }

  Future<void> _export() async {
    List<String> notes;
    try {
      notes = SketchwareExport.export(p).notes;
    } catch (e) {
      await _exportError(e);
      return;
    }
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text('Exportar para o Sketchware Pro', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Gera um backup .swb com telas, componentes, variáveis, eventos, blocos e "Meus blocos".',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.install_mobile),
                title: const Text('Colocar direto no Sketchware Pro'),
                subtitle: const Text('Aparece na lista de projetos dele (.sketchware/mysc/list)'),
                onTap: () => Navigator.pop(ctx, 'direct'),
              ),
              ListTile(
                leading: const Icon(Icons.download),
                title: const Text('Salvar .swb em Download'),
                subtitle: const Text('Restaure no Sketchware Pro: Restaurar backup'),
                onTap: () => Navigator.pop(ctx, 'download'),
              ),
              ListTile(leading: const Icon(Icons.share), title: const Text('Compartilhar .swb'), onTap: () => Navigator.pop(ctx, 'share')),
              if (notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Text(
                    'Avisos:\n${notes.map((n) => '• $n').join('\n')}',
                    style: const TextStyle(color: Colors.orange, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      String msg;
      switch (choice) {
        case 'direct':
          if (!await _storage()) return;
          final id = await SketchwareExport.installToSketchware(p);
          msg =
              'Pronto! Abra o Sketchware Pro: o projeto "${p.name}" está na lista (nº $id). '
              'Se não aparecer, feche e abra o Sketchware Pro de novo.';
        case 'download':
          if (!await _storage()) return;
          final f = await SketchwareExport.saveSwb(p, Directory('/storage/emulated/0/Download/CriadorDeAppsIA'));
          msg = 'Salvo em ${f.path}';
        default:
          final dir = Directory('${(await getTemporaryDirectory()).path}/swb');
          final f = await SketchwareExport.saveSwb(p, dir);
          await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'Projeto ${p.name} para Sketchware Pro'));
          return;
      }
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Exportado'),
            content: Text(msg),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
    } catch (e) {
      await _exportError(e);
    }
  }

  /// Mostra o motivo de a exportação falhar (antes ficava escondido e parecia que nada acontecia).
  Future<void> _exportError(Object e) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Não consegui exportar'),
        content: SingleChildScrollView(child: SelectableText('$e')),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _save() async {
    await Storage.instance.changed(p);
    if (mounted) setState(() {});
  }

  Future<void> _addScreen() async {
    final r = await askNewScreen(context);
    final name = r?.title ?? '';
    if (r == null || name.isEmpty) return;
    final base = AppProject.slug(name);
    var n = base, i = 2;
    while (p.screen(n) != null || n == 'main') {
      n = '$base$i';
      i++;
    }
    final ns = AppIdeas.buildScreen(r.kind, name: n, title: name);
    applyScreenFeatures(p, ns, r.features);
    p.screens.add(ns);
    p.link();
    await _save();
  }

  Future<void> _settings() async {
    if (await editAppSettings(context, p) && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _missing = MissingBlocks.of(p);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await confirmLeaveProject(context, p) && context.mounted) Navigator.pop(context);
      },
      child: _scaffold(context),
    );
  }

  Widget _scaffold(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          SaveAction(project: p),
          IconButton(tooltip: 'Configurações', icon: const Icon(Icons.tune), onPressed: _settings),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'sw') await _export();
              if (v == 'ai' && context.mounted) {
                final r = await openAiAssistant(context, p);
                if (!context.mounted) return;
                setState(() {});
                if (r == AiAssistantResult.appliedAndTest) {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p, autoStart: true)));
                  if (context.mounted) setState(() {});
                }
              }
              if (v == 'undo') {
                AiAssistant.revert(p);
                await _save();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mudança da IA desfeita.')));
                }
              }
              if (v == 'pack' && context.mounted) {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => PackageAnalyzerPage(project: p)));
                if (context.mounted) setState(() {});
              }
              if (v == 'apk' && context.mounted) {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const ApkWorkbenchPage()));
              }
              if (v == 'api' && context.mounted) {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => ApiLabPage(project: p)));
              }
              if (v == 'split' && context.mounted) {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => PackageSplitterPage(project: p)));
              }
              if (v == 'blocks' && context.mounted) {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => MyBlocksPage(project: p)));
                setState(() {});
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'ai',
                child: ListTile(leading: Icon(Icons.auto_fix_high), title: Text('Assistente IA')),
              ),
              if (AiAssistant.canUndo(p))
                const PopupMenuItem(
                  value: 'undo',
                  child: ListTile(leading: Icon(Icons.undo), title: Text('Desfazer mudança da IA')),
                ),
              const PopupMenuItem(
                value: 'sw',
                child: ListTile(leading: Icon(Icons.upload_file), title: Text('Exportar para Sketchware Pro')),
              ),
              const PopupMenuItem(
                value: 'blocks',
                child: ListTile(leading: Icon(Icons.extension), title: Text('Meus blocos')),
              ),
              const PopupMenuItem(
                value: 'pack',
                child: ListTile(leading: Icon(Icons.inventory_2_outlined), title: Text('Analisar pacote (ZIP/APK)')),
              ),
              const PopupMenuItem(
                value: 'apk',
                child: ListTile(leading: Icon(Icons.handyman_outlined), title: Text('Oficina de APK')),
              ),
              const PopupMenuItem(
                value: 'split',
                child: ListTile(leading: Icon(Icons.call_split), title: Text('Dividir e juntar arquivos')),
              ),
              const PopupMenuItem(
                value: 'api',
                child: ListTile(leading: Icon(Icons.api), title: Text('Laboratório de API')),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BuildScreen(project: p))),
        icon: const Icon(Icons.android),
        label: const Text('Gerar APK'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (_missing.isNotEmpty) _missingCard(),
          Card(
            child: ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 48, height: 48, child: appLogo(p)),
              ),
              title: const Text('Logo do app'),
              subtitle: Text(p.icon.isEmpty ? 'Ícone automático com a inicial. Toque para escolher uma foto.' : 'Foto escolhida'),
              trailing: p.icon.isEmpty
                  ? const Icon(Icons.add_photo_alternate_outlined)
                  : IconButton(
                      tooltip: 'Voltar ao ícone automático',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        p.icon = '';
                        _save();
                      },
                    ),
              onTap: () async {
                try {
                  final l = await Logo.pick();
                  if (l == null) return;
                  p.icon = l;
                  await _save();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não consegui abrir essa imagem.')));
                  }
                }
              },
            ),
          ),
          const SizedBox(height: 12),
          Text('Telas', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final s in p.screens)
            Card(
              child: InkWell(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScreenEditor(project: p, screen: s),
                    ),
                  );
                  if (mounted) setState(() {});
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: IgnorePointer(
                          child: PhonePreview(project: p, screen: s),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title.isEmpty ? s.name : s.title, style: Theme.of(context).textTheme.titleMedium),
                            Text('${s.name}${s.name == 'main' ? ' · tela inicial' : ''}'),
                            Text('${s.all.length} componente(s)', style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      if (s.name != 'main')
                        IconButton(
                          tooltip: 'Excluir tela',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Excluir a tela "${s.title.isEmpty ? s.name : s.title}"?'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              p.screens.remove(s);
                              await _save();
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _addScreen, icon: const Icon(Icons.add), label: const Text('Adicionar tela')),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text('Recursos do projeto', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          ProjectResourcesCard(project: p, onChanged: () => setState(() {})),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Exportar para Sketchware Pro (.swb)'),
              subtitle: const Text('Abra e continue o projeto no Sketchware Pro'),
              onTap: _export,
            ),
          ),
        ],
      ),
    );
  }
}

/// Configurações do app (nome, pacote, versão, cor, tema).
Future<bool> editAppSettings(BuildContext context, AppProject p) async {
  final name = TextEditingController(text: p.name);
  final pkg = TextEditingController(text: p.packageName);
  final ver = TextEditingController(text: p.versionName);
  final code = TextEditingController(text: '${p.versionCode}');
  var color = p.color;
  var dark = p.darkTheme;
  var follow = p.followSystemTheme;
  var free = p.freeLayout;
  var compat = p.useAndroidx;
  var m3 = p.material3;
  var target = p.target;
  var crash = p.crashScreen;
  final fbUrl = TextEditingController(text: p.firebaseUrl);
  final fbKey = TextEditingController(text: p.firebaseApiKey);
  final fbBucket = TextEditingController(text: p.firebaseBucket);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Configurações do app'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: pkg,
                decoration: const InputDecoration(labelText: 'Pacote (ex.: com.meusapps.app)'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ver,
                      decoration: const InputDecoration(labelText: 'Versão'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: code,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Código da versão'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in appColors)
                    GestureDetector(
                      onTap: () => set(() => color = c),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: Color(c),
                        child: c == color ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                      ),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(follow ? 'Editor no escuro' : 'Tema escuro'),
                value: dark,
                onChanged: (v) => set(() => dark = v),
              ),
              SwitchListTile(
                key: const ValueKey('followSystemTheme'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Seguir o tema do celular'),
                subtitle: const Text('O app fica claro ou escuro junto com o modo escuro do celular (gera res/values-night).'),
                value: follow,
                onChanged: (v) => set(() => follow = v),
              ),
              SwitchListTile(
                key: const ValueKey('freeLayout'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Layout livre (como Sketchware Pro)'),
                subtitle: const Text(
                  'Sem ScrollView, padding e margens automáticos; widgets do tamanho do conteúdo. '
                  'Você arrasta Linear/ScrollView e ajusta largura e margem no painel.',
                  style: TextStyle(fontSize: 12),
                ),
                value: free,
                onChanged: (v) => set(() => free = v),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<AppTarget>(
                key: const ValueKey('projectTarget'),
                initialValue: target,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Tipo de projeto', helperText: target.help, helperMaxLines: 2),
                items: [for (final t in AppTarget.values) DropdownMenuItem(value: t, child: Text(t.label))],
                onChanged: (v) => set(() => target = v ?? target),
              ),
              SwitchListTile(
                key: const ValueKey('material3'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Material 3'),
                subtitle: const Text('Tema Material 3, como no Library Manager do Sketchware Pro. Liga o AppCompat junto.', style: TextStyle(fontSize: 12)),
                value: m3,
                onChanged: (v) => set(() => m3 = v),
              ),
              SwitchListTile(
                key: const ValueKey('useAndroidx'),
                contentPadding: EdgeInsets.zero,
                title: const Text('AppCompat e Material (AndroidX)'),
                subtitle: const Text(
                  'Tema Material e Activity AppCompat, como no Library Manager do Sketchware Pro. '
                  'Liga sozinho com Abas, Navegação inferior, Campo Material ou Puxar para atualizar. O APK fica maior.',
                  style: TextStyle(fontSize: 12),
                ),
                value: compat,
                onChanged: (v) => set(() => compat = v),
              ),
              SwitchListTile(
                key: const ValueKey('crashScreen'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Tela de erro amigável'),
                subtitle: const Text(
                  'Se o app travar, abre uma tela explicando o erro (com botão para copiar), em vez de só fechar.',
                  style: TextStyle(fontSize: 12),
                ),
                value: crash,
                onChanged: (v) => set(() => crash = v),
              ),
              ExpansionTile(
                key: const ValueKey('firebase'),
                tilePadding: EdgeInsets.zero,
                title: const Text('Firebase'),
                subtitle: const Text('Banco online, login e arquivos, como no Library Manager do Sketchware', style: TextStyle(fontSize: 12)),
                initiallyExpanded: p.firebaseUrl.isNotEmpty,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Preencher com o google-services.json'),
                      onPressed: () async {
                        final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
                        final b = r?.files.single.bytes;
                        if (b == null || !ctx.mounted) return;
                        try {
                          final g = GoogleServicesInfo.parse(utf8.decode(b, allowMalformed: true), package: pkg.text.trim());
                          set(() {
                            if (g.databaseUrl.isNotEmpty) fbUrl.text = g.databaseUrl;
                            if (g.apiKey.isNotEmpty) fbKey.text = g.apiKey;
                            if (g.bucket.isNotEmpty) fbBucket.text = g.bucket;
                          });
                          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                            content: Text('Firebase "${g.projectId}" lido.'
                                '${g.databaseUrl.isEmpty ? ' Este projeto ainda não tem Realtime Database: crie no console e cole a URL.' : ''}'),
                          ));
                        } on FormatException catch (e) {
                          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.message)));
                        }
                      },
                    ),
                  ),
                  TextField(
                    controller: fbUrl,
                    decoration: const InputDecoration(labelText: 'URL do Realtime Database', hintText: 'meuapp-default-rtdb.firebaseio.com'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: fbKey,
                    decoration: const InputDecoration(labelText: 'Chave da web (Web API Key)', hintText: 'AIza…'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: fbBucket,
                    decoration: const InputDecoration(
                      labelText: 'Bucket do Storage (arquivos)',
                      hintText: 'meuapp.appspot.com',
                      helperText: 'Vazio = o padrão do projeto',
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  p
    ..name = name.text.trim().isEmpty ? p.name : name.text.trim()
    ..versionName = ver.text.trim().isEmpty ? '1.0' : ver.text.trim()
    ..versionCode = int.tryParse(code.text.trim()) ?? p.versionCode
    // cor trocada à mão: a cor da noite (da paleta) deixa de valer
    ..nightColor = color == p.color ? p.nightColor : 0
    ..color = color
    ..darkTheme = dark
    ..followSystemTheme = follow
    ..freeLayout = free
    ..useAndroidx = compat
    ..material3 = m3
    ..target = target
    ..crashScreen = crash
    ..firebaseUrl = fbUrl.text.trim()
    ..firebaseApiKey = fbKey.text.trim()
    ..firebaseBucket = fbBucket.text.trim();
  final newPkg = pkg.text.trim().toLowerCase();
  if (AppProject.validPackage.hasMatch(newPkg)) {
    p.packageName = newPkg;
  } else if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pacote inválido: mantive o anterior.')));
  }
  await Storage.instance.changed(p);
  return true;
}
