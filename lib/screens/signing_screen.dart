import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/apk_builder.dart';

/// Chave de assinatura dos APKs (como Sign APK / New KeyStore do Sketchware Pro — implementação própria).
/// A chave fica só neste aparelho; nunca é enviada para a IA nem para a internet.
class SigningScreen extends StatefulWidget {
  const SigningScreen({super.key});

  @override
  State<SigningScreen> createState() => _SigningScreenState();
}

class _SigningScreenState extends State<SigningScreen> {
  Map<String, dynamic>? _info;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final i = await ApkBuilder.instance.keyInfo();
      if (mounted) setState(() => _info = i);
    } catch (_) {
      if (mounted) setState(() => _info = const {});
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } on PlatformException catch (e) {
      _snack(e.message ?? '$e');
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<List<String>?> _ask(String title, List<(String, bool)> fields, {String ok = 'OK', String? note}) {
    final cs = [for (final _ in fields) TextEditingController()];
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (note != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(note)),
          for (var i = 0; i < fields.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: cs[i],
                obscureText: fields[i].$2,
                autofocus: i == 0,
                decoration: InputDecoration(labelText: fields[i].$1),
              ),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, [for (final c in cs) c.text]), child: Text(ok)),
        ],
      ),
    );
  }

  Future<void> _newKey() async {
    final r = await _ask('Criar chave nova', [('Seu nome ou da sua empresa', false)],
        ok: 'Criar',
        note: 'Apps assinados com a chave antiga não atualizam com a nova (precisa desinstalar). '
            'A antiga fica guardada no aparelho. Faça um backup da nova depois.');
    if (r == null) return;
    await _run(() async {
      await ApkBuilder.instance.newKey(r[0]);
      _snack('Chave nova criada.');
    });
  }

  Future<void> _export() async {
    final r = await _ask('Backup da chave (.p12)', [('Senha do backup', true), ('Repita a senha', true)],
        ok: 'Salvar', note: 'Guarde o arquivo e a senha em lugar seguro. Sem eles você não consegue atualizar seus apps.');
    if (r == null) return;
    if (r[0].length < 6) return _snack('Use uma senha com 6 ou mais caracteres.');
    if (r[0] != r[1]) return _snack('As senhas não conferem.');
    await _run(() async {
      final bytes = await ApkBuilder.instance.exportKey(r[0]);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Salvar backup da chave',
        fileName: 'chave_criador_apps.p12',
        bytes: bytes,
      );
      _snack(path == null ? 'Backup cancelado.' : 'Backup salvo.');
    });
  }

  Future<void> _import() async {
    final f = (await FilePicker.platform.pickFiles(type: FileType.any, withData: true))?.files.single;
    if (f?.bytes == null) return;
    final r = await _ask('Usar a chave de "${f!.name}"', [('Senha do arquivo', true), ('Senha da chave (se for outra)', true)],
        ok: 'Usar', note: 'Aceita .p12/.pfx (e .jks/.bks quando o aparelho suporta). A chave atual fica guardada como "antiga".');
    if (r == null) return;
    await _run(() async {
      final alias = await ApkBuilder.instance.importKey(f.bytes!, r[0], keyPassword: r[1].isEmpty ? null : r[1]);
      _snack('Pronto: os próximos APKs usam a chave "$alias".');
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final i = _info;
    return Scaffold(
      appBar: AppBar(title: const Text('Chave de assinatura')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: i == null
                ? const Center(child: CircularProgressIndicator())
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.key, color: cs.primary),
                      const SizedBox(width: 10),
                      Text(i['sha256'] == null ? 'Ainda sem chave' : 'Chave em uso',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ]),
                    const SizedBox(height: 10),
                    if (i['sha256'] == null)
                      const Text('Uma chave só sua é criada neste aparelho no primeiro APK (ou toque em "Criar chave nova").')
                    else ...[
                      if (i['subject'] != null) Text('Dono: ${i['subject']}'),
                      if (i['until'] != null) Text('Válida até: ${i['until']}'),
                      const SizedBox(height: 6),
                      const Text('SHA-256 do certificado:', style: TextStyle(fontSize: 12)),
                      SelectableText('${i['sha256']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                    ],
                  ]),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Todos os APKs gerados aqui são assinados com esta chave. Para publicar e atualizar um app, use sempre a mesma chave. '
          'Ela fica só neste aparelho: nunca vai para a IA nem para a internet.',
          style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        if (_busy) const LinearProgressIndicator(),
        FilledButton.icon(onPressed: _busy ? null : _export, icon: const Icon(Icons.save_alt), label: const Text('Fazer backup (.p12)')),
        const SizedBox(height: 10),
        OutlinedButton.icon(
            onPressed: _busy ? null : _import, icon: const Icon(Icons.file_open_outlined), label: const Text('Usar uma chave minha')),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: _busy ? null : _newKey, icon: const Icon(Icons.autorenew), label: const Text('Criar chave nova')),
      ]),
    );
  }
}
