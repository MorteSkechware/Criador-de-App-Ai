import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/theme_palette_editor.dart';
import '../models/app_project.dart';
import '../services/cloud_build.dart' show GoogleServicesInfo;
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/project_resources.dart' show NativeLibsPage, ProguardPage, ProjectJarsPage;
import 'local_libs_page.dart';

/// Gerenciador de bibliotecas, como o Library Manager do Sketchware Pro:
/// AppCompat e Design, Material 3, Firebase, AdMob e Google Maps; depois as bibliotecas externas
/// (locais e nativas). Cada item mostra se está ligado (ON/OFF) e abre a página dele.
class LibraryManagerPage extends StatefulWidget {
  const LibraryManagerPage({super.key, required this.project});
  final AppProject project;

  @override
  State<LibraryManagerPage> createState() => _LibraryManagerPageState();
}

class _LibraryManagerPageState extends State<LibraryManagerPage> {
  AppProject get p => widget.project;

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(t, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
    );
    Widget item(IconData icon, String title, String sub, bool? on, Widget page, String key) => Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: ListTile(
        key: ValueKey(key),
        leading: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon),
            if (on != null)
              Text(on ? 'ON' : 'OFF', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: on ? cs.primary : cs.outline)),
          ],
        ),
        title: Text(title),
        subtitle: Text(sub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(page),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Gerenciador de bibliotecas')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          item(Icons.layers_outlined, 'AppCompat e Design', 'Drawer, Toolbar, botão flutuante (FAB)', p.useAndroidx || p.material3,
              _SwitchLibPage(project: p, kind: _Lib.compat), 'libCompat'),
          item(Icons.palette_outlined, 'Material 3', 'Visual Material moderno com cores do tema', p.material3,
              _SwitchLibPage(project: p, kind: _Lib.material3), 'libMaterial3'),
          item(Icons.local_fire_department_outlined, 'Firebase', 'Banco online, login e arquivos', p.firebaseOn, FirebaseSettingsPage(project: p),
              'libFirebase'),
          item(Icons.campaign_outlined, 'AdMob', 'Anúncios do Google', p.admobOn, AdmobSettingsPage(project: p), 'libAdmob'),
          item(Icons.map_outlined, 'Google Maps', 'Mapa do Google', p.mapsOn, MapsSettingsPage(project: p), 'libMaps'),
          header('Bibliotecas externas'),
          item(Icons.inventory_2_outlined, 'Bibliotecas locais', p.localLibs.isEmpty ? 'Adicionar .jar/.aar e do Maven' : '${p.localLibs.length} ligada(s)',
              null, LocalLibsPage(project: p), 'libLocal'),
          item(Icons.memory_outlined, 'Bibliotecas nativas', p.nativeLibs.isEmpty ? 'Adicionar arquivos .so' : '${p.nativeLibs.length} arquivo(s)', null,
              NativeLibsPage(project: p), 'libNative'),
          if (p.jars.isNotEmpty)
            item(Icons.folder_zip_outlined, '.jar do projeto', '${p.jars.length} arquivo(s)', null, ProjectJarsPage(project: p), 'libJars'),
          item(Icons.shield_outlined, 'ProGuard', 'Encolher e proteger o código do app', p.proguardOn, ProguardPage(project: p), 'libProguard'),
        ],
      ),
    );
  }
}

enum _Lib { compat, material3 }

/// AppCompat e Design / Material 3: só o interruptor e a explicação (como no Pro).
class _SwitchLibPage extends StatefulWidget {
  const _SwitchLibPage({required this.project, required this.kind});
  final AppProject project;
  final _Lib kind;

  @override
  State<_SwitchLibPage> createState() => _SwitchLibPageState();
}

class _SwitchLibPageState extends State<_SwitchLibPage> {
  AppProject get p => widget.project;

  @override
  Widget build(BuildContext context) {
    final compat = widget.kind == _Lib.compat;
    final on = compat ? (p.useAndroidx || p.material3) : p.material3;
    return Scaffold(
      appBar: AppBar(title: Text(compat ? 'AppCompat e Design' : 'Material 3')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            key: const ValueKey('libSwitch'),
            title: const Text('Ligado'),
            value: on,
            onChanged: (v) async {
              setState(() {
                if (compat) {
                  p.useAndroidx = v;
                  if (!v) p.material3 = false; // Material 3 vive dentro da AppCompat (como no Pro)
                } else {
                  p.setMaterial3(v);
                }
              });
              await Storage.instance.changed(p);
            },
          ),
          const SizedBox(height: 8),
          Text(compat
              ? 'Usa a AppCompat e a Material Design do AndroidX: Drawer, Toolbar, botão flutuante, CardView, abas e '
                  'navegação inferior. Liga sozinha quando a tela usa uma dessas peças. O APK fica maior.'
              : 'Tema Material 3 (cores, botões e campos do visual novo do Android). Liga a AppCompat junto.'),
          if (!compat && on) ThemePaletteEditor(project: p),
        ],
      ),
    );
  }
}

/// Campo de texto com rótulo e ícone, no jeito das páginas do Library Manager do Pro.
Widget _field(String label, IconData icon, TextEditingController c, {String? hint, Key? key, bool enabled = true}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextField(
    key: key,
    controller: c,
    enabled: enabled,
    decoration: InputDecoration(labelText: label, hintText: hint, prefixIcon: Icon(icon), border: const OutlineInputBorder()),
  ),
);

/// Firebase Manager do Pro: ligar, URL do banco, App ID, chave da API, bucket e "importar do google-services.json".
class FirebaseSettingsPage extends StatefulWidget {
  const FirebaseSettingsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<FirebaseSettingsPage> createState() => _FirebaseSettingsPageState();
}

class _FirebaseSettingsPageState extends State<FirebaseSettingsPage> {
  AppProject get p => widget.project;
  late final url = TextEditingController(text: p.firebaseUrl);
  late final appId = TextEditingController(text: p.firebaseAppId);
  late final key = TextEditingController(text: p.firebaseApiKey);
  late final bucket = TextEditingController(text: p.firebaseBucket);
  late bool on = p.firebaseUrl.isNotEmpty && !p.firebaseOff;

  @override
  void dispose() {
    for (final c in [url, appId, key, bucket]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _usesFirebase => CodeGen.usesFirebase(p);

  Future<void> _toggle(bool v) async {
    if (!v && _usesFirebase) {
      // o Pro apaga os componentes Firebase ao desligar; o Criador não apaga nada, só avisa
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded),
          title: const Text('Aviso'),
          content: const Text('Este projeto tem componentes Firebase. Desligando, eles param de funcionar no app '
              '(nada é apagado: os dados ficam guardados aqui). Continuar?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Desligar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => on = v);
  }

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final b = r?.files.single.bytes;
    if (b == null || !mounted) return;
    try {
      final g = GoogleServicesInfo.parse(utf8.decode(b, allowMalformed: true), package: p.packageName);
      setState(() {
        if (g.databaseUrl.isNotEmpty) url.text = g.databaseUrl;
        if (g.appId.isNotEmpty) appId.text = g.appId;
        if (g.apiKey.isNotEmpty) key.text = g.apiKey;
        if (g.bucket.isNotEmpty) bucket.text = g.bucket;
        on = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Firebase "${g.projectId}" lido.'
            '${g.databaseUrl.isEmpty ? ' Este projeto ainda não tem Realtime Database: crie no console e cole a URL.' : ''}'),
      ));
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _save() async {
    if (on && url.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Coloque a URL do Realtime Database.')));
      return;
    }
    p
      ..firebaseUrl = url.text.trim().replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/+$'), '')
      ..firebaseAppId = appId.text.trim()
      ..firebaseApiKey = key.text.trim()
      ..firebaseBucket = bucket.text.trim()
      ..firebaseOff = !on;
    if (mounted) Navigator.pop(context);
    await Storage.instance.changed(p); // grava depois de voltar (a lista já mostra ON/OFF)
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Firebase'),
      actions: [IconButton(key: const ValueKey('libSave'), icon: const Icon(Icons.save_outlined), tooltip: 'Salvar', onPressed: _save)],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: SwitchListTile(key: const ValueKey('libSwitch'), title: const Text('Ligado'), value: on, onChanged: _toggle),
        ),
        const SizedBox(height: 16),
        _field('URL do banco (ex.: meuapp-default-rtdb.firebaseio.com)', Icons.link, url, key: const ValueKey('fbUrl'), enabled: on),
        _field('App ID', Icons.badge_outlined, appId, hint: '1:123…:android:…', key: const ValueKey('fbAppId'), enabled: on),
        _field('Chave da API (Web API Key)', Icons.key_outlined, key, hint: 'AIza…', key: const ValueKey('fbKey'), enabled: on),
        _field('Bucket do Storage', Icons.cloud_outlined, bucket, hint: 'meuapp.appspot.com', key: const ValueKey('fbBucket'), enabled: on),
        const SizedBox(height: 8),
        FilledButton.icon(icon: const Icon(Icons.upload_file), label: const Text('Importar do google-services.json'), onPressed: _import),
        const SizedBox(height: 8),
        const Text('Os dados vão dentro do APK, como no Sketchware. O Criador usa o FirebaseLite (sem biblioteca do Google).',
            style: TextStyle(fontSize: 12)),
      ],
    ),
  );
}

/// AdMob do Pro: ligar, App ID e os ids de anúncio. Vazio = id de teste do Google.
class AdmobSettingsPage extends StatefulWidget {
  const AdmobSettingsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<AdmobSettingsPage> createState() => _AdmobSettingsPageState();
}

class _AdmobSettingsPageState extends State<AdmobSettingsPage> {
  AppProject get p => widget.project;
  late bool on = p.admobOn;
  late final appId = TextEditingController(text: p.admobAppId);
  late final banner = TextEditingController(text: p.admobBanner);
  late final inter = TextEditingController(text: p.admobInterstitial);
  late final reward = TextEditingController(text: p.admobRewarded);

  @override
  void dispose() {
    for (final c in [appId, banner, inter, reward]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    p
      ..admobOn = on
      ..admobAppId = appId.text.trim()
      ..admobBanner = banner.text.trim()
      ..admobInterstitial = inter.text.trim()
      ..admobRewarded = reward.text.trim();
    if (mounted) Navigator.pop(context);
    await Storage.instance.changed(p); // grava depois de voltar (a lista já mostra ON/OFF)
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('AdMob'),
      actions: [IconButton(key: const ValueKey('libSave'), icon: const Icon(Icons.save_outlined), tooltip: 'Salvar', onPressed: _save)],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(child: SwitchListTile(key: const ValueKey('libSwitch'), title: const Text('Ligado'), value: on, onChanged: (v) => setState(() => on = v))),
        const SizedBox(height: 16),
        _field('App ID', Icons.badge_outlined, appId, hint: CodeGen.testAdmobAppId, key: const ValueKey('adAppId'), enabled: on),
        _field('Banner', Icons.view_day_outlined, banner, hint: CodeGen.testAdmobBanner, key: const ValueKey('adBanner'), enabled: on),
        _field('Intersticial', Icons.fullscreen, inter, hint: 'ca-app-pub-…/…', enabled: on),
        _field('Premiado', Icons.card_giftcard, reward, hint: 'ca-app-pub-…/…', enabled: on),
        const Text('Vazio = anúncio de teste do Google. Troque pelos seus ids do AdMob antes de publicar. '
            'O AdView compila pela nuvem (Compilar na nuvem).', style: TextStyle(fontSize: 12)),
      ],
    ),
  );
}

/// Google Maps do Pro: ligar e a chave da API.
class MapsSettingsPage extends StatefulWidget {
  const MapsSettingsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<MapsSettingsPage> createState() => _MapsSettingsPageState();
}

class _MapsSettingsPageState extends State<MapsSettingsPage> {
  AppProject get p => widget.project;
  late bool on = p.mapsOn;
  late final key = TextEditingController(text: p.mapsApiKey);

  @override
  void dispose() {
    key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    p
      ..mapsOn = on
      ..mapsApiKey = key.text.trim();
    if (mounted) Navigator.pop(context);
    await Storage.instance.changed(p); // grava depois de voltar (a lista já mostra ON/OFF)
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Google Maps'),
      actions: [IconButton(key: const ValueKey('libSave'), icon: const Icon(Icons.save_outlined), tooltip: 'Salvar', onPressed: _save)],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(child: SwitchListTile(key: const ValueKey('libSwitch'), title: const Text('Ligado'), value: on, onChanged: (v) => setState(() => on = v))),
        const SizedBox(height: 16),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.info_outline),
          title: Text('O MapView funciona. Coloque a chave da API do Google Maps para o mapa aparecer.', style: TextStyle(fontSize: 13)),
        ),
        _field('Chave da API', Icons.key_outlined, key, hint: 'AIza…', key: const ValueKey('mapsKey'), enabled: on),
      ],
    ),
  );
}
