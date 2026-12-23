import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/screens/ai_create_screen.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_project_check.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/api_apps.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _c(String id, String type, {String text = '', String itemLayout = '', List children = const []}) =>
    {'id': id, 'type': type, 'text': text, 'itemLayout': itemLayout, 'children': children, 'events': []};

Map<String, dynamic> _screen(String name, List comps, {List open = const [], List vars = const [], List logic = const []}) =>
    {'name': name, 'title': name, 'components': comps, 'onOpen': [], 'vars': vars, 'onOpenBlocks': open, 'logic': logic, 'funcs': [], 'activityEvents': [], 'imports': []};

Map<String, dynamic> _app(List screens, List apis, {List views = const []}) =>
    {'summary': '', 'name': 'App', 'color': '#3F51B5', 'darkTheme': false, 'screens': screens, 'customViews': views, 'apis': apis};

/// "App de filmes": a IA desenhou o visual e a tela de detalhe, e ainda pôs dados de exemplo na lista.
Map<String, dynamic> _filmes() => _app([
      _screen('main', [
        _c('campo', 'input'),
        _c('btn', 'button', text: 'Buscar'),
        _c('filmes', 'recycler', itemLayout: 'item_filme'),
      ], vars: [
        {'kind': 'listMap', 'name': 'exemplo', 'extra': ''},
      ], open: [
        {'op': 'addListMap', 'args': ['nome', 'Falso', 'exemplo']},
        {'op': 'recyclerSetCustomViewData', 'args': ['filmes', 'exemplo']},
      ]),
      _screen('detalhe', [_c('capa', 'image'), _c('titulo', 'text'), _c('sinopse', 'text')]),
    ], [
      {'screen': 'main', 'api': 'filmes', 'input': 'campo', 'button': 'btn', 'list': 'filmes', 'first': 'batman', 'detail': 'detalhe',
        'fields': [{'target': 'nome_filme', 'value': 'titulo'}], 'url': '', 'listPath': ''},
    ], views: [
      {'name': 'item_filme', 'components': [_c('cartao', 'card', children: [_c('poster', 'image'), _c('nome_filme', 'text'), _c('nota', 'text')])]},
    ]);

/// Só o mínimo: a IA disse a API e mais nada.
Map<String, dynamic> _minimo(String api) => _app([_screen('main', [_c('topo', 'text', text: 'Oi')])], [
      {'screen': 'main', 'api': api, 'input': '', 'button': '', 'list': '', 'first': 'teste', 'detail': '', 'fields': [], 'url': '', 'listPath': ''},
    ]);

/// Loja do próprio criador, com o endereço dele e uma chave que a IA inventou.
Map<String, dynamic> _loja() => _app([
      _screen('main', [_c('campo', 'input'), _c('btn', 'button', text: 'Buscar'), _c('produtos', 'grid', itemLayout: 'item_produto')]),
    ], [
      {'screen': 'main', 'api': 'outra', 'input': 'campo', 'button': 'btn', 'list': 'produtos', 'first': '', 'detail': 'produto',
        'fields': [{'target': 'foto', 'value': '{imagens.0.url}'}, {'target': 'nome', 'value': '{nome}'}, {'target': 'preco', 'value': r'R$ {preco}'}],
        'url': 'https://api.minhaloja.com.br/produtos?busca={q}&api_key=inventada123', 'listPath': 'dados'},
    ], views: [
      {'name': 'item_produto', 'components': [_c('caixa', 'linearV', children: [_c('foto', 'image'), _c('nome', 'text'), _c('preco', 'text')])]},
    ]);

/// GEN_OUT=pasta grava cada app como projeto Gradle, para compilar de verdade.
void _dump(AppProject p, String name) {
  final out = Platform.environment['GEN_OUT'];
  if (out == null) return;
  p.packageName = 'com.teste.$name';
  for (final e in GradleExport.files(p).entries) {
    final f = File('$out/$name/${e.key}')..createSync(recursive: true);
    final v = e.value;
    v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as List<int>);
  }
}

void main() {
  test('tela de detalhe da IA: ícone, descrição e o botão "Instalar" abrem o item de verdade', () {
    final app = _app([
      _screen('main', [_c('campo', 'input'), _c('btn', 'button', text: 'Buscar'), _c('apps', 'recycler', itemLayout: 'item_app')]),
      _screen('detail', [
        _c('btn_voltar', 'button', text: 'Voltar'),
        _c('app_icon', 'circleImage'),
        _c('app_title_text', 'text'),
        _c('app_desc_text', 'text'),
        _c('btn_install', 'materialButton', text: 'Instalar'),
      ], logic: [
        {'target': 'btn_voltar', 'event': 'click', 'blocks': [for (var i = 0; i < 2; i++) {'op': 'finishActivity', 'args': []}]},
        {'target': 'btn_install', 'event': 'click', 'blocks': [{'op': 'doToast', 'args': ['Instalando…']}]},
      ]),
    ], [
      {'screen': 'main', 'api': 'apps', 'input': 'campo', 'button': 'btn', 'list': 'apps', 'first': 'games', 'detail': 'detail', 'url': '', 'listPath': '',
        'fields': [{'target': 'app_title_text', 'value': 'titulo'}, {'target': 'app_desc_text', 'value': 'subtitulo'}]},
    ], views: [
      {'name': 'item_app', 'components': [_c('card', 'card', children: [_c('icone', 'image'), _c('app_title_text', 'text'), _c('app_desc_text', 'text')])]},
    ]);
    final p = AiService.projectFrom(app);
    expect(CodeGen.problems(p), isEmpty);
    final d = p.screen('detail')!;
    final java = CodeGen.activity(p, d);
    expect(java, contains(RegExp(r'app_icon.*"capa"')));
    expect(java, contains(RegExp(r'app_desc_text\.setText\(.*"detalhe"')));
    expect(java, contains('Intent.ACTION_VIEW'));
    expect(java, isNot(contains('Instalando')));
    expect(d.all.firstWhere((c) => c.id == 'btn_voltar').events[EventType.click], hasLength(1));
    expect(CodeGen.activity(p, p.screen('main')!), contains(RegExp(r'app_desc_text\S*setText\(.*"subtitulo"')));
    _dump(p, 'instalar');
  });

  test('Assistente: põe a busca num app que já existe, uma vez só, e respeita as permissões', () {
    final p = AppProject(id: 'x', name: 'Livros', packageName: 'com.teste.livros');
    p.screens.first.components.addAll([
      AppComponent(id: 'campo', type: CompType.input),
      AppComponent(id: 'btn', type: CompType.button, text: 'Buscar'),
      AppComponent(id: 'lista', type: CompType.recycler),
    ]);
    final answer = {
      'summary': 'Busca de livros.',
      'projectJson': '{}',
      'apis': [
        {'screen': 'main', 'api': 'livros', 'input': 'campo', 'button': 'btn', 'list': 'lista', 'first': '', 'detail': '', 'fields': [], 'url': '', 'listPath': ''},
      ],
    };
    final r = AiAssistant.parse(answer, p, AiPermissions());
    expect(r.problems, isEmpty);
    expect(r.diff.first, contains('ligado à API'));
    expect(p.screens.first.funcs, isEmpty, reason: 'nada muda no projeto antes de aplicar');
    final java = CodeGen.activity(r.project, r.project.screens.first);
    expect(java, contains('_buscar_livros('));
    _dump(r.project, 'assistente');

    final again = AiAssistant.parse(answer, r.project, AiPermissions());
    expect(again.project.screens.first.funcs, hasLength(1));
    expect(again.diff.single, contains('já estava ligada'));

    final no = AiAssistant.parse(answer, p, AiPermissions()..newBlocks = false);
    expect(no.project.screens.first.funcs, isEmpty);
    expect(no.blocked.single, contains('Busca em API'));
  });

  test('app de filmes: lista, busca, detalhe e chave ligados pela API', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_filmes(), notes: notes);
    final m = p.screen('main')!;
    expect(CodeGen.problems(p), isEmpty);
    expect(AiProjectCheck.run(p), isEmpty);
    expect(p.customBlocks.map((c) => c.name), ['apiEndereco', 'apiLerLista']);
    // os dados de exemplo não disputam a lista com a API
    expect(m.onOpen.where((a) => a.block?.op == 'recyclerSetCustomViewData'), isEmpty);
    final java = CodeGen.activity(p, m);
    expect(java, contains('_buscar_filmes(campo.getText().toString().trim())'));
    expect(java, contains('_buscar_filmes("batman")'));
    expect(java, contains('_imagemDaUrl('));
    expect(java, contains('DetalheActivity.class'));
    expect(CodeGen.activity(p, p.screen('detalhe')!), contains('sinopse.setText(_extra("detalhe"))'));
    expect(CodeGen.manifest(p), contains('android.permission.INTERNET'));
    // chave: campo vazio até o criador preencher
    final k = ApiApps.keysOf(p).single;
    expect(k.name, contains('TMDB'));
    expect(k.site, startsWith('https://www.themoviedb.org'));
    k.value = ' minhachave123 ';
    expect(CodeGen.activity(p, m), contains('chave_api_filmes = "minhachave123"'));
    _dump(p, 'detalhe');
  });

  test('toda API da lista gera um app que compila e exporta, mesmo sem a IA desenhar nada', () {
    for (final e in ApiApps.catalog) {
      final p = AiService.projectFrom(_minimo(e.id))..target = AppTarget.sketchware;
      expect(AiProjectCheck.run(p), isEmpty, reason: e.id);
      expect(ApiApps.keysOf(p).length, e.needsKey ? 1 : 0, reason: e.id);
      expect(e.fields.keys, everyElement(isIn(ApiApps.fieldNames)), reason: e.id);
      expect(e.fields.values.where((v) => v.contains('|')), isEmpty, reason: e.id);
      expect(p.screen('main')!.all.any((c) => c.type == CompType.input), e.searches, reason: e.id);
      _dump(p, e.id);
    }
  });

  test('duas APIs na mesma tela não se misturam', () {
    final r = _minimo('livros');
    (r['apis'] as List).add({...(r['apis'] as List).first as Map, 'api': 'livros'});
    (r['apis'] as List).add({...(r['apis'] as List).first as Map, 'api': 'moedas'});
    final p = AiService.projectFrom(r);
    expect(AiProjectCheck.run(p), isEmpty);
    expect(p.screen('main')!.vars.where((v) => v.kind == VarKind.requestNetwork).length, 3);
    _dump(p, 'varias');
  });

  test('API do próprio criador: endereço dele, sem a chave que a IA inventou', () {
    final p = AiService.projectFrom(_loja());
    expect(AiProjectCheck.run(p), isEmpty);
    final all = jsonEncode(p.toJson());
    expect(all, isNot(contains('inventada123')));
    expect(all, contains('api_key={key}'));
    expect(ApiApps.keysOf(p), hasLength(1));
    expect(p.screen('produto'), isNotNull);
    _dump(p, 'loja');
  });

  test('API sem endereço válido fica de fora e avisa', () {
    final r = _loja();
    ((r['apis'] as List).first as Map)['url'] = 'minha loja';
    final notes = <String>[];
    final p = AiService.projectFrom(r, notes: notes);
    expect(p.customBlocks, isEmpty);
    expect(notes.join('\n'), contains('não deu um endereço válido'));
    // app sem API continua como antes
    expect(AiService.projectFrom({..._loja(), 'apis': null}).customBlocks, isEmpty);
  });

  test('.swb: blocos, componente e eventos da API voltam iguais', () {
    final p = AiService.projectFrom(_filmes())..target = AppTarget.sketchware;
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    expect(back.customBlocks.map((c) => c.name), containsAll(['apiEndereco', 'apiLerLista']));
    expect(back.customBlocks.firstWhere((c) => c.name == 'apiLerLista').java, ApiApps.readBlock().java);
    final v = back.screen('main')!.vars.firstWhere((v) => v.kind == VarKind.requestNetwork);
    expect(v.events['onResponse'], isNotEmpty);
    expect(v.events['onErrorResponse'], isNotEmpty);
    expect(CodeGen.problems(back), isEmpty);
    _dump(back, 'swb');
  });

  test('a chave do criador não vai para a IA e volta na resposta', () {
    final p = AiService.projectFrom(_filmes());
    ApiApps.keysOf(p).single.value = 'abc123segredo';
    final java = CodeGen.activity(p, p.screen('main')!);
    for (final text in [jsonEncode(p.toJson()), jsonEncode({'json': jsonEncode(p.toJson())}), java]) {
      final (safe, marks) = ApiApps.hideKeys(text);
      expect(safe, isNot(contains('abc123segredo')));
      expect(ApiApps.restoreKeys({'a': [safe]}, marks), {'a': [text]});
    }
  });

  testWidgets('campo da chave: o que o criador cola vai para o projeto', (tester) async {
    final p = AiService.projectFrom(_filmes());
    final slot = ApiApps.keysOf(p).single;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ApiKeyField(slot: slot))));
    expect(find.text('Chave da API TMDB (filmes)'), findsOneWidget);
    expect(find.text('Pegar a chave grátis'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'colada456');
    expect(ApiApps.keysOf(p).single.value, 'colada456');
    expect(CodeGen.activity(p, p.screen('main')!), contains('chave_api_filmes = "colada456"'));
  });

  test('a IA recebe a lista de APIs e o esquema pede "apis"', () {
    final rules = AiService.debugRules(AiTask.createApp);
    for (final e in ApiApps.catalog) {
      expect(rules, contains('${e.id} | '));
    }
    expect((AiService.debugSchema(AiTask.createApp)['properties'] as Map).keys, contains('apis'));
  });
}
