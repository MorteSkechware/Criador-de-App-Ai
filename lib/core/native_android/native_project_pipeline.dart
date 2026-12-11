import '../../models/app_project.dart';
import '../../services/codegen.dart';
import '../../services/apk_builder.dart';
import '../architecture/operation_result.dart';

/// Pipeline de projetos Android nativos representados pelo AppProject atual.
/// CodeGen continua sendo a única fonte de geração dos arquivos Android.
class NativeProjectPipeline {
  const NativeProjectPipeline();

  OperationResult<Map<String, Object>> generateSources(AppProject project) {
    try {
      final files = CodeGen.generate(project);
      return OperationResult.success(files, messages: [
        '${files.length} arquivo(s) Android preparados.',
        'AndroidX necessário: ${CodeGen.usesAndroidx(project) ? "sim" : "não"}.',
      ]);
    } on Object catch (error) {
      return OperationResult.failure('Falha ao gerar fontes Android: $error');
    }
  }

  Future<OperationResult<String>> buildOnDevice(AppProject project) async {
    try {
      final apk = await ApkBuilder.instance.build(project);
      return OperationResult.success(apk.path,
          messages: const ['APK gerado pelo compilador Android integrado.']);
    } on Object catch (error) {
      return OperationResult.failure('Falha na compilação do APK: $error');
    }
  }
}
