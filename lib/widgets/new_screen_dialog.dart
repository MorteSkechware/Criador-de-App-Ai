import 'package:material_ui/material_ui.dart';

import '../services/app_ideas.dart';

/// Caixa "Nova tela": título e modelo (Em branco, Painel, Lista, Detalhe com ação, Perfil e planos).
/// Devolve null se cancelar.
Future<({String title, ScreenKind kind})?> askNewScreen(BuildContext context, {bool custom = false}) {
  final c = TextEditingController();
  var kind = ScreenKind.blank;
  return showDialog<({String title, ScreenKind kind})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(custom ? 'Nova Custom View' : 'Nova tela'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              key: const ValueKey('newScreenTitle'),
              controller: c,
              autofocus: true,
              decoration: InputDecoration(labelText: custom ? 'Nome (ex.: item_contato)' : 'Título (ex.: Detalhes)'),
            ),
            if (!custom) ...[
              const SizedBox(height: 12),
              const Text('Modelo', style: TextStyle(fontWeight: FontWeight.w600)),
              RadioGroup<ScreenKind>(
                groupValue: kind,
                onChanged: (v) => set(() => kind = v ?? ScreenKind.blank),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final k in ScreenKind.values)
                    RadioListTile<ScreenKind>(
                      key: ValueKey('newScreenKind:${k.name}'),
                      value: k,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(k.label),
                      subtitle: Text(k.help, style: const TextStyle(fontSize: 12)),
                    ),
                ]),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, (title: c.text.trim(), kind: kind)), child: const Text('Criar')),
        ],
      ),
    ),
  );
}
