import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/storage.dart';

/// Ícone de salvar que fica no topo de todas as telas do projeto (como no Sketchware Pro).
/// Com o salvamento automático desligado, mostra um ponto quando há mudanças não salvas.
class SaveAction extends StatelessWidget {
  const SaveAction({super.key, required this.project, this.beforeSave});
  final AppProject project;
  /// Chamado antes de gravar (ex.: o editor de código passa o texto para o projeto).
  final VoidCallback? beforeSave;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Storage.instance.revision,
      builder: (context, _, _) {
        final pending = Storage.instance.isUnsaved(project);
        return IconButton(
          key: const ValueKey('saveProject'),
          tooltip: pending ? 'Salvar (há mudanças não salvas)' : 'Salvar projeto',
          icon: Badge(isLabelVisible: pending, smallSize: 8, child: const Icon(Icons.save_outlined)),
          onPressed: () => saveProjectNow(context, project, beforeSave: beforeSave),
        );
      },
    );
  }
}

Future<void> saveProjectNow(BuildContext context, AppProject p, {VoidCallback? beforeSave}) async {
  beforeSave?.call();
  final m = ScaffoldMessenger.of(context);
  try {
    await Storage.instance.save(p);
    m.hideCurrentSnackBar();
    m.showSnackBar(const SnackBar(content: Text('Projeto salvo.'), duration: Duration(milliseconds: 1200)));
  } catch (e) {
    m.showSnackBar(SnackBar(content: Text('Não consegui salvar: $e')));
  }
}

/// Ao sair do projeto com mudanças não salvas: pergunta se salva (só com o salvamento automático desligado).
/// Devolve true se pode sair.
Future<bool> confirmLeaveProject(BuildContext context, AppProject p) async {
  if (!Storage.instance.isUnsaved(p)) return true;
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Salvar as mudanças?'),
      content: const Text('O salvamento automático está desligado e este projeto tem mudanças não salvas.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(ctx, 'discard'), child: const Text('Descartar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Salvar')),
      ],
    ),
  );
  if (r == 'save') {
    await Storage.instance.save(p);
    return true;
  }
  if (r == 'discard') {
    Storage.instance.unsaved.remove(p.id);
    Storage.instance.revision.value++;
    return true;
  }
  return false;
}
