import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as pth;
import 'package:share_plus/share_plus.dart';

import '../services/ai_service.dart';
import '../services/apk_builder.dart';
import '../services/apk_workbench.dart';
import '../services/build_doctor.dart';
import '../widgets/install_report_card.dart';

/// "Oficina de APK": abre um APK pronto, mostra o manifesto legível, o DEX e as assinaturas,
/// deixa editar/trocar/apagar arquivos (com desfazer), pede à IA um plano em passos
/// (cada um com antes/depois para aprovar) e gera um APK novo assinado com a chave do Criador.
class ApkWorkbenchPage extends StatefulWidget {
  const ApkWorkbenchPage({super.key});

  @override
  State<ApkWorkbenchPage> createState() => _ApkWorkbenchPageState();
}

class _ApkWorkbenchPageState extends State<ApkWorkbenchPage> {
  ApkEditSession? _s;
  ApkOverview? _o;
  InstallReport? _report;

  /// Nota do último APK gerado aqui.
  InstallReport? _newReport;
  bool _busy = false;
  String _busyText = '';
  String _search = '';
  String _classSearch = '';
  final _askCtrl = TextEditingController();
  final _classCtrl = TextEditingController();
  PatchPlan? _plan;
  bool _asking = false;
  String? _aiFile; // arquivo aberto mandado junto para a IA
  File? _lastApk;

  @override
  void dispose() {
    _askCtrl.dispose();
    _classCtrl.dispose();
    super.dispose();
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  static String _err(Object e) => '$e'.replaceFirst(RegExp(r'^(Exception|FormatException|PlatformException\([a-z]+, )'), '');

  static String _size(int b) => b < 1024
      ? '$b B'
      : b < 1024 * 1024
          ? '${(b / 1024).toStringAsFixed(1)} KB'
          : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

  Future<T?> _work<T>(String text, Future<T> Function() f) async {
    setState(() {
      _busy = true;
      _busyText = text;
    });
    try {
      return await f();
    } catch (e) {
      if (mounted) _msg(_err(e));
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- abrir
  Future<void> _open() async {
    if ((_s?.changeCount ?? 0) > 0 && !await _confirm('Abrir outro APK?', 'As mudanças deste APK que não viraram APK novo serão perdidas.')) {
      return;
    }
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    if (f == null) return;
    await _work('Lendo o APK…', () async {
      final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
      if (bytes == null) throw const FormatException('Não consegui abrir o arquivo.');
      if (bytes.length > ApkEditSession.maxBytes) throw const FormatException('APK grande demais (máximo 200 MB).');
      final (o, rep) = await Isolate.run(() {
        final o = ApkOverview.read(bytes);
        return (o, InstallDoctor.analyze(bytes, o));
      });
      final s = ApkEditSession(f.name, bytes);
      if (!s.paths.contains('AndroidManifest.xml')) {
        throw const FormatException('Este arquivo não é um APK (falta o AndroidManifest.xml). Use "Analisar pacote" para ZIPs.');
      }
      if (!mounted) return;
      setState(() {
        _s = s;
        _o = o;
        _report = rep;
        _newReport = null;
        _plan = null;
        _aiFile = null;
        _search = '';
        _classSearch = '';
        _classCtrl.clear();
        _lastApk = null;
      });
    });
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuar')),
          ],
        ),
      ) ??
      false;

  // ---------------------------------------------------------------- editar
  void _undo() {
    final l = _s?.undo();
    if (l != null) {
      setState(() {});
      _msg('Desfeito: $l');
    }
  }

  Future<void> _editText(String path) async {
    final s = _s!;
    final b = s.read(path);
    if (b == null || !ApkEditSession.isEditableText(path, b)) return;
    final ctrl = TextEditingController(text: utf8.decode(b, allowMalformed: true));
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(pth.basename(path)),
            actions: [
              IconButton(tooltip: 'Salvar', icon: const Icon(Icons.check), onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              controller: ctrl,
              maxLines: null,
              expands: true,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      s.putText(path, ctrl.text, label: 'editar $path');
      setState(() {});
    }
    ctrl.dispose();
  }

  Future<void> _replace(String path) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    if (f == null) return;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    if (bytes == null) return;
    final old = _s!.read(path);
    if (old != null && pth.extension(path).toLowerCase() == '.xml' && AxmlText.isBinary(old) && !AxmlText.isBinary(bytes)) {
      _msg('Aqui precisa de XML compilado: um XML em texto deixaria o app sem abrir.');
      return;
    }
    try {
      _s!.put(path, bytes, label: 'trocar $path');
      setState(() {});
      _msg('${pth.basename(path)} trocado por ${f.name}.');
    } catch (e) {
      _msg(_err(e));
    }
  }

  Future<void> _export(String path) async {
    final b = _s!.read(path);
    if (b == null) return;
    try {
      final out = await FilePicker.platform.saveFile(fileName: pth.basename(path), bytes: b);
      if (out != null && mounted) _msg('Salvo.');
    } catch (e) {
      if (mounted) _msg(_err(e));
    }
  }

  Future<void> _add() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    if (f == null || !mounted) return;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    if (bytes == null || !mounted) return;
    final ctrl = TextEditingController(text: 'assets/${f.name}');
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Onde colocar no APK?'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Caminho', helperText: 'Ex.: assets/dados.json'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Adicionar')),
        ],
      ),
    );
    ctrl.dispose();
    if (path == null) return;
    try {
      _s!.put(path, bytes);
      setState(() {});
    } catch (e) {
      _msg(_err(e));
    }
  }

  // ---------------------------------------------------------------- gerar
  Future<void> _generate() async {
    final s = _s;
    if (s == null) return;
    if (!Platform.isAndroid) {
      _msg('Gerar o APK assinado só funciona no celular Android.');
      return;
    }
    final original = s.original;
    final changes = s.rawChanges;
    final name = '${pth.basenameWithoutExtension(s.name)}_editado.apk'.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final apk = await _work('Montando, alinhando e assinando…', () async {
      final unsigned = await Isolate.run(() => ApkEditSession.buildFrom(original, changes));
      return ApkBuilder.instance.resign(unsigned, name);
    });
    if (apk == null || !mounted) return;
    setState(() => _lastApk = apk);
    try {
      final (rep, _) = await checkApkFile(apk);
      if (mounted) setState(() => _newReport = rep);
    } catch (_) {}
    if (!mounted) return;
    await _showApk(apk);
  }

  Future<void> _showApk(File apk) async {
    final len = await apk.length();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('APK novo pronto'),
        content: Text(
          '${pth.basename(apk.path)} (${_size(len)})\n\nAssinado com a sua chave do Criador (v1 + v2) e realinhado. '
          'Se o app original já está instalado com outra assinatura, desinstale ele antes de instalar este.',
        ),
        actions: [
          TextButton(
            onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(apk.path)])),
            child: const Text('Compartilhar'),
          ),
          TextButton(
            onPressed: () async {
              final out = await FilePicker.platform.saveFile(fileName: pth.basename(apk.path), bytes: await apk.readAsBytes());
              if (out != null && ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Salvar'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final r = await ApkBuilder.instance.install(apk);
              if (r == 'permission' && mounted) _msg('Permita "instalar apps" para o Criador e toque em Instalar de novo.');
            },
            child: const Text('Instalar'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- IA
  Future<void> _askAi() async {
    final s = _s;
    final ask = _askCtrl.text.trim();
    if (s == null || ask.isEmpty) return;
    setState(() => _asking = true);
    try {
      final r = await AiService.instance.run(AiTask.apkPatch, ask, context: s.aiContext(openPath: _aiFile));
      final plan = PatchPlan.fromJson(r);
      if (!mounted) return;
      setState(() => _plan = plan);
      if (plan.steps.isEmpty) _msg(plan.summary.isEmpty ? 'A IA não sugeriu nenhum passo.' : plan.summary);
    } catch (e) {
      if (mounted) _msg(_err(e));
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  void _applyStep(PatchStep st) {
    final e = st.apply(_s!);
    setState(() {
      st.status = e == null ? PatchStepStatus.applied : PatchStepStatus.failed;
      st.error = e ?? '';
    });
    if (e != null) _msg(e);
  }

  void _applyAll() {
    var ok = 0, bad = 0;
    for (final st in _plan!.steps.where((x) => x.status == PatchStepStatus.pending)) {
      final e = st.apply(_s!);
      st.status = e == null ? PatchStepStatus.applied : PatchStepStatus.failed;
      st.error = e ?? '';
      e == null ? ok++ : bad++;
    }
    setState(() {});
    _msg('$ok passo(s) aplicados${bad > 0 ? ', $bad com erro' : ''}.');
  }

  void _undoStep(PatchStep st) {
    // desfaz até o passo sair (os passos da IA entram na mesma pilha do desfazer)
    final label = 'IA: ${st.action.label.toLowerCase()} ${st.path}';
    if (_s!.lastUndoLabel == label) {
      _s!.undo();
    } else {
      // houve outras mudanças depois: volta este arquivo ao original
      _s!.revert(st.path);
      _msg('${pth.basename(st.path)} voltou ao original.');
    }
    setState(() => st.status = PatchStepStatus.pending);
  }

  Future<void> _showDiff(String title, String before, String after) async {
    final d = LineDiff.diff(before, after);
    final (add, del) = LineDiff.counts(d);
    final cs = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleMedium),
              Text('+$add  −$del linhas'),
              const SizedBox(height: 8),
              Flexible(
                child: d.isEmpty
                    ? const Text('Nada muda.')
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: d.length,
                        itemBuilder: (_, i) {
                          final l = d[i];
                          final color = switch (l.kind) {
                            '+' => Colors.green.withValues(alpha: 0.18),
                            '-' => Colors.red.withValues(alpha: 0.18),
                            _ => null,
                          };
                          return Container(
                            color: color,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              l.kind == '…' ? '  ⋯ ${l.text}' : '${l.kind} ${l.text}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: l.kind == '…' ? cs.outline : null,
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- ver arquivo
  Future<void> _view(String path) async {
    final s = _s!;
    final b = s.read(path);
    if (b == null) return;
    final ext = pth.extension(path).toLowerCase();
    final isImage = const {'.png', '.jpg', '.jpeg', '.webp', '.gif'}.contains(ext);
    final editable = ApkEditSession.isEditableText(path, b);
    final text = isImage ? null : s.readText(path);
    final kind = s.kindOf(path);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(path, style: Theme.of(ctx).textTheme.titleSmall),
                Text([
                  _size(b.length),
                  if (AxmlText.isBinary(b)) 'XML compilado (só leitura)',
                  if (DexReader.isDex(b)) 'código DEX (veja a aba DEX)',
                  if (kind != null) _kindLabel(kind),
                ].join(' • ')),
                const SizedBox(height: 8),
                Expanded(
                  child: isImage
                      ? InteractiveViewer(
                          child: Center(child: Image.memory(b, errorBuilder: (_, _, _) => const Text('Imagem sem prévia.'))),
                        )
                      : text == null
                          ? const Center(child: Text('Arquivo binário: sem prévia. Dá para trocar ou exportar.'))
                          : SingleChildScrollView(
                              child: SelectableText(
                                text.length > 200000 ? '${text.substring(0, 200000)}\n…' : text,
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                              ),
                            ),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (editable)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _editText(path);
                      },
                      icon: const Icon(Icons.edit),
                      label: const Text('Editar'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _replace(path);
                    },
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Trocar'),
                  ),
                  OutlinedButton.icon(onPressed: () => _export(path), icon: const Icon(Icons.save_alt), label: const Text('Exportar')),
                  if (text != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        _msg('Copiado.');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copiar'),
                    ),
                  if (text != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => _aiFile = path);
                        _msg('${pth.basename(path)} vai junto no próximo pedido à IA.');
                      },
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Mandar para a IA'),
                    ),
                  if (kind == EditKind.changed)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        final before = utf8.decode(s.readOriginal(path) ?? Uint8List(0), allowMalformed: true);
                        if (editable) {
                          _showDiff(path, before, text ?? '');
                        }
                      },
                      icon: const Icon(Icons.difference_outlined),
                      label: const Text('Antes/depois'),
                    ),
                  if (kind != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => s.revert(path));
                      },
                      icon: const Icon(Icons.restore),
                      label: const Text('Voltar ao original'),
                    ),
                  if (path != 'AndroidManifest.xml')
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => s.delete(path));
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Apagar'),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _kindLabel(EditKind k) => switch (k) {
        EditKind.changed => 'alterado',
        EditKind.added => 'novo',
        EditKind.deleted => 'apagado',
      };

  // ---------------------------------------------------------------- telas
  @override
  Widget build(BuildContext context) {
    final s = _s;
    final changes = s?.changeCount ?? 0;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Oficina de APK'),
          actions: [
            if (s != null && s.canUndo)
              IconButton(tooltip: 'Desfazer: ${s.lastUndoLabel}', icon: const Icon(Icons.undo), onPressed: _busy ? null : _undo),
            IconButton(tooltip: 'Abrir APK', icon: const Icon(Icons.folder_open), onPressed: _busy ? null : _open),
          ],
          bottom: s == null
              ? null
              : const TabBar(
                  isScrollable: true,
                  tabs: [Tab(text: 'Resumo'), Tab(text: 'Arquivos'), Tab(text: 'DEX'), Tab(text: 'IA')],
                ),
        ),
        floatingActionButton: s == null || _busy
            ? null
            : FloatingActionButton.extended(
                onPressed: _generate,
                icon: const Icon(Icons.build_circle_outlined),
                label: Text(changes == 0 ? 'Gerar APK' : 'Gerar APK ($changes)'),
              ),
        body: _busy
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(_busyText),
                ]),
              )
            : s == null
                ? _empty()
                : TabBarView(children: [_summary(s, _o!), _files(s), _dex(_o!), _ai(s)]),
      ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.handyman_outlined, size: 64),
              const SizedBox(height: 12),
              const Text(
                'Abra um APK pronto para ver o manifesto, o código DEX e as assinaturas. Dá para editar, trocar ou apagar '
                'arquivos (imagens, assets, textos), pedir mudanças à IA passo a passo e gerar um APK novo assinado com a sua chave.\n\n'
                'Nada do APK é executado. Use só em apps seus ou que você pode modificar.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _open, icon: const Icon(Icons.folder_open), label: const Text('Abrir APK')),
            ],
          ),
        ),
      );

  Widget _summary(ApkEditSession s, ApkOverview o) {
    final t = Theme.of(context).textTheme;
    final sig = o.signature;
    final changes = s.changes;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.android, size: 36),
            title: Text(o.packageId ?? s.name),
            subtitle: Text([
              s.name,
              if (o.versionName != null) 'versão ${o.versionName} (${o.versionCode ?? '?'})',
              if (o.minSdk != null) 'Android mínimo: API ${o.minSdk}',
              if (o.targetSdk != null) 'alvo: API ${o.targetSdk}',
              '${s.paths.length} arquivos',
              '${o.dex.length} DEX, ${o.totalClasses} classes',
              if (o.nativeAbis.isNotEmpty) 'nativo: ${o.nativeAbis.join(', ')}',
            ].join('\n')),
            isThreeLine: true,
          ),
        ),
        if (_newReport != null) ...[
          const SizedBox(height: 8),
          Text('APK novo (gerado aqui)', style: t.titleSmall),
          InstallReportCard(report: _newReport!),
        ],
        if (_report != null) ...[
          const SizedBox(height: 8),
          Text(_newReport != null ? 'APK original' : 'Diagnóstico', style: t.titleSmall),
          Builder(
            builder: (ctx) => InstallReportCard(
              report: _report!,
              permissions: PermissionInfo.fromManifest(o.manifest),
              onAskAi: () {
                _askCtrl.text = _report!.aiPrompt();
                DefaultTabController.of(ctx).animateTo(3);
              },
            ),
          ),
        ],
        if (o.madeWith.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Feito com', style: t.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final m in o.madeWith) Chip(label: Text(m))]),
        ],
        const SizedBox(height: 12),
        Text('Assinatura', style: t.titleSmall),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(
                    !sig.signed ? Icons.gpp_bad_outlined : (sig.intact ? Icons.verified_outlined : Icons.gpp_maybe_outlined),
                    color: !sig.signed ? Colors.red : (sig.intact ? Colors.green : Colors.orange),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(!sig.signed
                        ? 'Sem assinatura: o Android não instala assim.'
                        : 'Assinado com ${sig.schemes}${sig.hasV1 ? (sig.intact ? ', arquivos conferem' : ', arquivos mexidos depois da assinatura') : ''}.'),
                  ),
                ]),
                if (sig.hasV1) Text('${sig.checked} arquivo(s) conferidos pelo MANIFEST.MF.'),
                if (sig.broken.isNotEmpty) Text('Não batem: ${sig.broken.take(5).join(', ')}${sig.broken.length > 5 ? '…' : ''}'),
                if (sig.notListed.isNotEmpty)
                  Text('Fora da assinatura: ${sig.notListed.take(5).join(', ')}${sig.notListed.length > 5 ? '…' : ''}'),
                for (final c in o.certificates.take(2)) ...[
                  const Divider(),
                  Text('Dono: ${c.owner.isEmpty ? '(sem nome)' : c.owner}'),
                  if (c.validTo.isNotEmpty) Text('Válido até ${c.validTo}'),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: c.sha256));
                      _msg('SHA-256 copiado.');
                    },
                    child: Text('SHA-256: ${c.sha256}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                  ),
                ],
                const SizedBox(height: 6),
                const Text('O APK novo sai assinado com a sua chave do Criador (Configurações > Assinatura).',
                    style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: o.manifest == null ? null : () => _view('AndroidManifest.xml'),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Ver AndroidManifest.xml'),
          ),
          OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Adicionar arquivo')),
          if (_lastApk != null)
            OutlinedButton.icon(
              onPressed: () => _showApk(_lastApk!),
              icon: const Icon(Icons.install_mobile),
              label: const Text('Último APK gerado'),
            ),
        ]),
        const SizedBox(height: 16),
        Text('Mudanças (${changes.length})', style: t.titleSmall),
        if (changes.isEmpty) const Text('Nenhuma ainda. Edite na aba Arquivos ou peça à IA.'),
        for (final e in changes.entries)
          ListTile(
            dense: true,
            leading: Icon(switch (e.value) {
              EditKind.changed => Icons.edit_outlined,
              EditKind.added => Icons.add_circle_outline,
              EditKind.deleted => Icons.delete_outline,
            }),
            title: Text(e.key),
            subtitle: Text(_kindLabel(e.value)),
            trailing: IconButton(
              tooltip: 'Voltar ao original',
              icon: const Icon(Icons.restore),
              onPressed: () => setState(() => s.revert(e.key)),
            ),
            onTap: e.value == EditKind.deleted ? null : () => _view(e.key),
          ),
      ],
    );
  }

  Widget _files(ApkEditSession s) {
    final q = _search.trim().toLowerCase();
    final all = s.paths;
    final deleted = s.changes.entries.where((e) => e.value == EditKind.deleted).map((e) => e.key);
    final list = [...all, ...deleted].where((p) => q.isEmpty || p.toLowerCase().contains(q)).toList()..sort();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Procurar em ${all.length} arquivos',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: list.length > 3000 ? 3000 : list.length,
          itemBuilder: (_, i) {
            final p = list[i];
            final k = s.kindOf(p);
            final gone = k == EditKind.deleted;
            return ListTile(
              dense: true,
              leading: Icon(_iconFor(p)),
              title: Text(
                p,
                style: TextStyle(decoration: gone ? TextDecoration.lineThrough : null),
              ),
              subtitle: Text([if (!gone) _size(s.sizeOf(p)), if (k != null) _kindLabel(k)].join(' • ')),
              trailing: gone
                  ? IconButton(
                      tooltip: 'Trazer de volta',
                      icon: const Icon(Icons.restore),
                      onPressed: () => setState(() => s.revert(p)),
                    )
                  : null,
              onTap: gone ? null : () => _view(p),
            );
          },
        ),
      ),
    ]);
  }

  static IconData _iconFor(String p) {
    final l = p.toLowerCase();
    if (l == 'androidmanifest.xml') return Icons.description_outlined;
    if (l.endsWith('.dex')) return Icons.memory;
    if (l.endsWith('.so')) return Icons.developer_board;
    if (RegExp(r'\.(png|jpg|jpeg|webp|gif)$').hasMatch(l)) return Icons.image_outlined;
    if (l.startsWith('meta-inf/')) return Icons.verified_user_outlined;
    if (l.startsWith('assets/')) return Icons.folder_open_outlined;
    if (l.endsWith('.xml')) return Icons.code;
    return Icons.insert_drive_file_outlined;
  }

  Widget _dex(ApkOverview o) {
    final t = Theme.of(context).textTheme;
    final q = _classSearch.trim().toLowerCase();
    final found = q.length < 2
        ? const <String>[]
        : o.dex.expand((d) => d.classNames).where((c) => c.toLowerCase().contains(q)).take(300).toList();
    final pkgs = <String, int>{};
    for (final d in o.dex) {
      for (final e in d.topPackages(max: 40)) {
        pkgs[e.key] = (pkgs[e.key] ?? 0) + e.value;
      }
    }
    final top = pkgs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        if (o.dex.isEmpty) const Text('Este APK não tem classes.dex.'),
        for (final d in o.dex)
          Card(
            child: ListTile(
              leading: Icon(d.checksumOk ? Icons.memory : Icons.warning_amber, color: d.checksumOk ? null : Colors.orange),
              title: Text('${d.file}  •  DEX ${d.version}'),
              subtitle: Text('${d.classes} classes • ${d.methods} métodos • ${d.fields} campos • ${d.strings} textos • ${_size(d.size)}'
                  '${d.methods >= 65000 ? '\nPerto do limite de 65 536 métodos' : ''}'
                  '${d.checksumOk ? '' : '\nSoma de verificação não bate (arquivo mexido)'}'),
            ),
          ),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Pacotes com mais classes', style: t.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in top.take(20))
              ActionChip(
                label: Text('${e.key} (${e.value})'),
                onPressed: () => setState(() {
                  _classSearch = e.key;
                  _classCtrl.text = e.key;
                }),
              ),
          ]),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _classCtrl,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Procurar classe (ex.: MainActivity)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) => setState(() => _classSearch = v),
        ),
        const SizedBox(height: 8),
        if (q.length >= 2) Text('${found.length >= 300 ? '300+' : found.length} classe(s)'),
        for (final c in found)
          ListTile(
            dense: true,
            title: Text(c, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            onTap: () {
              Clipboard.setData(ClipboardData(text: c));
              _msg('Nome copiado.');
            },
          ),
      ],
    );
  }

  Widget _ai(ApkEditSession s) {
    final plan = _plan;
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        const Text(
          'Peça uma mudança e a IA monta um plano em passos. Cada passo mostra o antes/depois e só entra quando você aprova. '
          'A IA só mexe em arquivos de texto (assets, json, html, js…); código DEX e XML compilado ficam como estão.',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _askCtrl,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Ex.: troque o texto de boas-vindas do assets/config.json para "Olá!"',
          ),
        ),
        if (_aiFile != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: InputChip(
              avatar: const Icon(Icons.attach_file, size: 18),
              label: Text(_aiFile!),
              onDeleted: () => setState(() => _aiFile = null),
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          FilledButton.icon(
            onPressed: _asking ? null : _askAi,
            icon: _asking
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(_asking ? 'Pensando…' : 'Pedir plano'),
          ),
          const SizedBox(width: 8),
          if (plan != null && plan.steps.any((x) => x.status == PatchStepStatus.pending))
            OutlinedButton(onPressed: _applyAll, child: const Text('Aplicar todos')),
        ]),
        if (plan != null) ...[
          const SizedBox(height: 16),
          Text('Plano', style: t.titleSmall),
          if (plan.summary.isNotEmpty) Text(plan.summary),
          if (plan.dropped > 0) Text('${plan.dropped} passo(s) da IA ignorados (caminho ou ação inválidos).'),
          for (final (i, st) in plan.steps.indexed) _stepCard(s, i, st),
        ],
      ],
    );
  }

  Widget _stepCard(ApkEditSession s, int i, PatchStep st) {
    final (icon, color) = switch (st.status) {
      PatchStepStatus.pending => (Icons.radio_button_unchecked, null),
      PatchStepStatus.applied => (Icons.check_circle, Colors.green),
      PatchStepStatus.skipped => (Icons.remove_circle_outline, Colors.grey),
      PatchStepStatus.failed => (Icons.error_outline, Colors.red),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text('${i + 1}. ${st.action.label}: ${st.path}', style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
            if (st.reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(st.reason)),
            if (st.error.isNotEmpty) Text(st.error, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              TextButton.icon(
                onPressed: () {
                  final pv = st.preview(s);
                  if (pv == null) {
                    _msg('O trecho que a IA quer trocar não está no arquivo.');
                    return;
                  }
                  _showDiff('${st.action.label}: ${st.path}', pv.$1, pv.$2);
                },
                icon: const Icon(Icons.difference_outlined),
                label: const Text('Antes/depois'),
              ),
              if (st.status == PatchStepStatus.pending || st.status == PatchStepStatus.failed) ...[
                FilledButton.tonal(onPressed: () => _applyStep(st), child: const Text('Aplicar')),
                TextButton(onPressed: () => setState(() => st.status = PatchStepStatus.skipped), child: const Text('Pular')),
              ],
              if (st.status == PatchStepStatus.applied)
                TextButton.icon(onPressed: () => _undoStep(st), icon: const Icon(Icons.undo), label: const Text('Desfazer')),
              if (st.status == PatchStepStatus.skipped)
                TextButton(onPressed: () => setState(() => st.status = PatchStepStatus.pending), child: const Text('Voltar')),
            ]),
          ],
        ),
      ),
    );
  }
}
