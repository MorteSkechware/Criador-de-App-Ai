import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Repositório oficial do Criador (as abas Equipe/Changelog/Builds leem daqui).
const githubRepo = 'MorteSkechware/Criador-de-App-Ai';

class GhContributor {
  GhContributor({required this.login, required this.avatar, required this.contributions, required this.url, this.bot = false});
  final String login, avatar, url;
  final int contributions;
  final bool bot;

  factory GhContributor.fromJson(Map<String, dynamic> j) => GhContributor(
        login: '${j['login'] ?? '?'}',
        avatar: '${j['avatar_url'] ?? ''}',
        contributions: (j['contributions'] as num?)?.toInt() ?? 0,
        url: '${j['html_url'] ?? ''}',
        bot: j['type'] == 'Bot',
      );
}

class GhCommit {
  GhCommit({required this.sha, required this.title, required this.body, required this.author, required this.avatar, required this.date, required this.url});
  final String sha, title, body, author, avatar, url;
  final DateTime? date;
  String get short => sha.length > 7 ? sha.substring(0, 7) : sha;

  factory GhCommit.fromJson(Map<String, dynamic> j) {
    final c = (j['commit'] as Map?) ?? const {};
    final a = (c['author'] as Map?) ?? const {};
    final user = j['author'] as Map?; // null quando o e-mail não é de uma conta do GitHub
    final msg = '${c['message'] ?? ''}'.trim();
    final nl = msg.indexOf('\n');
    // tira as linhas de coautoria/sessão do corpo
    final body = nl < 0
        ? ''
        : msg
            .substring(nl + 1)
            .split('\n')
            .where((l) => !l.startsWith('Co-Authored-By:') && !l.startsWith('Claude-Session:'))
            .join('\n')
            .trim();
    return GhCommit(
      sha: '${j['sha'] ?? ''}',
      title: nl < 0 ? msg : msg.substring(0, nl).trim(),
      body: body,
      author: '${user?['login'] ?? a['name'] ?? '?'}',
      avatar: '${user?['avatar_url'] ?? ''}',
      date: DateTime.tryParse('${a['date'] ?? ''}')?.toLocal(),
      url: '${j['html_url'] ?? ''}',
    );
  }
}

class GhBuild {
  GhBuild({required this.id, required this.number, required this.name, required this.title, required this.status, required this.conclusion, required this.sha, required this.date, required this.url});
  final int id, number;
  final String name, title, status, sha, url;
  final String? conclusion;
  final DateTime? date;
  String get short => sha.length > 7 ? sha.substring(0, 7) : sha;
  bool get running => status != 'completed';
  bool get ok => conclusion == 'success';

  factory GhBuild.fromJson(Map<String, dynamic> j) => GhBuild(
        id: (j['id'] as num?)?.toInt() ?? 0,
        number: (j['run_number'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        title: '${j['display_title'] ?? ''}'.split('\n').first,
        status: '${j['status'] ?? ''}',
        conclusion: j['conclusion'] as String?,
        sha: '${j['head_sha'] ?? ''}',
        date: DateTime.tryParse('${j['created_at'] ?? ''}')?.toLocal(),
        url: '${j['html_url'] ?? ''}',
      );
}

/// Resultado de um pedido: os dados (da rede ou do cache) e, se deu errado, a mensagem.
class GhResult<T> {
  GhResult(this.data, {this.error, this.fromCache = false, this.savedAt});
  final List<T> data;
  final String? error;
  final bool fromCache;
  final DateTime? savedAt;
}

/// Lê colaboradores, commits e builds pela API pública do GitHub (sem token).
/// Nunca lança exceção: sem internet, limite da API ou repositório privado viram [GhResult.error],
/// e a última resposta boa é guardada para mostrar offline.
class GithubService {
  GithubService({http.Client? client, this.repo = githubRepo, this.timeout = const Duration(seconds: 12)}) : _client = client ?? http.Client();
  final http.Client _client;
  final String repo;
  final Duration timeout;

  static const _ttl = Duration(minutes: 10); // a API sem token permite 60 pedidos por hora

  Future<GhResult<GhContributor>> contributors({bool force = false}) =>
      _get('contributors?per_page=100', GhContributor.fromJson, force: force);

  Future<GhResult<GhCommit>> commits({bool force = false}) => _get('commits?per_page=40', GhCommit.fromJson, force: force);

  Future<GhResult<GhBuild>> builds({bool force = false}) =>
      _get('actions/runs?per_page=30', GhBuild.fromJson, force: force, listKey: 'workflow_runs');

  Future<GhResult<T>> _get<T>(String path, T Function(Map<String, dynamic>) parse, {bool force = false, String? listKey}) async {
    final key = 'gh:$repo:$path';
    SharedPreferences? prefs;
    String? cached;
    DateTime? savedAt;
    try {
      prefs = await SharedPreferences.getInstance();
      cached = prefs.getString(key);
      savedAt = DateTime.tryParse(prefs.getString('$key:at') ?? '');
    } catch (_) {}

    List<T> decode(String body) {
      final j = jsonDecode(body);
      final list = listKey == null ? j : (j as Map)[listKey];
      return [
        for (final e in (list as List? ?? const []))
          if (e is Map<String, dynamic>) parse(e),
      ];
    }

    GhResult<T> fallback(String error) {
      if (cached != null) {
        try {
          return GhResult(decode(cached), error: error, fromCache: true, savedAt: savedAt);
        } catch (_) {}
      }
      return GhResult(<T>[], error: error);
    }

    // cache novo o bastante: não gasta pedido
    if (!force && cached != null && savedAt != null && DateTime.now().difference(savedAt) < _ttl) {
      try {
        return GhResult(decode(cached), fromCache: true, savedAt: savedAt);
      } catch (_) {}
    }

    try {
      final r = await _client.get(Uri.parse('https://api.github.com/repos/$repo/$path'), headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'CriadorDeAppsIA',
      }).timeout(timeout);
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes);
        final data = decode(body);
        try {
          await prefs?.setString(key, body);
          await prefs?.setString('$key:at', DateTime.now().toIso8601String());
        } catch (_) {}
        return GhResult(data);
      }
      if (r.statusCode == 204) return GhResult(<T>[]); // repositório vazio
      if (r.statusCode == 404) return fallback('Repositório não encontrado ou privado. Ele precisa ser público para aparecer aqui.');
      if (r.statusCode == 403 || r.statusCode == 429) {
        final reset = int.tryParse(r.headers['x-ratelimit-reset'] ?? '');
        final when = reset == null ? '' : ' Tente de novo depois das ${_hm(DateTime.fromMillisecondsSinceEpoch(reset * 1000))}.';
        return fallback('O GitHub limitou os pedidos (60 por hora sem login).$when');
      }
      return fallback('O GitHub respondeu com erro ${r.statusCode}.');
    } on TimeoutException {
      return fallback('A conexão demorou demais. Verifique a internet.');
    } on SocketException {
      return fallback('Sem internet.');
    } on http.ClientException {
      return fallback('Sem internet.');
    } on FormatException {
      return fallback('Resposta inesperada do GitHub.');
    } catch (e) {
      return fallback('Não deu para carregar ($e).');
    }
  }

  static String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
