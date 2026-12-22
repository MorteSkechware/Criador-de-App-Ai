import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:material_ui/material_ui.dart';

import '../screens/motions_page.dart';
import 'code_text.dart';
import '../models/app_project.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import 'images_page.dart' show imageNameFrom;
import 'save_action.dart';

/// Gerenciadores de recursos do projeto (como Font/Assets/Java/Permission/AndroidManifest Manager
/// do Sketchware Pro — implementação própria).

const maxFontBytes = 4 * 1024 * 1024;
const maxAssetBytes = 8 * 1024 * 1024;

Future<void> _save(AppProject p) => Storage.instance.changed(p);

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

String _kb(String b64) => '${(b64.length * 3 / 4 / 1024).ceil()} KB';

Future<bool> _confirm(BuildContext context, String title, String msg) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    ) ==
    true;

Widget _empty(IconData icon, String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
        ]),
      ),
    );

/// Atalhos na tela do projeto.
class ProjectResourcesCard extends StatelessWidget {
  const ProjectResourcesCard({super.key, required this.project, required this.onChanged});
  final AppProject project;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = project;
    Widget tile(IconData icon, String title, String sub, Widget page) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(sub),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
            onChanged();
          },
        );
    final extraPerms = p.permissions.length;
    final man = (p.manifestTop.trim().isNotEmpty ? 1 : 0) + (p.manifestApp.trim().isNotEmpty ? 1 : 0);
    return Card(
      child: Column(children: [
        tile(Icons.animation, 'Animações', p.motions.isEmpty ? 'Letreiros e fundos animados' : '${p.motions.length} animação(ões)', MotionsPage(project: p)),
        tile(Icons.font_download_outlined, 'Fontes', p.fonts.isEmpty ? 'Nenhuma (.ttf/.otf)' : '${p.fonts.length} fonte(s)',
            FontsPage(project: p)),
        tile(Icons.folder_zip_outlined, 'Assets (arquivos extras)', p.assets.isEmpty ? 'Nenhum' : '${p.assets.length} arquivo(s)',
            AssetsPage(project: p)),
        tile(Icons.memory_outlined, 'Bibliotecas nativas (.so)',
            p.nativeLibs.isEmpty ? 'Nenhuma' : '${p.nativeLibs.length} arquivo(s)', NativeLibsPage(project: p)),
        tile(Icons.coffee_outlined, 'Arquivos Java e Kotlin', p.javaFiles.isEmpty && p.kotlinFiles.isEmpty ? 'Nenhuma classe extra' : '${p.javaFiles.length + p.kotlinFiles.length} classe(s)',
            JavaFilesPage(project: p)),
        tile(Icons.verified_user_outlined, 'Permissões', extraPerms == 0 ? 'Só as automáticas' : '+$extraPerms escolhida(s)',
            PermissionsPage(project: p)),
        tile(Icons.description_outlined, 'AndroidManifest', man == 0 ? 'Gerado automaticamente' : 'Com $man trecho(s) seu(s)',
            ManifestPage(project: p)),
      ]),
    );
  }
}

// ============================================================================
// Fontes
// ============================================================================
class FontsPage extends StatefulWidget {
  const FontsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<FontsPage> createState() => _FontsPageState();
}

class _FontsPageState extends State<FontsPage> {
  AppProject get p => widget.project;
  final _loaded = <String>{};

  Future<void> _preview(String n) async {
    if (_loaded.contains(n)) return;
    try {
      final l = FontLoader('proj_${p.id}_$n')..addFont(Future.value(ByteData.sublistView(base64Decode(p.fonts[n]!))));
      await l.load();
      _loaded.add(n);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _add() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    final bytes = f?.bytes;
    if (f == null || bytes == null || !mounted) return;
    final ext = f.name.toLowerCase().split('.').last;
    final magic = bytes.length > 4 ? String.fromCharCodes(bytes.sublist(0, 4)) : '';
    final isFont = ext == 'ttf' || ext == 'otf' || magic == 'OTTO' || magic == 'true' || (bytes.length > 4 && bytes[0] == 0 && bytes[1] == 1);
    if (!isFont) return _snack(context, 'Escolha um arquivo de fonte .ttf ou .otf.');
    if (bytes.length > maxFontBytes) return _snack(context, 'Fonte grande demais (máx. 4 MB).');
    final name = imageNameFrom(f.name, p.fonts.keys).replaceFirst(RegExp(r'^img_'), 'fonte_');
    p.fonts[name] = base64Encode(bytes);
    await _save(p);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final names = p.fonts.keys.toList()..sort();
    for (final n in names) {
      _preview(n);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Fontes'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar fonte'),
      ),
      body: names.isEmpty
          ? _empty(Icons.font_download_outlined,
              'Adicione fontes .ttf ou .otf. Use no bloco "fonte … estilo …" (Views) para trocar a fonte de um texto.')
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    title: Text('Aa Bb Cc 123 — Olá!',
                        style: TextStyle(fontFamily: _loaded.contains(n) ? 'proj_${p.id}_$n' : null, fontSize: 20)),
                    subtitle: Text('$n · ${_kb(p.fonts[n]!)} · assets/fonts/$n.ttf'),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirm(context, 'Remover "$n"?', 'Blocos que usam esta fonte vão ficar com aviso.')) return;
                        p.fonts.remove(n);
                        await _save(p);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

// ============================================================================
// Assets
// ============================================================================
class AssetsPage extends StatefulWidget {
  const AssetsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends State<AssetsPage> {
  AppProject get p => widget.project;

  static const _blocked = ['.jks', '.keystore', '.p12', '.pfx', '.pk8', '.pem', '.env', 'google-services', 'credential', 'secret'];

  Future<void> _add() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true, allowMultiple: true);
    if (r == null || !mounted) return;
    var added = 0;
    for (final f in r.files) {
      final bytes = f.bytes;
      if (bytes == null) continue;
      final low = f.name.toLowerCase();
      if (_blocked.any(low.contains)) {
        _snack(context, '"${f.name}" parece ser chave/credencial: não foi colocado no app.');
        continue;
      }
      if (bytes.length > maxAssetBytes) {
        _snack(context, '"${f.name}" é grande demais (máx. 8 MB).');
        continue;
      }
      var name = f.name.replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '_');
      if (!RegExp(r'^[A-Za-z0-9_]').hasMatch(name)) name = 'arquivo_$name';
      final base = name;
      var i = 2;
      while (p.assets.containsKey(name)) {
        final dot = base.lastIndexOf('.');
        name = dot > 0 ? '${base.substring(0, dot)}$i${base.substring(dot)}' : '$base$i';
        i++;
      }
      p.assets[name] = base64Encode(bytes);
      added++;
    }
    if (added > 0) await _save(p);
    if (mounted) setState(() {});
  }

  Future<void> _rename(String old) async {
    final c = TextEditingController(text: old);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Caminho do arquivo'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(helperText: 'Pode usar pastas, ex.: dados/lista.json'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    if (v == null || v == old || !mounted) return;
    if (!AppProject.validAsset.hasMatch(v) || v.contains('..') || v.startsWith('fonts/')) {
      return _snack(context, 'Caminho inválido (use letras, números, _ . - e /; "fonts/" é das Fontes).');
    }
    if (p.assets.containsKey(v)) return _snack(context, 'Já existe "$v".');
    p.assets[v] = p.assets.remove(old)!;
    await _save(p);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final names = p.assets.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Assets'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar arquivos'),
      ),
      body: names.isEmpty
          ? _empty(Icons.folder_zip_outlined,
              'Arquivos que vão dentro do APK (JSON, HTML, textos, dados…). No Java leia com '
              'getAssets().open("nome"). Na WebView: file:///android_asset/nome.')
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(n),
                    subtitle: Text('${_kb(p.assets[n]!)} · file:///android_asset/$n'),
                    onTap: () => _rename(n),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirm(context, 'Remover "$n"?', 'O arquivo sai do APK.')) return;
                        p.assets.remove(n);
                        await _save(p);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

// ============================================================================
// Bibliotecas nativas (Native Library Manager do Sketchware Pro)
// ============================================================================
class NativeLibsPage extends StatefulWidget {
  const NativeLibsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<NativeLibsPage> createState() => _NativeLibsPageState();
}

class _NativeLibsPageState extends State<NativeLibsPage> {
  AppProject get p => widget.project;

  /// Arquivo .so de verdade (cabeçalho ELF).
  static bool isElf(List<int> b) => b.length > 4 && b[0] == 0x7F && b[1] == 0x45 && b[2] == 0x4C && b[3] == 0x46;

  /// Arquitetura gravada no cabeçalho ELF (e_machine), ou null se não reconhecer.
  static String? abiOf(List<int> b) {
    if (!isElf(b) || b.length < 20) return null;
    final m = b[18] | (b[19] << 8);
    return switch (m) { 183 => 'arm64-v8a', 40 => 'armeabi-v7a', 3 => 'x86', 62 => 'x86_64', _ => null };
  }

  Future<void> _add() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true, allowMultiple: true);
    if (r == null || !mounted) return;
    var added = 0;
    for (final f in r.files) {
      final bytes = f.bytes;
      if (bytes == null) continue;
      if (!f.name.toLowerCase().endsWith('.so') || !isElf(bytes)) {
        _snack(context, '"${f.name}" não é uma biblioteca nativa (.so).');
        continue;
      }
      if (bytes.length > maxAssetBytes) {
        _snack(context, '"${f.name}" é grande demais (máx. 8 MB).');
        continue;
      }
      var name = f.name.replaceAll(RegExp(r'[^A-Za-z0-9_.\-]'), '_');
      if (!name.startsWith('lib')) name = 'lib$name';
      final abi = abiOf(bytes) ?? await _pickAbi(name);
      if (abi == null || !mounted) continue;
      p.nativeLibs['$abi/$name'] = base64Encode(bytes);
      added++;
    }
    if (added > 0) await _save(p);
    if (mounted) setState(() {});
  }

  Future<String?> _pickAbi(String name) => showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('Arquitetura de $name'),
          children: [
            for (final a in AppProject.nativeAbis) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, a), child: Text(a)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final names = p.nativeLibs.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Bibliotecas nativas'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar .so'),
      ),
      body: names.isEmpty
          ? _empty(Icons.memory_outlined,
              'Arquivos .so (C/C++) que vão em lib/<arquitetura>/ dentro do APK, como no Sketchware Pro. '
              'No Java: System.loadLibrary("nome") para libnome.so. A arquitetura é lida do próprio arquivo.')
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.memory_outlined),
                    title: Text(n.substring(n.indexOf('/') + 1)),
                    subtitle: Text('${n.substring(0, n.indexOf('/'))} · ${_kb(p.nativeLibs[n]!)}'),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirm(context, 'Remover "$n"?', 'O arquivo sai do APK.')) return;
                        p.nativeLibs.remove(n);
                        await _save(p);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

// ============================================================================
// Java
// ============================================================================
class JavaFilesPage extends StatefulWidget {
  const JavaFilesPage({super.key, required this.project});
  final AppProject project;

  @override
  State<JavaFilesPage> createState() => _JavaFilesPageState();
}

class _JavaFilesPageState extends State<JavaFilesPage> {
  AppProject get p => widget.project;

  Future<void> _new() async {
    final c = TextEditingController(text: 'Util');
    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nova classe'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome da classe', helperText: 'Começa com maiúscula, ex.: Util (Util.kt = Kotlin)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Criar')),
        ],
      ),
    );
    if (n == null || !mounted) return;
    if (n.endsWith('.kt')) {
      if (!RegExp(r'^[A-Z]').hasMatch(n) || !AppProject.validKotlinFile.hasMatch(n)) return _snack(context, 'Nome inválido. Ex.: Util.kt');
      final cls = n.replaceAll('.kt', '');
      if (p.kotlinFiles.containsKey(n) || p.javaFiles.containsKey('$cls.java')) return _snack(context, 'Já existe "$cls".');
      p.kotlinFiles[n] = 'package ${p.packageName}\n\n'
          'object $cls {\n'
          '    @JvmStatic\n'
          '    fun ola(nome: String): String = "Olá, \$nome!"\n'
          '}\n';
      await _save(p);
      if (mounted) await _edit(n);
      return;
    }
    final file = '${n.replaceAll(RegExp(r'\.java$'), '')}.java';
    if (!AppProject.validJavaFile.hasMatch(file)) return _snack(context, 'Nome inválido. Ex.: Util, MinhaClasse.');
    if (p.javaFiles.containsKey(file) || p.screens.any((s) => '${s.activity}.java' == file)) {
      return _snack(context, 'Já existe "$file".');
    }
    final cls = file.replaceAll('.java', '');
    p.javaFiles[file] = 'package ${p.packageName};\n\n'
        'import android.content.Context;\n\n'
        'public class $cls {\n\n'
        '    public static String ola(String nome) {\n'
        '        return "Olá, " + nome + "!";\n'
        '    }\n'
        '}\n';
    await _save(p);
    if (mounted) await _edit(file);
  }

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true, allowMultiple: true);
    if (r == null || !mounted) return;
    for (final f in r.files) {
      if (f.bytes == null || !RegExp(r'\.(java|kt)$').hasMatch(f.name)) continue;
      if (AppProject.validKotlinFile.hasMatch(f.name)) {
        p.kotlinFiles[f.name] = utf8.decode(f.bytes!, allowMalformed: true);
        continue;
      }
      if (!AppProject.validJavaFile.hasMatch(f.name)) {
        _snack(context, '"${f.name}": nome de classe inválido.');
        continue;
      }
      p.javaFiles[f.name] = utf8.decode(f.bytes!, allowMalformed: true);
    }
    await _save(p);
    if (mounted) setState(() {});
  }

  bool _kotlin(String file) => file.endsWith('.kt');
  Map<String, String> _filesOf(String file) => _kotlin(file) ? p.kotlinFiles : p.javaFiles;

  Future<void> _edit(String file) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TextEditPage(
          title: file,
          initial: _filesOf(file)[file] ?? '',
          hint: _kotlin(file)
              ? 'Classe Kotlin: compila só em "Compilar na nuvem".'
              : 'Classe usada pelas telas (ex.: $file → ${file.replaceAll('.java', '')}.ola("Ana") num bloco Java).',
          validate: (v) {
            if (_kotlin(file)) return v.trim().isEmpty ? 'O arquivo está vazio.' : null;
            final cls = file.replaceAll('.java', '');
            return RegExp('(class|interface|enum)\\s+$cls\\b').hasMatch(v) ? null : 'O código precisa declarar "class $cls".';
          },
          onSave: (v) async {
            _filesOf(file)[file] = v;
            await _save(p);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final names = [...p.javaFiles.keys, ...p.kotlinFiles.keys]..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Java e Kotlin'),
        actions: [SaveAction(project: p), IconButton(tooltip: 'Importar .java ou .kt', icon: const Icon(Icons.file_open_outlined), onPressed: _import)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _new,
        icon: const Icon(Icons.add),
        label: const Text('Nova classe'),
      ),
      body: names.isEmpty
          ? _empty(Icons.coffee_outlined,
              'Classes Java próprias (ajudantes, adaptadores, modelos…). Elas são compiladas junto com as telas '
              'e podem ser usadas em blocos Java e em "Meus blocos".')
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.code),
                    title: Text(n),
                    subtitle: Text((_kotlin(n) ? CodeGen.kotlinFile(p, n, p.kotlinFiles[n]!) : CodeGen.javaFile(p, n, p.javaFiles[n]!)).$1.replaceFirst('src/', '')),
                    onTap: () => _edit(n),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirm(context, 'Remover "$n"?', 'Código que usa esta classe deixa de compilar.')) return;
                        _filesOf(n).remove(n);
                        await _save(p);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

// ============================================================================
// Bibliotecas .jar do projeto (files/library/jar do Sketchware Pro)
// ============================================================================
class ProjectJarsPage extends StatefulWidget {
  const ProjectJarsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<ProjectJarsPage> createState() => _ProjectJarsPageState();
}

class _ProjectJarsPageState extends State<ProjectJarsPage> {
  AppProject get p => widget.project;

  @override
  Widget build(BuildContext context) {
    final names = p.jars.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('.jar do projeto'), actions: [SaveAction(project: p)]),
      body: names.isEmpty
          ? _empty(Icons.inventory_2_outlined, 'Nenhum .jar neste projeto. Para adicionar bibliotecas, use Bibliotecas locais.')
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(n),
                    subtitle: Text(_kb(p.jars[n]!)),
                    trailing: IconButton(
                      tooltip: 'Remover',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirm(context, 'Remover "$n"?', 'Código que usa esta biblioteca deixa de compilar.')) return;
                        p.jars.remove(n);
                        await _save(p);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
    );
  }
}

// ============================================================================
// ProGuard (Code Shrinking Manager do Sketchware Pro)
// ============================================================================
class ProguardPage extends StatefulWidget {
  const ProguardPage({super.key, required this.project});
  final AppProject project;

  @override
  State<ProguardPage> createState() => _ProguardPageState();
}

class _ProguardPageState extends State<ProguardPage> {
  AppProject get p => widget.project;

  Widget _switch(String key, String title, String sub, {required bool normal, bool enabled = true}) => SwitchListTile(
        key: ValueKey('proguard:$key'),
        title: Text(title),
        subtitle: Text(sub),
        value: (p.proguard[key] ?? '$normal') == 'true',
        onChanged: !enabled
            ? null
            : (v) async {
                setState(() => p.proguard[key] = '$v');
                await _save(p);
              },
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ProGuard'), actions: [SaveAction(project: p)]),
        body: ListView(children: [
          _switch('enabled', 'Usar ProGuard', 'Deixa o APK menor e o código mais difícil de copiar. Vale em "Compilar na nuvem".', normal: false),
          const Divider(height: 1),
          _switch('shrink', 'Encolher', 'Tira o código que o app não usa', normal: true, enabled: p.proguardOn),
          _switch('obfuscate', 'Embaralhar nomes', 'Troca os nomes das classes e métodos', normal: true, enabled: p.proguardOn),
          _switch('optimize', 'Otimizar', 'Melhora o código gerado', normal: false, enabled: p.proguardOn),
          ListTile(
            leading: const Icon(Icons.rule),
            title: const Text('Regras'),
            subtitle: Text(p.proguardRules.trim().isEmpty ? 'Nenhuma regra sua' : '${p.proguardRules.trim().split('\n').length} linha(s)'),
            trailing: const Icon(Icons.chevron_right),
            enabled: p.proguardOn,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TextEditPage(
                    title: 'proguard-rules.pro',
                    initial: p.proguardRules,
                    hint: 'Uma regra por linha, ex.: -keep class com.exemplo.** { *; }',
                    onSave: (v) async {
                      p.proguardRules = v;
                      await _save(p);
                    },
                  ),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
        ]),
      );
}

// ============================================================================
// Permissões
// ============================================================================
const commonPermissions = <String, String>{
  'android.permission.INTERNET': 'Internet',
  'android.permission.ACCESS_NETWORK_STATE': 'Ver se há conexão',
  'android.permission.ACCESS_WIFI_STATE': 'Ver o Wi-Fi',
  'android.permission.VIBRATE': 'Vibrar',
  'android.permission.WAKE_LOCK': 'Manter a tela/CPU ligada',
  'android.permission.CAMERA': 'Câmera',
  'android.permission.RECORD_AUDIO': 'Microfone',
  'android.permission.ACCESS_FINE_LOCATION': 'Localização precisa',
  'android.permission.ACCESS_COARSE_LOCATION': 'Localização aproximada',
  'android.permission.READ_EXTERNAL_STORAGE': 'Ler arquivos',
  'android.permission.WRITE_EXTERNAL_STORAGE': 'Gravar arquivos',
  'android.permission.READ_MEDIA_IMAGES': 'Ler fotos (Android 13+)',
  'android.permission.READ_MEDIA_AUDIO': 'Ler músicas (Android 13+)',
  'android.permission.READ_MEDIA_VIDEO': 'Ler vídeos (Android 13+)',
  'android.permission.POST_NOTIFICATIONS': 'Notificações (Android 13+)',
  'android.permission.CALL_PHONE': 'Fazer ligações',
  'android.permission.READ_CONTACTS': 'Ler contatos',
  'android.permission.SEND_SMS': 'Enviar SMS',
  'android.permission.BLUETOOTH': 'Bluetooth',
  'android.permission.BLUETOOTH_CONNECT': 'Bluetooth conectar (Android 12+)',
  'android.permission.FOREGROUND_SERVICE': 'Serviço em primeiro plano',
  'android.permission.RECEIVE_BOOT_COMPLETED': 'Iniciar com o celular',
  'android.permission.SET_WALLPAPER': 'Trocar papel de parede',
  'android.permission.REQUEST_INSTALL_PACKAGES': 'Instalar APKs',
};

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  AppProject get p => widget.project;

  /// Permissões que o app já põe sozinho (pelos componentes e blocos).
  Set<String> get _auto {
    final saved = List.of(p.permissions);
    p.permissions = [];
    final m = CodeGen.manifest(p);
    p.permissions = saved;
    return {for (final x in RegExp(r'uses-permission android:name="([^"]+)"').allMatches(m)) x.group(1)!};
  }

  Future<void> _toggle(String perm, bool on) async {
    setState(() => on ? p.permissions.add(perm) : p.permissions.remove(perm));
    await _save(p);
  }

  Future<void> _custom() async {
    final c = TextEditingController(text: 'android.permission.');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Outra permissão'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Adicionar')),
        ],
      ),
    );
    if (v == null || !mounted) return;
    if (!AppProject.validPermission.hasMatch(v)) return _snack(context, 'Nome inválido. Ex.: android.permission.CAMERA');
    if (!p.permissions.contains(v)) await _toggle(v, true);
  }

  @override
  Widget build(BuildContext context) {
    final auto = _auto;
    final all = {...commonPermissions.keys, ...p.permissions, ...auto}.toList()
      ..sort((a, b) => (commonPermissions[a] ?? a).compareTo(commonPermissions[b] ?? b));
    return Scaffold(
      appBar: AppBar(title: const Text('Permissões'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _custom,
        icon: const Icon(Icons.add),
        label: const Text('Outra'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 96), children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Text('As marcadas com "automática" o app já coloca pelos componentes e blocos. '
              'Permissões perigosas (câmera, localização, arquivos…) também precisam ser pedidas na hora, '
              'com o bloco de pedir permissão ou código Java.'),
        ),
        for (final perm in all)
          CheckboxListTile(
            value: auto.contains(perm) || p.permissions.contains(perm),
            onChanged: auto.contains(perm) && !p.permissions.contains(perm) ? null : (v) => _toggle(perm, v == true),
            title: Text(commonPermissions[perm] ?? perm.split('.').last),
            subtitle: Text(auto.contains(perm) ? '$perm · automática' : perm, style: const TextStyle(fontSize: 11.5)),
          ),
      ]),
    );
  }
}

// ============================================================================
// AndroidManifest
// ============================================================================
class ManifestPage extends StatefulWidget {
  const ManifestPage({super.key, required this.project});
  final AppProject project;

  @override
  State<ManifestPage> createState() => _ManifestPageState();
}

class _ManifestPageState extends State<ManifestPage> {
  AppProject get p => widget.project;

  Future<void> _edit(bool app) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TextEditPage(
          title: app ? 'Dentro de <application>' : 'Dentro de <manifest>',
          initial: app ? p.manifestApp : p.manifestTop,
          hint: app
              ? 'Ex.: <service android:name=".MeuServico" />, <receiver …>, <meta-data …>, <activity …> extra.'
              : 'Ex.: <uses-feature android:name="android.hardware.camera" android:required="false" />, <queries>…',
          validate: CodeGen.manifestXmlProblem,
          onSave: (v) async {
            if (app) {
              p.manifestApp = v;
            } else {
              p.manifestTop = v;
            }
            await _save(p);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('AndroidManifest'), actions: [SaveAction(project: p)]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.add_box_outlined),
              title: const Text('Acrescentar dentro de <manifest>'),
              subtitle: Text(p.manifestTop.trim().isEmpty ? 'uses-feature, queries, permissões com atributos…' : 'Editado'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(false),
            ),
            ListTile(
              leading: const Icon(Icons.apps_outlined),
              title: const Text('Acrescentar dentro de <application>'),
              subtitle: Text(p.manifestApp.trim().isEmpty ? 'services, receivers, providers, meta-data…' : 'Editado'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(true),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text('Manifesto final (gerado):', style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(CodeGen.manifest(p), style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
          ),
        ),
      ]),
    );
  }
}

// ============================================================================
// Editor de texto/código simples
// ============================================================================
class TextEditPage extends StatefulWidget {
  const TextEditPage({super.key, required this.title, required this.initial, required this.onSave, this.validate, this.hint = ''});
  final String title;
  final String initial;
  final String hint;
  final String? Function(String)? validate;
  final Future<void> Function(String) onSave;

  @override
  State<TextEditPage> createState() => _TextEditPageState();
}

class _TextEditPageState extends State<TextEditPage> {
  late final _c = CodeController(text: widget.initial);
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.validate?.call(_c.text);
    setState(() => _err = e);
    if (e != null) return;
    await widget.onSave(_c.text);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _c.text == widget.initial,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Sair sem salvar?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Continuar editando')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Descartar')),
            ],
          ),
        );
        if (ok == true && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [IconButton(tooltip: 'Salvar', icon: const Icon(Icons.save_outlined), onPressed: _save)],
        ),
        body: Column(children: [
          if (widget.hint.isNotEmpty || _err != null)
            Container(
              width: double.infinity,
              color: _err != null ? cs.errorContainer : cs.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Text(_err ?? widget.hint,
                  style: TextStyle(fontSize: 12.5, color: _err != null ? cs.onErrorContainer : cs.onSurfaceVariant)),
            ),
          Expanded(
            child: TextField(
              controller: _c,
              onChanged: (_) => setState(() {}),
              maxLines: null,
              expands: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: const InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.fromLTRB(12, 10, 12, 120),
              ),
            ),
          ),
          CodeBar(controller: _c),
        ]),
      ),
    );
  }
}
