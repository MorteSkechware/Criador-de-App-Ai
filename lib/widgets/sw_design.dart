// Peças do editor no visual do Sketchware Pro (DesignActivity, GPL-3.0):
// cartão de evento (fr_logic_list_item), cartão de componente (fr_logic_list_item_component),
// folha "Adicionar componente" (logic_add_component) e item do menu lateral (DesignDrawer).
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';

/// Nome do componente como aparece no Sketchware Pro.
String swCompName(VarKind k) => switch (k) {
  VarKind.intent => 'Intent',
  VarKind.file => 'SharedPreferences',
  VarKind.calendar => 'Calendar',
  VarKind.vibrator => 'Vibrator',
  VarKind.timer => 'Timer',
  VarKind.firebase => 'FirebaseDB',
  VarKind.dialog => 'Dialog',
  VarKind.mediaPlayer => 'MediaPlayer',
  VarKind.soundPool => 'SoundPool',
  VarKind.objectAnimator => 'ObjectAnimator',
  VarKind.firebaseAuth => 'FirebaseAuth',
  VarKind.firebaseStorage => 'FirebaseStorage',
  VarKind.gyroscope => 'Gyroscope',
  VarKind.bluetooth => 'BluetoothConnect',
  VarKind.locationManager => 'LocationManager',
  VarKind.camera => 'Camera',
  VarKind.textToSpeech => 'TextToSpeech',
  VarKind.speechToText => 'SpeechToText',
  VarKind.requestNetwork => 'RequestNetwork',
  VarKind.filePicker => 'FilePicker',
  VarKind.progressDialog => 'ProgressDialog',
  VarKind.datePickerDialog => 'DatePickerDialog',
  VarKind.timePickerDialog => 'TimePickerDialog',
  VarKind.bottomSheet => 'BottomSheet',
  VarKind.floatingMenu => 'FloatingMenu',
  VarKind.fragmentAdapter => 'FragmentAdapter',
  _ => k.label,
};

/// Descrição do componente (textos do Sketchware Pro, em português).
String swCompDescription(VarKind k) => switch (k) {
  VarKind.intent => 'Intent é usado para abrir uma nova tela (Activity).',
  VarKind.file => 'SharedPreferences é usado para salvar dados no aparelho.',
  VarKind.calendar => 'Calendar é usado para calcular data e hora.',
  VarKind.vibrator => 'Vibrator é usado para vibrar o aparelho.',
  VarKind.timer => 'Timer é usado para atrasar ou repetir ações.',
  VarKind.firebase => 'Firebase DB é um banco de dados online em tempo real.',
  VarKind.dialog => 'Dialog é usado para criar uma janela pop-up.',
  VarKind.mediaPlayer => 'MediaPlayer é usado para tocar arquivos de som grandes.',
  VarKind.soundPool => 'SoundPool é usado para tocar efeitos sonoros curtos.',
  VarKind.objectAnimator => 'ObjectAnimator é usado para animar propriedades de uma View.',
  VarKind.firebaseAuth => 'Firebase Auth permite login de usuários online.',
  VarKind.firebaseStorage => 'Firebase Storage é usado para enviar e baixar arquivos online.',
  VarKind.gyroscope => 'O giroscópio mede a rotação do aparelho nos eixos x, y e z.',
  VarKind.bluetooth => 'BluetoothConnect é usado para conectar e trocar dados com outro aparelho por Bluetooth.',
  VarKind.locationManager => 'LocationManager é usado para saber a localização atual.',
  VarKind.camera => 'Camera é usado para tirar uma foto com a câmera do aparelho.',
  VarKind.textToSpeech => 'TextToSpeech é usado para converter texto em fala.',
  VarKind.speechToText => 'SpeechToText é usado para converter fala em texto.',
  VarKind.requestNetwork => 'RequestNetwork é usado para chamar APIs da internet.',
  VarKind.filePicker => 'FilePicker é usado para escolher arquivos, imagens, sons e textos.',
  VarKind.progressDialog => 'ProgressDialog mostra uma janela de "carregando".',
  VarKind.datePickerDialog => 'DatePickerDialog abre uma janela para escolher a data.',
  VarKind.timePickerDialog => 'TimePickerDialog abre uma janela para escolher a hora.',
  VarKind.bottomSheet => 'BottomSheet abre um layout da tela num painel que sobe de baixo. Em "extra" ponha o id do layout.',
  VarKind.fragmentAdapter => 'FragmentAdapter mostra telas do tipo Fragment como páginas de um ViewPager.',
  VarKind.floatingMenu => 'Menu flutuante (mod menu): bolinha que se arrasta e abre um layout da tela. Extra: id do layout; "id|apps" fica por cima de outros apps.',
  _ => k.label,
};

/// Ícones dos componentes (os mesmos símbolos Material do Sketchware Pro: ic_mtrl_*).
IconData swCompIcon(VarKind k) => switch (k) {
  VarKind.intent => Icons.call_split,
  VarKind.file => Icons.save_outlined,
  VarKind.calendar => Icons.calendar_month_outlined,
  VarKind.vibrator => Icons.vibration,
  VarKind.timer => Icons.timer_outlined,
  VarKind.firebase => Icons.storage_outlined,
  VarKind.firebaseAuth => Icons.local_fire_department_outlined,
  VarKind.firebaseStorage => Icons.cloud_upload_outlined,
  VarKind.gyroscope => Icons.screen_rotation_outlined,
  VarKind.bluetooth => Icons.bluetooth,
  VarKind.locationManager => Icons.location_on_outlined,
  VarKind.camera => Icons.photo_camera_outlined,
  VarKind.dialog => Icons.chat_bubble_outline,
  VarKind.mediaPlayer => Icons.smart_display_outlined,
  VarKind.soundPool => Icons.volume_up_outlined,
  VarKind.objectAnimator => Icons.animation,
  VarKind.textToSpeech => Icons.record_voice_over_outlined,
  VarKind.speechToText => Icons.mic_none,
  VarKind.requestNetwork => Icons.wifi,
  VarKind.filePicker => Icons.insert_drive_file_outlined,
  VarKind.progressDialog => Icons.hourglass_empty,
  VarKind.datePickerDialog => Icons.event_outlined,
  VarKind.timePickerDialog => Icons.schedule,
  VarKind.bottomSheet => Icons.vertical_align_top,
  VarKind.floatingMenu => Icons.bubble_chart,
  VarKind.fragmentAdapter => Icons.view_carousel_outlined,
  VarKind.custom => Icons.code,
  VarKind.boolean => Icons.toggle_on_outlined,
  VarKind.number => Icons.pin_outlined,
  VarKind.string => Icons.text_fields,
  VarKind.map => Icons.data_object,
  _ => Icons.list,
};

/// Cartão de evento, igual ao fr_logic_list_item do Sketchware Pro: ícone, tipo pequeno,
/// id do alvo e, embaixo, o ícone pequeno + nome do evento; setinha com opções à direita.
class SwEventCard extends StatelessWidget {
  const SwEventCard({
    super.key,
    required this.icon,
    required this.targetType,
    required this.targetId,
    required this.eventName,
    required this.blocks,
    required this.onTap,
    this.eventIcon = Icons.touch_app_outlined,
    this.onReset,
    this.onDelete,
    this.extraMenu = const [],
    this.error = false,
  });
  final IconData icon;
  final String targetType;
  final String targetId;
  final String eventName;
  final IconData eventIcon;
  final int blocks;
  final VoidCallback onTap;
  final VoidCallback? onReset;
  final VoidCallback? onDelete;
  final List<(String, VoidCallback)> extraMenu;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final menu = <(String, VoidCallback)>[
      ('Abrir', onTap),
      ...extraMenu,
      if (onReset != null && blocks > 0) ('Limpar blocos', onReset!),
      if (onDelete != null) ('Remover evento', onDelete!),
    ];
    return Card(
      margin: const EdgeInsets.all(8),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const SizedBox(width: 16),
              Icon(icon, size: 24, color: cs.onSurfaceVariant),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(targetType, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(targetId, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodyMedium),
                    ),
                    Row(
                      children: [
                        Icon(eventIcon, size: 12, color: error ? cs.error : cs.primary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            blocks > 0 ? '$eventName  ·  $blocks' : eventName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(color: error ? cs.error : null),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<int>(
                tooltip: 'Opções do evento',
                icon: Icon(Icons.arrow_drop_down, color: cs.onSurfaceVariant),
                onSelected: (i) => menu[i].$2(),
                itemBuilder: (_) => [for (var i = 0; i < menu.length; i++) PopupMenuItem(value: i, child: Text(menu[i].$1))],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ícone pequeno do evento (event_*_48dp do Sketchware Pro).
IconData swEventIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('longclick')) return Icons.pan_tool_alt_outlined;
  if (n.contains('click') || n.contains('fab')) return Icons.touch_app_outlined;
  if (n.contains('text')) return Icons.keyboard_outlined;
  if (n.contains('check')) return Icons.check_box_outlined;
  if (n.contains('progress')) return Icons.linear_scale;
  if (n.contains('create')) return Icons.play_circle_outline;
  if (n.contains('back')) return Icons.arrow_back;
  if (n.contains('bind')) return Icons.view_list_outlined;
  if (n.contains('select')) return Icons.check_circle_outline;
  if (n.contains('response') || n.contains('child')) return Icons.cloud_download_outlined;
  if (n.contains('error') || n.contains('cancel')) return Icons.error_outline;
  if (n.contains('speech')) return Icons.mic_none;
  if (n.contains('anim')) return Icons.animation;
  if (n.contains('file')) return Icons.insert_drive_file_outlined;
  return Icons.bolt;
}

/// Aba "Componente" (fr_component_list do Sketchware Pro): cartões dos componentes da tela
/// com os eventos de cada um, e o botão + que abre "Adicionar componente".
class SwComponentsTab extends StatefulWidget {
  const SwComponentsTab({super.key, required this.screen, required this.onChanged, required this.onOpenEvent});
  final AppScreen screen;
  final VoidCallback onChanged;
  final Future<void> Function(ScreenVar v, VarEvent e) onOpenEvent;

  @override
  State<SwComponentsTab> createState() => _SwComponentsTabState();
}

class _SwComponentsTabState extends State<SwComponentsTab> {
  final _open = <String>{};

  AppScreen get s => widget.screen;

  Future<void> _add() async {
    final r = await showSwAddComponent(context, s);
    if (r == null || !mounted) return;
    setState(() => s.vars.add(r));
    widget.onChanged();
  }

  Future<void> _delete(ScreenVar v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Excluir ${v.name}?'),
        content: const Text('Os blocos dos eventos deste componente também serão apagados.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => s.vars.remove(v));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final comps = [
      for (final v in s.vars)
        if (v.kind.isComponent) v,
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        key: const ValueKey('addComponent'),
        tooltip: 'Adicionar componente',
        onPressed: _add,
        child: const Icon(Icons.add, size: 32),
      ),
      body: comps.isEmpty
          ? Center(child: Text('Nenhum componente para mostrar', style: Theme.of(context).textTheme.bodySmall))
          : ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 88),
              children: [
                for (final v in comps)
                  Card(
                    margin: const EdgeInsets.all(8),
                    child: InkWell(
                      onTap: () => setState(() => _open.contains(v.name) ? _open.remove(v.name) : _open.add(v.name)),
                      onLongPress: () => _delete(v),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 66,
                              child: Row(
                                children: [
                                  const SizedBox(width: 8),
                                  Icon(swCompIcon(v.kind), size: 24, color: cs.onSurfaceVariant),
                                  const SizedBox(width: 20),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(swCompName(v.kind), style: const TextStyle(fontSize: 14)),
                                        Text(
                                          v.name + (v.extra.isEmpty ? '' : '  ·  ${v.extra}'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  for (final e in v.kind.events.take(4))
                                    Padding(
                                      padding: const EdgeInsets.only(left: 2),
                                      child: Icon(
                                        swEventIcon(e.name),
                                        size: 16,
                                        color: (v.events[e.name]?.isNotEmpty ?? false) ? cs.primary : cs.outlineVariant,
                                      ),
                                    ),
                                  Icon(_open.contains(v.name) ? Icons.arrow_drop_up : Icons.arrow_drop_down, color: cs.onSurfaceVariant),
                                  const SizedBox(width: 4),
                                ],
                              ),
                            ),
                            if (_open.contains(v.name))
                              SizedBox(
                                height: 90,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  children: [
                                    for (final e in v.kind.events) _eventChip(v, e),
                                    _chip(Icons.delete_outline, 'Excluir', () => _delete(v), color: cs.error),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _eventChip(ScreenVar v, VarEvent e) {
    final n = v.events[e.name]?.length ?? 0;
    return _chip(swEventIcon(e.name), n > 0 ? '${e.name} · $n' : e.name, () async {
      await widget.onOpenEvent(v, e);
      if (mounted) setState(() {});
    });
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap, {Color? color}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 96,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 28, color: color ?? cs.primary),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Folha "Adicionar componente" do Sketchware Pro: grade com os componentes e, ao escolher um,
/// o título, a descrição e o campo do nome (e do arquivo / caminho / tipo, quando o componente pede).
Future<ScreenVar?> showSwAddComponent(BuildContext context, AppScreen s) => showModalBottomSheet<ScreenVar>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _AddComponentSheet(screen: s),
);

class _AddComponentSheet extends StatefulWidget {
  const _AddComponentSheet({required this.screen});
  final AppScreen screen;

  @override
  State<_AddComponentSheet> createState() => _AddComponentSheetState();
}

class _AddComponentSheetState extends State<_AddComponentSheet> {
  VarKind? _kind;
  final _name = TextEditingController();
  final _extra = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _extra.dispose();
    super.dispose();
  }

  void _choose(VarKind k) {
    final s = widget.screen;
    for (var i = 1; ; i++) {
      final n = '${k.menu.toLowerCase()}$i';
      if (!s.vars.any((v) => v.name == n) && !s.all.any((x) => x.id == n)) {
        _name.text = n;
        break;
      }
    }
    _extra.clear();
    setState(() {
      _kind = k;
      _err = null;
    });
  }

  String? get _extraHint => switch (_kind) {
    VarKind.file => 'Nome do arquivo',
    VarKind.firebase => 'Local dos dados (ex.: usuarios)',
    VarKind.firebaseStorage => 'Pasta dos arquivos (ex.: fotos)',
    VarKind.filePicker => 'Tipo MIME (ex.: image/*; vazio = qualquer)',
    VarKind.bottomSheet => 'Id do layout do painel (ex.: linear_painel)',
    VarKind.floatingMenu => 'Id do layout do menu (ex.: linear_menu; "linear_menu|apps" = por cima de outros apps)',
    _ => null,
  };

  void _addIt() {
    final s = widget.screen;
    final n = _name.text.trim();
    if (!ScreenVar.validName.hasMatch(n)) {
      setState(() => _err = 'Use letras, números e _ (começando com letra)');
    } else if (s.vars.any((v) => v.name == n) || s.all.any((c) => c.id == n)) {
      setState(() => _err = 'Esse nome já existe nesta tela');
    } else {
      Navigator.pop(context, ScreenVar(kind: _kind!, name: n, extra: _extra.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final k = _kind;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: k == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                      child: Text('Adicionar componente', style: tt.titleLarge),
                    ),
                    const Divider(),
                    Flexible(
                      child: GridView.count(
                        shrinkWrap: true,
                        crossAxisCount: 4,
                        padding: const EdgeInsets.all(12),
                        childAspectRatio: 0.82,
                        children: [
                          for (final v in VarKind.values)
                            if (v.isComponent)
                              Card(
                                key: ValueKey('kind:${v.name}'),
                                margin: const EdgeInsets.all(4),
                                child: InkWell(
                                  onTap: () => _choose(v),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Card(
                                        elevation: 0,
                                        color: cs.secondaryContainer,
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Icon(swCompIcon(v), color: cs.onSecondaryContainer),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4),
                                        child: Text(
                                          swCompName(v),
                                          maxLines: 2,
                                          textAlign: TextAlign.center,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                    const Divider(),
                  ],
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(swCompName(k), style: tt.titleLarge)),
                          Icon(swCompIcon(k), size: 32, color: cs.primary),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(swCompDescription(k), style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                      if (k.isFirebase)
                        Card(
                          elevation: 0,
                          color: cs.tertiaryContainer,
                          margin: const EdgeInsets.only(top: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline, color: cs.onTertiaryContainer),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Configure a URL e a Web API Key do Firebase no menu lateral → Bibliotecas.',
                                    style: TextStyle(color: cs.onTertiaryContainer),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('compName'),
                        controller: _name,
                        decoration: InputDecoration(labelText: 'Digite o nome', errorText: _err, border: const OutlineInputBorder()),
                      ),
                      if (_extraHint != null) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _extra,
                          decoration: InputDecoration(labelText: _extraHint, border: const OutlineInputBorder()),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(onPressed: () => setState(() => _kind = null), child: const Text('Voltar')),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: _addIt, child: const Text('Adicionar')),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Item do menu lateral do editor (DesignDrawer do Sketchware Pro): ícone, título e descrição.
class SwDrawerItem extends StatelessWidget {
  const SwDrawerItem({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: cs.onSurfaceVariant),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grupo de configurações igual ao LibraryCategoryView do Sketchware Pro: título azul e,
/// embaixo, um cartão preenchido com os itens (ícone, título, descrição) separados por linhas.
class SwSettingsGroup extends StatelessWidget {
  const SwSettingsGroup({super.key, required this.title, required this.items});
  final String title;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text(
              title,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
            ),
          ),
          Card(
            elevation: 0,
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            color: cs.surfaceContainer,
            child: Column(
              children: [
                for (final (i, it) in items.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: cs.outlineVariant.withValues(alpha: 0.6)),
                  it,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SwSettingsItem extends StatelessWidget {
  const SwSettingsItem({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 0, 12),
            child: Icon(icon, size: 24, color: cs.onSurfaceVariant),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: tt.bodyMedium?.copyWith(fontSize: 13, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
