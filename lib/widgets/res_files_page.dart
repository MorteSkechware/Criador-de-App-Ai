import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

import '../models/app_project.dart';
import '../services/storage.dart';
import 'project_resources.dart';

/// Resource Manager / Resource Editor do Sketchware Pro: os arquivos XML de res/ do projeto
/// (drawable, values, anim, menu, xml…). Com [valuesOnly] mostra só values/ (strings, cores, estilos).
class ResFilesPage extends StatefulWidget {
  const ResFilesPage({super.key, required this.project, this.valuesOnly = false});
  final AppProject project;
  final bool valuesOnly;

  @override
  State<ResFilesPage> createState() => _ResFilesPageState();
}

/// Modelos de arquivo novo (pasta → conteúdo).
const _templates = <String, String>{
  'values/strings.xml': '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <string name="ola">Olá!</string>\n</resources>\n',
  'values/colors.xml': '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="minha_cor">#FF6200EE</color>\n</resources>\n',
  'values/styles.xml': '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
      '    <style name="MeuTexto">\n        <item name="android:textSize">18sp</item>\n    </style>\n</resources>\n',
  'values/dimens.xml': '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <dimen name="espaco">16dp</dimen>\n</resources>\n',
  'drawable': '<?xml version="1.0" encoding="utf-8"?>\n<shape xmlns:android="http://schemas.android.com/apk/res/android">\n'
      '    <solid android:color="#FFFFFFFF" />\n    <corners android:radius="12dp" />\n</shape>\n',
  'anim': '<?xml version="1.0" encoding="utf-8"?>\n<alpha xmlns:android="http://schemas.android.com/apk/res/android"\n'
      '    android:duration="300" android:fromAlpha="0" android:toAlpha="1" />\n',
  'menu': '<?xml version="1.0" encoding="utf-8"?>\n<menu xmlns:android="http://schemas.android.com/apk/res/android">\n'
      '    <item android:id="@+id/item1" android:title="Item" />\n</menu>\n',
  'xml': '<?xml version="1.0" encoding="utf-8"?>\n<paths />\n',
  'color': '<?xml version="1.0" encoding="utf-8"?>\n<selector xmlns:android="http://schemas.android.com/apk/res/android">\n'
      '    <item android:color="#FF000000" />\n</selector>\n',
};

String? validateResXml(String text) {
  try {
    XmlDocument.parse(text);
    return null;
  } on XmlException catch (e) {
    return 'XML com erro: ${e.message}';
  }
}

class _ResFilesPageState extends State<ResFilesPage> {
  AppProject get p => widget.project;

  Iterable<String> get _keys => (p.resFiles.keys.where((k) => !widget.valuesOnly || k.startsWith('values')).toList()..sort());

  Future<void> _save() async {
    await Storage.instance.changed(p);
    if (mounted) setState(() {});
  }

  Future<void> _edit(String key) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TextEditPage(
          title: key,
          initial: p.resFiles[key] ?? '',
          validate: validateResXml,
          onSave: (v) async {
            p.resFiles[key] = v;
            await _save();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _new() async {
    final folders = widget.valuesOnly ? ['values'] : ['drawable', 'values', 'anim', 'menu', 'color', 'xml'];
    var folder = folders.first;
    final name = TextEditingController(text: widget.valuesOnly ? 'strings' : 'fundo_cartao');
    final key = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Novo arquivo de recurso'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: folder,
              decoration: const InputDecoration(labelText: 'Pasta'),
              items: [for (final f in folders) DropdownMenuItem(value: f, child: Text(f))],
              onChanged: (v) => set(() => folder = v ?? folder),
            ),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nome', suffixText: '.xml')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, '$folder/${name.text.trim().replaceAll(RegExp(r'\.xml$'), '')}.xml'), child: const Text('Criar')),
          ],
        ),
      ),
    );
    if (key == null || !mounted) return;
    if (!AppProject.validResFile.hasMatch(key)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nome inválido: use letras minúsculas, números e _.')));
      return;
    }
    if (p.resFiles.containsKey(key)) return _edit(key);
    p.resFiles[key] = _templates[key] ?? _templates[key.split('/').first] ?? _templates['values/strings.xml']!;
    await _save();
    await _edit(key);
  }

  @override
  Widget build(BuildContext context) {
    final keys = _keys.toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.valuesOnly ? 'Resource Editor' : 'Resource Manager')),
      floatingActionButton: FloatingActionButton(key: const ValueKey('resNew'), tooltip: 'Novo arquivo', onPressed: _new, child: const Icon(Icons.add)),
      body: keys.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  widget.valuesOnly
                      ? 'Nenhum arquivo em values/. Toque em + para criar strings.xml, colors.xml ou styles.xml.'
                      : 'Nenhum recurso XML ainda. Toque em + para criar um drawable, anim, menu ou values.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(padding: const EdgeInsets.all(8), children: [
              for (final k in keys)
                Card(
                  child: ListTile(
                    key: ValueKey('res:$k'),
                    leading: Icon(k.startsWith('values') ? Icons.data_object : (k.startsWith('drawable') ? Icons.brush_outlined : Icons.description_outlined)),
                    title: Text(k.substring(k.indexOf('/') + 1)),
                    subtitle: Text('res/${k.substring(0, k.indexOf('/'))}'),
                    onTap: () => _edit(k),
                    trailing: IconButton(
                      tooltip: 'Apagar',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('Apagar $k?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        p.resFiles.remove(k);
                        await _save();
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}
