import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_project.dart';

/// Widget salvo na coleção (como "Create a widget" / coleção de widgets do Sketchware Pro):
/// um componente já configurado (com os de dentro, se for layout) para arrastar em qualquer tela.
class WidgetTemplate {
  WidgetTemplate(this.name, this.json);
  String name;

  /// Componente em JSON, sem eventos (eles dependem da tela).
  final Map<String, dynamic> json;

  CompType get type => CompType.from(json['type']);

  /// Cópia nova para pôr na tela [s] (ids livres nela).
  AppComponent instantiate(AppScreen s) {
    final c = AppComponent.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    final taken = s.all.map((x) => x.id).toSet();
    void rename(AppComponent x) {
      final base = x.id.replaceFirst(RegExp(r'\d+$'), '');
      var n = 1;
      var id = '${base.isEmpty ? 'comp' : base}$n';
      while (taken.contains(id)) {
        n++;
        id = '${base.isEmpty ? 'comp' : base}$n';
      }
      x.id = id;
      taken.add(id);
      x.events.clear();
      for (final ch in x.children) {
        rename(ch);
      }
    }

    rename(c);
    return c;
  }

  static Map<String, dynamic> strip(AppComponent c) {
    final j = c.toJson()..remove('events');
    if (j['children'] is List) {
      j['children'] = [for (final ch in c.children) strip(ch)];
    }
    return j;
  }

  Map<String, dynamic> toJson() => {'name': name, 'comp': json};
}

class WidgetCollection {
  WidgetCollection._();
  static final instance = WidgetCollection._();
  static const _key = 'widget_collection';

  final items = <WidgetTemplate>[];
  bool _loaded = false;

  Future<List<WidgetTemplate>> load() async {
    if (_loaded) return items;
    final sp = await SharedPreferences.getInstance();
    try {
      final l = jsonDecode(sp.getString(_key) ?? '[]') as List;
      items
        ..clear()
        ..addAll([
          for (final m in l.whereType<Map>())
            if (m['comp'] is Map) WidgetTemplate('${m['name'] ?? 'Widget'}', Map<String, dynamic>.from(m['comp'] as Map)),
        ]);
    } catch (_) {}
    _loaded = true;
    return items;
  }

  Future<void> _save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode([for (final t in items) t.toJson()]));
  }

  Future<void> add(String name, AppComponent c) async {
    await load();
    items.add(WidgetTemplate(name, WidgetTemplate.strip(c)));
    await _save();
  }

  Future<void> remove(WidgetTemplate t) async {
    items.remove(t);
    await _save();
  }

  Future<void> rename(WidgetTemplate t, String name) async {
    t.name = name;
    await _save();
  }
}
