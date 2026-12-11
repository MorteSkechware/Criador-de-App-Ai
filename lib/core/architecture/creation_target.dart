/// Caminhos de criação suportados pelo Criador de Apps IA.
enum CreationTarget {
  sketchware,
  nativeAndroid,
  both,
}

enum ProjectOrigin {
  sketchwareImport,
  nativeFromScratch,
  existingCriadorProject,
}

/// Preferências de execução sem alterar o formato atual de AppProject.
class CreationProfile {
  const CreationProfile({
    this.target = CreationTarget.both,
    this.preferSketchwareCompatibility = true,
    this.enableNativeAndroid = true,
  });

  final CreationTarget target;
  final bool preferSketchwareCompatibility;
  final bool enableNativeAndroid;

  bool get supportsSketchware =>
      target == CreationTarget.sketchware || target == CreationTarget.both;
  bool get supportsNative =>
      target == CreationTarget.nativeAndroid || target == CreationTarget.both;
}
