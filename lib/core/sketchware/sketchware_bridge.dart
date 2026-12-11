import 'dart:typed_data';

import '../../models/app_project.dart';
import '../../services/sketchware_import.dart';
import '../../services/sketchware_export.dart';
import '../architecture/operation_result.dart';
import 'sketchware_diagnosis.dart';

/// Ponte isolada para os formatos .swb e pastas Sketchware/Sketchware Pro.
/// A conversão continua delegada ao importador/exportador já existente.
class SketchwareBridge {
  const SketchwareBridge();

  OperationResult<AppProject> importBackup(
    Uint8List bytes, {
    required String sourcePath,
  }) {
    try {
      final source = SketchwareImport.fromSwb(bytes, sourcePath);
      final converted = SketchwareImport.convert(source);
      return OperationResult.success(converted.project, messages: converted.notes);
    } on Object catch (error) {
      return OperationResult.failure('Não foi possível importar o backup: $error');
    }
  }

  /// Diagnóstico antes de restaurar: converte sem salvar e diz o que não vai funcionar igual ao Sketchware.
  OperationResult<SketchwareDiagnosis> diagnose(SwSource source) {
    try {
      final d = SketchwareDiagnosis.of(source);
      return OperationResult.success(d, messages: [d.summary, ...d.issues.map((i) => i.toString())]);
    } on Object catch (error) {
      return OperationResult.failure('Não foi possível analisar o projeto: $error');
    }
  }

  /// Diagnóstico de um backup .swb (bytes do arquivo).
  OperationResult<SketchwareDiagnosis> diagnoseBackup(Uint8List bytes, {required String sourcePath}) {
    try {
      return diagnose(SketchwareImport.fromSwb(bytes, sourcePath));
    } on Object catch (error) {
      return OperationResult.failure('Não foi possível ler o backup: $error');
    }
  }

  /// Exporta o projeto para o formato de backup compatível com Sketchware Pro.
  OperationResult<Uint8List> exportBackup(AppProject project) {
    try {
      final exported = SketchwareExport.export(project);
      return OperationResult.success(exported.swb, messages: exported.notes);
    } on Object catch (error) {
      return OperationResult.failure('Não foi possível exportar o backup: $error');
    }
  }
}
