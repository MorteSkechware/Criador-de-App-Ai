import 'dart:io';

import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

/// App com Firebase Storage + Auth completo (verificação de e-mail, mudar nome/senha, apagar conta).
Map<String, dynamic> _app() => {
  'name': 'Fotos',
  'color': '#1565C0',
  'screens': [
    {
      'name': 'main',
      'title': 'Fotos',
      'components': [
        {'id': 'enviar', 'type': 'button', 'text': 'Enviar foto'},
        {'id': 'status', 'type': 'text', 'text': ''},
      ],
      'vars': [
        {'kind': 'firebaseStorage', 'name': 'arquivos', 'extra': 'fotos'},
        {'kind': 'firebaseAuth', 'name': 'auth', 'extra': ''},
        {'kind': 'string', 'name': 'link', 'extra': ''},
      ],
      'onOpenBlocks': [
        {
          'op': 'firebaseauthReloadUser',
          'args': ['auth'],
        },
      ],
      'logic': [
        {
          'target': 'enviar',
          'event': 'click',
          'blocks': [
            {
              'op': 'firebasestorageUploadFile',
              'args': ['arquivos', '/sdcard/foto.jpg', 'foto.jpg'],
            },
            {
              'op': 'firebaseauthSendEmailVerification',
              'args': ['auth'],
            },
            {
              'op': 'firebaseauthUpdateProfile',
              'args': ['auth', 'Ana', '=var:link'],
            },
            {
              'op': 'firebaseauthUpdatePassword',
              'args': ['auth', '123456'],
            },
            {
              'op': 'firebaseauthUpdateEmail',
              'args': ['auth', 'ana@exemplo.com'],
            },
            {
              'op': 'firebaseauthDeleteUser',
              'args': ['auth'],
            },
            {
              'op': 'firebasestorageDownloadFile',
              'args': ['arquivos', '=var:link', '/sdcard/copia.jpg'],
            },
            {
              'op': 'firebasestorageDelete',
              'args': ['arquivos', '=var:link'],
            },
          ],
        },
        {
          'target': 'arquivos',
          'event': 'onUploadProgress',
          'blocks': [
            {
              'op': 'setText',
              'args': ['status', '=toString(=arg:progressValue)'],
            },
          ],
        },
        {
          'target': 'arquivos',
          'event': 'onUploadSuccess',
          'blocks': [
            {
              'op': 'setVarString',
              'args': ['link', '=arg:downloadUrl'],
            },
          ],
        },
        {
          'target': 'arquivos',
          'event': 'onFailure',
          'blocks': [
            {
              'op': 'setText',
              'args': ['status', '=arg:message'],
            },
          ],
        },
        {
          'target': 'auth',
          'event': 'onEmailVerificationSent',
          'blocks': [
            {
              'op': 'setText',
              'args': ['status', '=firebaseauthGetDisplayName()'],
            },
          ],
        },
      ],
    },
  ],
};

void main() {
  test('Firebase completo: Storage e Auth geram Java e o FirebaseLite vai junto', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_app(), notes: notes)..firebaseUrl = 'teste-default-rtdb.firebaseio.com';
    expect(notes, isEmpty);
    final s = p.screen('main')!;
    expect(s.vars.firstWhere((v) => v.name == 'arquivos').kind, VarKind.firebaseStorage);
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final java = files.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('FirebaseStorage.getInstance().getReference("fotos")'));
    expect(java, contains('arquivos.setListener(new StorageReference.Listener()'));
    expect(java, contains('_auth_email_verification_listener = new OnCompleteListener<Void>()'));
    expect(files.keys.any((k) => k.endsWith('FirebaseLite.java')), isTrue);
    final out = Platform.environment['GEN'];
    if (out != null) {
      for (final e in files.entries) {
        if (e.value is! String) continue;
        File('$out/${e.key}')
          ..createSync(recursive: true)
          ..writeAsStringSync(e.value as String);
      }
    }
  });
}
