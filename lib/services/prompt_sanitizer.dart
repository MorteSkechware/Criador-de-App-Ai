/// Remove credenciais e dados de conta ANTES de qualquer texto/JSON ir para a IA.
class PromptSanitizer {
  PromptSanitizer._();

  /// Chaves removidas de qualquer nível do JSON (comparação sem maiúsculas e sem _/-).
  static const _blockedKeys = {
    'token', 'accesstoken', 'refreshtoken', 'apikey', 'xapikey', 'authorization', 'password', 'senha',
    'secret', 'clientsecret', 'signingkeyid', 'keyalias', 'storepassword', 'keypassword', 'email',
    'storagesync', 'drivefileid', 'github', 'githubconfig', 'googleaccountid',
  };

  static final List<RegExp> _secretPatterns = [
    RegExp(r'github_pat_[A-Za-z0-9_]{20,}'),
    RegExp(r'gh[pousr]_[A-Za-z0-9]{20,}'),
    RegExp(r'sk-ant-[A-Za-z0-9_\-]{10,}'),
    RegExp(r'ya29\.[A-Za-z0-9_\-.]{10,}'), // token OAuth Google
    RegExp(r'AIza[0-9A-Za-z_\-]{30,}'),
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----'),
    RegExp(r'bearer\s+[A-Za-z0-9_\-.=]{16,}', caseSensitive: false),
  ];

  static String _norm(String k) => k.toLowerCase().replaceAll(RegExp(r'[_\-\s]'), '');

  static bool _isBlockedKey(String k) {
    final n = _norm(k);
    return _blockedKeys.contains(n) || n.contains('token') || n.contains('secret') || n.contains('password');
  }

  static String redactText(String s) {
    var out = s;
    for (final rx in _secretPatterns) {
      out = out.replaceAll(rx, '[REMOVIDO]');
    }
    return out;
  }

  static Object? sanitizeJson(Object? v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          if (!_isBlockedKey('${e.key}')) '${e.key}': sanitizeJson(e.value),
      };
    }
    if (v is List) return v.map(sanitizeJson).toList();
    if (v is String) return redactText(v);
    return v;
  }

  static bool containsSecret(String s) => _secretPatterns.any((rx) => rx.hasMatch(s));
}
