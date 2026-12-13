import 'dart:ui' show PlatformDispatcher;

import '../models/app_project.dart';
import '../models/blocks.dart';
import 'ai_service.dart';

/// Um texto do projeto que aparece para quem usa o app (título, texto de widget, dica, mensagem…).
class TranslatableText {
  TranslatableText(this.where, this.text, this.apply);
  final String where;
  final String text;
  final void Function(String) apply;
}

/// Traduz os textos de um projeto (ex.: .swb pego em outra língua) para o idioma escolhido, com a IA.
/// Só mexe no que aparece na tela: nomes de widgets, variáveis, chaves e código ficam como estão.
class ProjectTranslator {
  static const languages = <String, String>{
    'pt': 'Português (Brasil)',
    'en': 'English',
    'es': 'Español',
    'fr': 'Français',
    'de': 'Deutsch',
    'it': 'Italiano',
    'ru': 'Русский',
    'ar': 'العربية',
    'hi': 'हिन्दी',
    'id': 'Bahasa Indonesia',
    'tr': 'Türkçe',
    'ja': '日本語',
    'zh': '中文',
  };

  /// Idioma do celular (o da região de quem usa), se estiver na lista; senão português.
  static String deviceLanguage() {
    final l = PlatformDispatcher.instance.locale.languageCode;
    return languages.containsKey(l) ? l : 'pt';
  }

  /// Blocos cujo texto aparece na tela, e qual parâmetro é o texto.
  static const _visibleBlocks = <String, List<int>>{
    'setText': [1],
    'setHint': [1],
    'doToast': [0],
    'dialogSetTitle': [1],
    'dialogSetMessage': [1],
    'dialogOkButton': [1],
    'dialogCancelButton': [1],
    'dialogNeutralButton': [1],
    'setTitle': [0],
  };

  static const _visibleActions = {ActionType.toast, ActionType.setText, ActionType.dialog};

  /// Parece texto de gente (e não id, URL, chave ou código)?
  static bool looksLikeText(String t) {
    final s = t.trim();
    if (s.isEmpty || s.length > 2000) return false;
    if (!RegExp(r'[^\W\d_]', unicode: true).hasMatch(s)) return false; // só números/símbolos
    if (RegExp(r'^(https?|ftp|file|content)://|^www\.').hasMatch(s)) return false;
    if (RegExp(r'^\{[^}]+\}$').hasMatch(s)) return false; // {item}
    if (!s.contains(' ') && RegExp(r'[._/\\]|^[a-z]+[A-Z]').hasMatch(s)) return false; // id, pacote, camelCase, caminho
    if (RegExp(r'[;{]\s*$|\breturn\b|\bnew\s+[A-Z]').hasMatch(s)) return false; // código
    return true;
  }

  static List<TranslatableText> collect(AppProject p) {
    final out = <TranslatableText>[];
    void add(String where, String text, void Function(String) apply) {
      if (looksLikeText(text)) out.add(TranslatableText(where, text, apply));
    }

    late void Function(String, List<AppAction>) actions;
    void block(String where, Block b) {
      final idx = _visibleBlocks[b.op];
      if (idx != null) {
        for (final i in idx) {
          if (i < b.params.length && b.params[i] is String) {
            add(where, b.params[i] as String, (v) => b.params[i] = v);
          }
        }
      }
      for (final x in b.params) {
        if (x is Block) block(where, x);
      }
      actions(where, b.sub1);
      actions(where, b.sub2);
    }

    void actionsInner(String where, List<AppAction> l) {
      for (final a in l) {
        if (_visibleActions.contains(a.type)) {
          add(where, a.text, (v) => a.text = v);
          if (a.type == ActionType.dialog) add(where, a.text2, (v) => a.text2 = v);
        }
        if (a.block != null) block(where, a.block!);
        actionsInner(where, a.then);
        actionsInner(where, a.otherwise);
      }
    }

    actions = actionsInner;

    for (final s in [...p.screens, ...p.customViews]) {
      add('${s.name}: título', s.title, (v) => s.title = v);
      for (final c in s.all) {
        add('${s.name}: ${c.id}', c.text, (v) => c.text = v);
        add('${s.name}: ${c.id} (dica)', c.hint, (v) => c.hint = v);
        for (final l in c.events.values) {
          actionsInner(s.name, l);
        }
        for (final m in c.includeEvents.values) {
          for (final l in m.values) {
            actionsInner(s.name, l);
          }
        }
      }
      actionsInner(s.name, s.onOpen);
      actionsInner(s.name, s.onFab);
      for (final f in s.funcs) {
        actionsInner(s.name, f.actions);
      }
      for (final l in s.activityEvents.values) {
        actionsInner(s.name, l);
      }
      for (final m in s.drawerEvents.values) {
        for (final l in m.values) {
          actionsInner(s.name, l);
        }
      }
      for (final v in s.vars) {
        for (final l in v.events.values) {
          actionsInner(s.name, l);
        }
      }
    }
    return out;
  }

  /// Aplica as traduções (texto original → traduzido). Devolve quantos textos mudaram.
  static int apply(List<TranslatableText> items, Map<String, String> tr) {
    var n = 0;
    for (final it in items) {
      final v = tr[it.text];
      if (v == null || v.trim().isEmpty || v == it.text) continue;
      // marcações como {item} e %s precisam continuar iguais
      final keep = RegExp(r'\{[^}]+\}|%[sd]').allMatches(it.text).map((m) => m.group(0)!).toList();
      if (!keep.every((k) => v.contains(k))) continue;
      it.apply(v);
      n++;
    }
    return n;
  }

  /// Traduz o projeto com a IA configurada. [onProgress] recebe (feitos, total).
  static Future<int> translate(AppProject p, String lang, {void Function(int, int)? onProgress}) async {
    final items = collect(p);
    final unique = {for (final it in items) it.text}.toList();
    if (unique.isEmpty) return 0;
    final tr = <String, String>{};
    const batch = 120;
    for (var i = 0; i < unique.length; i += batch) {
      final part = unique.sublist(i, i + batch > unique.length ? unique.length : i + batch);
      final req = StringBuffer('Traduza para ${languages[lang] ?? lang} cada texto da lista (id: texto):\n');
      for (var j = 0; j < part.length; j++) {
        req.writeln('${j + 1}: ${part[j].replaceAll('\n', r'\n')}');
      }
      final r = await AiService.instance.run(AiTask.translate, req.toString());
      for (final x in (r['items'] as List? ?? const [])) {
        if (x is! Map) continue;
        final id = int.tryParse('${x['id']}') ?? 0;
        final t = '${x['text'] ?? ''}'.replaceAll(r'\n', '\n');
        if (id >= 1 && id <= part.length && t.trim().isNotEmpty) tr[part[id - 1]] = t;
      }
      onProgress?.call(i + part.length, unique.length);
    }
    return apply(items, tr);
  }
}
