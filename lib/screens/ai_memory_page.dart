import 'package:material_ui/material_ui.dart';

import '../services/ai_memory.dart';

/// O que a IA já aprendeu neste aparelho (enganos consertados, erros resolvidos, apps que compilaram).
class AiMemoryPage extends StatefulWidget {
  const AiMemoryPage({super.key});

  @override
  State<AiMemoryPage> createState() => _AiMemoryPageState();
}

class _AiMemoryPageState extends State<AiMemoryPage> {
  static const _titles = {
    'evite': ('Enganos que não repete mais', Icons.block),
    'conserto': ('Erros de build que já sabe resolver', Icons.build_circle_outlined),
    'ok': ('Apps que compilaram (modelo do que funciona)', Icons.check_circle_outline),
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = AiMemory.instance.lessons;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Memória da IA'),
        actions: [
          IconButton(
            key: const ValueKey('clearAiMemory'),
            tooltip: 'Esquecer tudo',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: l.isEmpty
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Esquecer o que a IA aprendeu?'),
                        content: const Text('A IA volta a começar do zero neste aparelho.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Esquecer')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await AiMemory.instance.clear();
                      if (mounted) setState(() {});
                    }
                  },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
            'A cada app criado, conserto e APK que compila, a IA guarda uma lição curta aqui (só neste aparelho) e usa '
            'as mais importantes nos próximos pedidos. Assim ela melhora a cada melhoria.',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          if (l.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('Nada ainda. Crie um app com a IA ou gere um APK.')),
          for (final e in _titles.entries)
            if (l.any((x) => x.kind == e.key)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                child: Row(children: [
                  Icon(e.value.$2, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Text(e.value.$1, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
                ]),
              ),
              for (final x in l.where((x) => x.kind == e.key))
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerHigh,
                  child: ListTile(
                    dense: true,
                    title: Text(x.text),
                    trailing: x.count > 1 ? Text('${x.count}x', style: TextStyle(color: cs.onSurfaceVariant)) : null,
                  ),
                ),
            ],
        ],
      ),
    );
  }
}
