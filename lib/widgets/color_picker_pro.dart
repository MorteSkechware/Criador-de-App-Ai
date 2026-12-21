import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/storage.dart';

/// Seletor de cor igual ao ColorPickerDialog do Sketchware Pro: tela inteira, faixa de grupos em cima
/// (CUSTOM, colors.xml, RED … WHITE, TRANSPARENT, NONE), os tons do grupo embaixo e o botão
/// "Nova cor" que abre "Salvar na coleção" com o código hex e a amostra ao lado.
/// Devolve a cor escolhida: 0 = NONE (sem cor), [proTransparent] = TRANSPARENT.
const int proTransparent = 0x00FFFFFF;

/// Grupos de cores do Pro (a.a.a.sq), na mesma ordem: o primeiro tom é o do título.
const proColorGroups = <(String, List<int>)>[
  (
    'RED',
    [
      0xFFF44336,
      0xFFFFEBEE,
      0xFFFFCDD2,
      0xFFEF9A9A,
      0xFFE57373,
      0xFFEF5350,
      0xFFF44336,
      0xFFE53935,
      0xFFD32F2F,
      0xFFC62828,
      0xFFB71C1C,
      0xFFFF8A80,
      0xFFFF5252,
      0xFFFF1744,
      0xFFD50000,
    ],
  ),
  (
    'PINK',
    [
      0xFFE91E63,
      0xFFFCE4EC,
      0xFFF8BBD0,
      0xFFF48FB1,
      0xFFF06292,
      0xFFEC407A,
      0xFFE91E63,
      0xFFD81B60,
      0xFFC2185B,
      0xFFAD1457,
      0xFF880E4F,
      0xFFFF80AB,
      0xFFFF4081,
      0xFFF50057,
      0xFFC51162,
    ],
  ),
  (
    'PURPLE',
    [
      0xFF9C27B0,
      0xFFF3E5F5,
      0xFFE1BEE7,
      0xFFCE93D8,
      0xFFBA68C8,
      0xFFAB47BC,
      0xFF9C27B0,
      0xFF8E24AA,
      0xFF7B1FA2,
      0xFF6A1B9A,
      0xFF4A148C,
      0xFFEA80FC,
      0xFFE040FB,
      0xFFD500F9,
      0xFFAA00FF,
    ],
  ),
  (
    'DEEP PURPLE',
    [
      0xFF673AB7,
      0xFFEDE7F6,
      0xFFD1C4E9,
      0xFFB39DDB,
      0xFF9575CD,
      0xFF7E57C2,
      0xFF673AB7,
      0xFF5E35B1,
      0xFF512DA8,
      0xFF4527A0,
      0xFF311B92,
      0xFFB388FF,
      0xFF7C4DFF,
      0xFF651FFF,
      0xFF6200EA,
    ],
  ),
  (
    'INDIGO',
    [
      0xFF3F51B5,
      0xFFE8EAF6,
      0xFFC5CAE9,
      0xFF9FA8DA,
      0xFF7986CB,
      0xFF5C6BC0,
      0xFF3F51B5,
      0xFF3949AB,
      0xFF303F9F,
      0xFF283593,
      0xFF1A237E,
      0xFF8C9EFF,
      0xFF536DFE,
      0xFF3D5AFE,
      0xFF304FFE,
    ],
  ),
  (
    'BLUE',
    [
      0xFF2196F3,
      0xFFE3F2FD,
      0xFFBBDEFB,
      0xFF90CAF9,
      0xFF64B5F6,
      0xFF42A5F5,
      0xFF2196F3,
      0xFF1E88E5,
      0xFF1976D2,
      0xFF1565C0,
      0xFF0D47A1,
      0xFF82B1FF,
      0xFF448AFF,
      0xFF2979FF,
      0xFF2962FF,
    ],
  ),
  (
    'LIGHT BLUE',
    [
      0xFF03A9F4,
      0xFFE1F5FE,
      0xFFB3E5FC,
      0xFF81D4FA,
      0xFF4FC3F7,
      0xFF29B6F6,
      0xFF03A9F4,
      0xFF039BE5,
      0xFF0288D1,
      0xFF0277BD,
      0xFF01579B,
      0xFF80D8FF,
      0xFF40C4FF,
      0xFF00B0FF,
      0xFF0091EA,
    ],
  ),
  (
    'CYAN',
    [
      0xFF00BCD4,
      0xFFE0F7FA,
      0xFFB2EBF2,
      0xFF80DEEA,
      0xFF4DD0E1,
      0xFF26C6DA,
      0xFF00BCD4,
      0xFF00ACC1,
      0xFF0097A7,
      0xFF00838F,
      0xFF006064,
      0xFF84FFFF,
      0xFF18FFFF,
      0xFF00E5FF,
      0xFF00B8D4,
    ],
  ),
  (
    'TEAL',
    [
      0xFF009688,
      0xFFE0F2F1,
      0xFFB2DFDB,
      0xFF80CBC4,
      0xFF4DB6AC,
      0xFF26A69A,
      0xFF009688,
      0xFF00897B,
      0xFF00796B,
      0xFF00695C,
      0xFF004D40,
      0xFFA7FFEB,
      0xFF64FFDA,
      0xFF1DE9B6,
      0xFF00BFA5,
    ],
  ),
  (
    'GREEN',
    [
      0xFF4CAF50,
      0xFFE8F5E9,
      0xFFC8E6C9,
      0xFFA5D6A7,
      0xFF81C784,
      0xFF66BB6A,
      0xFF4CAF50,
      0xFF43A047,
      0xFF388E3C,
      0xFF2E7D32,
      0xFF1B5E20,
      0xFFB9F6CA,
      0xFF69F0AE,
      0xFF00E676,
      0xFF00C853,
    ],
  ),
  (
    'LIGHT GREEN',
    [
      0xFF8BC34A,
      0xFFF1F8E9,
      0xFFDCEDC8,
      0xFFC5E1A5,
      0xFFAED581,
      0xFF9CCC65,
      0xFF8BC34A,
      0xFF7CB342,
      0xFF689F38,
      0xFF558B2F,
      0xFF33691E,
      0xFFCCFF90,
      0xFFB2FF59,
      0xFF76FF03,
      0xFF64DD17,
    ],
  ),
  (
    'LIME',
    [
      0xFFCDDC39,
      0xFFF9FBE7,
      0xFFF0F4C3,
      0xFFE6EE9C,
      0xFFDCE775,
      0xFFD4E157,
      0xFFCDDC39,
      0xFFC0CA33,
      0xFFAFB42B,
      0xFF9E9D24,
      0xFF827717,
      0xFFF4FF81,
      0xFFEEFF41,
      0xFFC6FF00,
      0xFFAEEA00,
    ],
  ),
  (
    'YELLOW',
    [
      0xFFFFEB3B,
      0xFFFFFDE7,
      0xFFFFF9C4,
      0xFFFFF59D,
      0xFFFFF176,
      0xFFFFEE58,
      0xFFFFEB3B,
      0xFFFDD835,
      0xFFFBC02D,
      0xFFF9A825,
      0xFFF57F17,
      0xFFFFFF8D,
      0xFFFFFF00,
      0xFFFFEA00,
      0xFFFFD600,
    ],
  ),
  (
    'AMBER',
    [
      0xFFFFC107,
      0xFFFFF8E1,
      0xFFFFECB3,
      0xFFFFE082,
      0xFFFFD54F,
      0xFFFFCA28,
      0xFFFFC107,
      0xFFFFB300,
      0xFFFFA000,
      0xFFFF8F00,
      0xFFFF6F00,
      0xFFFFE57F,
      0xFFFFD740,
      0xFFFFC400,
      0xFFFFAB00,
    ],
  ),
  (
    'ORANGE',
    [
      0xFFFF9800,
      0xFFFFF3E0,
      0xFFFFE0B2,
      0xFFFFCC80,
      0xFFFFB74D,
      0xFFFFA726,
      0xFFFF9800,
      0xFFFB8C00,
      0xFFF57C00,
      0xFFEF6C00,
      0xFFE65100,
      0xFFFFD180,
      0xFFFFAB40,
      0xFFFF9100,
      0xFFFF6D00,
    ],
  ),
  (
    'DEEP ORANGE',
    [
      0xFFFF5722,
      0xFFFBE9E7,
      0xFFFFCCBC,
      0xFFFFAB91,
      0xFFFF8A65,
      0xFFFF7043,
      0xFFFF5722,
      0xFFF4511E,
      0xFFE64A19,
      0xFFD84315,
      0xFFBF360C,
      0xFFFF9E80,
      0xFFFF6E40,
      0xFFFF3D00,
      0xFFDD2C00,
    ],
  ),
  ('BROWN', [0xFF795548, 0xFFEFEBE9, 0xFFD7CCC8, 0xFFBCAAA4, 0xFFA1887F, 0xFF8D6E63, 0xFF795548, 0xFF6D4C41, 0xFF5D4037, 0xFF4E342E, 0xFF3E2723]),
  ('GREY', [0xFF9E9E9E, 0xFFFAFAFA, 0xFFF5F5F5, 0xFFEEEEEE, 0xFFE0E0E0, 0xFFBDBDBD, 0xFF9E9E9E, 0xFF757575, 0xFF616161, 0xFF424242, 0xFF212121]),
  ('BLUE GREY', [0xFF607D8B, 0xFFECEFF1, 0xFFCFD8DC, 0xFFB0BEC5, 0xFF90A4AE, 0xFF78909C, 0xFF607D8B, 0xFF546E7A, 0xFF455A64, 0xFF37474F, 0xFF263238]),
  ('BLACK', [0xFF000000]),
  ('WHITE', [0xFFFFFFFF]),
];

const _customKey = 'customColors';

/// Cores salvas pelo "Nova cor" (iguais para todos os projetos, como o custom_colors do Pro).
List<int> proCustomColors() {
  final raw = Storage.instance.settings[_customKey];
  if (raw is! List) return [];
  return [
    for (final x in raw)
      if (int.tryParse('$x') case final int v) v,
  ];
}

/// Lê um código hex digitado (RGB, ARGB, com ou sem #). Como o Pro: sem alfa vira opaco.
int? parseHexColor(String text) {
  var t = text.trim();
  if (t.startsWith('#')) t = t.substring(1);
  if (!RegExp(r'^[0-9a-fA-F]{6}$|^[0-9a-fA-F]{8}$').hasMatch(t)) return null;
  if (t.length == 6) t = 'FF$t';
  return int.parse(t, radix: 16);
}

String _hex(int c) => '#${(c & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';
String _hex6(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Texto escuro em cor clara e branco em cor escura (o displayNameColor do Pro).
Color _ink(int c) => Color(c | 0xFF000000).computeLuminance() > 0.6 ? const Color(0xFF212121) : Colors.white;

/// Cores de values/colors.xml do projeto (as padrão do tema e as do usuário).
List<(String, int)> projectXmlColors(AppProject p) {
  final out = <(String, int)>[
    ('colorAccent', p.color),
    ('colorPrimary', p.color),
    ('colorPrimaryDark', _darken(p.color)),
    ('colorControlHighlight', 0x40000000 | (p.color & 0xFFFFFF)),
    ('colorControlNormal', p.color),
  ];
  for (final e in p.resFiles.entries) {
    if (!e.key.endsWith('.xml') || !e.key.contains('values')) continue;
    for (final m in RegExp(r'<color\s+name="([^"]+)"\s*>\s*(#[0-9a-fA-F]{6,8})\s*<').allMatches(e.value)) {
      final v = parseHexColor(m.group(2)!);
      if (v == null) continue;
      out.removeWhere((x) => x.$1 == m.group(1));
      out.add((m.group(1)!, v));
    }
  }
  return out;
}

int _darken(int argb) {
  int ch(int shift) => (((argb >> shift) & 0xFF) * 0.8).round() << shift;
  return (argb & 0xFF000000) | ch(16) | ch(8) | ch(0);
}

Future<int?> showProColorPicker(BuildContext context, {required int value, AppProject? project, bool transparent = true}) {
  return Navigator.push<int>(
    context,
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black54,
      pageBuilder: (_, _, _) => ProColorPicker(value: value, project: project, transparent: transparent),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

class ProColorPicker extends StatefulWidget {
  const ProColorPicker({super.key, required this.value, this.project, this.transparent = true});
  final int value;
  final AppProject? project;
  final bool transparent;

  @override
  State<ProColorPicker> createState() => _ProColorPickerState();
}

/// Um grupo da faixa de cima.
class _Group {
  _Group(this.name, this.title, this.rows, {this.custom = false, this.xml = false});
  final String name;
  final int title; // cor do quadrado do título
  final List<(String, int)> rows; // (nome, cor)
  final bool custom, xml;
}

class _ProColorPickerState extends State<ProColorPicker> {
  late List<_Group> _groups;
  late int _shown; // grupo mostrado embaixo
  int _selGroup = -1, _selRow = -1; // onde está a cor atual (o ✓)

  @override
  void initState() {
    super.initState();
    _build();
    _shown = _selGroup >= 0 ? _selGroup : _firstPalette;
  }

  int get _firstPalette => _groups.indexWhere((g) => !g.custom && !g.xml);

  void _build() {
    _groups = [
      _Group('CUSTOM', 0xFFF6F6F6, [for (final c in proCustomColors()) ('', c)], custom: true),
      if (widget.project != null) _Group('colors.xml', 0xFFF6F6F6, projectXmlColors(widget.project!), xml: true),
      for (final (n, cs) in proColorGroups) _Group(n, cs.first, [for (final c in cs) (n, c)]),
      if (widget.transparent) _Group('TRANSPARENT', 0x00000000, [('TRANSPARENT', proTransparent)]),
      _Group('NONE', 0x00000000, [('NONE', 0)]),
    ];
    _selGroup = _selRow = -1;
    // como o Pro: procura a cor nos grupos de cores (o último que tiver ganha), não no colors.xml
    for (var g = 0; g < _groups.length; g++) {
      if (_groups[g].xml) continue;
      for (var r = 0; r < _groups[g].rows.length; r++) {
        if (_groups[g].rows[r].$2 == widget.value) {
          _selGroup = g;
          _selRow = r;
          break;
        }
      }
    }
  }

  void _tapGroup(int i) {
    final g = _groups[i];
    if (g.rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(g.custom ? 'Nenhuma cor salva ainda' : 'colors.xml está vazio')));
      return;
    }
    setState(() => _shown = i);
  }

  Future<void> _newColor() async {
    final c = TextEditingController();
    final r = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final v = parseHexColor(c.text);
          return AlertDialog(
            key: const ValueKey('newColorDialog'),
            title: const Text('Salvar na coleção', textAlign: TextAlign.center),
            content: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('newColorHex'),
                    controller: c,
                    autofocus: true,
                    autocorrect: false,
                    decoration: InputDecoration(
                      hintText: 'Código hex da cor',
                      errorText: c.text.isEmpty || v != null ? null : 'Use 6 ou 8 dígitos (ex.: FF5722)',
                    ),
                    onChanged: (_) => set(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  key: const ValueKey('newColorPreview'),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: v == null ? Colors.white : Color(v),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.black26),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              TextButton(key: const ValueKey('newColorSave'), onPressed: v == null ? null : () => Navigator.pop(ctx, v), child: const Text('Salvar')),
            ],
          );
        },
      ),
    );
    if (r == null || !mounted) return;
    final list = proCustomColors()..remove(r);
    list.insert(0, r);
    final save = Storage.instance.setSetting(_customKey, list); // a lista muda na hora; o arquivo grava depois
    setState(() {
      _build();
      _shown = 0;
    });
    await save;
  }

  Future<void> _removeCustom(int color) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar cor salva?'),
        content: Text(_hex(color)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await Storage.instance.setSetting(_customKey, proCustomColors()..remove(color));
    if (!mounted) return;
    setState(() {
      _build();
      if (_groups[0].rows.isEmpty && _shown == 0) _shown = _firstPalette;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = _groups[_shown];
    return Scaffold(
      key: const ValueKey('proColorPicker'),
      backgroundColor: cs.surface,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('newColor'),
        onPressed: _newColor,
        icon: const Icon(Icons.add),
        label: const Text('Nova cor'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
              child: Text('Escolha a cor', style: Theme.of(context).textTheme.headlineSmall),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                'Digite um código hex em "Nova cor" ou escolha uma cor da lista abaixo.',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
            // faixa de grupos (layout_color_title do Pro)
            SizedBox(
              height: 72,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ListView.builder(
                  key: const ValueKey('colorGroups'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _groups.length,
                  itemBuilder: (_, i) {
                    final x = _groups[i];
                    final clear = x.title >> 24 == 0;
                    final ink = clear ? cs.onSurface : _ink(x.title);
                    return GestureDetector(
                      key: ValueKey('colorGroup:${x.name}'),
                      onTap: () => _tapGroup(i),
                      onLongPress: x.custom && x.rows.isNotEmpty ? () => _removeAll() : null,
                      child: Container(
                        width: 76,
                        margin: const EdgeInsets.only(right: 2),
                        padding: const EdgeInsets.all(6),
                        color: clear ? cs.surfaceContainerHighest : Color(x.title),
                        child: Stack(
                          children: [
                            Text(
                              x.name,
                              style: TextStyle(fontSize: 12, color: ink, height: 1.15),
                              textAlign: TextAlign.center,
                            ),
                            if (i == _selGroup)
                              Align(
                                alignment: Alignment.bottomRight,
                                child: Icon(Icons.check_circle_outline, size: 18, color: ink),
                              ),
                            if (i == _shown)
                              Align(
                                alignment: Alignment.bottomLeft,
                                child: Container(width: 18, height: 3, color: ink),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            // tons do grupo (color_picker_item do Pro)
            Expanded(
              child: ListView.builder(
                key: const ValueKey('colorRows'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                itemCount: g.rows.length,
                itemBuilder: (_, r) {
                  final (name, c) = g.rows[r];
                  final clear = c >> 24 == 0;
                  final ink = clear ? cs.onSurfaceVariant : _ink(c);
                  final code = c == 0 ? 'NONE' : (c == proTransparent ? 'TRANSPARENT' : (g.custom ? _hex(c) : _hex6(c)));
                  return InkWell(
                    key: ValueKey('colorRow:$r'),
                    onTap: () => Navigator.pop(context, c),
                    onLongPress: g.custom ? () => _removeCustom(c) : null,
                    child: Container(
                      height: 56,
                      color: clear ? null : Color(c),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 28,
                            child: _shown == _selGroup && r == _selRow ? Icon(Icons.check_circle_outline, size: 20, color: ink) : null,
                          ),
                          Expanded(
                            child: Text(
                              g.xml || r == 0 ? name : '',
                              style: TextStyle(color: ink, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text(code, style: TextStyle(color: ink, letterSpacing: 0.5)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _removeAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar todas as cores salvas?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await Storage.instance.setSetting(_customKey, null);
    if (!mounted) return;
    setState(() {
      _build();
      if (_shown == 0) _shown = _firstPalette;
    });
  }
}
