import '../models/app_project.dart';
import '../models/blocks.dart';
import 'ai_wiring.dart';
import '../models/motion.dart';
import 'block_java.dart';
import 'codegen.dart';

/// Deixa o app que a IA criou inteiro e funcionando: toda tela que um botão abre existe,
/// a variável Intent que os blocos de navegação usam existe, e cada tela nova tem como voltar.
class AiAppBuilder {
  AiAppBuilder._();

  static final _screenName = RegExp(r'^[a-z][a-z0-9_]{0,40}$');

  /// Nome de tela a partir do que a IA escreveu ("PerfilActivity", "perfil", "Perfil do usuário").
  static String screenNameOf(String v) {
    var t = v.trim();
    if (t.endsWith('Activity') && t.length > 8) t = t.substring(0, t.length - 8);
    t = t
        .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m[1]}')
        .toLowerCase()
        .replaceAll(RegExp(r'[áàâã]'), 'a')
        .replaceAll(RegExp(r'[éê]'), 'e')
        .replaceAll('í', 'i')
        .replaceAll(RegExp(r'[óôõ]'), 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    if (t.isEmpty) return '';
    if (!RegExp(r'^[a-z]').hasMatch(t)) t = 'tela_$t';
    return t;
  }

  static AppScreen? _find(AppProject p, String v) {
    final n = screenNameOf(v);
    return p.screen(v) ?? p.screen(n) ?? p.screens.where((s) => s.activity == v).firstOrNull;
  }

  /// Classes que o código Java costuma usar e que não estão nos imports padrão da Activity
  /// (android.app/content/graphics/net/os/text/view/webkit/widget, java.util/io/text, org.json…).
  static const autoImportClasses = <String, String>{
    'Executors': 'java.util.concurrent.Executors',
    'ExecutorService': 'java.util.concurrent.ExecutorService',
    'TimeUnit': 'java.util.concurrent.TimeUnit',
    'Callable': 'java.util.concurrent.Callable',
    'ConcurrentHashMap': 'java.util.concurrent.ConcurrentHashMap',
    'AtomicInteger': 'java.util.concurrent.atomic.AtomicInteger',
    'AtomicBoolean': 'java.util.concurrent.atomic.AtomicBoolean',
    'URL': 'java.net.URL',
    'HttpURLConnection': 'java.net.HttpURLConnection',
    'URLEncoder': 'java.net.URLEncoder',
    'URLDecoder': 'java.net.URLDecoder',
    'InetAddress': 'java.net.InetAddress',
    'HttpsURLConnection': 'javax.net.ssl.HttpsURLConnection',
    'MessageDigest': 'java.security.MessageDigest',
    'SecureRandom': 'java.security.SecureRandom',
    'BigDecimal': 'java.math.BigDecimal',
    'BigInteger': 'java.math.BigInteger',
    'RoundingMode': 'java.math.RoundingMode',
    'StandardCharsets': 'java.nio.charset.StandardCharsets',
    'InputMethodManager': 'android.view.inputmethod.InputMethodManager',
    'EditorInfo': 'android.view.inputmethod.EditorInfo',
    'MediaStore': 'android.provider.MediaStore',
    'PackageManager': 'android.content.pm.PackageManager',
    'PackageInfo': 'android.content.pm.PackageInfo',
    'ApplicationInfo': 'android.content.pm.ApplicationInfo',
    'WifiManager': 'android.net.wifi.WifiManager',
    'MediaRecorder': 'android.media.MediaRecorder',
    'ToneGenerator': 'android.media.ToneGenerator',
    'RingtoneManager': 'android.media.RingtoneManager',
    'MediaMetadataRetriever': 'android.media.MediaMetadataRetriever',
    'AudioAttributes': 'android.media.AudioAttributes',
    'CameraManager': 'android.hardware.camera2.CameraManager',
    'SensorManager': 'android.hardware.SensorManager',
    'SensorEvent': 'android.hardware.SensorEvent',
    'SensorEventListener': 'android.hardware.SensorEventListener',
    'LocationManager': 'android.location.LocationManager',
    'LocationListener': 'android.location.LocationListener',
    'Geocoder': 'android.location.Geocoder',
    'TelephonyManager': 'android.telephony.TelephonyManager',
    'SmsManager': 'android.telephony.SmsManager',
    'BluetoothAdapter': 'android.bluetooth.BluetoothAdapter',
    'BluetoothDevice': 'android.bluetooth.BluetoothDevice',
    'BluetoothSocket': 'android.bluetooth.BluetoothSocket',
  };

  /// Classes do AndroidX/Material: só entram quando o app usa AppCompat/Material.
  static const autoImportAndroidx = <String, String>{
    'ContextCompat': 'androidx.core.content.ContextCompat',
    'ActivityCompat': 'androidx.core.app.ActivityCompat',
    'NotificationCompat': 'androidx.core.app.NotificationCompat',
    'Snackbar': 'com.google.android.material.snackbar.Snackbar',
    'MaterialAlertDialogBuilder': 'com.google.android.material.dialog.MaterialAlertDialogBuilder',
    'LinearLayoutManager': 'androidx.recyclerview.widget.LinearLayoutManager',
    'GridLayoutManager': 'androidx.recyclerview.widget.GridLayoutManager',
  };

  /// Código Java da tela (ações Java, código direto e More Blocks) + Java dos blocos novos do projeto.
  static String _screenJava(AppProject p, AppScreen s) => [
        for (final c in p.customBlocks) c.java,
        for (final a in CodeGen.actionsOf(s)) ...[
          if (a.type == ActionType.java) a.code,
          if (a.block case final Block b) ..._blockStrings(b),
        ],
      ].join('\n');

  static Iterable<String> _blockStrings(Block b) sync* {
    for (final x in b.params) {
      if (x is String && x.contains(RegExp(r'[(.;]'))) yield x;
      if (x is Block) yield* _blockStrings(x);
    }
    for (final a in [...b.sub1, ...b.sub2]) {
      if (a.block != null) yield* _blockStrings(a.block!);
    }
  }

  /// Põe na tela os imports que o código Java dela usa (para compilar no Criador e no Sketchware Pro).
  static List<String> autoImports(AppProject p) {
    final notes = <String>[];
    final own = {for (final k in p.javaFiles.keys) k.substring(0, k.length - 5), for (final s in p.screens) s.activity};
    final ax = CodeGen.usesAndroidx(p);
    for (final s in p.screens) {
      final code = _screenJava(p, s);
      if (code.trim().isEmpty) continue;
      final added = <String>[];
      for (final e in {...autoImportClasses, if (ax) ...autoImportAndroidx}.entries) {
        if (own.contains(e.key) || s.imports.contains(e.value)) continue;
        // usado pelo nome curto (não "java.net.URL", que já vem completo)
        if (!RegExp(r'(?<![\w.])' + e.key + r'\b(?=\s*[.(<\[]|\s+\w)').hasMatch(code)) continue;
        s.imports.add(e.value);
        added.add(e.key);
      }
      if (added.isNotEmpty) notes.add('${s.name}: imports acrescentados para o código Java (${added.join(', ')}).');
    }
    return notes;
  }

  /// Manifesto e imports do app inteiro: imports das telas, permissões que o código usa e
  /// Activities/serviços/receivers das classes Java. Devolve o que foi feito.
  static List<String> completeManifest(AppProject p) {
    final notes = autoImports(p);
    final fromCode = CodeGen.permissionsFromCode(p).difference(p.permissions.toSet());
    if (fromCode.isNotEmpty) {
      notes.add('Permissões no manifesto pelo que o código usa: ${fromCode.map((x) => x.split('.').last).join(', ')}.');
    }
    final comps = CodeGen.manifestComponents(p);
    if (comps.isNotEmpty) {
      p.manifestApp = [p.manifestApp.trim(), comps].where((x) => x.isNotEmpty).join('\n');
      notes.add('Manifesto: ${'android:name='.allMatches(comps).length} classe(s) Java registradas (activity/service/receiver).');
    }
    return notes;
  }

  /// Nome da biblioteca de fora que o código usa (null = nenhuma).
  static String? externalLib(String code) => _externalLib.firstMatch(code)?.group(1);

  /// Completa o projeto. Devolve o que foi acrescentado (para mostrar ao criador).
  /// [known]: telas e listas que já existiam (o assistente só liga/preenche as novas).
  static List<String> complete(AppProject p, {bool reportIdle = true, AppProject? known}) {
    final notes = <String>[];
    notes.addAll(connectScreens(p, skip: {for (final s in known?.screens ?? const <AppScreen>[]) s.name}));
    notes.addAll(fillLists(p, skip: {for (final s in known?.screens ?? const <AppScreen>[]) for (final c in s.all) '${s.name}/${c.id}'}));
    // telas que alguém abre
    for (var i = 0; i < p.screens.length; i++) {
      final s = p.screens[i];
      final intents = <String>{};
      for (final a in CodeGen.actionsOf(s).toList()) {
        if (a.type == ActionType.goTo && a.screen.trim().isNotEmpty) {
          a.screen = _ensure(p, a.screen, s, notes).name;
        }
        final b = a.block;
        if (b == null) continue;
        _walk(b, (x) {
          if (x.op == 'intentSetScreen' && x.params.length >= 2 && x.params[1] is String && '${x.params[1]}'.trim().isNotEmpty &&
              // o nome da classe (HomeActivity, como no .swb) já abre a tela certa: fica como está
              !p.screens.any((t) => t.activity == x.params[1])) {
            x.params[1] = _ensure(p, '${x.params[1]}', s, notes).name;
          }
          if (const {'intentSetScreen', 'intentPutExtra', 'startActivity', 'intentSetFlags', 'intentSetAction', 'intentSetData'}.contains(x.op) &&
              x.params.isNotEmpty &&
              x.params[0] is String) {
            final v = '${x.params[0]}'.trim();
            intents.add(v.isEmpty ? 'intent' : v);
            if (v.isEmpty) x.params[0] = 'intent';
          }
        });
      }
      for (final n in intents) {
        if (!ScreenVar.validName.hasMatch(n) || s.vars.any((v) => v.name == n) || s.all.any((c) => c.id == n)) continue;
        s.vars.add(ScreenVar(kind: VarKind.intent, name: n));
        notes.add('${s.name}: variável Intent "$n" criada para abrir as telas.');
      }
    }
    // botões sem nada para fazer
    for (final s in reportIdle ? p.screens : const <AppScreen>[]) {
      for (final c in s.all) {
        if (const {CompType.button, CompType.materialButton}.contains(c.type) && (c.events[EventType.click]?.isEmpty ?? true)) {
          notes.add('${s.name}: o botão "${c.text.isEmpty ? c.id : c.text}" ainda não faz nada.');
        } else if (const {CompType.button, CompType.materialButton}.contains(c.type)) {
          var hollow = false;
          void look(List<AppAction> l) {
            for (final a in l) {
              final b = a.block;
              if (b != null) _walk(b, (x) => hollow |= (x.op == 'if' || x.op == 'ifElse') && x.sub1.isEmpty);
              look(a.then);
            }
          }

          look(c.events[EventType.click]!);
          if (hollow) notes.add('${s.name}: o botão "${c.text.isEmpty ? c.id : c.text}" só confere o campo; falta a ação no "então".');
        }
      }
    }
    return notes;
  }

  static String _norm(String t) => screenNameOf(t).replaceAll('_', '');

  /// Telas abertas por alguém (Intent ou "ir para a tela").
  static Set<String> _opened(AppProject p) {
    final out = <String>{};
    for (final s in p.screens) {
      for (final a in CodeGen.actionsOf(s)) {
        if (a.type == ActionType.goTo && a.screen.trim().isNotEmpty) out.add(_find(p, a.screen)?.name ?? a.screen);
        final b = a.block;
        if (b != null) {
          _walk(b, (x) {
            if (x.op == 'intentSetScreen' && x.params.length >= 2 && x.params[1] is String) {
              out.add(_find(p, '${x.params[1]}')?.name ?? '${x.params[1]}');
            }
          });
        }
        if (a.type == ActionType.java) {
          for (final m in RegExp(r'(\w+)Activity\.class').allMatches(a.code)) {
            final t = p.screens.where((s) => s.activity == '${m[1]}Activity').firstOrNull;
            if (t != null) out.add(t.name);
          }
        }
      }
    }
    return out;
  }

  static List<AppAction> _openBlocks(String screen) => [
        AppAction.ofBlock(Block(op: 'intentSetScreen', params: ['intent', screen])),
        AppAction.ofBlock(Block(op: 'startActivity', params: ['intent'])),
      ];

  /// Liga as telas que ninguém abre: usa um botão/cartão sem ação com o mesmo nome ou cria
  /// um botão na tela principal. Cada tela nova sem jeito de voltar ganha "Voltar".
  static List<String> connectScreens(AppProject p, {Set<String> skip = const {}}) {
    final notes = <String>[];
    if (p.screens.length < 2) return notes;
    final main = p.screen('main') ?? p.screens.first;
    final opened = _opened(p);
    for (final t in p.screens.where((x) => x != main && !opened.contains(x.name) && !skip.contains(x.name)).toList()) {
      final keys = {_norm(t.name), _norm(t.title)}..remove('');
      AppComponent? hit;
      AppScreen? where;
      for (final s in [main, ...p.screens.where((x) => x != main && x != t)]) {
        for (final c in s.all.where((c) => !c.isIncluded)) {
          final clickable = const {CompType.button, CompType.materialButton, CompType.card, CompType.text, CompType.image, CompType.linearH, CompType.linearV}
              .contains(c.type);
          if (!clickable || (c.events[EventType.click]?.isNotEmpty ?? false)) continue;
          final label = _norm(c.text.isEmpty ? c.id : c.text), id = _norm(c.id);
          if (keys.any((k) => k.length >= 3 && (label.contains(k) || id.contains(k) || (label.length >= 4 && k.contains(label))))) {
            hit = c;
            where = s;
            break;
          }
        }
        if (hit != null) break;
      }
      if (hit == null) {
        where = main;
        var id = 'btn_${t.name}';
        while (main.all.any((c) => c.id == id)) {
          id = '${id}_';
        }
        hit = AppComponent(id: id, type: CompType.button, text: t.title.isEmpty ? t.name : t.title, width: 'match');
        main.components.add(hit);
        notes.add('${main.name}: botão "${hit.text}" criado para abrir a tela ${t.name}, que estava desligada.');
      } else {
        notes.add('${where!.name}: "${hit.text.isEmpty ? hit.id : hit.text}" agora abre a tela ${t.name}.');
      }
      hit.events[EventType.click] = _openBlocks(t.name);
      opened.add(t.name);
    }
    // jeito de voltar: o voltar do Android já fecha a tela; sem nenhum botão, põe um "Voltar" no fim
    for (final t in p.screens.where((x) => x != main && !skip.contains(x.name))) {
      final hasBack = CodeGen.actionsOf(t).any((a) => a.block?.op == 'finishActivity' || a.type == ActionType.back) ||
          t.all.any((c) => const {CompType.button, CompType.materialButton}.contains(c.type));
      if (hasBack || t.components.isEmpty) continue;
      var id = 'voltar';
      while (t.all.any((c) => c.id == id)) {
        id = '${id}_';
      }
      t.components.add(AppComponent(id: id, type: CompType.button, text: 'Voltar', events: {
        EventType.click: [AppAction.ofBlock(Block(op: 'finishActivity'))],
      }));
    }
    return notes;
  }

  static const _dataOps = {
    CompType.list: 'listSetCustomViewData',
    CompType.grid: 'gridSetCustomViewData',
    CompType.recycler: 'recyclerSetCustomViewData',
    CompType.viewPager: 'pagerSetCustomViewData',
    CompType.spinner: 'spnSetCustomViewData',
  };

  /// Listas com Custom View e sem dados: cria a lista de mapas com exemplos, liga na lista e
  /// preenche "ao montar cada item". Listas simples sem nada ganham itens de exemplo.
  static List<String> fillLists(AppProject p, {Set<String> skip = const {}}) {
    final notes = <String>[];
    for (final s in p.screens) {
      final acts = CodeGen.actionsOf(s).toList();
      bool fed(AppComponent c) => acts.any((a) {
            var hit = false;
            final b = a.block;
            if (b != null) {
              _walk(b, (x) => hit |= (x.op.endsWith('SetCustomViewData') || x.op == 'listSetData' || x.op == 'spnSetData' || x.op == 'gridSetData') &&
                  x.params.isNotEmpty && '${x.params[0]}' == c.id);
            }
            return hit || (a.type == ActionType.java && a.code.contains('${c.id}.setAdapter'));
          });
      for (final c in s.all.where((c) => !c.isIncluded && _dataOps.containsKey(c.type))) {
        if (skip.contains('${s.name}/${c.id}') || fed(c)) continue;
        final item = c.itemLayout.isEmpty ? null : p.customView(c.itemLayout);
        if (item == null) {
          if (c.items.trim().isEmpty && const {CompType.list, CompType.grid, CompType.spinner}.contains(c.type)) {
            c.items = 'Item 1\nItem 2\nItem 3';
            notes.add('${s.name}: a lista ${c.id} estava vazia; ganhou itens de exemplo.');
          }
          continue;
        }
        final fields = item.all.where((x) => const {CompType.text, CompType.button, CompType.materialButton}.contains(x.type)).toList();
        final pics = item.all.where((x) => (x.type == CompType.image || x.type == CompType.circleImage) && p.images.containsKey(x.text)).toList();
        if (fields.isEmpty && pics.isEmpty) continue;
        var name = 'dados_${c.id}';
        while (s.vars.any((v) => v.name == name) || s.all.any((x) => x.id == name)) {
          name = '${name}_';
        }
        s.vars.add(ScreenVar(kind: VarKind.listMap, name: name));
        final title = s.title.isEmpty ? 'Item' : s.title;
        final fill = <AppAction>[];
        for (var i = 0; i < 3; i++) {
          var first = true;
          for (final f in fields) {
            final v = f.text.trim().isEmpty ? '$title ${i + 1}' : (i == 0 ? f.text : '${f.text} ${i + 1}');
            fill.add(AppAction.ofBlock(first
                ? Block(op: 'addListMap', params: [f.id, v, name])
                : Block(op: 'setListMap', params: [f.id, v, '$i', name])));
            first = false;
          }
          for (final f in pics) {
            fill.add(AppAction.ofBlock(first
                ? Block(op: 'addListMap', params: [f.id, f.text, name])
                : Block(op: 'setListMap', params: [f.id, f.text, '$i', name])));
            first = false;
          }
        }
        fill.add(AppAction.ofBlock(Block(op: _dataOps[c.type]!, params: [c.id, name])));
        s.onOpen.addAll(fill);
        final bind = c.events[EventType.bindItem] ??= [];
        if (bind.isEmpty) {
          final pos = Block(op: 'getArg', spec: 'position', type: 'd');
          for (final f in fields) {
            bind.add(AppAction.ofBlock(Block(op: 'setText', params: [f.id, Block(op: 'getAtListMap', params: [pos.copy(), f.id, name])])));
          }
          for (final f in pics) {
            bind.add(AppAction.ofBlock(Block(op: 'setImageIdentifier', params: [f.id, Block(op: 'getAtListMap', params: [pos.copy(), f.id, name])])));
          }
        }
        notes.add('${s.name}: a lista ${c.id} ganhou dados de exemplo ($name) e o "ao montar cada item".');
      }
    }
    return notes;
  }

  static void _walk(Block b, void Function(Block) f) {
    f(b);
    for (final x in b.params) {
      if (x is Block) _walk(x, f);
    }
    for (final a in [...b.sub1, ...b.sub2]) {
      if (a.block != null) _walk(a.block!, f);
    }
  }

  /// A tela [v] (cria uma simples, com título e botão voltar, se não existir).
  static AppScreen _ensure(AppProject p, String v, AppScreen from, List<String> notes) {
    final have = _find(p, v);
    if (have != null) return have;
    var name = screenNameOf(v);
    if (!_screenName.hasMatch(name)) name = 'tela${p.screens.length + 1}';
    final title = v.trim().endsWith('Activity')
        ? name.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ')
        : v.trim();
    final s = AppScreen(name: name, title: title.isEmpty ? name : title);
    s.components.addAll([
      AppComponent(id: 'titulo', type: CompType.text, text: s.title, textSize: 22, bold: true),
      AppComponent(id: 'conteudo', type: CompType.text, text: 'Conteúdo de ${s.title}.'),
      AppComponent(
        id: 'voltar',
        type: CompType.button,
        text: 'Voltar',
        events: {
          EventType.click: [AppAction.ofBlock(Block(op: 'finishActivity'))],
        },
      ),
    ]);
    p.screens.add(s);
    notes.add('Tela "${s.name}" criada: o ${from.name} abre ela.');
    return s;
  }

  /// A IA pede uma animação pronta escrevendo "modelo:Título" no fundo da peça (ex.: "letreiro:Loja da Ana").
  /// O Criador monta as camadas; depois dá para abrir e mudar tudo no Estúdio.
  static const motionModels = <String, String>{
    'letreiro': 'Letreiro',
    'cartao_destaque': 'Cartão com destaque',
    'promocao': 'Promoção',
    'titulo_simples': 'Título simples',
    'fundo_movimento': 'Fundo em movimento',
  };

  static void aiMotions(AppProject p) {
    for (final s in p.screens) {
      for (final c in s.all.where((c) => !c.isIncluded && c.bgImage.isNotEmpty && !p.motions.containsKey(c.bgImage) && !p.images.containsKey(c.bgImage))) {
        final at = c.bgImage.indexOf(':');
        final key = (at < 0 ? c.bgImage : c.bgImage.substring(0, at)).trim();
        final title = at < 0 ? '' : c.bgImage.substring(at + 1).trim();
        if (!motionModels.containsKey(key) || p.resFiles.containsKey('drawable/$key.xml')) continue;
        final m = Motion.templates[motionModels[key]]!(title.isEmpty ? p.name : title, p.color);
        c.bgImage = p.addMotion(key, m);
        if (c.height == 0 && c.children.isEmpty) c.height = m.height;
      }
    }
  }

  /// Tira as referências a imagens/fundos/Custom Views que não estão no projeto (senão o APK não compila).
  /// [keep]: nomes que ainda podem chegar (materiais sugeridos esperando confirmação).
  /// [only]: se dado, só mexe nesses nomes (ex.: materiais que o criador recusou).
  static List<String> dropMissingRefs(AppProject p, {Set<String> keep = const {}, Set<String>? only}) {
    final notes = <String>[];
    aiMotions(p);
    bool has(String n) => p.images.containsKey(n) || p.motions.containsKey(n) || p.resFiles.keys.any((k) => k.startsWith('drawable') && k.endsWith('/$n.xml'));
    bool drop(String n) => n.isNotEmpty && !keep.contains(n) && (only == null || only.contains(n)) && !has(n);
    for (final s in [...p.screens, ...p.customViews]) {
      for (final c in s.all.where((c) => !c.isIncluded)) {
        if ((c.type == CompType.image || c.type == CompType.circleImage) && drop(c.text)) {
          notes.add('${s.name}: imagem "${c.text}" não está no projeto; ${c.id} ficou sem imagem (adicione em Imagens).');
          c.text = '';
        }
        if (drop(c.bgImage)) {
          notes.add('${s.name}: imagem de fundo "${c.bgImage}" não está no projeto; ${c.id} ficou sem ela.');
          c.bgImage = '';
        }
        if (only == null && c.type.hasItemLayout && c.itemLayout.isNotEmpty && p.customView(c.itemLayout) == null) {
          notes.add('${s.name}: Custom View "${c.itemLayout}" não existe; ${c.id} usa o item padrão.');
          c.itemLayout = '';
        }
      }
    }
    return notes;
  }

  static final _externalLib = RegExp(
      r'\b(com\.bumptech\.glide|Glide\.with|okhttp3|com\.squareup\.[a-z]+|Picasso\.|com\.google\.firebase|com\.google\.android\.gms|com\.airbnb\.lottie|de\.hdodenhof)');

  /// Tira do app da IA o que não existe no projeto e quebraria o APK: imagens que não foram
  /// adicionadas, Custom View que não existe e código Java com bibliotecas de fora.
  static List<String> sanitize(AppProject p, {Set<String> keep = const {}}) {
    final notes = <String>[];
    p.link();
    notes.addAll(dropMissingRefs(p, keep: keep));
    void fixComps(AppScreen s) {
      void clean(List<AppAction> l) {
        l.removeWhere((a) {
          final bad = a.type == ActionType.java && _externalLib.hasMatch(a.code);
          if (bad) notes.add('${s.name}: código Java com biblioteca de fora foi tirado (${_externalLib.firstMatch(a.code)![1]}).');
          return bad;
        });
        for (final a in l) {
          clean(a.then);
          clean(a.otherwise);
        }
      }

      clean(s.onOpen);
      for (final c in s.all) {
        for (final l in c.events.values) {
          clean(l);
        }
      }
    }

    for (final s in [...p.screens, ...p.customViews]) {
      fixComps(s);
    }
    p.link();
    notes.addAll(repairBlocks(p));
    notes.addAll(AiWiring.complete(p));
    return notes;
  }

  static const _textWidgets = {CompType.text, CompType.input, CompType.button};

  /// Conserta enganos comuns da IA nos blocos (também vale para projetos importados feitos por ela):
  /// "definir variável" num campo de texto vira setText, e lista e posição trocadas de lugar
  /// (ex.: remover posição [lista] de (pos)) voltam para a ordem certa.
  static List<String> repairBlocks(AppProject p) {
    final notes = <String>[];
    for (final s in [...p.screens, ...p.customViews]) {
      final vars = {for (final v in s.vars) v.name};
      final textIds = {for (final c in s.all) if (_textWidgets.contains(c.type)) c.id};
      final lists = BlockJava.options(p, s, 'list').toSet();
      // More Block vira o método _nome(): código direto que chama nome() sem o "_" não compila
      final funcNames = {for (final f in s.funcs) f.name};
      final callRe = funcNames.isEmpty
          ? null
          : RegExp(r'(?<![\w.$])(' + funcNames.map(RegExp.escape).join('|') + r')\s*\(');
      String fixCalls(String code, String where) {
        if (callRe == null) return code;
        final out = code.replaceAllMapped(callRe, (m) {
          // não mexe na declaração do próprio método (ex.: "void nome(")
          final before = code.substring(0, m.start).trimRight();
          if (RegExp(r'\b(void|int|String|boolean|double|long|float|Object|public|private|static)$').hasMatch(before)) return m.group(0)!;
          return '_${m.group(0)}';
        });
        if (out != code) notes.add('${s.name}: $where chamava More Block sem o "_" (ex.: nome() → _nome()), foi arrumado.');
        return out;
      }

      void fix(Block b) {
        if (b.op == 'addSourceDirectly' && b.params.isNotEmpty && b.params[0] is String) {
          b.params[0] = fixCalls(b.params[0] as String, 'código direto');
        }
        if (b.op == 'setVarString' && b.params.length == 2) {
          final t = b.params[0];
          if (t is String && !vars.contains(t) && textIds.contains(t)) {
            b.op = 'setText';
            notes.add('${s.name}: "definir $t" virou "mudar texto de $t" ($t é um widget, não variável).');
          }
        }
        final kinds = findBlockDef(b.op)?.params ?? const <String>[];
        if (kinds.length != b.params.length) return;
        for (var j = 0; j < kinds.length; j++) {
          if (!kinds[j].startsWith('m.list')) continue;
          final lv = b.params[j];
          if (lv is String && lists.contains(lv)) continue;
          for (var i = 0; i < kinds.length; i++) {
            final x = b.params[i];
            if (kinds[i] == 'd' && x is String && lists.contains(x)) {
              b.params[i] = lv;
              b.params[j] = x;
              notes.add('${s.name}: bloco ${b.op} com lista e posição trocadas foi arrumado.');
              break;
            }
          }
        }
      }

      void walkActions(List<AppAction> l) {
        for (final a in l) {
          if (a.type == ActionType.java) a.code = fixCalls(a.code, 'código Java');
          if (a.block != null) _walk(a.block!, fix);
          walkActions(a.then);
          walkActions(a.otherwise);
        }
      }

      walkActions(s.onOpen);
      walkActions(s.onFab);
      for (final f in s.funcs) {
        walkActions(f.actions);
      }
      for (final l in s.activityEvents.values) {
        walkActions(l);
      }
      for (final m in s.drawerEvents.values) {
        for (final l in m.values) {
          walkActions(l);
        }
      }
      for (final c in s.all) {
        for (final l in c.events.values) {
          walkActions(l);
        }
        for (final m in c.includeEvents.values) {
          for (final l in m.values) {
            walkActions(l);
          }
        }
      }
      for (final v in s.vars) {
        for (final l in v.events.values) {
          walkActions(l);
        }
      }
    }
    return notes;
  }
}
