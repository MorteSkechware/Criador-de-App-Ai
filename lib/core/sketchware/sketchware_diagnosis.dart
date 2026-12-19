import 'dart:convert';

import '../../models/app_project.dart';
import '../../models/blocks.dart';
import '../../services/ai_blueprint.dart';
import '../../services/block_java.dart';
import '../../services/codegen.dart';
import '../../services/missing_blocks.dart';
import '../../services/sketchware_import.dart';

/// Gravidade de um ponto do diagnóstico.
enum CompatLevel {
  /// Só para saber (ex.: biblioteca local que o código não usa).
  info,

  /// O app compila, mas algo ficou diferente do Sketchware (ex.: bloco desativado).
  warning,

  /// O Java gerado não vai compilar sem ajuste (ex.: biblioteca que não veio).
  blocker,
}

class CompatIssue {
  const CompatIssue(this.level, this.title, [this.details = const []]);
  final CompatLevel level;
  final String title;

  /// Exemplos (nomes de blocos, classes, recursos...), no máximo alguns.
  final List<String> details;

  @override
  String toString() => '[${level.name}] $title${details.isEmpty ? '' : ': ${details.join(', ')}'}';
}

/// Diagnóstico de um projeto do Sketchware ANTES de restaurar: converte (sem salvar nada)
/// e procura o que não vai funcionar igual ao Sketchware.
class SketchwareDiagnosis {
  SketchwareDiagnosis._(this.project, this.notes, this.issues);

  /// Projeto já convertido (pode ser salvo se a pessoa confirmar).
  final AppProject project;

  /// Notas do importador (o que veio e o que não veio).
  final List<String> notes;
  final List<CompatIssue> issues;

  List<CompatIssue> get blockers => issues.where((i) => i.level == CompatLevel.blocker).toList();
  List<CompatIssue> get warnings => issues.where((i) => i.level == CompatLevel.warning).toList();

  /// Sem nada que impeça o Java gerado de compilar.
  bool get canCompile => blockers.isEmpty;

  String get summary => canCompile
      ? (warnings.isEmpty ? 'Pronto: deve compilar como no Sketchware.' : 'Deve compilar, com ${warnings.length} ponto(s) de atenção.')
      : 'Precisa de ajuste: ${blockers.length} ponto(s) impedem a compilação.';

  static const _maxExamples = 6;
  static List<String> _few(Iterable<String> l) {
    final all = l.toSet().toList()..sort();
    return all.length <= _maxExamples ? all : [...all.take(_maxExamples), '+${all.length - _maxExamples}'];
  }

  /// Pacotes que todo app gerado já tem.
  static const _knownPackages = ['android.', 'androidx.', 'java.', 'javax.', 'dalvik.', 'org.json.', 'org.w3c.', 'org.xml.', 'org.xmlpull.',
    'com.google.android.material.'];

  /// Widgets de biblioteca que o Criador já tem como componente próprio.
  static const _builtInWidgets = {
    'CircleImageView', 'CardView', 'MaterialCardView', 'MaterialButton', 'TextInputLayout', 'TextInputEditText',
    'SwipeRefreshLayout', 'RecyclerView', 'ViewPager', 'TabLayout', 'BottomNavigationView', 'NestedScrollView',
  };

  static SketchwareDiagnosis of(SwSource src) {
    final r = SketchwareImport.convert(src);
    final p = r.project;
    final issues = <CompatIssue>[];

    // 1) Library Manager do Sketchware (Firebase, AdMob, Google Maps)
    String data(String k) => src.dataFiles[k] == null ? '' : SketchwareImport.decodeText(src.dataFiles[k]!);
    final lib = data('library');
    for (final (key, label) in const [('firebaseDB', 'Firebase'), ('admob', 'AdMob'), ('googleMap', 'Google Maps')]) {
      final i = lib.indexOf('@$key');
      if (i < 0) continue;
      final end = lib.indexOf('@', i + 1);
      if (!RegExp(r'"useYn"\s*:\s*"Y"').hasMatch(lib.substring(i, end < 0 ? lib.length : end))) continue;
      if (key == 'firebaseDB') {
        // o Criador faz Firebase sem biblioteca (FirebaseLite): banco, login e arquivos
        issues.add(CompatIssue(CompatLevel.info, 'Firebase (banco, login e arquivos) funciona pelo FirebaseLite, sem biblioteca do Google'));
      } else {
        // só o interruptor ligado não impede: componentes e código que usam a biblioteca são conferidos abaixo
        issues.add(CompatIssue(CompatLevel.warning,
            '$label está ligado no Library Manager, mas o Criador não tem essa biblioteca do Google: o app compila sem ${key == 'admob' ? 'os anúncios' : 'o mapa'}'));
      }
    }

    // 2) Código Java gerado (sem compilar): bibliotecas e recursos que não existem
    useProjectBlocks(p.customBlocks);
    Map<String, Object> files = const {};
    try {
      files = CodeGen.generate(p);
    } catch (e) {
      issues.add(CompatIssue(CompatLevel.blocker, 'Não foi possível gerar o código', ['$e']));
    }
    final java = {for (final e in files.entries) if (e.key.endsWith('.java')) e.key: '${e.value}'};
    final ownPackages = <String>{p.packageName};
    for (final code in java.values) {
      final m = RegExp(r'^\s*package\s+([\w.]+)\s*;', multiLine: true).firstMatch(code);
      if (m != null) ownPackages.add(m.group(1)!);
    }
    // sem textos entre aspas e sem comentários (exemplos em comentário não contam)
    final clean = [
      for (final code in java.values)
        code
            .replaceAll(RegExp(r"'(?:\\.|[^'\\\n])'"), "' '")
            .replaceAll(RegExp(r'"(?:\\.|[^"\\\n])*"'), '""')
            .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
            .replaceAll(RegExp(r'//[^\n]*'), ''),
    ];
    final external = <String>{};
    for (final noStrings in clean) {
      for (final m in RegExp(r'\b([a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+)\.[A-Z]\w*').allMatches(noStrings)) {
        final pkg = m.group(1)!;
        if (_knownPackages.any((k) => '$pkg.'.startsWith(k))) continue;
        if (ownPackages.any((o) => pkg == o || pkg.startsWith('$o.'))) continue;
        // variável seguida de campo (ex.: lista.size) não é pacote: pacote tem 2+ partes sem ser campo de objeto conhecido
        if (!pkg.contains('.')) continue;
        external.add(pkg);
      }
    }
    // bibliotecas locais (local_libs) do Sketchware Pro: usadas ou não
    final locals = <String, String>{}; // nome -> pacote
    try {
      final l = jsonDecode(data('local_library').trim().isEmpty ? '[]' : data('local_library'));
      if (l is List) {
        for (final x in l.whereType<Map>()) {
          locals['${x['name'] ?? ''}'] = '${x['packageName'] ?? ''}';
        }
      }
    } catch (_) {}
    final usedLocals = <String>{};
    for (final e in locals.entries) {
      final pk = e.value;
      if (pk.isNotEmpty && external.any((x) => x == pk || x.startsWith('$pk.'))) usedLocals.add(e.key);
    }
    if (usedLocals.isNotEmpty) {
      // o Criador já tem bibliotecas locais: elas vêm ligadas no projeto, só falta copiar para o aparelho do Criador
      issues.add(CompatIssue(CompatLevel.warning,
          'O código usa bibliotecas locais: copie em ⋮ → Bibliotecas locais → Copiar do Sketchware Pro (ou baixe do Maven)', _few(usedLocals)));
    }
    final unused = locals.keys.where((k) => k.isNotEmpty && !usedLocals.contains(k));
    if (unused.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.info, 'Bibliotecas locais no projeto que o código não parece usar', _few(unused)));
    }
    final localPkgs = locals.values.where((v) => v.isNotEmpty);
    final otherExternal = external.where((x) => !localPkgs.any((pk) => x == pk || x.startsWith('$pk.')));
    if (otherExternal.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.blocker, 'O código cita bibliotecas que o app gerado não tem',
          _few(otherExternal.map((x) => x.split('.').take(3).join('.')))));
    }

    // recursos citados (R.anim.x, R.drawable.y...) que não vieram
    final have = _resources(files);
    final missingRes = <String>{};
    for (final code in clean) {
      for (final m in RegExp(r'(?<![\w.])R\.(\w+)\.(\w+)').allMatches(code)) {
        final type = m.group(1)!, name = m.group(2)!;
        if (!_checkedTypes.contains(type)) continue;
        // ids do Material (menu de baixo/BottomSheet): o Criador liga o AndroidX e eles passam a existir
        if (type == 'id' && SketchwareImport.materialLibraryIds.contains(name)) continue;
        if (!(have[type]?.contains(name) ?? false)) missingRes.add('R.$type.$name');
      }
    }
    if (missingRes.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.blocker, 'O código usa recursos que não estão no projeto', _few(missingRes)));
    }

    // widgets "convertidos" (Sketchware Pro: propriedade convert) para classes de biblioteca
    final converted = <String>{};
    for (final line in (src.texts['view'] ?? '').split('\n')) {
      if (!line.contains('"convert"')) continue;
      try {
        final v = jsonDecode(line);
        if (v is! Map) continue;
        final conv = '${v['convert'] ?? ''}'.trim();
        if (!conv.contains('.') || _knownPackages.any(conv.startsWith)) continue;
        if (_builtInWidgets.contains(conv.split('.').last)) continue; // o Criador já tem esse widget
        if (ownPackages.any((o) => conv.startsWith('$o.'))) continue;
        converted.add('${v['id']} → $conv');
      } catch (_) {}
    }
    if (converted.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.blocker, 'Widgets convertidos para classes de biblioteca (propriedade convert), que viram layouts comuns',
          _few(converted)));
    }

    // 3) Fragments do Sketchware Pro (telas "*_fragment") viram telas comuns aqui
    final fragments = p.screens.where((s) => s.name.endsWith('_fragment')).map((s) => s.name);
    if (fragments.isNotEmpty) {
      final usedAsFragment = java.values.any((c) => RegExp(r'FragmentActivity\(\)|extends\s+[\w.]*Fragment\w*PagerAdapter').hasMatch(c));
      issues.add(CompatIssue(usedAsFragment ? CompatLevel.blocker : CompatLevel.warning,
          'Telas Fragment do Sketchware Pro viram telas comuns (Fragment ainda não é suportado)', _few(fragments)));
    }

    // 4) Blocos
    final missing = MissingBlocks.of(p);
    if (missing.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.blocker, '${missing.length} tipo(s) de bloco que o Criador não conhece',
          _few(missing.map((m) => '${m.op} (${m.count}x)'))));
    }
    var off = 0;
    for (final s in p.screens) {
      for (final a in CodeGen.actionsOf(s)) {
        if (a.block != null) off += _countOff(a.block!);
      }
    }
    if (off > 0) {
      issues.add(CompatIssue(CompatLevel.warning, '$off bloco(s) de código Java desativados na importação (citam peças que não vieram)'));
    }

    // 4b) Componentes, widgets e eventos que não vieram (o importador anota cada um)
    final comps = <String>[], needLib = <String>[];
    for (final n in r.notes) {
      final m = RegExp(r'componente "([^"]+)" \(tipo (\d+)\)').firstMatch(n);
      if (m == null) continue;
      final t = int.tryParse(m.group(2)!) ?? 0;
      final name = componentTypeNames[t] ?? 'tipo $t';
      (_libComponents.contains(t) ? needLib : comps).add('${m.group(1)} ($name)');
    }
    if (needLib.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.blocker, 'Componentes que precisam de biblioteca do Google (AdMob, login Google/telefone, FCM), que o Criador ainda não tem',
          _few(needLib)));
    }
    if (comps.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.warning, 'Componentes que ainda não existem no Criador (os blocos deles não vêm)', _few(comps)));
    }
    final lost = [for (final n in r.notes) if (RegExp(r'não importad[oa] \(ainda não existe no Criador\)|evento "[^"]+" de "[^"]+" não importado').hasMatch(n)) n];
    if (lost.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.warning, 'Widgets ou eventos que não vieram', _few(lost)));
    }

    // 5) Avisos do gerador (bloco com escolha inválida, componente que falta...)
    final probs = CodeGen.problems(p).where((x) => !x.contains('código desativado na importação')).toList();
    if (probs.isNotEmpty) {
      issues.add(CompatIssue(CompatLevel.warning, '${probs.length} aviso(s) do gerador de código', probs.take(_maxExamples).toList()));
    }

    // 6) Gabarito (ids repetidos, palavras do Java, widgets dentro de widget comum…): com a correção automática
    // ligada vira aviso, porque é corrigido ao gerar o APK
    final gab = AiBlueprint.validate(p, fix: false).blockers;
    if (gab.isNotEmpty) {
      issues.add(CompatIssue(AiBlueprint.autoFix ? CompatLevel.warning : CompatLevel.blocker,
          'Fora do gabarito${AiBlueprint.autoFix ? ' (a correção automática arruma ao gerar)' : ''}', _few(gab.map((i) => i.note))));
    }

    issues.sort((a, b) => b.level.index - a.level.index);
    return SketchwareDiagnosis._(p, r.notes, issues);
  }

  /// Nomes dos componentes do Sketchware Pro (ComponentBean.COMPONENT_TYPE_*).
  static const componentTypeNames = {
    1: 'Intent', 2: 'SharedPreferences', 3: 'Calendar', 4: 'Vibrator', 5: 'Timer', 6: 'Firebase DB', 7: 'Dialog',
    8: 'MediaPlayer', 9: 'SoundPool', 10: 'ObjectAnimator', 11: 'Gyroscope', 12: 'Firebase Auth', 13: 'InterstitialAd',
    14: 'Firebase Storage', 15: 'Camera', 16: 'FilePicker', 17: 'RequestNetwork', 18: 'TextToSpeech', 19: 'SpeechToText',
    20: 'BluetoothConnect', 21: 'LocationManager', 22: 'RewardedVideoAd', 23: 'ProgressDialog', 24: 'DatePickerDialog',
    25: 'TimePickerDialog', 26: 'Notification', 27: 'FragmentAdapter', 28: 'Firebase Phone Auth', 30: 'Firebase Cloud Messaging',
    31: 'Firebase Google Login',
  };

  /// Componentes que só funcionam com biblioteca do Google (Play Services / Firebase SDK).
  static const _libComponents = {13, 22, 28, 30, 31};

  static int _countOff(Block b) {
    var n = b.op == 'javaOff' ? 1 : 0;
    for (final x in b.params) {
      if (x is Block) n += _countOff(x);
    }
    for (final a in BlockJava.nested(b)) {
      if (a.block != null) n += _countOff(a.block!);
    }
    return n;
  }

  static const _checkedTypes = {'layout', 'drawable', 'raw', 'anim', 'animator', 'menu', 'xml', 'font', 'mipmap', 'string', 'color', 'dimen', 'id', 'style'};

  /// Recursos que o app gerado terá: tipo -> nomes.
  static Map<String, Set<String>> _resources(Map<String, Object> files) {
    final out = <String, Set<String>>{};
    void add(String t, String n) => out.putIfAbsent(t, () => {}).add(n.replaceAll('.', '_'));
    for (final e in files.entries) {
      final m = RegExp(r'^res/([a-z]+)(?:-[\w-]+)?/([^/]+?)(?:\.9)?\.\w+$').firstMatch(e.key);
      if (m == null) continue;
      final type = m.group(1)!, name = m.group(2)!;
      final v = e.value;
      final text = v is String ? v : (e.key.endsWith('.xml') ? utf8.decode(v as List<int>, allowMalformed: true) : '');
      if (type == 'values') {
        for (final x in RegExp(r'<(\w[\w-]*)\s+name="([^"]+)"').allMatches(text)) {
          final tag = x.group(1)!;
          final t = switch (tag) {
            'item' => RegExp(r'type="(\w+)"').firstMatch(x.group(0)!)?.group(1) ?? 'item',
            'string-array' || 'integer-array' || 'array' => 'array',
            'declare-styleable' => 'styleable',
            _ => tag,
          };
          add(t, x.group(2)!);
        }
      } else {
        add(type, name);
      }
      if (text.isNotEmpty) {
        for (final x in RegExp(r'@\+id/(\w+)').allMatches(text)) {
          add('id', x.group(1)!);
        }
      }
    }
    return out;
  }
}
