import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/screens/api_lab_page.dart';
import 'package:criador_apps_ia/services/api_lab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

ApiServerSpec _spec({Set<String>? modules}) => ApiServerSpec(
  name: 'Loja Do Daniel',
  modules: modules,
  resources: [ApiResource('produtos', ['titulo', 'preco'], required: {'titulo'})],
  extra: [ApiEndpoint('GET', '/ranking/:id', 'Ranking')],
);

ApiRequest _r(String m, String path, {String body = '', Map<String, String>? h}) =>
    ApiRequest(method: m, url: '${ApiLab.localHost}$path', body: body, headers: h);

Finder _list(String k) => find.descendant(of: find.byKey(Key(k)), matching: find.byType(Scrollable)).first;

void main() {
  test('spec: rotas, nome do npm e problemas', () {
    final s = _spec();
    expect(s.packageName, 'loja-do-daniel');
    expect(s.routes.map((e) => '${e.method} ${e.path}'), [
      'GET /api/saude',
      'GET /api/produtos',
      'GET /api/produtos/:id',
      'POST /api/produtos',
      'PUT /api/produtos/:id',
      'DELETE /api/produtos/:id',
      'GET /api/ranking/:id',
    ]);
    expect(s.problems(), isEmpty);
    s.resources.add(ApiResource('Produtos X', ['id', 'a b']));
    s.port = 0;
    final p = s.problems().join('\n');
    expect(p, contains('Porta'));
    expect(p, contains('Coleção "Produtos X"'));
    expect(p, contains('Campo "id"'));
    expect(p, contains('Campo "a b"'));
    expect(ApiServerSpec(basePath: '/').base, '');
    expect(ApiServerSpec(basePath: 'v1/').base, '/v1');
  });

  test('spec vai e volta em JSON', () {
    final s = _spec(modules: {'express', 'zod', 'jsonwebtoken'});
    final b = ApiServerSpec.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    expect(b.toJson(), s.toJson());
  });

  test('gerador: package.json só com os módulos marcados, .zip com a pasta', () {
    final s = _spec(modules: {'cors', 'zod'});
    final pkg = jsonDecode(NodeServerGenerator.packageJson(s)) as Map;
    expect((pkg['dependencies'] as Map).keys.toSet(), {'express', 'cors', 'zod'});
    final js = NodeServerGenerator.serverJs(s);
    expect(js, contains("app.put('/api/produtos/:id'"));
    expect(js, contains('schema_produtos.safeParse'));
    expect(js, isNot(contains('dotenv')));
    expect(js, isNot(contains('autenticar')));
    final names = ZipDecoder().decodeBytes(NodeServerGenerator.zip(s)).files.map((f) => f.name).toSet();
    expect(names, {
      'loja-do-daniel/package.json',
      'loja-do-daniel/server.js',
      'loja-do-daniel/.env.example',
      'loja-do-daniel/.gitignore',
      'loja-do-daniel/README.md',
    });
    expect(NodeServerGenerator.readme(_spec(modules: {'jsonwebtoken'})), contains('Authorization: Bearer'));
  });

  test('servidor de teste: CRUD completo, filtro e obrigatórios', () {
    final m = MockApi(_spec(modules: {'cors'}));
    expect(m.handle(_r('GET', '/api/saude')).status, 200);
    expect(m.handle(_r('POST', '/api/produtos', body: '{"preco": 2}')).body, contains('titulo'));
    final c = m.handle(_r('POST', '/api/produtos', body: '{"titulo": "Bola", "preco": 10, "lixo": 1}'));
    expect(c.status, 201);
    expect(c.headers['access-control-allow-origin'], '*');
    final item = jsonDecode(c.body) as Map;
    expect(item.containsKey('lixo'), isFalse);
    final id = item['id'];
    m.handle(_r('POST', '/api/produtos', body: '{"titulo": "Taco", "preco": 5}'));
    expect((jsonDecode(m.handle(_r('GET', '/api/produtos')).body) as Map)['total'], 2);
    expect((jsonDecode(m.handle(_r('GET', '/api/produtos?preco=5')).body) as Map)['total'], 1);
    final u = m.handle(_r('PUT', '/api/produtos/$id', body: '{"preco": 12}'));
    expect(jsonDecode(u.body)['preco'], 12);
    expect(jsonDecode(u.body)['titulo'], 'Bola');
    expect(m.handle(_r('DELETE', '/api/produtos/$id')).status, 200);
    expect(m.handle(_r('GET', '/api/produtos/$id')).status, 404);
    expect(m.handle(_r('POST', '/api/produtos', body: '{quebrado')).status, 400);
    expect(m.handle(_r('GET', '/api/ranking/7')).status, 200);
    expect(m.handle(_r('GET', '/api/nada')).status, 404);
  });

  test('servidor de teste: login com token protege criar/editar/apagar', () {
    final m = MockApi(_spec(modules: {'jsonwebtoken'}));
    expect(m.handle(_r('POST', '/api/produtos', body: '{"titulo": "x"}')).status, 401);
    expect(m.handle(_r('POST', '/api/login', body: '{"usuario": "admin", "senha": "errada"}')).status, 401);
    final t = jsonDecode(m.handle(_r('POST', '/api/login', body: '{"usuario": "admin", "senha": "admin"}')).body)['token'];
    expect(m.handle(_r('POST', '/api/produtos', body: '{"titulo": "x"}', h: {'Authorization': 'Bearer outro'})).status, 403);
    expect(m.handle(_r('POST', '/api/produtos', body: '{"titulo": "x"}', h: {'authorization': 'Bearer $t'})).status, 201);
    expect(m.handle(_r('GET', '/api/produtos')).status, 200);
  });

  test('chaves do JSON, links do projeto e curl', () {
    expect(ApiLab.jsonKeys('{"total": 1, "dados": [{"titulo": "a", "dono": {"nome": "b"}}]}'),
        ['total', 'dados', 'dados[].titulo', 'dados[].dono', 'dados[].dono.nome']);
    expect(ApiLab.jsonKeys('não é json'), isEmpty);
    expect(
      ApiLab.urlsIn('{"a": "https://api.site.com/v1/x?y=1", "b": "http://schemas.android.com/apk/res/android", "c": "ver https://api.site.com/v1/x?y=1."}'),
      ['https://api.site.com/v1/x?y=1'],
    );
    expect(ApiLab.checkUrl('site.com'), isNotNull);
    expect(ApiLab.checkUrl('https://site.com'), isNull);
    final curl = ApiRequest(method: 'POST', url: 'https://a.com/x', body: "{\"n\": \"it's\"}").toCurl();
    expect(curl, contains("-H 'Content-Type: application/json'"));
    expect(curl, contains(r"it'\''s"));
  });

  test('chamada de verdade: método, cabeçalhos, corpo e acentos', () async {
    late http.Request seen;
    final client = MockClient((req) async {
      seen = req;
      return http.Response.bytes(utf8.encode('{"ok": "ação"}'), 201, headers: {'content-type': 'application/json'});
    });
    final res = await ApiLab.send(
      ApiRequest(method: 'POST', url: 'https://api.exemplo.com/itens', headers: {'X-Chave': '1'}, body: '{"a": 1}'),
      client: client,
    );
    expect(seen.method, 'POST');
    expect(seen.headers['X-Chave'], '1');
    expect(seen.body, '{"a": 1}');
    expect(res.status, 201);
    expect(res.ok, isTrue);
    expect(res.pretty, contains('ação'));
    expect(res.jsonKeys, ['ok']);
  });

  testWidgets('tela abre, testa no servidor local e mostra o server.js', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const MaterialApp(home: ApiLabPage()));
    await t.pumpAndSettle();
    await t.tap(find.text('Enviar'));
    await t.pumpAndSettle();
    expect(find.text('200 OK'), findsOneWidget);
    await t.tap(find.text('POST /api/produtos'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Enviar'), 200, scrollable: _list('api_lab_test'));
    await t.tap(find.text('Enviar'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('400 Bad Request'), 200, scrollable: _list('api_lab_test'));
    expect(find.text('400 Bad Request'), findsOneWidget);
    await t.tap(find.text('Servidor Node.js'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Salvar .zip'), 300, scrollable: _list('api_lab_server'));
    expect(find.text('Salvar .zip'), findsOneWidget);
    await t.scrollUntilVisible(find.textContaining('app.listen(PORT'), 300, scrollable: _list('api_lab_server'));
    expect(find.textContaining('app.listen(PORT'), findsOneWidget);
  });
}
