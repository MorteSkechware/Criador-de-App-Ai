import 'app_project.dart';

/// Propriedades que o Sketchware Pro tem como campo próprio no painel (ViewBean/TextBean/ImageBean)
/// e que no Criador ficam guardadas em [AppComponent.customAttrs] (o gerador de XML já as escreve).
///
/// O código do Pro foi só referência (Ox.java, sq.java): aqui cada propriedade é um atalho para um
/// atributo XML, sem campo novo no modelo. Ao importar um .swb os campos do Pro viram estes atributos
/// e ao exportar voltam para os campos do Pro (e saem do "inject").
class ProProp {
  const ProProp(this.attr, this.label, this.types, this.options, this.def, {this.number = false, this.color = false, this.unit = ''});

  /// Atributo XML (ex.: android:inputType).
  final String attr;
  final String label;
  final Set<CompType> types;

  /// Valor XML → nome mostrado (vazio quando é número ou cor).
  final Map<String, String> options;

  /// Valor quando o atributo não está em customAttrs (o que o app gerado já usa).
  final String def;
  final bool number, color;
  final String unit;

  String valueOf(AppComponent c) => c.customAttrs[attr] ?? def;

  String shown(AppComponent c) {
    final v = valueOf(c);
    if (number) return v.isEmpty ? 'padrão' : (v.endsWith(unit) ? v : '$v$unit');
    if (color) return v.isEmpty ? 'padrão' : v;
    return options[v] ?? v;
  }

  /// Grava (o valor padrão tira o atributo, para o XML ficar limpo).
  void set(AppComponent c, String v) {
    if (v.isEmpty || v == def) {
      c.customAttrs.remove(attr);
    } else {
      c.customAttrs[attr] = v;
    }
  }

  bool appliesTo(CompType t) => types.contains(t);
}

class ProViewProps {
  static const _inputs = {CompType.input, CompType.autoComplete, CompType.multiAutoComplete, CompType.textInput};
  static const _checkable = {CompType.checkbox, CompType.toggle, CompType.radio};

  // valores iguais aos do Pro (sq.i / sq.e / sq.f / sq.h / sq.j)
  static const inputTypes = {
    'text': 'texto',
    'numberSigned': 'número',
    'numberDecimal': 'número decimal',
    'numberSigned|numberDecimal': 'número com sinal e decimal',
    'phone': 'telefone',
    'textPassword': 'senha',
    'textEmailAddress': 'e-mail',
    'textMultiLine': 'várias linhas',
  };
  static const imeOptions = {
    '': 'normal',
    'actionNone': 'nenhuma',
    'actionGo': 'ir',
    'actionSearch': 'buscar',
    'actionSend': 'enviar',
    'actionNext': 'próximo',
    'actionDone': 'concluído',
  };
  static const scaleTypes = {
    'fitXY': 'FIT_XY',
    'fitStart': 'FIT_START',
    'fitCenter': 'FIT_CENTER',
    'fitEnd': 'FIT_END',
    'center': 'CENTER',
    'centerCrop': 'CENTER_CROP',
    'centerInside': 'CENTER_INSIDE',
  };
  static const days = {
    '1': 'domingo',
    '2': 'segunda',
    '3': 'terça',
    '4': 'quarta',
    '5': 'quinta',
    '6': 'sexta',
    '7': 'sábado',
  };
  static const _bool = {'true': 'sim', 'false': 'não'};
  static const progressCircle = '?android:attr/progressBarStyle';
  static const progressHorizontal = '?android:attr/progressBarStyleHorizontal';

  static final all = <ProProp>[
    ProProp('android:inputType', 'Tipo de entrada', _inputs, inputTypes, 'text'),
    ProProp('android:imeOptions', 'Botão do teclado', _inputs, imeOptions, ''),
    ProProp('android:singleLine', 'Linha única', {..._inputs, CompType.text, CompType.button, CompType.materialButton}, _bool, 'false'),
    ProProp('android:textColorHint', 'Cor da dica', _inputs, {}, '', color: true),
    ProProp('android:checked', 'Marcado', _checkable, _bool, 'false'),
    ProProp('android:scaleType', 'Escala da imagem', {CompType.image}, scaleTypes, 'fitCenter'),
    ProProp('android:spinnerMode', 'Modo da lista suspensa', {CompType.spinner}, {'dropdown': 'dropdown', 'dialog': 'dialog'}, 'dropdown'),
    ProProp('android:dividerHeight', 'Altura do divisor', {CompType.list}, {}, '', number: true, unit: 'dp'),
    ProProp('style', 'Estilo da barra', {CompType.progress}, {progressHorizontal: 'horizontal', progressCircle: 'círculo'}, progressHorizontal),
    ProProp('android:indeterminate', 'Indeterminado', {CompType.progress}, _bool, 'false'),
    ProProp('android:firstDayOfWeek', 'Primeiro dia da semana', {CompType.calendarView}, days, '1'),
    ProProp('android:weightSum', 'Soma dos pesos', {CompType.linearH, CompType.linearV}, {}, '', number: true),
    ProProp('android:enabled', 'Ativado', {...CompType.values}, _bool, 'true'),
    ProProp('android:clickable', 'Clicável', {...CompType.values}, _bool, 'true'),
  ];

  /// Regras de posição dentro do RelativeLayout (property_parent_attr do Pro).
  /// As que apontam para outro widget levam "@id/outro"; as outras valem "true".
  static const relativeIds = [
    'android:layout_below',
    'android:layout_above',
    'android:layout_toStartOf',
    'android:layout_toEndOf',
    'android:layout_toLeftOf',
    'android:layout_toRightOf',
    'android:layout_alignStart',
    'android:layout_alignEnd',
    'android:layout_alignLeft',
    'android:layout_alignRight',
    'android:layout_alignTop',
    'android:layout_alignBottom',
    'android:layout_alignBaseline',
  ];
  static const relativeFlags = [
    'android:layout_centerInParent',
    'android:layout_centerVertical',
    'android:layout_centerHorizontal',
    'android:layout_alignParentStart',
    'android:layout_alignParentEnd',
    'android:layout_alignParentLeft',
    'android:layout_alignParentRight',
    'android:layout_alignParentTop',
    'android:layout_alignParentBottom',
  ];
  static bool isRelativeRule(String attr) => relativeIds.contains(attr) || relativeFlags.contains(attr);

  /// Nome curto da regra (ex.: android:layout_below → below).
  static String ruleName(String attr) => attr.replaceFirst('android:layout_', '');

  /// Regras ativas do widget, em texto curto (ex.: "below texto1, alignParentEnd").
  static String rulesOf(AppComponent c) {
    final r = [
      for (final e in c.customAttrs.entries)
        if (isRelativeRule(e.key)) relativeIds.contains(e.key) ? '${ruleName(e.key)} ${e.value.replaceFirst(RegExp(r'^@\+?id/'), '')}' : ruleName(e.key),
    ];
    return r.isEmpty ? 'nenhuma' : r.join(', ');
  }

  /// Sugestões de atributos para "Atributos personalizados" (populateAttributes do Pro).
  static List<String> attrSuggestions(CompType t) {
    final out = <String>[
      'android:background', 'android:backgroundTint', 'android:alpha', 'android:visibility',
      'android:padding', 'android:layout_margin', 'android:elevation', 'android:rotation',
      'android:scaleX', 'android:scaleY', 'android:translationX', 'android:translationY',
    ];
    if (t.hasText) {
      out.addAll(const [
        'android:textSize', 'android:textColor', 'android:textStyle', 'android:fontFamily', 'android:typeface',
        'android:lines', 'android:maxLines', 'android:singleLine', 'android:gravity', 'android:ellipsize',
        'android:letterSpacing', 'android:lineSpacingExtra', 'android:textAllCaps',
        'android:drawableLeft', 'android:drawableTop', 'android:drawableRight', 'android:drawableBottom',
        'android:drawablePadding', 'android:drawableTint',
      ]);
    }
    if (t.isInput) out.addAll(const ['android:hint', 'android:textColorHint', 'android:inputType', 'android:imeOptions', 'android:maxLength']);
    if (t == CompType.image || t == CompType.circleImage) {
      out.addAll(const ['android:src', 'android:scaleType', 'android:tint', 'android:adjustViewBounds', 'android:cropToPadding']);
    }
    if (t == CompType.linearH || t == CompType.linearV || t == CompType.radioGroup || t == CompType.card) {
      out.addAll(const ['android:orientation', 'android:gravity', 'android:weightSum', 'android:baselineAligned']);
    }
    if (t.isContainer) out.addAll(const ['android:clipChildren', 'android:clipToPadding', 'android:animateLayoutChanges']);
    if (t == CompType.progress || t == CompType.seek) {
      out.addAll(const ['android:max', 'android:progress', 'android:indeterminate', 'android:indeterminateTint', 'android:progressTint']);
    }
    if (t == CompType.seek) out.add('android:thumbTint');
    if (_checkable.contains(t)) out.addAll(const ['android:checked', 'android:button', 'android:buttonTint']);
    if (t == CompType.list) out.addAll(const ['android:divider', 'android:dividerHeight', 'android:choiceMode', 'android:fastScrollEnabled']);
    final seen = <String>{};
    return [for (final x in out) if (seen.add(x)) x]..sort();
  }

  static List<ProProp> of(CompType t) => [for (final p in all) if (p.appliesTo(t) && t != CompType.include) p];

  static const _inputTypeCodes = {
    1: 'text',
    4098: 'numberSigned',
    8194: 'numberDecimal',
    12290: 'numberSigned|numberDecimal',
    3: 'phone',
    129: 'textPassword',
  };
  static const _imeCodes = {1: 'actionNone', 2: 'actionGo', 3: 'actionSearch', 4: 'actionSend', 5: 'actionNext', 6: 'actionDone'};

  static String _hex(int v) => '#${(v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

  /// Campos do ViewBean do Pro (num .swb) → atributos do Criador. Só o que foge do padrão.
  /// O "inject" do .swb é lido depois e vence (igual ao Pro, que pula o campo quando o inject já tem o atributo).
  static void fromBean(AppComponent c, Map<String, dynamic> v, Map<String, dynamic> text, Map<String, dynamic> layout) {
    int n(Object? x, int def) => x is num ? x.toInt() : int.tryParse('$x') ?? def;
    final t = c.type;
    void put(String k, String val) {
      final p = all.firstWhere((p) => p.attr == k);
      if (p.appliesTo(t)) p.set(c, val);
    }

    if (_inputs.contains(t)) {
      final it = _inputTypeCodes[n(text['inputType'], 1)];
      if (it != null) put('android:inputType', it);
      final ime = _imeCodes[n(text['imeOption'], 0)];
      if (ime != null) put('android:imeOptions', ime);
      final hc = text['hintColor'];
      if (hc is num && (hc.toInt() & 0xFFFFFFFF) != 0xFF607D8B && (hc.toInt() & 0xFFFFFF) != 0xFFFFFF) {
        put('android:textColorHint', _hex(hc.toInt()));
      }
    }
    if (n(text['singleLine'], 0) != 0) put('android:singleLine', 'true');
    if (n(v['checked'], 0) == 1) put('android:checked', 'true');
    if (n(v['enabled'], 1) == 0) put('android:enabled', 'false');
    if (n(v['clickable'], 1) == 0) put('android:clickable', 'false');
    if (t == CompType.image) {
      final img = v['image'];
      final st = img is Map ? '${img['scaleType'] ?? ''}' : '';
      final xml = {
        'FIT_XY': 'fitXY',
        'FIT_START': 'fitStart',
        'FIT_CENTER': 'fitCenter',
        'FIT_END': 'fitEnd',
        'CENTER': 'center',
        'CENTER_CROP': 'centerCrop',
        'CENTER_INSIDE': 'centerInside',
      }[st];
      if (xml != null) put('android:scaleType', xml);
    }
    if (t == CompType.spinner) put('android:spinnerMode', n(v['spinnerMode'], 1) == 0 ? 'dialog' : 'dropdown');
    if (t == CompType.list) {
      final dh = n(v['dividerHeight'], 1);
      if (dh != 1 && dh >= 0) put('android:dividerHeight', '${dh}dp');
    }
    if (t == CompType.progress) {
      final ps = '${v['progressStyle'] ?? ''}';
      if (ps.contains('Horizontal')) {
        put('style', progressHorizontal);
      } else if (ps.isNotEmpty) {
        put('style', progressCircle);
      }
      if ('${v['indeterminate']}' == 'true') put('android:indeterminate', 'true');
    }
    if (t == CompType.calendarView) {
      final d = n(v['firstDayOfWeek'], 1);
      if (d >= 1 && d <= 7) put('android:firstDayOfWeek', '$d');
    }
    if (t == CompType.linearH || t == CompType.linearV) {
      final ws = n(layout['weightSum'], 0);
      if (ws > 0) put('android:weightSum', '$ws');
    }    final pa = v['parentAttributes'];
    if (pa is Map) {
      pa.forEach((k, val) {
        final key = '$k', value = '$val'.trim();
        if (value.isEmpty || !isRelativeRule(key)) return;
        if (relativeIds.contains(key)) {
          final id = value.replaceFirst(RegExp(r'^@\+?id/'), '');
          if (AppComponent.validId.hasMatch(id)) c.customAttrs[key] = '@id/$id';
        } else if (value == 'true' || value == 'false') {
          c.customAttrs[key] = value;
        }
      });
    }
  }

  /// Atributos do Criador → campos do ViewBean do Pro. Devolve os atributos que já foram
  /// para um campo (o exportador não os repete no "inject").
  static Set<String> toBean(AppComponent c, Map<String, dynamic> v) {
    final done = <String>{};
    final text = v['text'] as Map<String, dynamic>;
    final layout = v['layout'] as Map<String, dynamic>;
    final a = c.customAttrs;
    final t = c.type;
    bool has(String k) => a.containsKey(k) && all.any((p) => p.attr == k && p.appliesTo(t));
    void ok(String k) => done.add(k);

    if (has('android:inputType')) {
      final code = _inputTypeCodes.entries.where((e) => e.value == a['android:inputType']).firstOrNull?.key;
      if (code != null) {
        text['inputType'] = code;
        ok('android:inputType');
      }
    }
    if (has('android:imeOptions')) {
      final code = _imeCodes.entries.where((e) => e.value == a['android:imeOptions']).firstOrNull?.key;
      if (code != null) {
        text['imeOption'] = code;
        ok('android:imeOptions');
      }
    }
    if (has('android:textColorHint')) {
      final h = a['android:textColorHint']!;
      final m = RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$').firstMatch(h);
      if (m != null) {
        var x = int.parse(m[1]!, radix: 16);
        if (m[1]!.length == 6) x |= 0xFF000000;
        text['hintColor'] = x >= 0x80000000 ? x - 0x100000000 : x;
        ok('android:textColorHint');
      }
    }
    if (has('android:singleLine') && a['android:singleLine'] == 'true') {
      text['singleLine'] = 1;
      ok('android:singleLine');
    }
    if (has('android:checked') && a['android:checked'] == 'true') {
      v['checked'] = 1;
      ok('android:checked');
    }
    if (has('android:enabled') && a['android:enabled'] == 'false') {
      v['enabled'] = 0;
      ok('android:enabled');
    }
    if (has('android:clickable') && a['android:clickable'] == 'false') {
      v['clickable'] = 0;
      ok('android:clickable');
    }
    if (has('android:scaleType')) {
      final st = scaleTypes[a['android:scaleType']];
      final img = v['image'];
      if (st != null && img is Map) {
        img['scaleType'] = st;
        ok('android:scaleType');
      }
    }
    if (has('android:spinnerMode')) {
      v['spinnerMode'] = a['android:spinnerMode'] == 'dialog' ? 0 : 1;
      ok('android:spinnerMode');
    }
    if (has('android:dividerHeight')) {
      final d = int.tryParse(a['android:dividerHeight']!.replaceAll('dp', ''));
      if (d != null) {
        v['dividerHeight'] = d;
        ok('android:dividerHeight');
      }
    }
    if (has('style')) {
      final s = a['style']!;
      if (s == progressCircle || s == progressHorizontal) {
        v['progressStyle'] = s == progressCircle ? '?android:progressBarStyle' : '?android:progressBarStyleHorizontal';
        ok('style');
      }
    }
    if (has('android:indeterminate')) {
      v['indeterminate'] = a['android:indeterminate'];
      ok('android:indeterminate');
    }
    if (has('android:firstDayOfWeek')) {
      final d = int.tryParse(a['android:firstDayOfWeek']!);
      if (d != null) {
        v['firstDayOfWeek'] = d;
        ok('android:firstDayOfWeek');
      }
    }
    if (has('android:weightSum')) {
      final d = int.tryParse(a['android:weightSum']!);
      if (d != null) {
        layout['weightSum'] = d;
        ok('android:weightSum');
      }
    }
    final pa = <String, String>{};
    for (final e in a.entries) {
      if (!isRelativeRule(e.key)) continue;
      pa[e.key] = relativeIds.contains(e.key) ? e.value.replaceFirst(RegExp(r'^@\+?id/'), '') : e.value;
      ok(e.key);
    }
    if (pa.isNotEmpty) v['parentAttributes'] = pa;
    return done;
  }
}
