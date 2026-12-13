import 'package:flutter/services.dart';

/// Comando de voz: abre o reconhecedor de fala do Android e devolve o que a pessoa disse.
/// Não precisa de permissão de microfone no Criador (o app de voz do aparelho cuida disso).
class VoiceInput {
  static const _ch = MethodChannel('criadorapps/builder');

  /// Texto falado, ou null se a pessoa cancelou. Lança [VoiceError] se o aparelho não tem voz.
  static Future<String?> listen({String prompt = 'Fale com a IA', String lang = 'pt-BR'}) async {
    try {
      final r = await _ch.invokeMethod<String>('voice', {'prompt': prompt, 'lang': lang});
      final t = r?.trim();
      return (t == null || t.isEmpty) ? null : t;
    } on PlatformException catch (e) {
      throw VoiceError(e.message ?? 'Reconhecimento de voz indisponível.');
    } on MissingPluginException {
      throw const VoiceError('Comando de voz só funciona no aparelho Android.');
    }
  }
}

class VoiceError implements Exception {
  const VoiceError(this.message);
  final String message;
  @override
  String toString() => message;
}
