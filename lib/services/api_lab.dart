import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

// "Laboratório de API" (ideias do NodeLab, reescritas para o Criador):
// - testar qualquer API de verdade (GET/POST/PUT/PATCH/DELETE), ver status, tempo, cabeçalhos e JSON;
// - um servidor de teste dentro do aparelho, sem internet, que responde igual ao servidor gerado;
// - gerar um servidor Node.js (Express) completo para o app criado: package.json, server.js, .env, README.
// No NodeLab o "teste" era falso (só 3 rotas fixas de produtos) e o PUT/DELETE gerado não fazia nada.
// Aqui as rotas saem dos recursos que a pessoa escolhe e o CRUD gerado funciona de verdade.

const apiMethods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'];

/// Módulo do npm que o servidor gerado pode usar.
class NodeModule {
  const NodeModule(this.id, this.version, this.category, this.summary, {this.core = false});
  final String id;
  final String version;
  final String category;
  final String summary;
  final bool core;
}

class NodeModules {
  static const all = <NodeModule>[
    NodeModule('express', '^4.21.2', 'Base', 'Servidor e rotas REST', core: true),
    NodeModule('cors', '^2.8.5', 'Segurança', 'Deixa o app Android e sites chamarem a API'),
    NodeModule('dotenv', '^16.4.7', 'Base', 'Porta e segredos no arquivo .env'),
    NodeModule('helmet', '^8.0.0', 'Segurança', 'Cabeçalhos HTTP de proteção'),
    NodeModule('morgan', '^1.10.0', 'Logs', 'Mostra cada chamada no terminal'),
    NodeModule('zod', '^3.23.8', 'Validação', 'Recusa dados faltando ou errados no POST/PUT'),
    NodeModule('uuid', '^11.0.5', 'Utilitários', 'IDs únicos automáticos'),
    NodeModule('jsonwebtoken', '^9.0.2', 'Segurança', 'Login com token: só quem entrou cria, edita e apaga'),
  ];
  static const defaults = {'express', 'cors', 'dotenv'};
  static NodeModule? byId(String id) => all.where((m) => m.id == id).firstOrNull;
}

/// Uma coleção da API (ex.: produtos), com os campos de cada item.
class ApiResource {
  ApiResource(this.name, this.fields, {Set<String>? required}) : required = required ?? {};
  String name;
  List<String> fields;
  Set<String> required;

  Map<String, dynamic> toJson() => {'name': name, 'fields': fields, 'required': required.toList()};
  factory ApiResource.fromJson(Map<String, dynamic> j) => ApiResource(
    '${j['name'] ?? ''}',
    [for (final f in (j['fields'] as List? ?? [])) '$f'],
    required: {for (final f in (j['required'] as List? ?? [])) '$f'},
  );
}

/// Rota extra, fora do CRUD (ex.: GET /status).
class ApiEndpoint {
  ApiEndpoint(this.method, this.path, [this.description = '']);
  String method;
  String path;
  String description;
  Map<String, dynamic> toJson() => {'method': method, 'path': path, 'description': description};
  factory ApiEndpoint.fromJson(Map<String, dynamic> j) =>
      ApiEndpoint('${j['method'] ?? 'GET'}', '${j['path'] ?? '/'}', '${j['description'] ?? ''}');
}

/// O que a pessoa escolhe para o servidor.
class ApiServerSpec {
  ApiServerSpec({
    this.name = 'minha-api',
    this.basePath = '/api',
    this.port = 3000,
    Set<String>? modules,
    List<ApiResource>? resources,
    List<ApiEndpoint>? extra,
  }) : modules = modules ?? {...NodeModules.defaults},
       resources = resources ?? [ApiResource('produtos', ['titulo', 'descricao', 'preco'], required: {'titulo'})],
       extra = extra ?? [];

  String name;
  String basePath;
  int port;
  Set<String> modules;
  List<ApiResource> resources;
  List<ApiEndpoint> extra;

  bool has(String id) => modules.contains(id);

  /// Caminho base sempre com "/" no começo e sem "/" no fim ("" = raiz).
  String get base {
    var b = basePath.trim();
    if (b.isEmpty || b == '/') return '';
    if (!b.startsWith('/')) b = '/$b';
    return b.replaceAll(RegExp(r'/+$'), '');
  }

  /// Nome que o npm aceita.
  String get packageName {
    final n = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]+'), '-').replaceAll(RegExp(r'^[-._]+|-+$'), '');
    return n.isEmpty ? 'minha-api' : n;
  }

  /// Rotas que o servidor vai ter, na ordem em que aparecem no server.js.
  List<ApiEndpoint> get routes => [
    ApiEndpoint('GET', '$base/saude', 'Ver se a API está no ar'),
    if (has('jsonwebtoken')) ApiEndpoint('POST', '$base/login', 'Entrar e receber o token'),
    for (final r in resources) ...[
      ApiEndpoint('GET', '$base/${r.name}', 'Listar ${r.name}'),
      ApiEndpoint('GET', '$base/${r.name}/:id', 'Buscar um item'),
      ApiEndpoint('POST', '$base/${r.name}', 'Criar item'),
      ApiEndpoint('PUT', '$base/${r.name}/:id', 'Atualizar item'),
      ApiEndpoint('DELETE', '$base/${r.name}/:id', 'Apagar item'),
    ],
    for (final e in extra) ApiEndpoint(e.method.toUpperCase(), '$base${_slash(e.path)}', e.description),
  ];

  /// Problemas que impedem de gerar (vazio = pode gerar).
  List<String> problems() {
    final out = <String>[];
    final ident = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
    final seen = <String>{};
    if (port < 1 || port > 65535) out.add('Porta deve ficar entre 1 e 65535.');
    if (resources.isEmpty && extra.isEmpty) out.add('Adicione pelo menos uma coleção ou rota.');
    for (final r in resources) {
      if (!RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(r.name)) {
        out.add('Coleção "${r.name}": use letras minúsculas, números, "-" ou "_".');
      }
      if (!seen.add(r.name)) out.add('Coleção "${r.name}" repetida.');
      for (final f in r.fields) {
        if (!ident.hasMatch(f)) out.add('Campo "$f" em ${r.name}: use só letras, números e "_".');
        if (f == 'id') out.add('Campo "id" em ${r.name} já é criado sozinho.');
      }
    }
    for (final e in extra) {
      if (!apiMethods.contains(e.method.toUpperCase())) out.add('Método "${e.method}" não existe.');
      if (!RegExp(r'^/?[A-Za-z0-9_\-/:.]*$').hasMatch(e.path)) out.add('Rota "${e.path}" tem caracteres inválidos.');
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'basePath': basePath,
    'port': port,
    'modules': modules.toList(),
    'resources': [for (final r in resources) r.toJson()],
    'extra': [for (final e in extra) e.toJson()],
  };

  factory ApiServerSpec.fromJson(Map<String, dynamic> j) => ApiServerSpec(
    name: '${j['name'] ?? 'minha-api'}',
    basePath: '${j['basePath'] ?? '/api'}',
    port: (j['port'] as num?)?.toInt() ?? 3000,
    modules: {'express', for (final m in (j['modules'] as List? ?? [])) '$m'},
    resources: [for (final r in (j['resources'] as List? ?? [])) ApiResource.fromJson(Map<String, dynamic>.from(r as Map))],
    extra: [for (final e in (j['extra'] as List? ?? [])) ApiEndpoint.fromJson(Map<String, dynamic>.from(e as Map))],
  );
}

String _slash(String p) => p.startsWith('/') ? p : '/$p';
String _js(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll('\n', ' ');

/// Gera os arquivos do servidor Node.js (Express).
class NodeServerGenerator {
  static Map<String, String> files(ApiServerSpec s) => {
    'package.json': packageJson(s),
    'server.js': serverJs(s),
    '.env.example': envFile(s),
    '.gitignore': 'node_modules/\n.env\ndados.json\n',
    'README.md': readme(s),
  };

  static String packageJson(ApiServerSpec s) {
    final deps = <String, String>{
      for (final m in NodeModules.all)
        if (m.core || s.has(m.id)) m.id: m.version,
    };
    return const JsonEncoder.withIndent('  ').convert({
      'name': s.packageName,
      'version': '1.0.0',
      'description': 'API criada no Criador de Apps IA',
      'main': 'server.js',
      'scripts': {'start': 'node server.js', 'dev': 'node --watch server.js'},
      'dependencies': deps,
    });
  }

  static String envFile(ApiServerSpec s) => [
    '# Copie para .env e ajuste',
    'PORT=${s.port}',
    if (s.has('jsonwebtoken')) ...['JWT_SECRET=troque-esta-chave', 'API_USER=admin', 'API_PASS=troque-esta-senha'],
    '',
  ].join('\n');

  static String serverJs(ApiServerSpec s) {
    final b = StringBuffer();
    final base = s.base;
    final auth = s.has('jsonwebtoken') ? 'autenticar, ' : '';
    b.writeln('// ${s.packageName}: API gerada pelo Criador de Apps IA');
    b.writeln('// Rodar: npm install && npm start');
    if (s.has('dotenv')) b.writeln("require('dotenv').config();");
    b.writeln("const fs = require('fs');");
    b.writeln("const path = require('path');");
    b.writeln("const express = require('express');");
    if (s.has('cors')) b.writeln("const cors = require('cors');");
    if (s.has('helmet')) b.writeln("const helmet = require('helmet');");
    if (s.has('morgan')) b.writeln("const morgan = require('morgan');");
    if (s.has('zod')) b.writeln("const { z } = require('zod');");
    if (s.has('uuid')) b.writeln("const { v4: uuidv4 } = require('uuid');");
    if (s.has('jsonwebtoken')) b.writeln("const jwt = require('jsonwebtoken');");
    b.writeln();
    b.writeln('const app = express();');
    b.writeln('const PORT = process.env.PORT || ${s.port};');
    if (s.has('helmet')) b.writeln('app.use(helmet());');
    if (s.has('cors')) b.writeln('app.use(cors());');
    if (s.has('morgan')) b.writeln("app.use(morgan('dev'));");
    b.writeln('app.use(express.json());');
    b.writeln();
    b.writeln('// Dados salvos no arquivo dados.json (continua lá depois de reiniciar)');
    b.writeln("const ARQUIVO = path.join(__dirname, 'dados.json');");
    b.writeln('let banco = {};');
    b.writeln("try { banco = JSON.parse(fs.readFileSync(ARQUIVO, 'utf8')); } catch (e) { banco = {}; }");
    b.writeln('for (const c of [${s.resources.map((r) => "'${r.name}'").join(', ')}]) banco[c] = banco[c] || [];');
    b.writeln('function salvar() { fs.writeFileSync(ARQUIVO, JSON.stringify(banco, null, 2)); }');
    if (s.has('uuid')) {
      b.writeln('const novoId = () => uuidv4();');
    } else {
      b.writeln('let ultimoId = Date.now();');
      b.writeln('const novoId = () => String(++ultimoId);');
    }
    if (s.has('jsonwebtoken')) {
      b.writeln();
      b.writeln("const JWT_SECRET = process.env.JWT_SECRET || 'troque-esta-chave';");
      b.writeln("app.post('$base/login', (req, res) => {");
      b.writeln('  const { usuario, senha } = req.body || {};');
      b.writeln("  if (usuario !== (process.env.API_USER || 'admin') || senha !== (process.env.API_PASS || 'admin')) {");
      b.writeln("    return res.status(401).json({ erro: 'Usuário ou senha errados' });");
      b.writeln('  }');
      b.writeln("  res.json({ token: jwt.sign({ usuario }, JWT_SECRET, { expiresIn: '7d' }) });");
      b.writeln('});');
      b.writeln('function autenticar(req, res, next) {');
      b.writeln("  const token = (req.headers.authorization || '').replace(/^Bearer /, '');");
      b.writeln("  if (!token) return res.status(401).json({ erro: 'Token ausente. Faça POST $base/login' });");
      b.writeln('  try { req.usuario = jwt.verify(token, JWT_SECRET); next(); }');
      b.writeln("  catch (e) { res.status(403).json({ erro: 'Token inválido' }); }");
      b.writeln('}');
    }
    b.writeln();
    b.writeln("app.get('$base/saude', (req, res) => {");
    b.writeln("  res.json({ status: 'online', api: '${_js(s.packageName)}', colecoes: Object.keys(banco), hora: new Date().toISOString() });");
    b.writeln('});');

    for (final r in s.resources) {
      final c = r.name;
      final route = '$base/$c';
      final fields = r.fields;
      b.writeln();
      b.writeln('// ---------- $c ----------');
      if (s.has('zod')) {
        b.writeln('const schema_${_ident(c)} = z.object({');
        for (final f in fields) {
          b.writeln('  $f: z.any()${r.required.contains(f) ? ".refine(v => v !== undefined && v !== null && v !== '', 'obrigatório')" : '.optional()'},');
        }
        b.writeln('});');
      }
      b.writeln('function pegar_${_ident(c)}(body) {');
      b.writeln('  const item = {};');
      b.writeln('  for (const k of [${fields.map((f) => "'$f'").join(', ')}]) if (body[k] !== undefined) item[k] = body[k];');
      b.writeln('  return item;');
      b.writeln('}');
      b.writeln("app.get('$route', (req, res) => {");
      b.writeln('  let lista = banco.$c;');
      b.writeln('  // filtro simples: ?campo=valor');
      b.writeln('  for (const [k, v] of Object.entries(req.query)) lista = lista.filter(i => String(i[k]) === String(v));');
      b.writeln('  res.json({ total: lista.length, dados: lista });');
      b.writeln('});');
      b.writeln("app.get('$route/:id', (req, res) => {");
      b.writeln('  const item = banco.$c.find(i => i.id === req.params.id);');
      b.writeln("  if (!item) return res.status(404).json({ erro: 'Não encontrado' });");
      b.writeln('  res.json(item);');
      b.writeln('});');
      b.writeln("app.post('$route', $auth(req, res) => {");
      b.writeln('  const body = req.body || {};');
      if (s.has('zod')) {
        b.writeln('  const v = schema_${_ident(c)}.safeParse(body);');
        b.writeln("  if (!v.success) return res.status(400).json({ erro: 'Dados inválidos', detalhes: v.error.flatten().fieldErrors });");
      } else if (r.required.isNotEmpty) {
        b.writeln("  const faltando = [${r.required.map((f) => "'$f'").join(', ')}].filter(k => body[k] === undefined || body[k] === null || body[k] === '');");
        b.writeln("  if (faltando.length) return res.status(400).json({ erro: 'Campos obrigatórios: ' + faltando.join(', ') });");
      }
      b.writeln('  const item = { id: novoId(), ...pegar_${_ident(c)}(body), criadoEm: new Date().toISOString() };');
      b.writeln('  banco.$c.push(item);');
      b.writeln('  salvar();');
      b.writeln('  res.status(201).json(item);');
      b.writeln('});');
      b.writeln("app.put('$route/:id', $auth(req, res) => {");
      b.writeln('  const i = banco.$c.findIndex(x => x.id === req.params.id);');
      b.writeln("  if (i < 0) return res.status(404).json({ erro: 'Não encontrado' });");
      b.writeln('  banco.$c[i] = { ...banco.$c[i], ...pegar_${_ident(c)}(req.body || {}), atualizadoEm: new Date().toISOString() };');
      b.writeln('  salvar();');
      b.writeln('  res.json(banco.$c[i]);');
      b.writeln('});');
      b.writeln("app.delete('$route/:id', $auth(req, res) => {");
      b.writeln('  const antes = banco.$c.length;');
      b.writeln('  banco.$c = banco.$c.filter(x => x.id !== req.params.id);');
      b.writeln("  if (banco.$c.length === antes) return res.status(404).json({ erro: 'Não encontrado' });");
      b.writeln('  salvar();');
      b.writeln("  res.json({ apagado: req.params.id });");
      b.writeln('});');
    }

    if (s.extra.isNotEmpty) {
      b.writeln();
      b.writeln('// ---------- rotas extras (complete a lógica) ----------');
      for (final e in s.extra) {
        final p = '$base${_slash(e.path)}';
        b.writeln("app.${e.method.toLowerCase()}('$p', (req, res) => {");
        b.writeln("  res.json({ rota: '$p', descricao: '${_js(e.description)}', params: req.params, query: req.query, body: req.body || null });");
        b.writeln('});');
      }
    }
    b.writeln();
    b.writeln("app.use((req, res) => res.status(404).json({ erro: 'Rota ' + req.method + ' ' + req.path + ' não existe' }));");
    b.writeln();
    b.writeln("app.listen(PORT, '0.0.0.0', () => console.log('API no ar: http://localhost:' + PORT + '$base/saude'));");
    return b.toString();
  }

  static String _ident(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');

  static String readme(ApiServerSpec s) {
    final b = StringBuffer();
    b.writeln('# ${s.packageName}');
    b.writeln();
    b.writeln('API Node.js gerada pelo Criador de Apps IA.');
    b.writeln();
    b.writeln('## Rodar');
    b.writeln();
    b.writeln('No PC (ou no Termux: `pkg install nodejs`):');
    b.writeln();
    b.writeln('```');
    b.writeln('npm install');
    b.writeln('cp .env.example .env');
    b.writeln('npm start');
    b.writeln('```');
    b.writeln();
    b.writeln('No app Android, use o IP do PC na mesma rede Wi-Fi (ex.: `http://192.168.0.10:${s.port}${s.base}`), não `localhost`.');
    b.writeln('Em HTTP sem "s", o app precisa de `android:usesCleartextTraffic="true"` no manifesto.');
    b.writeln();
    b.writeln('## Rotas');
    b.writeln();
    for (final e in s.routes) {
      b.writeln('- `${e.method} ${e.path}` ${e.description}');
    }
    if (s.has('jsonwebtoken')) {
      b.writeln();
      b.writeln('Criar, editar e apagar pedem o cabeçalho `Authorization: Bearer <token>` (pegue o token em `POST ${s.base}/login`).');
    }
    return b.toString();
  }

  /// .zip com a pasta do servidor.
  static Uint8List zip(ApiServerSpec s) {
    final a = Archive();
    for (final e in files(s).entries) {
      final bytes = utf8.encode(e.value);
      a.addFile(ArchiveFile.bytes('${s.packageName}/${e.key}', bytes));
    }
    return Uint8List.fromList(ZipEncoder().encode(a));
  }
}

/// Pedido HTTP (do teste ou do histórico).
class ApiRequest {
  ApiRequest({this.method = 'GET', this.url = '', Map<String, String>? headers, this.body = ''}) : headers = headers ?? {};
  String method;
  String url;
  Map<String, String> headers;
  String body;

  bool get sendsBody => method != 'GET' && method != 'DELETE' && body.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {'method': method, 'url': url, 'headers': headers, 'body': body};
  factory ApiRequest.fromJson(Map<String, dynamic> j) => ApiRequest(
    method: '${j['method'] ?? 'GET'}',
    url: '${j['url'] ?? ''}',
    headers: {for (final e in Map<String, dynamic>.from(j['headers'] as Map? ?? {}).entries) e.key: '${e.value}'},
    body: '${j['body'] ?? ''}',
  );

  /// Mesmo pedido em linha de comando (para mandar a alguém ou testar no PC).
  String toCurl() {
    String q(String s) => "'${s.replaceAll("'", r"'\''")}'";
    final b = StringBuffer('curl -X $method ${q(url)}');
    final h = {...headers};
    if (sendsBody && !h.keys.any((k) => k.toLowerCase() == 'content-type')) h['Content-Type'] = 'application/json';
    for (final e in h.entries) {
      b.write(' \\\n  -H ${q('${e.key}: ${e.value}')}');
    }
    if (sendsBody) b.write(' \\\n  -d ${q(body)}');
    return b.toString();
  }
}

class ApiResponse {
  ApiResponse({required this.status, this.reason = '', this.headers = const {}, this.body = '', this.ms = 0, this.local = false});
  final int status;
  final String reason;
  final Map<String, String> headers;
  final String body;
  final int ms;
  final bool local;

  bool get ok => status >= 200 && status < 300;
  int get size => utf8.encode(body).length;

  /// JSON bonito, ou o texto como veio.
  String get pretty {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(body));
    } catch (_) {
      return body;
    }
  }

  /// Chaves do JSON (até 3 níveis, "dados[].titulo"), para montar os blocos de Mapa/Lista no app.
  List<String> get jsonKeys => ApiLab.jsonKeys(body);
}

class ApiLab {
  static const localHost = 'http://teste.local';

  /// Erro de digitação mais comum antes de chamar.
  static String? checkUrl(String url) {
    final u = Uri.tryParse(url.trim());
    if (url.trim().isEmpty) return 'Digite a URL.';
    if (u == null || !(u.isScheme('http') || u.isScheme('https')) || u.host.isEmpty) {
      return 'A URL deve começar com http:// ou https://';
    }
    return null;
  }

  static List<String> jsonKeys(String body, {int depth = 3}) {
    Object? v;
    try {
      v = jsonDecode(body);
    } catch (_) {
      return [];
    }
    final out = <String>[];
    void walk(Object? o, String prefix, int d) {
      if (d > depth) return;
      if (o is Map) {
        for (final e in o.entries) {
          final k = prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}';
          if (!out.contains(k)) out.add(k);
          walk(e.value, k, d + 1);
        }
      } else if (o is List && o.isNotEmpty) {
        walk(o.first, '$prefix[]', d);
      }
    }

    walk(v, '', 1);
    return out;
  }

  /// Links http(s) usados no projeto (blocos do RequestNetwork, WebView, textos).
  static List<String> urlsIn(String projectJson) {
    final seen = <String>{};
    for (final m in RegExp(r'''https?://[^\s"'\\<>]+''').allMatches(projectJson)) {
      final u = m.group(0)!.replaceAll(RegExp(r'[),.;]+$'), '');
      if (u.contains('schemas.android.com') || u.contains('www.w3.org') || u.contains('apache.org/licenses')) continue;
      seen.add(u);
    }
    return seen.toList();
  }

  /// Chamada de verdade pela internet.
  static Future<ApiResponse> send(ApiRequest r, {http.Client? client, Duration timeout = const Duration(seconds: 30)}) async {
    final c = client ?? http.Client();
    final sw = Stopwatch()..start();
    try {
      final req = http.Request(r.method, Uri.parse(r.url.trim()));
      req.headers.addAll(r.headers);
      if (r.sendsBody) {
        req.headers.putIfAbsent('Content-Type', () => 'application/json; charset=utf-8');
        req.body = r.body;
      }
      final res = await http.Response.fromStream(await c.send(req).timeout(timeout));
      String text;
      try {
        text = utf8.decode(res.bodyBytes);
      } catch (_) {
        text = latin1.decode(res.bodyBytes);
      }
      return ApiResponse(status: res.statusCode, reason: res.reasonPhrase ?? '', headers: res.headers, body: text, ms: sw.elapsedMilliseconds);
    } finally {
      if (client == null) c.close();
    }
  }
}

/// Servidor de teste dentro do aparelho: responde como o server.js gerado, sem internet.
/// Os dados ficam só na memória enquanto a tela está aberta.
class MockApi {
  MockApi(this.spec);
  ApiServerSpec spec;
  final Map<String, List<Map<String, dynamic>>> data = {};
  int _id = 0;
  String? _token;

  List<Map<String, dynamic>> _col(String c) => data.putIfAbsent(c, () => []);

  ApiResponse handle(ApiRequest r) {
    final sw = Stopwatch()..start();
    ApiResponse reply(int code, Object body, [String reason = '']) => ApiResponse(
      status: code,
      reason: reason.isEmpty ? _reason(code) : reason,
      headers: {
        'content-type': 'application/json; charset=utf-8',
        if (spec.has('cors')) 'access-control-allow-origin': '*',
        if (spec.has('helmet')) 'x-content-type-options': 'nosniff',
      },
      body: const JsonEncoder.withIndent('  ').convert(body),
      ms: sw.elapsedMilliseconds,
      local: true,
    );

    final uri = Uri.tryParse(r.url.trim());
    if (uri == null) return reply(400, {'erro': 'URL inválida'});
    final method = r.method.toUpperCase();
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    final base = spec.base;
    Map<String, dynamic> body = {};
    if (r.body.trim().isNotEmpty && method != 'GET' && method != 'DELETE') {
      try {
        final d = jsonDecode(r.body);
        if (d is! Map) return reply(400, {'erro': 'O corpo deve ser um objeto JSON { ... }'});
        body = Map<String, dynamic>.from(d);
      } catch (_) {
        return reply(400, {'erro': 'JSON inválido no corpo'});
      }
    }

    if (method == 'GET' && path == '$base/saude') {
      return reply(200, {'status': 'online', 'api': spec.packageName, 'colecoes': [for (final x in spec.resources) x.name], 'local': true});
    }
    if (spec.has('jsonwebtoken') && method == 'POST' && path == '$base/login') {
      if (body['usuario'] != 'admin' || body['senha'] != 'admin') {
        return reply(401, {'erro': 'Usuário ou senha errados (no teste: admin / admin)'});
      }
      _token = 'teste-${DateTime.now().microsecondsSinceEpoch}';
      return reply(200, {'token': _token});
    }

    for (final res in spec.resources) {
      final root = '$base/${res.name}';
      String? id;
      if (path == root) {
        id = null;
      } else if (path.startsWith('$root/') && !path.substring(root.length + 1).contains('/')) {
        id = Uri.decodeComponent(path.substring(root.length + 1));
      } else {
        continue;
      }
      final writes = method != 'GET';
      if (writes && spec.has('jsonwebtoken')) {
        final auth = r.headers.entries.where((e) => e.key.toLowerCase() == 'authorization').map((e) => e.value).firstOrNull ?? '';
        final t = auth.replaceFirst(RegExp(r'^Bearer\s+'), '');
        if (t.isEmpty) return reply(401, {'erro': 'Token ausente. Faça POST $base/login'});
        if (t != _token) return reply(403, {'erro': 'Token inválido'});
      }
      final col = _col(res.name);
      Map<String, dynamic> pick(Map<String, dynamic> b) => {
        for (final f in res.fields)
          if (b.containsKey(f)) f: b[f],
      };
      final i = id == null ? -1 : col.indexWhere((x) => x['id'] == id);
      switch ((method, id == null)) {
        case ('GET', true):
          var list = col;
          for (final q in uri.queryParameters.entries) {
            list = list.where((x) => '${x[q.key]}' == q.value).toList();
          }
          return reply(200, {'total': list.length, 'dados': list});
        case ('GET', false):
          return i < 0 ? reply(404, {'erro': 'Não encontrado'}) : reply(200, col[i]);
        case ('POST', true):
          final missing = [
            for (final f in res.required)
              if (body[f] == null || body[f] == '') f,
          ];
          if (missing.isNotEmpty) {
            return reply(400, spec.has('zod')
                ? {'erro': 'Dados inválidos', 'detalhes': {for (final f in missing) f: ['obrigatório']}}
                : {'erro': 'Campos obrigatórios: ${missing.join(', ')}'});
          }
          final item = {'id': '${++_id}', ...pick(body), 'criadoEm': DateTime.now().toUtc().toIso8601String()};
          col.add(item);
          return reply(201, item);
        case ('PUT', false):
        case ('PATCH', false):
          if (i < 0) return reply(404, {'erro': 'Não encontrado'});
          col[i] = {...col[i], ...pick(body), 'atualizadoEm': DateTime.now().toUtc().toIso8601String()};
          return reply(200, col[i]);
        case ('DELETE', false):
          if (i < 0) return reply(404, {'erro': 'Não encontrado'});
          col.removeAt(i);
          return reply(200, {'apagado': id});
      }
      return reply(404, {'erro': 'Rota $method ${uri.path} não existe'});
    }

    for (final e in spec.extra) {
      if (e.method.toUpperCase() == method && _match('$base${_slash(e.path)}', path)) {
        return reply(200, {'rota': '$base${_slash(e.path)}', 'descricao': e.description, 'query': uri.queryParameters, 'body': body.isEmpty ? null : body});
      }
    }
    return reply(404, {'erro': 'Rota $method ${uri.path} não existe'});
  }

  static bool _match(String pattern, String path) {
    final a = pattern.replaceAll(RegExp(r'/+$'), '').split('/');
    final b = path.split('/');
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!a[i].startsWith(':') && a[i] != b[i]) return false;
    }
    return true;
  }

  static String _reason(int c) => switch (c) {
    200 => 'OK',
    201 => 'Created',
    400 => 'Bad Request',
    401 => 'Unauthorized',
    403 => 'Forbidden',
    404 => 'Not Found',
    _ => '',
  };
}
