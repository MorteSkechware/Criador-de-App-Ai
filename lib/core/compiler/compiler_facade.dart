import '../architecture/creation_target.dart';
import '../architecture/operation_result.dart';
import '../native_android/native_project_pipeline.dart';
import '../sketchware/sketchware_bridge.dart';

/// Ponto único de entrada para a arquitetura dupla (Sketchware + Android nativo).
/// Não substitui os serviços antigos: apenas organiza o acesso a eles.
class CompilerFacade {
  const CompilerFacade({
    this.sketchware = const SketchwareBridge(),
    this.nativeAndroid = const NativeProjectPipeline(),
    this.profile = const CreationProfile(),
  });

  final SketchwareBridge sketchware;
  final NativeProjectPipeline nativeAndroid;
  final CreationProfile profile;

  bool get sketchwareEnabled => profile.supportsSketchware;
  bool get nativeEnabled => profile.supportsNative;

  OperationResult<void> validateTarget(CreationTarget requested) {
    if (requested == CreationTarget.sketchware && !sketchwareEnabled) {
      return const OperationResult.failure('O caminho Sketchware está desativado neste perfil.');
    }
    if (requested == CreationTarget.nativeAndroid && !nativeEnabled) {
      return const OperationResult.failure('O caminho Android nativo está desativado neste perfil.');
    }
    if (requested == CreationTarget.both && !(sketchwareEnabled && nativeEnabled)) {
      return const OperationResult.failure('Os dois caminhos precisam estar ativados.');
    }
    return const OperationResult.success(null);
  }
}
