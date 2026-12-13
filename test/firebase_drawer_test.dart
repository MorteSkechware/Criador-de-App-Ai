import 'dart:io';
import 'dart:typed_data';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

Block _b(String op, [List<Object?> p = const [], List<AppAction> sub1 = const []]) => Block(op: op, params: [...p], sub1: [...sub1]);
AppAction _a(Block b) => AppAction.ofBlock(b);

/// App com Firebase (banco + login), menu lateral e Spinner com Custom View.
AppProject app() {
  final p = AppProject(id: 'fb', name: 'Chat', packageName: 'com.teste.chat', firebaseUrl: 'chat-teste-default-rtdb.firebaseio.com', firebaseApiKey: 'AIzaTeste');
  final item = AppScreen(name: 'item_spinner', components: [AppComponent(id: 'nome', type: CompType.text)]);
  final menu = AppScreen(name: 'item_drawer_main', components: [
    AppComponent(id: 'perfil', type: CompType.text, text: 'Perfil'),
    AppComponent(id: 'sair', type: CompType.button, text: 'Sair'),
  ]);
  p.customViews.addAll([item, menu]);
  final s = p.screens.first
    ..drawer = 'item_drawer_main'
    ..vars.addAll([
      ScreenVar(kind: VarKind.firebase, name: 'db', extra: 'mensagens'),
      ScreenVar(kind: VarKind.firebaseAuth, name: 'auth'),
      ScreenVar(kind: VarKind.map, name: 'mapa'),
      ScreenVar(kind: VarKind.listMap, name: 'lista'),
    ]);
  s.components.addAll([
    AppComponent(id: 'texto', type: CompType.text),
    AppComponent(id: 'escolha', type: CompType.spinner, itemLayout: 'item_spinner'),
    AppComponent(id: 'enviar', type: CompType.button, text: 'Enviar', events: {
      EventType.click: [
        _a(_b('firebaseAdd', ['db', _b('firebaseGetPushKey', ['db']), 'mapa'])),
        _a(_b('firebaseGetChildren', ['db', 'lista'], [_a(_b('spnSetCustomViewData', ['escolha', 'lista']))])),
        _a(_b('firebaseauthCreateUser', ['auth', 'a@b.com', '123456'])),
        _a(_b('openDrawer')),
      ],
    }),
  ]);
  s.vars.firstWhere((v) => v.name == 'db').events['onChildAdded'] = [_a(_b('setText', ['texto', _b('firebaseauthGetUid')]))];
  s.vars.firstWhere((v) => v.name == 'auth').events['onCreateUserComplete'] = [_a(_b('doToast', ['Conta criada']))];
  s.drawerEvents['sair'] = {EventType.click: [_a(_b('firebaseauthSignOutUser')), _a(_b('closeDrawer'))]};
  p.link();
  return p;
}

void main() {
  test('Firebase sem biblioteca, menu lateral e Spinner com Custom View geram Java e XML', () {
    final p = app();
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final java = files['src/com/teste/chat/MainActivity.java'] as String;
    final xml = files['res/layout/main.xml'] as String;
    expect(files.containsKey('src/com/teste/chat/FirebaseLite.java'), isTrue);
    expect((files['src/com/teste/chat/FirebaseLite.java'] as String), startsWith('package com.teste.chat;'));
    expect(java, contains('import com.teste.chat.FirebaseLite.*;'));
    expect(java, contains('FirebaseLite.init(this, "chat-teste-default-rtdb.firebaseio.com", "AIzaTeste", "");'));
    expect(java, contains('private DatabaseReference db = FirebaseDatabase.getInstance().getReference("mensagens");'));
    expect(java, contains('db.child(db.push().getKey()).updateChildren(mapa);'));
    expect(java, contains('db.addChildEventListener(_db_child_listener);'));
    expect(java, contains('auth.createUserWithEmailAndPassword("a@b.com", "123456").addOnCompleteListener(_auth_create_user_listener);'));
    // menu lateral
    expect(xml, contains('<androidx.drawerlayout.widget.DrawerLayout'));
    expect(xml, contains('android:id="@+id/_nav_view"'));
    expect(xml, contains('layout="@layout/item_drawer_main"'));
    expect(java, contains('_drawer_sair = (Button) findViewById(R.id._nav_view).findViewById(R.id.sair);'));
    expect(java, contains('_drawer.openDrawer(androidx.core.view.GravityCompat.START);'));
    expect(java, contains('if (_drawer.isDrawerOpen(androidx.core.view.GravityCompat.START)) {'));
    expect(CodeGen.usesAndroidx(p), isTrue);
    // Spinner com Custom View
    expect(java, contains('escolha_custom = new BaseAdapter() {'));
    expect(java, contains('escolha_dados = lista;'));
    expect(CodeGen.manifest(p), contains('android.permission.INTERNET'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in files.entries) {
        final f = File('$out/${p.packageName}/${e.key}')..createSync(recursive: true);
        final v = e.value;
        v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as Uint8List);
      }
    }
  });

  test('blocos do menu lateral sem menu ligado viram aviso', () {
    final p = app();
    p.screens.first.drawer = '';
    expect(CodeGen.problems(p).join('\n'), contains('menu lateral'));
  });
}
