import '../models/app_project.dart';
import '../models/blocks.dart';
import 'codegen.dart';

/// Bloco usado no projeto que este app ainda não conhece (ex.: veio do Sketchware).
class MissingBlock {
  MissingBlock(this.op, this.spec, this.type);
  final String op;
  final String spec;
  final String type;
  int count = 0;
  final Set<String> screens = {};

  /// Tipo aceito por "Meus blocos" (o do Sketchware pode ter letras extras, ex.: "f").
  String get customType => type == 'e' ? 'c' : (CustomBlock.types.containsKey(type) ? type : ' ');
}

class MissingBlocks {
  MissingBlocks._();

  static const _special = {'definedFunc', 'getVar', 'getArg', 'javaOff'};

  /// Blocos sem definição, agrupados por op (precisa de [useProjectBlocks] antes).
  static List<MissingBlock> of(AppProject p) {
    final found = <String, MissingBlock>{};
    void visit(Block b, String screen) {
      if (!_special.contains(b.op) && findBlockDef(b.op) == null && CustomBlock.validName.hasMatch(b.op)) {
        final m = found.putIfAbsent(b.op, () => MissingBlock(b.op, b.spec, b.type));
        m.count++;
        m.screens.add(screen);
      }
      for (final x in b.params) {
        if (x is Block) visit(x, screen);
      }
    }

    for (final s in p.screens) {
      for (final a in CodeGen.actionsOf(s)) {
        if (a.block != null) visit(a.block!, s.name);
      }
    }
    return found.values.where((m) => m.spec.trim().isNotEmpty).toList()..sort((a, b) => b.count - a.count);
  }

  /// Texto para a IA (sem dados de conta: só nomes de blocos e telas).
  static String context(AppProject p, List<MissingBlock> list) {
    final b = StringBuffer()
      ..writeln('App "${p.name}". Telas: ${p.screens.map((s) => s.name).join(', ')}.')
      ..writeln('Blocos que faltam (name | spec | type | usos | telas):');
    for (final m in list.take(40)) {
      b.writeln('${m.op} | ${m.spec} | "${m.customType}" | ${m.count} | ${m.screens.join(', ')}');
    }
    for (final s in p.screens) {
      b.writeln('Tela ${s.name}: componentes ${s.all.map((c) => '${c.id}:${c.type.androidClass}').join(', ')}; '
          'variáveis ${s.vars.map((v) => '${v.name}:${v.kind.name}').join(', ')}');
    }
    return b.toString();
  }
}
