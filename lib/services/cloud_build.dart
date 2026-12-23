import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

import '../models/app_project.dart';
import 'codegen.dart';

// =============================================================================
// Compilar na nuvem (ideias do ApkCraft, reescritas no Criador):
// o projeto do Criador vira um projeto Gradle, vai num commit só para um repositório
// do GitHub do usuário, o GitHub Actions compila e o Criador baixa o APK e
// assina de novo com a chave dele (instala por cima das builds do celular).
// =============================================================================

/// Uma biblioteca do catálogo (Gradle) com as permissões que ela precisa.
class LibraryModule {
  const LibraryModule(this.id, this.name, this.about, this.deps, {this.perms = const [], this.processors = const [], this.jitpack = false});

  final String id;
  final String name;
  final String about;

  /// Linhas do bloco dependencies (coordenadas Maven).
  final List<String> deps;

  /// annotationProcessor (ex.: Room, Glide).
  final List<String> processors;
  final List<String> perms;

  /// Precisa do repositório jitpack.io.
  final bool jitpack;
}

class LibraryCatalog {
  LibraryCatalog._();

  static const _net = ['android.permission.INTERNET'];

  /// Bibliotecas que funcionam com o Java que o Criador gera (sem Kotlin/Compose).
  static const all = <LibraryModule>[
    LibraryModule('okhttp', 'OkHttp', 'Pedidos HTTP rápidos (APIs, downloads).', ['com.squareup.okhttp3:okhttp:4.12.0'], perms: _net),
    LibraryModule('retrofit', 'Retrofit + Gson', 'APIs REST com classes Java.', [
      'com.squareup.retrofit2:retrofit:2.11.0',
      'com.squareup.retrofit2:converter-gson:2.11.0',
    ], perms: _net),
    LibraryModule('gson', 'Gson', 'Converter JSON em objetos e de volta.', ['com.google.code.gson:gson:2.11.0']),
    LibraryModule(
      'glide',
      'Glide',
      'Imagens da internet com cache.',
      ['com.github.bumptech.glide:glide:4.16.0'],
      processors: ['com.github.bumptech.glide:compiler:4.16.0'],
      perms: _net,
    ),
    LibraryModule('picasso', 'Picasso', 'Carregar imagens da web (simples).', ['com.squareup.picasso:picasso:2.8'], perms: _net),
    LibraryModule('lottie', 'Lottie', 'Animações .json do After Effects.', ['com.airbnb.android:lottie:6.6.2']),
    LibraryModule('circleimageview', 'CircleImageView', 'Foto redonda (perfil).', ['de.hdodenhof:circleimageview:3.1.0']),
    LibraryModule(
      'room',
      'Room',
      'Banco de dados SQLite com classes.',
      ['androidx.room:room-runtime:2.6.1'],
      processors: ['androidx.room:room-compiler:2.6.1'],
    ),
    LibraryModule('work', 'WorkManager', 'Tarefas em segundo plano que sobrevivem ao reinício.', ['androidx.work:work-runtime:2.10.0']),
    LibraryModule('biometric', 'Biometria', 'Entrar com digital ou rosto.', ['androidx.biometric:biometric:1.1.0']),
    LibraryModule('exoplayer', 'Media3 ExoPlayer', 'Tocar vídeo e áudio (inclusive streaming).', [
      'androidx.media3:media3-exoplayer:1.5.1',
      'androidx.media3:media3-ui:1.5.1',
    ], perms: _net),
    LibraryModule(
      'camerax',
      'CameraX',
      'Câmera com prévia e foto.',
      [
        'androidx.camera:camera-core:1.4.1',
        'androidx.camera:camera-camera2:1.4.1',
        'androidx.camera:camera-lifecycle:1.4.1',
        'androidx.camera:camera-view:1.4.1',
      ],
      perms: ['android.permission.CAMERA'],
    ),
    LibraryModule(
      'location',
      'Localização (Google)',
      'Localização precisa com pouca bateria.',
      ['com.google.android.gms:play-services-location:21.3.0'],
      perms: ['android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION'],
    ),
    LibraryModule(
      'admob',
      'AdMob',
      'Anúncios do Google.',
      ['com.google.android.gms:play-services-ads:23.6.0'],
      perms: ['android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE'],
    ),
    LibraryModule(
      'zxing',
      'Leitor de QR Code',
      'Ler e gerar QR Code (ZXing).',
      ['com.journeyapps:zxing-android-embedded:4.3.0'],
      perms: ['android.permission.CAMERA'],
    ),
    LibraryModule(
      'youtube',
      'YouTube Player',
      'Tocar vídeos do YouTube dentro do app (YoutubePlayer do Pro).',
      // a 13 identifica o app para o YouTube; nas anteriores o vídeo abre com "Erro 153"
      ['com.pierfrancescosoffritti.androidyoutubeplayer:core:13.1.0'],
      perms: _net,
    ),
    LibraryModule(
      'maps',
      'Google Maps',
      'Mapa do Google (MapView do Pro). Precisa da sua chave no manifesto.',
      ['com.google.android.gms:play-services-maps:19.0.0'],
      perms: _net,
    ),
    LibraryModule(
      'gauth',
      'Login com Google',
      'Botão "Entrar com Google" (SignInButton do Pro).',
      ['com.google.android.gms:play-services-auth:21.3.0'],
      perms: _net,
    ),
    LibraryModule('mpchart', 'MPAndroidChart', 'Gráficos de linha, barra e pizza.', [
      'com.github.PhilJay:MPAndroidChart:v3.1.0',
    ], jitpack: true),
  ];

  static LibraryModule? byId(String id) => all.where((m) => m.id == id).firstOrNull;

  static List<LibraryModule> pick(Iterable<String> ids) => [
    for (final m in all)
      if (ids.contains(m.id)) m,
  ];
}

/// Monta o projeto Gradle (Android Studio / GitHub Actions) a partir do código que o Criador gera.
class GradleExport {
  GradleExport._();

  static const agp = '8.7.3';
  static const gradle = '8.11.1';
  static const kotlin = '2.0.21';
  static const branch = 'criador-build';
  static const workflowPath = '.github/workflows/criador-build.yml';

  /// Arquivos do projeto Gradle (texto ou bytes). [jars] = bibliotecas locais (nome → classes.jar).
  static Map<String, Object> files(AppProject p, {Iterable<String> modules = const [], Map<String, Uint8List> jars = const {}}) {
    final gen = CodeGen.generate(p);
    // os componentes Lottie/YouTube/Maps/AdView/login Google já pedem a biblioteca deles
    final mods = LibraryCatalog.pick({...modules, ...CodeGen.libModules(p)});
    final out = <String, Object>{};
    for (final e in gen.entries) {
      final k = e.key;
      if (k == 'AndroidManifest.xml') {
        out['app/src/main/AndroidManifest.xml'] = manifest(e.value as String, mods);
      } else if (k.startsWith('src/com/google/gson/') && mods.any((m) => m.deps.any((d) => d.contains('gson')))) {
        continue; // a biblioteca de verdade foi marcada: a versão simplificada daria classe repetida
      } else if (k.startsWith('src/')) {
        out['app/src/main/java/${k.substring(4)}'] = e.value;
      } else {
        out['app/src/main/$k'] = e.value; // res/… e assets/…
      }
    }
    for (final j in jars.entries) {
      out['app/libs/${j.key}.jar'] = j.value;
    }
    for (final j in p.jars.entries) {
      try {
        out['app/libs/${j.key}'] = base64Decode(j.value);
      } catch (_) {} // arquivo estragado: fica de fora
    }
    final kt = p.kotlinFiles.isNotEmpty;
    final androidx = CodeGen.usesAndroidx(p);
    if (p.proguardOn) out['app/proguard-rules.pro'] = proguardRules(p);
    final jitpack = mods.any((m) => m.jitpack);
    out['settings.gradle'] =
        '''
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()${jitpack ? "\n        maven { url 'https://jitpack.io' }" : ''}
    }
}
rootProject.name = '${_groovy(projectName(p.name))}'
include ':app'
''';
    out['build.gradle'] =
        '''
plugins {
    id 'com.android.application' version '$agp' apply false${kt ? "\n    id 'org.jetbrains.kotlin.android' version '$kotlin' apply false" : ''}
}
''';
    out['gradle.properties'] = '''
org.gradle.jvmargs=-Xmx3g -Dfile.encoding=UTF-8
android.useAndroidX=true
android.nonTransitiveRClass=false
android.nonFinalResIds=false
''';
    final deps = <String>[
      if (androidx) ...[
        'androidx.appcompat:appcompat:1.7.0',
        'com.google.android.material:material:1.12.0',
        'androidx.constraintlayout:constraintlayout:2.1.4',
        'androidx.recyclerview:recyclerview:1.3.2',
        'androidx.cardview:cardview:1.0.0',
        'androidx.swiperefreshlayout:swiperefreshlayout:1.1.0',
        'androidx.viewpager:viewpager:1.0.0',
        if (kt) 'androidx.core:core-ktx:1.13.1',
      ],
      for (final m in mods) ...m.deps,
    ];
    final procs = {for (final m in mods) ...m.processors};
    out['app/build.gradle'] =
        '''
plugins {
    id 'com.android.application'${kt ? "\n    id 'org.jetbrains.kotlin.android'" : ''}
}

android {
    namespace '${p.packageName}'
    compileSdk 35

    defaultConfig {
        applicationId '${p.packageName}'
        minSdk 21
        targetSdk 28
        versionCode ${p.versionCode < 1 ? 1 : p.versionCode}
        versionName '${_groovy(p.versionName)}'
        multiDexEnabled true
    }

    buildTypes {
        release {
            minifyEnabled ${p.proguardOn}${p.proguardOn ? "\n            proguardFiles getDefaultProguardFile('proguard-android${p.proguard['optimize'] == 'true' ? '-optimize' : ''}.txt'), 'proguard-rules.pro'" : ''}
        }
    }

    compileOptions {
        sourceCompatibility JavaVersion.VERSION_1_8
        targetCompatibility JavaVersion.VERSION_1_8
    }
${kt ? "\n    kotlinOptions {\n        jvmTarget = '1.8'\n    }\n" : ''}
    lint {
        abortOnError false
        checkReleaseBuilds false
    }
}

dependencies {
    implementation fileTree(dir: 'libs', include: ['*.jar'])
${deps.toSet().map((d) => "    implementation '$d'").join('\n')}${procs.isEmpty ? '' : '\n${procs.map((d) => "    annotationProcessor '$d'").join('\n')}'}
}
''';
    out['.gitignore'] = '.gradle/\nbuild/\napp/build/\nlocal.properties\n*.jks\n*.keystore\n';
    out[workflowPath] = workflow();
    out['README.md'] =
        '# ${p.name}\n\nProjeto gerado pelo Criador de Apps IA.\n\n'
        '- Android Studio: abra esta pasta.\n'
        '- GitHub Actions: cada envio ao branch `$branch`, `main` ou `master` compila o APK (aba Actions > Artifacts).\n'
        '- No computador (com Android SDK e Gradle $gradle): `gradle assembleRelease` nesta pasta.\n';
    return out;
  }

  /// Regras do ProGuard do projeto, com as opções do Sketchware Pro que viram regras.
  static String proguardRules(AppProject p) => [
        '# Regras do projeto',
        p.proguardRules.trim(),
        if (p.proguard['shrink'] == 'false') '-dontshrink',
        if (p.proguard['obfuscate'] == 'false') '-dontobfuscate',
        '# Classes citadas por nome nos layouts do app',
        '-keep class criador.widget.** { *; }',
        '',
      ].join('\n');

  /// Manifesto do Criador ajustado para o Gradle: o pacote vira "namespace" e o que o
  /// Gradle junta sozinho (inicialização do AndroidX) sai. As permissões do catálogo entram.
  static String manifest(String xml, List<LibraryModule> mods) {
    var m = xml.replaceFirst(RegExp(r'\s+package="[^"]*"'), '');
    m = m.replaceAll(RegExp(r'\s*<uses-sdk\b[^>]*/>'), '');
    m = m.replaceAll(RegExp(r'\s*<provider android:name="androidx\.startup\.InitializationProvider".*?</provider>', dotAll: true), '');
    final have = {for (final x in RegExp(r'<uses-permission[^>]*android:name="([^"]+)"').allMatches(m)) x.group(1)};
    final add = {for (final mod in mods) ...mod.perms}.where((x) => !have.contains(x)).toList()..sort();
    if (add.isNotEmpty) {
      final i = m.indexOf('>', m.indexOf('<manifest')) + 1;
      m = '${m.substring(0, i)}\n${add.map((x) => '    <uses-permission android:name="$x" />').join('\n')}${m.substring(i)}';
    }
    return m;
  }

  /// Workflow do GitHub Actions: compila a cada envio ao branch do Criador e guarda o APK.
  static String workflow() =>
      '''
name: Criador - compilar APK

on:
  push:
    # criador-build: envio do Criador; main/master: quando você sobe o .zip num repositório seu
    branches: [$branch, main, master]
  workflow_dispatch:

concurrency:
  group: criador-build
  cancel-in-progress: true

jobs:
  apk:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: gradle/actions/setup-gradle@v4
        with:
          gradle-version: '$gradle'
      - name: Compilar
        run: gradle assembleRelease --no-daemon --stacktrace
      - uses: actions/upload-artifact@v4
        with:
          name: apk
          path: app/build/outputs/apk/release/*.apk
          if-no-files-found: error
''';

  /// Lista do que vai no .zip, em ordem (pastas primeiro), com o tamanho de imagens/binários.
  static List<String> listing(Map<String, Object> files) {
    final keys = files.keys.toList()
      ..sort((a, b) {
        final da = a.contains('/') ? 1 : 0, db = b.contains('/') ? 1 : 0;
        return da != db ? da - db : a.compareTo(b);
      });
    return [
      for (final k in keys) files[k] is String ? k : '$k (${((files[k] as List<int>).length / 1024).ceil()} KB)',
    ];
  }

  /// O projeto inteiro num .zip (para abrir no Android Studio).
  static Uint8List zip(Map<String, Object> files, {String root = ''}) {
    final a = Archive();
    for (final e in files.entries) {
      final v = e.value;
      final b = v is String ? utf8.encode(v) : v as List<int>;
      a.addFile(ArchiveFile('$root${e.key}', b.length, b));
    }
    return Uint8List.fromList(ZipEncoder().encode(a));
  }

  /// Nome aceito pelo Gradle (sem / \\ : < > " ? * |).
  static String projectName(String name) {
    final n = name.replaceAll(RegExp(r'[/\\:<>"?*|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return n.isEmpty ? 'MeuApp' : n;
  }

  static String _groovy(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
}

/// Estado da compilação no GitHub Actions.
class CloudRun {
  const CloudRun({required this.id, required this.status, required this.conclusion, required this.url});

  final int id;

  /// queued, in_progress, completed…
  final String status;

  /// success, failure, cancelled… (vazio enquanto roda)
  final String conclusion;
  final String url;

  bool get done => status == 'completed';
  bool get ok => conclusion == 'success';

  String get label => switch (status) {
    'queued' || 'waiting' || 'pending' || 'requested' => 'Na fila do GitHub…',
    'in_progress' => 'Compilando na nuvem…',
    'completed' => switch (conclusion) {
      'success' => 'Pronto! APK compilado.',
      'cancelled' => 'Cancelada (uma build mais nova começou).',
      _ => 'A compilação falhou ($conclusion).',
    },
    _ => status,
  };
}

class CloudBuildException implements Exception {
  CloudBuildException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Cliente da API do GitHub para a compilação na nuvem (usa o token do usuário).
class CloudBuild {
  CloudBuild({required this.token, required String repo, http.Client? client}) : repo = cleanRepo(repo), _c = client ?? http.Client();

  final String token;

  /// dono/repositorio. Só com o nome do repositório, [verify] completa com o dono do token.
  String repo;

  /// Aceita também o link copiado do navegador e espaços que o teclado põe no fim.
  static String cleanRepo(String v) => v
      .trim()
      .replaceFirst(RegExp(r'^(https?://)?(www\.)?github\.com/', caseSensitive: false), '')
      .replaceFirst(RegExp(r'(\.git)?/*$'), '')
      .split('/')
      .take(2)
      .join('/');

  static final _name = RegExp(r'^[A-Za-z0-9_.-]+$');
  final http.Client _c;

  static final repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');
  static const api = 'https://api.github.com';

  Map<String, String> get _h => {
    'Accept': 'application/vnd.github+json',
    'Authorization': 'Bearer ${token.trim()}',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  void _validate() {
    if (!repoPattern.hasMatch(repo) && !_name.hasMatch(repo)) throw CloudBuildException('Use o formato usuario/repositorio (ex.: meuuser/meu-app).');
    if (token.trim().isEmpty) throw CloudBuildException('Cole o seu token do GitHub.');
  }

  Future<dynamic> _req(String method, String path, {Object? body, Set<int> okAlso = const {}}) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$api/repos/$repo$path');
    final Future<http.Response> f = switch (method) {
      'GET' => _c.get(uri, headers: _h),
      'POST' => _c.post(uri, headers: _h, body: jsonEncode(body)),
      'PATCH' => _c.patch(uri, headers: _h, body: jsonEncode(body)),
      'PUT' => _c.put(uri, headers: _h, body: jsonEncode(body)),
      _ => throw ArgumentError(method),
    };
    final r = await f.timeout(const Duration(seconds: 60));
    if (r.statusCode >= 200 && r.statusCode < 300) return r.body.isEmpty ? null : jsonDecode(r.body);
    if (okAlso.contains(r.statusCode)) return null;
    throw CloudBuildException(_explain(r.statusCode, r.body));
  }

  String _explain(int code, String body) {
    var msg = '';
    try {
      msg = '${(jsonDecode(body) as Map)['message'] ?? ''}';
    } catch (_) {}
    return switch (code) {
      401 => 'Token do GitHub inválido ou vencido.',
      403 when msg.toLowerCase().contains('workflow') =>
        'O token não pode mexer em workflows. Marque "workflow" (token clássico) ou "Workflows: Read and write".',
      403 || 404 => 'Sem acesso ao repositório $repo. Confira se ele existe no GitHub com esse nome se o token tem as permissões Contents, Actions e Workflows.',
      409 => 'O repositório está vazio. Crie um README nele pelo site e tente de novo.',
      422 => 'O GitHub recusou: $msg',
      _ => 'GitHub respondeu $code${msg.isEmpty ? '' : ': $msg'}',
    };
  }

  /// Confere o acesso e devolve o branch padrão.
  Future<String> verify() async {
    _validate();
    if (!repo.contains('/')) {
      final me = await _req('GET', '$api/user') as Map;
      repo = '${me['login']}/$repo';
    }
    final j = await _req('GET', '') as Map;
    return '${j['default_branch'] ?? 'main'}';
  }

  /// Envia todos os arquivos num commit só (blobs → árvore → commit → branch).
  /// Bem mais rápido que um pedido por arquivo. Devolve o sha do commit.
  Future<String> push(
    Map<String, Object> files, {
    String message = 'Criador de Apps IA: compilar',
    void Function(double)? onProgress,
  }) async {
    _validate();
    final base = await verify();
    final ref = await _req('GET', '/git/ref/heads/${GradleExport.branch}', okAlso: {404, 409}) as Map?;
    String? parent = (ref?['object'] as Map?)?['sha'] as String?;
    if (parent == null) {
      final b = await _req('GET', '/git/ref/heads/$base', okAlso: {404, 409}) as Map?;
      parent = (b?['object'] as Map?)?['sha'] as String?;
      // repositório recém-criado, sem nada: o GitHub só aceita o envio depois do primeiro arquivo
      parent ??= ((await _req('PUT', '/contents/README.md', body: {
        'message': 'Primeiro arquivo',
        'content': base64Encode(utf8.encode('Compilações do Criador de Apps IA Prime.\n')),
      }) as Map)['commit'] as Map)['sha'] as String?;
      if (parent == null) throw CloudBuildException(_explain(409, ''));
    }
    final tree = <Map<String, Object>>[];
    var n = 0;
    for (final e in files.entries) {
      final v = e.value;
      if (v is String) {
        tree.add({'path': e.key, 'mode': '100644', 'type': 'blob', 'content': v});
      } else {
        final blob = await _req('POST', '/git/blobs', body: {'content': base64Encode(v as List<int>), 'encoding': 'base64'}) as Map;
        tree.add({'path': e.key, 'mode': '100644', 'type': 'blob', 'sha': '${blob['sha']}'});
      }
      onProgress?.call(++n / (files.length + 2));
    }
    // sem base_tree: o branch fica exatamente com os arquivos do projeto
    final t = await _req('POST', '/git/trees', body: {'tree': tree}) as Map;
    final c = await _req(
      'POST',
      '/git/commits',
      body: {
        'message': message,
        'tree': t['sha'],
        'parents': [parent],
      },
    ) as Map;
    final sha = '${c['sha']}';
    onProgress?.call((files.length + 1) / (files.length + 2));
    if (ref == null) {
      await _req('POST', '/git/refs', body: {'ref': 'refs/heads/${GradleExport.branch}', 'sha': sha});
    } else {
      await _req('PATCH', '/git/refs/heads/${GradleExport.branch}', body: {'sha': sha, 'force': true});
    }
    onProgress?.call(1);
    return sha;
  }

  /// A compilação do commit [sha] (null enquanto o GitHub ainda não começou).
  Future<CloudRun?> runFor(String sha) async {
    final j = await _req('GET', '/actions/runs?head_sha=$sha&per_page=5') as Map;
    final runs = (j['workflow_runs'] as List? ?? const []).cast<Map>();
    if (runs.isEmpty) return null;
    final r = runs.first;
    return CloudRun(
      id: (r['id'] as num).toInt(),
      status: '${r['status'] ?? ''}',
      conclusion: '${r['conclusion'] ?? ''}',
      url: '${r['html_url'] ?? 'https://github.com/$repo/actions'}',
    );
  }

  /// Baixa o APK guardado pela compilação [runId].
  Future<(String, Uint8List)> downloadApk(int runId) async {
    final j = await _req('GET', '/actions/runs/$runId/artifacts') as Map;
    final arts = (j['artifacts'] as List? ?? const []).cast<Map>().where((a) => a['expired'] != true).toList();
    if (arts.isEmpty) throw CloudBuildException('A compilação não guardou nenhum APK.');
    final url = '${arts.first['archive_download_url']}';
    final r = await _c.get(Uri.parse(url), headers: _h).timeout(const Duration(minutes: 3));
    if (r.statusCode != 200) throw CloudBuildException(_explain(r.statusCode, r.body));
    return apkFromZip(r.bodyBytes);
  }

  /// Tira o primeiro .apk de dentro do .zip do artifact.
  static (String, Uint8List) apkFromZip(Uint8List zip) {
    final a = ZipDecoder().decodeBytes(zip);
    for (final f in a.files) {
      if (f.isFile && f.name.toLowerCase().endsWith('.apk')) {
        return (f.name.split('/').last, Uint8List.fromList(f.content as List<int>));
      }
    }
    throw CloudBuildException('O artifact não tem nenhum .apk.');
  }
}

/// O que interessa ao Criador de um google-services.json (Firebase pelo REST, como o FirebaseLite).
class GoogleServicesInfo {
  const GoogleServicesInfo({required this.projectId, this.databaseUrl = '', this.apiKey = '', this.bucket = '', this.appId = '', this.packages = const []});

  final String projectId;

  /// URL do Realtime Database, sem https:// (como no campo do Criador).
  final String databaseUrl;
  final String apiKey;
  final String bucket;

  /// App ID do app Android (mobilesdk_app_id), o "App ID" do Firebase Manager do Pro.
  final String appId;
  final List<String> packages;

  /// Lê o arquivo baixado do console do Firebase. [package] escolhe o app certo quando há vários.
  static GoogleServicesInfo parse(String raw, {String? package}) {
    final Object? j;
    try {
      j = jsonDecode(raw.trim());
    } on FormatException {
      throw const FormatException('Este arquivo não é um JSON válido.');
    }
    if (j is! Map || j['project_info'] is! Map) throw const FormatException('Falta "project_info": não parece um google-services.json.');
    final info = j['project_info'] as Map;
    final id = '${info['project_id'] ?? ''}'.trim();
    if (id.isEmpty) throw const FormatException('O google-services.json não tem project_id.');
    final clients = (j['client'] as List? ?? const []).whereType<Map>().toList();
    String pkgOf(Map c) => '${((c['client_info'] as Map?)?['android_client_info'] as Map?)?['package_name'] ?? ''}';
    final pkgs = [for (final c in clients) pkgOf(c)].where((x) => x.isNotEmpty).toList();
    final client = clients.where((c) => pkgOf(c) == package).firstOrNull ?? clients.firstOrNull;
    final keys = (client?['api_key'] as List? ?? const []).whereType<Map>();
    final key = keys.map((k) => '${k['current_key'] ?? ''}').firstWhere((k) => k.isNotEmpty, orElse: () => '');
    var url = '${info['firebase_url'] ?? ''}'.trim();
    url = url.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/+$'), '');
    return GoogleServicesInfo(
      projectId: id,
      databaseUrl: url,
      apiKey: key,
      bucket: '${info['storage_bucket'] ?? ''}'.trim(),
      appId: '${(client?['client_info'] as Map?)?['mobilesdk_app_id'] ?? ''}'.trim(),
      packages: pkgs,
    );
  }
}
