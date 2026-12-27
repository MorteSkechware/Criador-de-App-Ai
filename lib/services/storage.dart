import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';

/// Tempo de segurar para começar a arrastar um widget ou bloco: no Sketchware Pro é metade do long press
/// do Android (ViewConfiguration.getLongPressTimeout() / 2 = 200 ms), no ViewEditor e no LogicEditor.
const proHoldDelay = Duration(milliseconds: 200);

/// O que o Assistente IA guarda de cada projeto.
enum AiSaved { conversa, desfazer }

/// Projetos salvos no aparelho (um JSON por app).
class Storage {
  Storage._();
  static final Storage instance = Storage._();

  late Directory _dir;
  final ValueNotifier<int> revision = ValueNotifier(0);

  // ---------------------------------------------------------------------------
  // Configurações gerais do app (Configurações → Configurações do app / Aparência / Sistema)
  // ---------------------------------------------------------------------------
  File? _settingsFile;
  final Map<String, dynamic> settings = {};
  /// Muda quando uma configuração muda (o tema do app escuta isto).
  final ValueNotifier<int> settingsRevision = ValueNotifier(0);

  static const defaultBackupName = r'$projectNumber - $projectName v$versionName ($pkgName, $versionCode) $time';

  bool get autoSave => settings['autoSave'] != false;
  bool get vibrate => settings['vibrate'] != false;
  /// Atalhos de atributos salvos pelo usuário (como o attribute_shortcuts.json do Pro).
  List<String> get attrShortcuts => [for (final x in (settings['attrShortcuts'] as List?) ?? const []) '$x'];

  bool get allPaletteBlocks => settings['allPaletteBlocks'] == true;
  bool get installAfterBuild => settings['installAfterBuild'] == true;
  /// 'system', 'light' ou 'dark'
  String get theme => '${settings['theme'] ?? 'system'}';
  String get backupName => '${settings['backupName'] ?? ''}'.trim().isEmpty ? defaultBackupName : '${settings['backupName']}';

  Future<void> setSetting(String key, Object? value) async {
    if (value == null) {
      settings.remove(key);
    } else {
      settings[key] = value;
    }
    settingsRevision.value++;
    final f = _settingsFile;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(settings));
    } catch (_) {}
  }

  /// Projetos com mudanças ainda não salvas (salvamento automático desligado).
  final Set<String> unsaved = {};

  /// Chamado pelas telas do projeto a cada mudança: salva na hora com o salvamento automático,
  /// ou só marca como "não salvo" até o usuário tocar no ícone de salvar.
  Future<void> changed(AppProject pr) async {
    if (autoSave) return save(pr);
    unsaved.add(pr.id);
    revision.value++;
  }

  bool isUnsaved(AppProject pr) => unsaved.contains(pr.id);

  static const _vibCh = MethodChannel('criadorapps/builder');

  /// Vibração de verdade (serviço Vibrator do Android, como o Pro). Se o canal não existir
  /// (testes, outro sistema), usa o retorno tátil do Flutter.
  void _buzz(int ms) {
    if (!vibrate) return;
    try {
      _vibCh.invokeMethod<bool>('vibrate', {'ms': ms}).then((ok) {
        if (ok != true) HapticFeedback.mediumImpact();
      }, onError: (_) {
        HapticFeedback.mediumImpact();
      });
    } catch (_) {}
  }

  /// Vibra ao SEGURAR um widget/bloco na área de trabalho (100 ms, igual ao ViewEditor do Pro).
  void grab() => _buzz(100);

  /// Vibra ao SOLTAR um widget/bloco na tela (mais curto).
  void tick() => _buzz(40);

  /// Nome do arquivo de backup a partir do formato escolhido pelo usuário.
  String backupFileName(AppProject pr, [DateTime? now]) {
    final t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    var name = backupName.replaceAllMapped(RegExp(r'\$time\(([^)]*)\)'), (m) {
      return m[1]!
          .replaceAll("'T'", 'T')
          .replaceAll('yyyy', '${t.year}')
          .replaceAll('MM', two(t.month))
          .replaceAll('dd', two(t.day))
          .replaceAll('HH', two(t.hour))
          .replaceAll('mm', two(t.minute))
          .replaceAll('ss', two(t.second));
    });
    name = name
        .replaceAll(r'$projectNumber', '${pr.number > 0 ? pr.number : ''}')
        .replaceAll(r'$projectName', pr.name)
        .replaceAll(r'$versionName', pr.versionName)
        .replaceAll(r'$versionCode', '${pr.versionCode}')
        .replaceAll(r'$pkgName', pr.packageName)
        .replaceAll(r'$time', '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}');
    name = name.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), '_').replaceFirst(RegExp(r'^\s*-\s*'), '').trim();
    if (name.isEmpty) name = AppProject.slug(pr.name);
    return name.length > 120 ? name.substring(0, 120) : name;
  }

  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory(p.join(docs.path, 'criador_apps', 'projetos'));
    await _dir.create(recursive: true);
    _scanNumbers();
    _aiDir = Directory(p.join(docs.path, 'criador_apps', 'ia'));
    _collFile = File(p.join(docs.path, 'criador_apps', 'colecao_blocos.json'));
    _labelsFile = File(p.join(docs.path, 'criador_apps', 'traducao_blocos.json'));
    _settingsFile = File(p.join(docs.path, 'criador_apps', 'configuracoes.json'));
    try {
      if (await _settingsFile!.exists()) {
        final m = jsonDecode(await _settingsFile!.readAsString());
        if (m is Map) settings.addAll({for (final e in m.entries) '${e.key}': e.value});
      }
    } catch (_) {}
    try {
      if (await _labelsFile!.exists()) {
        final m = jsonDecode(await _labelsFile!.readAsString()) as Map;
        blockLabels
          ..clear()
          ..addAll({for (final e in m.entries) '${e.key}': '${e.value}'});
      }
    } catch (_) {}
    try {
      if (await _collFile!.exists()) {
        final l = jsonDecode(await _collFile!.readAsString()) as List;
        collection
          ..clear()
          ..addAll(l.whereType<Map>().map((m) => Map<String, dynamic>.from(m)));
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Coleção de blocos (como a "Block Collection" do Sketchware): vale para todos os projetos.
  // Cada item: {"name": "...", "actions": [ações/blocos com os de dentro]} — editável pelo usuário.
  // ---------------------------------------------------------------------------
  File? _collFile;
  File? _labelsFile;

  /// Grava a tradução dos blocos (texto que aparece nas peças).
  Future<void> saveBlockLabels() async {
    final f = _labelsFile;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(blockLabels));
    } catch (_) {}
  }

  final List<Map<String, dynamic>> collection = [];

  /// Blocos de um item da coleção (cópia nova a cada chamada).
  List<AppAction> collectionActions(int i) {
    if (i < 0 || i >= collection.length) return [];
    final e = collection[i];
    try {
      if (e['actions'] is List) {
        return [for (final m in (e['actions'] as List).whereType<Map>()) AppAction.fromJson(Map<String, dynamic>.from(m))];
      }
      if (e['block'] is Map) return [AppAction.ofBlock(Block.fromJson(Map<String, dynamic>.from(e['block'] as Map)))];
    } catch (_) {}
    return [];
  }

  Future<void> addToCollection(String name, List<AppAction> actions) async {
    collection.insert(0, {'name': name, 'actions': [for (final a in actions) a.toJson()]});
    await _saveCollection();
  }

  Future<void> updateCollection(int i, {String? name, List<AppAction>? actions}) async {
    if (i < 0 || i >= collection.length) return;
    final e = Map<String, dynamic>.from(collection[i]);
    if (name != null) e['name'] = name;
    if (actions != null) {
      e['actions'] = [for (final a in actions) a.toJson()];
      e.remove('block');
    }
    collection[i] = e;
    await _saveCollection();
  }

  Future<void> removeFromCollection(int i) async {
    if (i < 0 || i >= collection.length) return;
    collection.removeAt(i);
    await _saveCollection();
  }

  Future<void> _saveCollection() async {
    final f = _collFile;
    if (f == null) return;
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode(collection));
  }

  Future<List<AppProject>> list() async {
    final out = <AppProject>[];
    for (final f in _dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        out.add(AppProject.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
      } catch (_) {}
    }
    // projetos antigos (sem número) ganham 601, 602… na ordem em que foram criados
    final semNumero = out.where((p) => p.number <= 0).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (semNumero.isNotEmpty) {
      final n = nextNumber(out) - 1;
      if (n > _maxNumber) _maxNumber = n;
    }
    for (final pr in semNumero) {
      pr.number = _takeNumber();
      await _write(pr);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  /// Próximo número livre de projeto (601 no primeiro, depois o maior + 1, como no Sketchware).
  static int nextNumber(Iterable<AppProject> all) {
    var max = AppProject.firstNumber - 1;
    for (final p in all) {
      if (p.number > max) max = p.number;
    }
    return max + 1;
  }

  /// Maior número de projeto já dado (lido dos arquivos na hora de abrir o app).
  int _maxNumber = AppProject.firstNumber - 1;

  int _takeNumber() => _maxNumber = (_maxNumber < AppProject.firstNumber - 1 ? AppProject.firstNumber - 1 : _maxNumber) + 1;

  void _scanNumbers() {
    for (final f in _dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        final m = RegExp(r'"number":\s*(\d+)').firstMatch(f.readAsStringSync());
        final n = m == null ? 0 : int.parse(m.group(1)!);
        if (n > _maxNumber) _maxNumber = n;
      } catch (_) {}
    }
  }

  int _tmpSeq = 0;

  Future<void> _write(AppProject pr) async {
    final f = File(p.join(_dir.path, '${pr.id}.json'));
    // nome temporário único: dois salvamentos ao mesmo tempo não brigam pelo mesmo arquivo
    final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}${_tmpSeq++}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent(' ').convert(pr.toJson()));
    await tmp.rename(f.path);
  }

  Future<void> save(AppProject pr) async {
    pr.updatedAt = DateTime.now();
    if (pr.number <= 0) pr.number = _takeNumber();
    await _write(pr);
    unsaved.remove(pr.id);
    revision.value++;
  }

  Future<void> delete(String id) async {
    final f = File(p.join(_dir.path, '$id.json'));
    if (await f.exists()) await f.delete();
    for (final what in AiSaved.values) {
      await writeAi(id, what, null);
    }
    revision.value++;
  }

  // ---------------------------------------------------------------------------
  // Assistente IA: a conversa e a cópia de "Desfazer" de cada projeto (fora do projeto: não vão no backup)
  // ---------------------------------------------------------------------------
  Directory? _aiDir;

  File? _aiFile(String id, AiSaved what) => _aiDir == null ? null : File(p.join(_aiDir!.path, '$id.${what.name}.json'));

  bool hasAi(String id, AiSaved what) => _aiFile(id, what)?.existsSync() ?? false;

  /// null = não tem ou o arquivo está quebrado.
  Future<Object?> readAi(String id, AiSaved what) async {
    final f = _aiFile(id, what);
    try {
      return f != null && await f.exists() ? jsonDecode(await f.readAsString()) : null;
    } catch (_) {
      return null;
    }
  }

  /// [value] null apaga. Sem espaço no aparelho não atrapalha o projeto: só não fica guardado.
  Future<void> writeAi(String id, AiSaved what, Object? value) async {
    final f = _aiFile(id, what);
    if (f == null) return;
    try {
      if (value == null) {
        if (await f.exists()) await f.delete();
        return;
      }
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}${_tmpSeq++}.tmp');
      await tmp.writeAsString(jsonEncode(value));
      await tmp.rename(f.path);
    } on FileSystemException {
      // segue sem guardar
    }
  }

  /// Exporta o projeto (.json) para backup/compartilhar.
  Future<File> exportFile(AppProject pr) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'export'));
    await dir.create(recursive: true);
    final f = File(p.join(dir.path, '${backupFileName(pr)}.criadorapp.json'));
    await f.writeAsString(const JsonEncoder.withIndent(' ').convert(pr.toJson()));
    return f;
  }

  Future<AppProject> importFile(String path) async {
    final j = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    final pr = AppProject.fromJson({...j, 'id': AppProject.newId()})..number = 0; // ganha um número novo
    await save(pr);
    return pr;
  }
}
