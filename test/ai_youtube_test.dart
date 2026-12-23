import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/ai_wiring.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _bl(String op, List<Object> args, [List<Object> inside = const []]) => {'op': op, 'args': args, 'inside': inside, 'otherwise': []};
Map<String, dynamic> _c(String id, String type, [Map<String, dynamic> more = const {}]) => {'id': id, 'type': type, ...more};

AppProject _app(List<Map<String, dynamic>> screens, {List<Map<String, dynamic>> views = const [], List<Map<String, dynamic>> apis = const []}) =>
    AiService.projectFrom({'name': 'Videos', 'screens': screens, 'customViews': views, 'apis': apis});

/// Grava o projeto Gradle para compilar de verdade (GEN_OUT=pasta).
void _dump(AppProject p, String name) {
  final out = Platform.environment['GEN_OUT'];
  if (out == null) return;
  for (final e in GradleExport.files(p).entries) {
    final f = File('$out/$name/${e.key}')..createSync(recursive: true);
    final v = e.value;
    v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as List<int>);
  }
}

const _rows = '[{"titulo":"Um","canal":"A","id_video":"aqz-KE-bpKQ"}]';

void main() {
  test('lista abre o player: o id que faltava vai no toque e o player toca, para e avisa erro', () {
    final p = _app([
      {
        'name': 'main', 'title': 'Vídeos',
        'components': [_c('lista', 'list')],
        'vars': [{'kind': 'listMap', 'name': 'videos', 'extra': ''}, {'kind': 'intent', 'name': 'ir', 'extra': ''}],
        'onOpenBlocks': [_bl('strToListMap', [_rows, 'videos']), _bl('listSetCustomViewData', ['lista', 'videos'])],
      },
      {'name': 'player', 'title': 'Player', 'components': [_c('titulo', 'text'), _c('tocador', 'youtube')]},
    ]);
    final main = p.screen('main')!, player = p.screen('player')!;
    main.all.first.events[EventType.itemClick] = [
      for (final b in [
        Block(op: 'intentPutExtra', params: ['ir', 'id_video', Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'id_video', 'videos'])]),
        Block(op: 'intentSetScreen', params: ['ir', 'player']),
        Block(op: 'startActivity', params: ['ir']),
      ])
        AppAction.ofBlock(b),
    ];
    player.onOpen
      ..clear()
      ..add(AppAction.ofBlock(Block(op: 'setText', params: ['titulo', Block(op: 'intentGetString', params: ['titulo'])])));
    final notes = AiWiring.complete(p);
    expect(notes.join(), allOf(contains('manda "titulo"'), contains('o vídeo que a tela main manda')));
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, player);
    expect(java, contains('getLifecycle().addObserver(tocador);'));
    expect(java, contains('tocador.getYouTubePlayerWhenReady('));
    expect(java, contains('youTubePlayer.loadVideo(_videoId(_extra("id_video")), 0);'));
    expect(java, contains('onError('));
    expect(CodeGen.activity(p, main), contains('ir.putExtra("titulo", '));
    expect(AiWiring.complete(p), isEmpty, reason: 'rodar de novo não muda nada');
    _dump(p, 'lista');
  });

  test('player e lista na mesma tela; botão com link; botões do player', () {
    final p = _app([
      {
        'name': 'main', 'title': 'Vídeos',
        'components': [_c('player', 'youtube'), _c('lista', 'recycler', {'itemLayout': 'item'})],
        'vars': [{'kind': 'listMap', 'name': 'videos', 'extra': ''}],
        'onOpenBlocks': [_bl('strToListMap', [_rows, 'videos']), _bl('recyclerSetCustomViewData', ['lista', 'videos'])],
      },
      {
        'name': 'colar', 'title': 'Colar',
        'components': [
          _c('campo', 'input', {'hint': 'Link do vídeo'}), _c('btn_assistir', 'button', {'text': 'Assistir'}), //
          _c('yt', 'youtube'), _c('capa', 'image'), _c('pausar', 'button', {'text': 'Pausar'}),
        ],
        'onOpenBlocks': [
          _bl('ytOnEnd', ['yt'], [_bl('ytSeek', ['yt', '0']), _bl('ytPlay', ['yt'])]), _bl('ytMute', ['yt', 'false']), _bl('ytPause', ['yt']), //
          _bl('setImageUrl', ['capa', '=ytThumb(https://youtu.be/aqz-KE-bpKQ)']), _bl('setText', ['campo', '=ytVideoId(https://youtu.be/aqz-KE-bpKQ)']),
        ],
      },
    ], views: [{'name': 'item', 'components': [_c('cartao', 'linearV', {'children': [_c('txt', 'text')]})]}]);
    expect(CodeGen.problems(p), isEmpty);
    expect(CodeGen.activity(p, p.screen('main')!), contains('youTubePlayer.loadVideo(_videoId('));
    final java = CodeGen.activity(p, p.screen('colar')!);
    expect(java, contains('_videoId(campo.getText().toString())'));
    expect(java, contains('PlayerState.ENDED) return;'));
    _dump(p, 'mesma');

    // o .swb leva os blocos que o Pro não tem e volta igual
    final a = Archive();
    SketchwareExport.export(p).files.forEach((k, v) => a.addFile(ArchiveFile(k, v.length, v)));
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(Uint8List.fromList(ZipEncoder().encode(a)), 'y.swb')).project;
    useProjectBlocks(back.customBlocks);
    expect(CodeGen.problems(back), isEmpty);
    expect(back.screen('colar')!.toJson().toString(), allOf(contains('ytOnEnd'), contains('ytThumb')));
  });

  test('sem vídeo e sem pista: avisa em vez de fingir; link fixo não ganha bloco de tocar', () {
    final p = _app([
      {'name': 'main', 'title': 'V', 'components': [_c('yt', 'youtube')]},
      {'name': 'fixo', 'title': 'F', 'components': [_c('yt', 'youtube', {'text': 'https://youtu.be/aqz-KE-bpKQ'})]},
    ]);
    expect(p.screen('main')!.toJson().toString(), isNot(contains('YTPVSetListener')));
    expect(p.screen('fixo')!.toJson().toString(), allOf(contains('YTPVLifecycle'), contains('ytOnError'), isNot(contains('YTPVSetListener'))));
    expect(CodeGen.problems(p), isEmpty);
  });

  test('API de vídeos: a tela de detalhe com player toca o item tocado', () {
    final p = _app([
      {'name': 'main', 'title': 'Buscar', 'components': [_c('lista', 'recycler')]},
      {'name': 'assistir', 'title': 'Assistir', 'components': [_c('yt', 'youtube'), _c('titulo', 'text')], 'onOpenBlocks': [_bl('YTPVSetListener', ['yt', '=intentGetString(video)'])]},
    ], apis: [
      {'screen': 'main', 'api': 'videos', 'input': '', 'button': '', 'list': 'lista', 'first': 'música', 'detail': 'assistir', 'fields': [], 'url': '', 'listPath': ''},
    ]);
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, p.screen('assistir')!);
    expect(java, contains('youTubePlayer.loadVideo(_videoId(_extra("link")), 0);'));
    expect(java, isNot(contains('_extra("video")')));
    _dump(p, 'api');
  });
}
