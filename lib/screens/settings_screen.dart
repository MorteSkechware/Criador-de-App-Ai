import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/ai_blueprint.dart';
import '../services/storage.dart';
import '../widgets/block_translation_page.dart';
import '../widgets/sw_design.dart';
import 'ai_memory_page.dart';
import 'ai_settings_screen.dart';
import 'signing_screen.dart';

/// Configurações (menu lateral), no estilo das do Sketchware Pro: gerenciadores e opções gerais.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget item(String key, IconData icon, String title, String sub, VoidCallback onTap) =>
        SwSettingsItem(key: ValueKey(key), icon: icon, title: title, subtitle: sub, onTap: onTap);
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    // mesmo desenho do AppSettings do Sketchware Pro: grupos "Gerenciadores" e "Geral" em cartões
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          SwSettingsGroup(
            title: 'Gerenciadores',
            items: [
              item(
                'set:translate',
                Icons.translate,
                'Tradução dos blocos',
                'Mudar o texto que aparece nas peças',
                () => go(const BlockTranslationPage()),
              ),
              item(
                'set:libs',
                Icons.inventory_2_outlined,
                'Bibliotecas locais',
                'AppCompat, Material e AndroidX que vêm no app',
                () => go(const LibrariesPage()),
              ),
              item(
                'set:sign',
                Icons.key_outlined,
                'Chave de assinatura',
                'Assinar os APKs com a sua chave',
                () => go(const SigningScreen()),
              ),
              item('set:ai', Icons.auto_awesome_outlined, 'IA', 'Chave de API e como a IA ajuda', () => go(const AiSettingsScreen())),
              item(
                'set:aiMemory',
                Icons.psychology_outlined,
                'Memória da IA',
                'O que a IA aprendeu a cada app, conserto e build',
                () => go(const AiMemoryPage()),
              ),
              item(
                'set:aiBlueprint',
                Icons.checklist_rtl,
                'Gabarito da IA',
                'Etapas que a IA segue e correção automática',
                () => go(const AiBlueprintPage()),
              ),
            ],
          ),
          SwSettingsGroup(
            title: 'Geral',
            items: [
              item(
                'set:app',
                Icons.settings_applications_outlined,
                'Configurações do app',
                'Salvamento, blocos, build e backup',
                () => go(const AppSettingsPage()),
              ),
              item('set:look', Icons.palette_outlined, 'Aparência', 'Tema claro, escuro ou do sistema', () => pickTheme(context)),
              item(
                'set:system',
                Icons.settings_outlined,
                'Sistema',
                'Salvamento automático e vibração',
                () => go(const AppSettingsPage(system: true)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> pickTheme(BuildContext context) async {
  final st = Storage.instance;
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Aparência'),
      children: [
        for (final (v, t) in const [('system', 'Igual ao sistema'), ('light', 'Claro'), ('dark', 'Escuro')])
          ListTile(
            key: ValueKey('theme:$v'),
            leading: Icon(st.theme == v ? Icons.radio_button_checked : Icons.radio_button_off),
            title: Text(t),
            onTap: () => Navigator.pop(ctx, v),
          ),
      ],
    ),
  );
  if (r != null) await st.setSetting('theme', r == 'system' ? null : r);
}

/// Configurações do app (como o "App Settings" do Sketchware Pro). [system] mostra só as do sistema.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key, this.system = false});
  final bool system;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  final st = Storage.instance;

  Widget _switch(String key, String title, String sub, bool value, {bool def = true}) => SwitchListTile(
    key: ValueKey('opt:$key'),
    title: Text(title),
    subtitle: Text(sub),
    value: value,
    onChanged: (v) async {
      await st.setSetting(key, v == def ? null : v);
      setState(() {});
    },
  );

  Future<void> _backupName() async {
    final c = TextEditingController(text: st.backupName);
    final sample = AppProject(
      id: 'exemplo',
      name: 'Meu App',
      packageName: 'com.meusapps.meuapp',
      screens: [AppScreen(name: 'main')],
    );
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Formato do nome do backup'),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(key: const ValueKey('backupField'), controller: c, maxLines: 2, onChanged: (_) => setD(() {})),
                  const SizedBox(height: 8),
                  const Text(
                    r'Use: $projectNumber, $projectName, $versionName, $versionCode, $pkgName, $time ou $time(yyyy-MM-dd)',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Text('Exemplo: ${_preview(c.text, sample)}.criadorapp.json', style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Padrão')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    // o controlador fica para o coletor: o diálogo ainda usa o campo durante a animação de fechar
    if (r == null) return;
    await st.setSetting('backupName', r.trim().isEmpty || r.trim() == Storage.defaultBackupName ? null : r.trim());
    if (mounted) setState(() {});
  }

  String _preview(String format, AppProject p) {
    final old = st.settings['backupName'];
    st.settings['backupName'] = format;
    final n = st.backupFileName(p);
    if (old == null) {
      st.settings.remove('backupName');
    } else {
      st.settings['backupName'] = old;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final system = [
      _switch(
        'autoSave',
        'Salvamento automático',
        'Salva o projeto a cada mudança. Desligado, use o ícone de salvar no topo das telas do projeto.',
        st.autoSave,
      ),
      _switch('vibrate', 'Vibração', 'Vibra ao segurar (100 ms, como no Sketchware Pro) e ao soltar um widget ou um bloco.', st.vibrate),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.system ? 'Sistema' : 'Configurações do app')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          SwSettingsGroup(title: 'Sistema', items: system),
          if (!widget.system) ...[
            SwSettingsGroup(
              title: 'Blocos e build',
              items: [
                _switch(
                  'allPaletteBlocks',
                  'Mostrar todos os blocos das paletas',
                  'Mostra cada bloco disponível, mesmo os de componentes que a tela ainda não tem. Deixa a paleta mais longa.',
                  st.allPaletteBlocks,
                  def: false,
                ),
                _switch(
                  'installAfterBuild',
                  'Instalar depois de gerar o APK',
                  'Abre o instalador do Android assim que o APK fica pronto.',
                  st.installAfterBuild,
                  def: false,
                ),
              ],
            ),
            SwSettingsGroup(
              title: 'Geral',
              items: [
                ListTile(
                  key: const ValueKey('opt:backupName'),
                  title: const Text('Formato do nome do backup'),
                  subtitle: Text('Atual: "${st.backupName}"'),
                  onTap: _backupName,
                ),
                ListTile(
                  key: const ValueKey('opt:theme'),
                  title: const Text('Aparência'),
                  subtitle: Text(switch (st.theme) {
                    'light' => 'Claro',
                    'dark' => 'Escuro',
                    _ => 'Igual ao sistema',
                  }),
                  onTap: () async {
                    await pickTheme(context);
                    if (mounted) setState(() {});
                  },
                ),
                _switch(
                  'aiMaterials',
                  'Sugestões de arquivos da IA',
                  'A IA sugere telas, blocos e recursos dos seus .swb, .zip e pastas, com o porquê. Nada entra sem você confirmar.',
                  st.settings['aiMaterials'] == true,
                  def: false,
                ),
                _switch(
                  'aiFloating',
                  'IA flutuante no editor',
                  'Botão da IA que você arrasta pela tela. Toque para escrever ou falar o pedido; segure para falar e mandar direto.',
                  st.settings['aiFloating'] != false,
                ),
                _switch(
                  AiBlueprint.settingKey,
                  'Correção automática da IA',
                  'Confere pelo gabarito o que a IA montou (Linear, tamanhos, ids, eventos) e corrige sozinho. Desligada, só avisa.',
                  AiBlueprint.autoFix,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Bibliotecas locais: as que vêm dentro do app e entram no APK quando o projeto usa AppCompat/Material.
class LibrariesPage extends StatelessWidget {
  const LibrariesPage({super.key});

  static const libs = [
    ('Material Components', 'com.google.android.material:material 1.12.0'),
    ('AppCompat', 'androidx.appcompat:appcompat 1.7.0'),
    ('RecyclerView', 'androidx.recyclerview:recyclerview 1.3.2'),
    ('SwipeRefreshLayout', 'androidx.swiperefreshlayout:swiperefreshlayout 1.1.0'),
    ('ViewPager', 'androidx.viewpager:viewpager 1.0.0'),
    ('CardView', 'androidx.cardview:cardview 1.0.0'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Bibliotecas locais')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Estas bibliotecas já vêm dentro do app (funcionam sem internet). Elas entram no APK sozinhas quando o '
              'projeto usa TabLayout, navegação inferior, campo Material ou "puxar para atualizar", ou quando você liga '
              '"AppCompat e Material" nas configurações do projeto. O primeiro build com elas demora um pouco mais.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ),
          for (final (n, id) in libs) ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(n), subtitle: Text(id)),
          ListTile(
            leading: const Icon(Icons.more_horiz),
            title: const Text('E as dependências delas'),
            subtitle: const Text('core, lifecycle, fragment, activity, collection, kotlin-stdlib… (56 no total)'),
          ),
        ],
      ),
    );
  }
}

/// Gabarito da IA: as etapas que ela segue e a tabela de widgets, com a chave da correção automática.
class AiBlueprintPage extends StatefulWidget {
  const AiBlueprintPage({super.key});

  @override
  State<AiBlueprintPage> createState() => _AiBlueprintPageState();
}

class _AiBlueprintPageState extends State<AiBlueprintPage> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = TextStyle(color: cs.onSurfaceVariant, fontSize: 13);
    return Scaffold(
      appBar: AppBar(title: const Text('Gabarito da IA')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SwitchListTile(
            key: const ValueKey('opt:aiAutoFix'),
            title: const Text('Correção automática'),
            subtitle: const Text('Ligada: a IA confere o que montou pelo gabarito e corrige sozinha. Desligada: só mostra os avisos.'),
            value: AiBlueprint.autoFix,
            onChanged: (v) async {
              await Storage.instance.setSetting(AiBlueprint.settingKey, v ? null : false);
              setState(() {});
            },
          ),
          const Divider(),
          for (final (t, d) in AiBlueprint.steps)
            ListTile(dense: true, title: Text(t), subtitle: Text(d)),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Widgets: guarda outros dentro e eventos aceitos', style: Theme.of(context).textTheme.titleSmall),
          ),
          for (final t in CompType.values)
            ListTile(
              dense: true,
              leading: Icon(t.isContainer ? Icons.view_agenda_outlined : Icons.widgets_outlined, size: 20),
              title: Text('${t.label} (${t.name})'),
              subtitle: Text(
                '${t.isContainer ? 'Guarda widgets' : 'Sem widgets dentro'} · '
                '${t.events.isEmpty ? 'sem eventos' : t.events.map((e) => e.label).join(', ')}',
                style: small,
              ),
            ),
        ],
      ),
    );
  }
}
