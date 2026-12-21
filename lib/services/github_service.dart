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
  GhBuild({
    required this.id,
    required this.number,
    required this.name,
    required this.title,
    required this.status,
    required this.conclusion,
    required this.sha,
    required this.date,
    required this.url,
    this.message = '',
    this.branch = '',
    this.event = '',
    this.author = '',
    this.updated,
  });
  final int id, number;
  final String name, title, status, sha, url;

  /// Mensagem completa do commit, ramo (main), o que disparou (push, pull_request) e quem fez o commit.
  final String message, branch, event, author;
  final String? conclusion;
  final DateTime? date, updated;

  /// Quanto tempo o build levou (null enquanto roda).
  Duration? get duration => running || date == null || updated == null ? null : updated!.difference(date!);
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
        message: '${(j['head_commit'] as Map?)?['message'] ?? ''}'.trim(),
        branch: '${j['head_branch'] ?? ''}',
        event: '${j['event'] ?? ''}',
        author: '${((j['head_commit'] as Map?)?['author'] as Map?)?['name'] ?? ''}',
        updated: DateTime.tryParse('${j['updated_at'] ?? ''}')?.toLocal(),
      );
}

/// APK publicado na release "ultima-versao" (o workflow troca a cada push no main). Baixar não precisa de login.
class GhRelease {
  GhRelease({required this.sha, required this.apkUrl, required this.size, required this.date});
  final String sha, apkUrl;
  final int size;
  final DateTime? date;

  /// Este APK saiu deste build (mesmo commit)?
  bool isFrom(GhBuild b) => sha.isNotEmpty && b.sha.isNotEmpty && (sha.startsWith(b.sha) || b.sha.startsWith(sha));

  static GhRelease? fromJson(Map<String, dynamic> j) {
    final assets = (j['assets'] as List? ?? const []).whereType<Map>();
    final apk = assets.where((a) => '${a['name']}'.toLowerCase().endsWith('.apk')).firstOrNull;
    if (apk == null) return null;
    return GhRelease(
      sha: '${j['target_commitish'] ?? ''}',
      apkUrl: '${apk['browser_download_url'] ?? ''}',
      size: (apk['size'] as num?)?.toInt() ?? 0,
      date: DateTime.tryParse('${j['published_at'] ?? ''}')?.toLocal(),
    );
  }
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
  GithubService({http.Client? client, this.repo = githubRepo, this.timeout = const Duration(seconds: 30)}) : _client = client ?? http.Client();
  final http.Client _client;
  final String repo;
  final Duration timeout;

  static const _ttl = Duration(minutes: 10); // a API sem token permite 60 pedidos por hora

  Future<GhResult<GhContributor>> contributors({bool force = false}) =>
      _get('contributors?per_page=100', GhContributor.fromJson, force: force);

  Future<GhResult<GhCommit>> commits({bool force = false}) => _get('commits?per_page=30', GhCommit.fromJson, force: force);

  /// Só as builds do APK (workflow build-apk.yml), sem as "pages build and deployment" do site.
  Future<GhResult<GhBuild>> builds({bool force = false}) =>
      _get('actions/workflows/build-apk.yml/runs?per_page=15', GhBuild.fromJson, force: force, listKey: 'workflow_runs');

  /// Tag da release que o workflow "Build APK" publica a cada push no main.
  static const releaseTag = 'ultima-versao';

  /// APK mais novo publicado (null sem internet, sem release ou sem APK).
  Future<GhRelease?> latestApk({bool force = false}) async {
    // passa pelo mesmo cache com ETag dos outros pedidos (não gasta o limite de 60 por hora à toa)
    final r = await _get('releases/tags/$releaseTag', (j) => GhRelease.fromJson(j), force: force, single: true);
    return r.data.firstOrNull;
  }

  /// Baixa [url] para [to], avisando o progresso (0 a 1; null quando o tamanho é desconhecido).
  Future<File> download(String url, File to, {void Function(double? progress)? onProgress}) async {
    final res = await _client.send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = 'CriadorDeAppsIA');
    if (res.statusCode != 200) throw HttpException('O GitHub respondeu com erro ${res.statusCode}.');
    await to.parent.create(recursive: true);
    final tmp = File('${to.path}.part');
    final sink = tmp.openWrite();
    var got = 0;
    final total = res.contentLength;
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total == null || total == 0 ? null : got / total);
      }
    } finally {
      await sink.close();
    }
    if (await to.exists()) await to.delete();
    return tmp.rename(to.path);
  }

  Future<GhResult<T>> _get<T>(String path, T? Function(Map<String, dynamic>) parse, {bool force = false, String? listKey, bool single = false}) async {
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
      final list = single ? [j] : (listKey == null ? j : (j as Map)[listKey]);
      return [
        for (final e in (list as List? ?? const []))
          if (e is Map<String, dynamic>)
            if (parse(e) case final T x) x,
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
      // ETag: se nada mudou o GitHub responde 304, que não conta no limite de 60 pedidos por hora
      final etag = cached == null ? null : prefs?.getString('$key:etag');
      Future<http.Response> send() => _client.get(Uri.parse('https://api.github.com/repos/$repo/$path'), headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'CriadorDeAppsIA',
        if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
      }).timeout(timeout);
      http.Response r;
      try {
        r = await send();
      } on TimeoutException {
        r = await send(); // internet lenta: tenta mais uma vez antes de mostrar o erro
      }
      if (r.statusCode == 304 && cached != null) {
        try {
          await prefs?.setString('$key:at', DateTime.now().toIso8601String());
          return GhResult(decode(cached));
        } catch (_) {}
      }
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes);
        final data = decode(body);
        try {
          await prefs?.setString(key, body);
          await prefs?.setString('$key:at', DateTime.now().toIso8601String());
          final tag = r.headers['etag'];
          if (tag != null) await prefs?.setString('$key:etag', tag);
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
