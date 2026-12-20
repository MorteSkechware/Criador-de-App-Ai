import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as pth;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_project.dart';
import '../services/api_lab.dart';

/// "Laboratório de API": testa APIs de verdade (ou no servidor de teste, sem internet)
/// e gera o servidor Node.js que o app vai usar. Com [project], mostra os links que o projeto já usa.
class ApiLabPage extends StatefulWidget {
  const ApiLabPage({super.key, this.project});
  final AppProject? project;

  @override
  State<ApiLabPage> createState() => _ApiLabPageState();
}

class _ApiLabPageState extends State<ApiLabPage> {
  static const _specKey = 'api_lab_spec';
  static const _histKey = 'api_lab_history';

  ApiServerSpec _spec = ApiServerSpec();
  late MockApi _mock = MockApi(_spec);

  // testar
  String _method = 'GET';
  final _url = TextEditingController();
  final _headers = TextEditingController();
  final _body = TextEditingController();
  bool _local = true;
  bool _busy = false;
  ApiResponse? _res;
  String? _error;
  List<ApiRequest> _history = [];
  List<String> _projectUrls = [];

  // servidor
  String _file = 'server.js';

  @override
  void initState() {
    super.initState();
    _url.text = '${ApiLab.localHost}${_spec.base}/saude';
    final p = widget.project;
    if (p != null) {
      try {
        _projectUrls = ApiLab.urlsIn(jsonEncode(p.toJson()));
      } catch (_) {}
      if (_projectUrls.isNotEmpty) {
        _local = false;
        _url.text = _projectUrls.first;
      }
    }
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _headers.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final sp = await SharedPreferences.getInstance();
    try {
      final s = sp.getString(_specKey);
      if (s != null) _spec = ApiServerSpec.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
    } catch (_) {}
    try {
      _history = [for (final h in (jsonDecode(sp.getString(_histKey) ?? '[]') as List)) ApiRequest.fromJson(Map<String, dynamic>.from(h as Map))];
    } catch (_) {}
    if (!mounted) return;
    setState(() => _mock = MockApi(_spec));
  }

  Future<void> _saveSpec() async {
    _mock.spec = _spec;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_specKey, jsonEncode(_spec.toJson()));
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Map<String, String> _parseHeaders() {
    final out = <String, String>{};
    for (final l in _headers.text.split('\n')) {
      final i = l.indexOf(':');
      if (i > 0) out[l.substring(0, i).trim()] = l.substring(i + 1).trim();
    }
    return out;
  }

  ApiRequest _request() => ApiRequest(method: _method, url: _url.text.trim(), headers: _parseHeaders(), body: _body.text);

  Future<void> _send() async {
    final r = _request();
    final bad = ApiLab.checkUrl(r.url);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    if (r.sendsBody) {
      try {
        jsonDecode(r.body);
      } catch (_) {
        // texto que não é JSON também pode ser enviado; só avisa
        _msg('O corpo não é JSON válido. Vai do jeito que está.');
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _local ? _mock.handle(r) : await ApiLab.send(r);
      if (!mounted) return;
      setState(() => _res = res);
      // guarda o token do login para os próximos pedidos
      if (res.ok && r.url.endsWith('/login')) {
        try {
          final t = (jsonDecode(res.body) as Map)['token'];
          if (t is String) {
            final h = _parseHeaders()..removeWhere((k, _) => k.toLowerCase() == 'authorization');
            h['Authorization'] = 'Bearer $t';
            _headers.text = h.entries.map((e) => '${e.key}: ${e.value}').join('\n');
            _msg('Token guardado nos cabeçalhos.');
          }
        } catch (_) {}
      }
      _history.removeWhere((h) => h.method == r.method && h.url == r.url && h.body == r.body);
      _history.insert(0, r);
      if (_history.length > 20) _history = _history.sublist(0, 20);
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_histKey, jsonEncode([for (final h in _history) h.toJson()]));
    } on SocketException catch (e) {
      if (mounted) setState(() => _error = 'Sem conexão com o servidor (${e.message}). Confira a internet e a URL.');
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst(RegExp(r'^\w*Exception: '), ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _use(ApiRequest r) {
    setState(() {
      _method = r.method;
      _url.text = r.url;
      _headers.text = r.headers.entries.map((e) => '${e.key}: ${e.value}').join('\n');
      _body.text = r.body;
      _local = r.url.startsWith(ApiLab.localHost);
    });
  }

  void _useRoute(ApiEndpoint e) {
    final res = _spec.resources.where((x) => e.path.startsWith('${_spec.base}/${x.name}')).firstOrNull;
    final withBody = e.method == 'POST' || e.method == 'PUT' || e.method == 'PATCH';
    String body = '';
    if (e.path.endsWith('/login')) {
      body = '{\n  "usuario": "admin",\n  "senha": "admin"\n}';
    } else if (withBody && res != null) {
      body = const JsonEncoder.withIndent('  ').convert({for (final f in res.fields) f: ''});
    }
    var path = e.path;
    if (path.contains(':id')) {
      final col = res == null ? null : _mock.data[res.name];
      path = path.replaceAll(':id', (col != null && col.isNotEmpty) ? '${col.last['id']}' : '1');
    }
    setState(() {
      _local = true;
      _method = e.method;
      _url.text = '${ApiLab.localHost}$path';
      _body.text = body;
    });
  }

  // ---------------- aba Testar

  Widget _testTab(ColorScheme cs) {
    final r = _res;
    return ListView(
      key: const Key('api_lab_test'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _local,
          onChanged: (v) => setState(() {
            _local = v;
            if (v && !_url.text.startsWith(ApiLab.localHost)) _url.text = '${ApiLab.localHost}${_spec.base}/saude';
          }),
          title: const Text('Servidor de teste (sem internet)'),
          subtitle: Text(_local
              ? 'Responde como o servidor da aba "Servidor Node.js". Os dados somem ao sair.'
              : 'Chamada de verdade pela internet.'),
        ),
        if (_local) ...[
          Text('Rotas do servidor', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in _spec.routes)
                ActionChip(label: Text('${e.method} ${e.path}'), onPressed: () => _useRoute(e)),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (!_local && _projectUrls.isNotEmpty) ...[
          Text('Links do projeto', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final u in _projectUrls.take(12))
                ActionChip(
                  label: Text(u.length > 48 ? '${u.substring(0, 48)}…' : u),
                  onPressed: () => setState(() => _url.text = u),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            DropdownButton<String>(
              value: _method,
              items: [for (final m in apiMethods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) => setState(() => _method = v ?? 'GET'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'URL', isDense: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _headers,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Cabeçalhos (um por linha, Nome: valor)', isDense: true),
        ),
        if (_method != 'GET' && _method != 'DELETE') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _body,
            minLines: 3,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(labelText: 'Corpo (JSON)', alignLabelWithHint: true),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _send,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
                label: Text(_busy ? 'Enviando…' : 'Enviar'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Copiar como curl',
              icon: const Icon(Icons.terminal),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _request().toCurl()));
                _msg('Comando curl copiado.');
              },
            ),
            IconButton(
              tooltip: 'Histórico',
              icon: const Icon(Icons.history),
              onPressed: _history.isEmpty ? null : _showHistory,
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: TextStyle(color: cs.error)),
          ),
        if (r != null) ...[const SizedBox(height: 16), _responseCard(r, cs)],
      ],
    );
  }

  Widget _responseCard(ApiResponse r, ColorScheme cs) {
    final color = r.ok ? Colors.green.shade700 : (r.status >= 500 ? cs.error : Colors.orange.shade800);
    final keys = r.jsonKeys;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: DefaultTabController(
          length: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                    child: Text('${r.status} ${r.reason}', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${r.ms} ms · ${r.size} bytes${r.local ? ' · teste' : ''}')),
                  IconButton(
                    tooltip: 'Copiar resposta',
                    icon: const Icon(Icons.copy),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: r.pretty));
                      _msg('Resposta copiada.');
                    },
                  ),
                ],
              ),
              TabBar(tabs: [const Tab(text: 'Corpo'), Tab(text: 'Cabeçalhos (${r.headers.length})'), Tab(text: 'Chaves (${keys.length})')]),
              SizedBox(
                height: 320,
                child: TabBarView(
                  children: [
                    SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 8),
                      child: SelectableText(r.pretty, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
                    ),
                    ListView(
                      children: [
                        for (final e in r.headers.entries)
                          ListTile(dense: true, title: Text(e.key), subtitle: SelectableText(e.value)),
                      ],
                    ),
                    keys.isEmpty
                        ? const Center(child: Text('A resposta não é JSON.'))
                        : ListView(
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('Use estas chaves nos blocos de Mapa/Lista do app (ex.: Map pegar "titulo"). "[]" é lista.'),
                              ),
                              for (final k in keys)
                                ListTile(
                                  dense: true,
                                  title: Text(k, style: const TextStyle(fontFamily: 'monospace')),
                                  trailing: const Icon(Icons.copy, size: 18),
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: k.split('.').last.replaceAll('[]', '')));
                                    _msg('Chave copiada.');
                                  },
                                ),
                            ],
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showHistory() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final h in _history)
            ListTile(
              leading: Text(h.method, style: const TextStyle(fontWeight: FontWeight.w700)),
              title: Text(h.url, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () {
                Navigator.pop(ctx);
                _use(h);
              },
            ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _history = []);
              (await SharedPreferences.getInstance()).remove(_histKey);
            },
            child: const Text('Limpar histórico'),
          ),
        ],
      ),
    );
  }

  // ---------------- aba Servidor

  Future<void> _editResource([ApiResource? r]) async {
    final name = TextEditingController(text: r?.name ?? '');
    final fields = TextEditingController(text: r?.fields.join(', ') ?? '');
    final req = TextEditingController(text: r?.required.join(', ') ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r == null ? 'Nova coleção' : 'Editar coleção'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Nome (ex.: clientes)')),
              const SizedBox(height: 8),
              TextField(controller: fields, decoration: const InputDecoration(labelText: 'Campos, separados por vírgula')),
              const SizedBox(height: 8),
              TextField(controller: req, decoration: const InputDecoration(labelText: 'Obrigatórios (vírgula)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true) return;
    List<String> split(String s) => [for (final x in s.split(',')) if (x.trim().isNotEmpty) x.trim()];
    final f = split(fields.text);
    final n = ApiResource(name.text.trim().toLowerCase(), f, required: split(req.text).where(f.contains).toSet());
    setState(() {
      if (r == null) {
        _spec.resources.add(n);
      } else {
        _spec.resources[_spec.resources.indexOf(r)] = n;
      }
    });
    _saveSpec();
  }

  Future<void> _addEndpoint() async {
    var method = 'GET';
    final path = TextEditingController(text: '/');
    final desc = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Rota extra'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                value: method,
                isExpanded: true,
                items: [for (final m in apiMethods) DropdownMenuItem(value: m, child: Text(m))],
                onChanged: (v) => set(() => method = v ?? 'GET'),
              ),
              TextField(controller: path, decoration: const InputDecoration(labelText: 'Caminho (ex.: /ranking/:id)')),
              TextField(controller: desc, decoration: const InputDecoration(labelText: 'Para que serve')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Adicionar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _spec.extra.add(ApiEndpoint(method, path.text.trim(), desc.text.trim())));
    _saveSpec();
  }

  Future<void> _exportZip({required bool share}) async {
    final problems = _spec.problems();
    if (problems.isNotEmpty) {
      _msg(problems.first);
      return;
    }
    final bytes = NodeServerGenerator.zip(_spec);
    final name = '${_spec.packageName}.zip';
    try {
      if (share) {
        final f = File(pth.join((await getTemporaryDirectory()).path, name));
        await f.writeAsBytes(bytes);
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
      } else {
        final out = await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
        if (out != null && mounted) _msg('Salvo: $name');
      }
    } catch (e) {
      if (mounted) _msg('$e');
    }
  }

  Widget _serverTab(ColorScheme cs) {
    final s = _spec;
    final problems = s.problems();
    final files = problems.isEmpty ? NodeServerGenerator.files(s) : <String, String>{};
    if (!files.containsKey(_file)) _file = 'server.js';
    return ListView(
      key: const Key('api_lab_server'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        TextFormField(
          initialValue: s.name,
          decoration: const InputDecoration(labelText: 'Nome da API'),
          onChanged: (v) {
            setState(() => s.name = v);
            _saveSpec();
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: s.basePath,
                decoration: const InputDecoration(labelText: 'Caminho base'),
                onChanged: (v) {
                  setState(() => s.basePath = v);
                  _saveSpec();
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: TextFormField(
                initialValue: '${s.port}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Porta'),
                onChanged: (v) {
                  setState(() => s.port = int.tryParse(v) ?? 0);
                  _saveSpec();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Módulos (npm)', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        for (final m in NodeModules.all)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: m.core || s.has(m.id),
            onChanged: m.core
                ? null
                : (v) {
                    setState(() => v == true ? s.modules.add(m.id) : s.modules.remove(m.id));
                    _saveSpec();
                  },
            title: Text('${m.id}  ·  ${m.category}'),
            subtitle: Text(m.summary),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: Text('Coleções (CRUD completo)', style: Theme.of(context).textTheme.titleSmall)),
            TextButton.icon(onPressed: () => _editResource(), icon: const Icon(Icons.add), label: const Text('Coleção')),
          ],
        ),
        for (final r in s.resources)
          Card(
            child: ListTile(
              title: Text('${s.base}/${r.name}'),
              subtitle: Text(r.fields.isEmpty
                  ? 'sem campos'
                  : r.fields.map((f) => r.required.contains(f) ? '$f*' : f).join(', ')),
              onTap: () => _editResource(r),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() => s.resources.remove(r));
                  _saveSpec();
                },
              ),
            ),
          ),
        Row(
          children: [
            Expanded(child: Text('Rotas extras', style: Theme.of(context).textTheme.titleSmall)),
            TextButton.icon(onPressed: _addEndpoint, icon: const Icon(Icons.add), label: const Text('Rota')),
          ],
        ),
        for (final e in [...s.extra])
          ListTile(
            dense: true,
            title: Text('${e.method} ${s.base}${e.path.startsWith('/') ? e.path : '/${e.path}'}'),
            subtitle: e.description.isEmpty ? null : Text(e.description),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                setState(() => s.extra.remove(e));
                _saveSpec();
              },
            ),
          ),
        const SizedBox(height: 12),
        if (problems.isNotEmpty)
          for (final p in problems) Text('• $p', style: TextStyle(color: cs.error))
        else ...[
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(onPressed: () => _exportZip(share: false), icon: const Icon(Icons.save_alt), label: const Text('Salvar .zip')),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(onPressed: () => _exportZip(share: true), icon: const Icon(Icons.share), label: const Text('Compartilhar')),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            children: [
              for (final f in files.keys) ChoiceChip(label: Text(f), selected: _file == f, onSelected: (_) => setState(() => _file = f)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
            child: SelectableText(files[_file] ?? '', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Laboratório de API'),
          bottom: const TabBar(tabs: [Tab(icon: Icon(Icons.send), text: 'Testar'), Tab(icon: Icon(Icons.dns_outlined), text: 'Servidor Node.js')]),
        ),
        body: TabBarView(children: [_testTab(cs), _serverTab(cs)]),
      ),
    );
  }
}
