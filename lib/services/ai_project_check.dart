import '../core/sketchware/sketchware_diagnosis.dart';
import '../models/app_project.dart';
import 'ai_blueprint.dart';
import 'codegen.dart';
import 'sketchware_export.dart';
import 'sketchware_import.dart';

/// Diagnóstico final do app que a IA criou, antes de entregar: o que ainda impede de compilar
/// (APK do Criador) ou de abrir e rodar no Sketchware Pro (.swb). Lista vazia = tudo certo.
class AiProjectCheck {
  AiProjectCheck._();

  static List<String> run(AppProject p) {
    final out = <String>[
      // mesmos avisos da tela de build (blocos com campo errado, ids, recursos que faltam…)
      ...CodeGen.problems(p),
      for (final i in AiBlueprint.validate(AppProject.fromJson(p.toJson()), fix: false).blockers) i.note,
    ];
    if (p.target == AppTarget.sketchware) {
      try {
        // exporta e lê de volta como o Sketchware Pro leria: o que o diagnóstico do .swb trava ou avisa
        final swb = SketchwareExport.export(p).swb;
        final d = SketchwareDiagnosis.of(SketchwareImport.fromSwb(swb, SketchwareExport.fileName(p)));
        for (final i in [...d.blockers, ...d.warnings]) {
          out.add('Sketchware: $i');
        }
        if (p.manifestTop.trim().isNotEmpty) out.add('Sketchware: o trecho "dentro de <manifest>" não vai para o Sketchware Pro.');
      } on Object catch (e) {
        out.add('Sketchware: não deu para exportar o .swb ($e).');
      }
    }
    return {...out}.toList();
  }
}
