import 'dart:convert';

/// Exemplos de referência para a IA do Criador: apps de verdade feitos no Sketchware, resumidos no
/// mesmo formato que a IA devolve (createApp). Servem de modelo de como organizar telas, Custom Views
/// e blocos. Nunca guardar aqui chaves de API, endereços de servidores de terceiros ou dados pessoais.
class AiExamples {
  AiExamples._();

  /// Lições tiradas do AI.Senix (app de chat com IA feito no Sketchware Pro).
  static const lessons = '''
LIÇÕES DE UM APP REAL (AI.Senix, chat com IA feito no Sketchware Pro):
- Separe em telas pequenas: lista (conversas) -> detalhe (chat). A tela de detalhe recebe a chave do item por Intent
  extra (intentPutExtra antes de startActivity; na outra tela intentHasExtra + intentGetString) e, sem extra, cria uma
  chave nova (stringJoin("conversa_", toString(random(1000, 9999)))).
- Salve listas inteiras como JSON em Dados salvos (SharedPreferences): fileSetData(dados, chave, =listMapToStr(lista)) e,
  ao abrir, if fileContainsData(dados, chave) -> strToListMap(=fileGetData(dados, chave), lista).
- Lista estilo chat/cartões: recycler + Custom View; no onOpenBlocks recyclerSetLayoutManager + recyclerSetCustomViewData.
  Depois de addMapToList: recyclerRefresh e recyclerSmoothScrollToPosition para o último item.
- Bolhas "eu" x "outro" numa só Custom View: dois linearH (um align end, outro align start); no bindItem compare
  getAtListMap(position, "quem", lista) com stringEquals e mostre um (VISIBLE) e esconda o outro (GONE).
- Toque num item do recycler: no bindItem use viewOnClick no layout raiz do item (o recycler só tem bindItem).
- Internet: componente requestNetwork (vars kind "requestNetwork"); monte um mapa com mapCreateNew/mapPut,
  requestnetworkSetParams(api, params, REQUEST_PARAM) e requestnetworkStartRequestNetwork(api, GET ou POST, url, tag).
  A resposta chega em logic {target: "api", event: "onResponse"} com =arg:response (texto); erro em "onErrorResponse"
  com =arg:message. Leia o JSON com strToMap(=arg:response, resposta) e mapContainKey/mapGet.
- Estado de carregando: antes de pedir, progress VISIBLE e setEnable(botão, false); no onResponse e no onErrorResponse,
  progress GONE e setEnable(botão, true). Valide o campo antes (not(stringEquals(trim(getText(campo)), ""))).
- Mensagem de vazio ("Nenhuma conversa ainda") que some (GONE) quando a lista tem itens.
- Cantos redondos com setCornerRadiusView (campo 24, bolhas 18, botões 24) e uma cor de destaque só (ex.: roxo #5B2B9E).
- Endereço do servidor e chave de API NUNCA ficam no código de exemplo: use uma variável de texto (ex.: url_api) com
  "https://SEU-SERVIDOR/api/chat" e diga no summary onde trocar.''';

  /// Lições dos apps de token que o Daniel fez com o próprio Criador (Gerador, Tradutor, Token Reader, JWT Decoder).
  static const toolLessons = '''
LIÇÕES DE APPS DE FERRAMENTA FEITOS NO CRIADOR (gerador/leitor de token):
- Texto aleatório seguro: um bloco de código (addSourceDirectly) com java.security.SecureRandom sorteando de uma string de
  caracteres, guardando numa variável de texto; depois setText(campo, =var). Valide o tamanho (toNumber de getText, > 0).
- Botão Copiar: só copie se o campo não estiver vazio ou com o texto inicial; copyToClipboard(getText(campo)) + doToast.
- Decodificar JWT/Base64: separe por "." e decodifique cada parte com android.util.Base64.decode(parte,
  Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING) dentro de try/catch; mostre "--- Parte N ---" e o texto UTF-8.
  Token aleatório (sem pontos e sem Base64) NÃO tem texto escondido: diga "não é um JWT" em vez de mostrar lixo.
- Formatar JSON: bloco de código com try { String t = campo.trim(); resultado = t.startsWith("[") ?
  new org.json.JSONArray(t).toString(2) : new org.json.JSONObject(t).toString(2); } catch (Exception e) { "JSON inválido" }.
- NUNCA deixe o "então" vazio: se o botão confere o campo (ifElse not(stringEquals(trim(...), ""))), o "então" precisa
  ter a ação de verdade (decodificar, formatar, traduzir, pedir na internet) e mostrar o resultado com setText.
- More Block "nome" vira o método Java _nome(): em código direto (addSourceDirectly) chame sempre _nome(), nunca nome().
- Ler JSON digitado: tryCatch com strToMap(getText(campo), mapa); no catch, doToast("JSON inválido").
- Histórico: cada resultado vira mapa (mapCreateNew/mapPut) somado à lista (addMapToList), salvo com
  fileSetData(dados, chave, =listMapToStr(lista)); tela "historico" separada (intentSetScreen + startActivity) com recycler,
  botão Limpar (clear lista, fileRemoveData, recyclerRefresh) e Voltar (finishActivity). Tocar num item repõe o resultado.
- Cadastro (ex.: tokens de bots do BotFather): lista + tela "detalhe". Botão Novo abre detalhe sem extra; tocar num item
  manda intentPutExtra(intent, "pos", toString(position)). No detalhe: se houver "pos", preencha os campos com
  getAtListMap(toNumber(pos), chave, lista); Salvar faz setListMap (editar) ou addMapToList (novo), salva com fileSetData e
  finishActivity; Excluir remove o item e salva; a lista recarrega no onResume. Token de bot é segredo: nunca no código.
- Bot do Telegram (API oficial, sem biblioteca): o usuário cola o token do BotFather num campo (salvo em Dados salvos).
  url = stringJoin("https://api.telegram.org/bot", token, "/metodo"). Testar: getMe. Enviar: sendMessage com params
  chat_id e text (requestnetworkSetParams + GET ou POST). Receber: getUpdates com offset = último update_id + 1, chamado
  por um Timer (timerEvery 0 ms, a cada 3000 ms) enquanto o app está aberto; no onResponse strToMap e leia "result" (lista) com
  "message" -> "text" e "chat" -> "id"; responda com sendMessage. Explique no summary que o bot só responde com o app
  aberto (para 24 h precisa de servidor). Nunca escreva um token de verdade no projeto.''';

  /// O AI.Senix resumido no formato createApp (2 telas + 2 Custom Views, lógica toda em blocos).
  static const Map<String, dynamic> chatApp = {
    'summary': 'Chat com IA: lista de conversas salvas e tela de chat que manda a mensagem para um servidor.',
    'name': 'Chat IA',
    'color': '#5B2B9E',
    'darkTheme': false,
    'images': [],
    'customViews': [
      {
        'name': 'item_conversa',
        'components': [
          {
            'id': 'cartao',
            'type': 'card',
            'padding': 12,
            'children': [
              {'id': 'titulo', 'type': 'text', 'text': 'Conversa', 'textSize': 16, 'bold': true},
              {'id': 'previa', 'type': 'text', 'text': 'Última mensagem', 'textSize': 13, 'color': '#757575'},
            ],
          },
        ],
      },
      {
        'name': 'item_mensagem',
        'components': [
          {
            'id': 'bolha_eu',
            'type': 'linearH',
            'align': 'end',
            'padding': 6,
            'children': [
              {'id': 'texto_eu', 'type': 'text', 'text': 'Olá', 'textSize': 15, 'color': '#FFFFFF', 'padding': 12},
            ],
          },
          {
            'id': 'bolha_ia',
            'type': 'linearH',
            'align': 'start',
            'padding': 6,
            'children': [
              {'id': 'texto_ia', 'type': 'text', 'text': 'Oi! Como posso ajudar?', 'textSize': 15, 'padding': 12},
            ],
          },
        ],
      },
    ],
    'screens': [
      {
        'name': 'main',
        'title': 'Conversas',
        'components': [
          {'id': 'cabecalho', 'type': 'text', 'text': 'Minhas conversas', 'textSize': 22, 'bold': true},
          {'id': 'vazio', 'type': 'text', 'text': 'Nenhuma conversa ainda', 'align': 'center', 'color': '#757575'},
          {'id': 'lista_conversas', 'type': 'recycler', 'itemLayout': 'item_conversa', 'weight': 1},
          {'id': 'nova_conversa', 'type': 'button', 'text': '+ Nova conversa', 'background': '#5B2B9E'},
        ],
        'vars': [
          {'kind': 'intent', 'name': 'intent', 'extra': ''},
          {'kind': 'file', 'name': 'dados', 'extra': 'chat'},
          {'kind': 'listMap', 'name': 'conversas', 'extra': ''},
        ],
        'onOpenBlocks': [
          {
            'op': 'if',
            'args': ['=fileContainsData(dados, lista)'],
            'inside': [
              {
                'op': 'strToListMap',
                'args': ['=fileGetData(dados, lista)', 'conversas'],
              },
              {
                'op': 'setVisible',
                'args': ['vazio', 'GONE'],
              },
            ],
          },
          {
            'op': 'recyclerSetLayoutManager',
            'args': ['lista_conversas'],
          },
          {
            'op': 'recyclerSetCustomViewData',
            'args': ['lista_conversas', 'conversas'],
          },
          {
            'op': 'setCornerRadiusView',
            'args': ['nova_conversa', '24', '#5B2B9E'],
          },
        ],
        'logic': [
          {
            'target': 'nova_conversa',
            'event': 'click',
            'blocks': [
              {
                'op': 'intentSetScreen',
                'args': ['intent', 'chat'],
              },
              {
                'op': 'startActivity',
                'args': ['intent'],
              },
            ],
          },
          {
            'target': 'lista_conversas',
            'event': 'bindItem',
            'blocks': [
              {
                'op': 'setText',
                'args': ['titulo', '=getAtListMap(=arg:position, titulo, conversas)'],
              },
              {
                'op': 'setText',
                'args': ['previa', '=getAtListMap(=arg:position, previa, conversas)'],
              },
              {
                'op': 'viewOnClick',
                'args': ['cartao'],
                'inside': [
                  {
                    'op': 'intentSetScreen',
                    'args': ['intent', 'chat'],
                  },
                  {
                    'op': 'intentPutExtra',
                    'args': ['intent', 'chave', '=getAtListMap(=arg:position, chave, conversas)'],
                  },
                  {
                    'op': 'startActivity',
                    'args': ['intent'],
                  },
                ],
              },
            ],
          },
        ],
      },
      {
        'name': 'chat',
        'title': 'Assistente',
        'components': [
          {
            'id': 'topo',
            'type': 'linearH',
            'padding': 8,
            'children': [
              {'id': 'voltar', 'type': 'button', 'text': 'Voltar'},
              {'id': 'titulo_chat', 'type': 'text', 'text': 'Assistente IA', 'textSize': 18, 'bold': true, 'weight': 1},
            ],
          },
          {'id': 'vazio', 'type': 'text', 'text': 'Diga olá para começar', 'align': 'center', 'color': '#757575'},
          {'id': 'mensagens_lista', 'type': 'recycler', 'itemLayout': 'item_mensagem', 'weight': 1},
          {
            'id': 'rodape',
            'type': 'linearH',
            'padding': 8,
            'children': [
              {'id': 'mensagem', 'type': 'input', 'hint': 'Digite sua mensagem', 'weight': 1},
              {'id': 'carregando', 'type': 'progress'},
              {'id': 'enviar', 'type': 'button', 'text': 'Enviar', 'background': '#5B2B9E'},
            ],
          },
        ],
        'vars': [
          {'kind': 'requestNetwork', 'name': 'api', 'extra': ''},
          {'kind': 'file', 'name': 'dados', 'extra': 'chat'},
          {'kind': 'map', 'name': 'params', 'extra': ''},
          {'kind': 'map', 'name': 'resposta', 'extra': ''},
          {'kind': 'map', 'name': 'msg', 'extra': ''},
          {'kind': 'listMap', 'name': 'mensagens', 'extra': ''},
          {'kind': 'listMap', 'name': 'conversas', 'extra': ''},
          {'kind': 'string', 'name': 'chave', 'extra': ''},
          {'kind': 'string', 'name': 'url_api', 'extra': ''},
        ],
        'onOpenBlocks': [
          {
            'op': 'setVarString',
            'args': ['url_api', 'https://SEU-SERVIDOR/api/chat'],
          },
          {
            'op': 'setVisible',
            'args': ['carregando', 'GONE'],
          },
          {
            'op': 'ifElse',
            'args': ['=intentHasExtra(chave)'],
            'inside': [
              {
                'op': 'setVarString',
                'args': ['chave', '=intentGetString(chave)'],
              },
            ],
            'otherwise': [
              {
                'op': 'setVarString',
                'args': ['chave', '=stringJoin(conversa_, =toString(=random(1000, 9999)))'],
              },
            ],
          },
          {
            'op': 'if',
            'args': ['=fileContainsData(dados, =var:chave)'],
            'inside': [
              {
                'op': 'strToListMap',
                'args': ['=fileGetData(dados, =var:chave)', 'mensagens'],
              },
              {
                'op': 'setVisible',
                'args': ['vazio', 'GONE'],
              },
            ],
          },
          {
            'op': 'recyclerSetLayoutManager',
            'args': ['mensagens_lista'],
          },
          {
            'op': 'recyclerSetCustomViewData',
            'args': ['mensagens_lista', 'mensagens'],
          },
          {
            'op': 'setCornerRadiusView',
            'args': ['mensagem', '24', '#EEEEEE'],
          },
          {
            'op': 'setCornerRadiusView',
            'args': ['enviar', '24', '#5B2B9E'],
          },
        ],
        'logic': [
          {
            'target': 'voltar',
            'event': 'click',
            'blocks': [
              {'op': 'finishActivity', 'args': []},
            ],
          },
          {
            'target': 'enviar',
            'event': 'click',
            'blocks': [
              {
                'op': 'if',
                'args': ['=not(=stringEquals(=trim(=getText(mensagem)), ""))'],
                'inside': [
                  {
                    'op': 'mapCreateNew',
                    'args': ['msg'],
                  },
                  {
                    'op': 'mapPut',
                    'args': ['msg', 'quem', 'eu'],
                  },
                  {
                    'op': 'mapPut',
                    'args': ['msg', 'texto', '=getText(mensagem)'],
                  },
                  {
                    'op': 'addMapToList',
                    'args': ['msg', 'mensagens'],
                  },
                  {
                    'op': 'if',
                    'args': ['==(=lengthList(mensagens), 1)'],
                    'inside': [
                      {
                        'op': 'if',
                        'args': ['=fileContainsData(dados, lista)'],
                        'inside': [
                          {
                            'op': 'strToListMap',
                            'args': ['=fileGetData(dados, lista)', 'conversas'],
                          },
                        ],
                        'otherwise': [],
                      },
                      {
                        'op': 'mapCreateNew',
                        'args': ['msg'],
                      },
                      {
                        'op': 'mapPut',
                        'args': ['msg', 'chave', '=var:chave'],
                      },
                      {
                        'op': 'mapPut',
                        'args': ['msg', 'titulo', '=getText(mensagem)'],
                      },
                      {
                        'op': 'mapPut',
                        'args': ['msg', 'previa', 'Nova conversa'],
                      },
                      {
                        'op': 'addMapToList',
                        'args': ['msg', 'conversas'],
                      },
                      {
                        'op': 'fileSetData',
                        'args': ['dados', 'lista', '=listMapToStr(conversas)'],
                      },
                    ],
                    'otherwise': [],
                  },
                  {
                    'op': 'mapCreateNew',
                    'args': ['params'],
                  },
                  {
                    'op': 'mapPut',
                    'args': ['params', 'texto', '=getText(mensagem)'],
                  },
                  {
                    'op': 'requestnetworkSetParams',
                    'args': ['api', 'params', 'REQUEST_PARAM'],
                  },
                  {
                    'op': 'requestnetworkStartRequestNetwork',
                    'args': ['api', 'GET', '=var:url_api', 'chat'],
                  },
                  {
                    'op': 'setText',
                    'args': ['mensagem', ''],
                  },
                  {
                    'op': 'setVisible',
                    'args': ['vazio', 'GONE'],
                  },
                  {
                    'op': 'setVisible',
                    'args': ['carregando', 'VISIBLE'],
                  },
                  {
                    'op': 'setEnable',
                    'args': ['enviar', 'false'],
                  },
                  {
                    'op': 'recyclerRefresh',
                    'args': ['mensagens_lista'],
                  },
                  {
                    'op': 'fileSetData',
                    'args': ['dados', '=var:chave', '=listMapToStr(mensagens)'],
                  },
                ],
              },
            ],
          },
          {
            'target': 'api',
            'event': 'onResponse',
            'blocks': [
              {
                'op': 'strToMap',
                'args': ['=arg:response', 'resposta'],
              },
              {
                'op': 'ifElse',
                'args': ['=mapContainKey(resposta, message)'],
                'inside': [
                  {
                    'op': 'mapCreateNew',
                    'args': ['msg'],
                  },
                  {
                    'op': 'mapPut',
                    'args': ['msg', 'quem', 'ia'],
                  },
                  {
                    'op': 'mapPut',
                    'args': ['msg', 'texto', '=mapGet(resposta, message)'],
                  },
                  {
                    'op': 'addMapToList',
                    'args': ['msg', 'mensagens'],
                  },
                  {
                    'op': 'recyclerRefresh',
                    'args': ['mensagens_lista'],
                  },
                  {
                    'op': 'recyclerSmoothScrollToPosition',
                    'args': ['mensagens_lista', '=-(=lengthList(mensagens), 1)'],
                  },
                  {
                    'op': 'fileSetData',
                    'args': ['dados', '=var:chave', '=listMapToStr(mensagens)'],
                  },
                ],
                'otherwise': [
                  {
                    'op': 'doToast',
                    'args': ['O servidor respondeu sem mensagem'],
                  },
                ],
              },
              {
                'op': 'setVisible',
                'args': ['carregando', 'GONE'],
              },
              {
                'op': 'setEnable',
                'args': ['enviar', 'true'],
              },
            ],
          },
          {
            'target': 'api',
            'event': 'onErrorResponse',
            'blocks': [
              {
                'op': 'doToast',
                'args': ['=stringJoin("Sem internet: ", =arg:message)'],
              },
              {
                'op': 'setVisible',
                'args': ['carregando', 'GONE'],
              },
              {
                'op': 'setEnable',
                'args': ['enviar', 'true'],
              },
            ],
          },
          {
            'target': 'mensagens_lista',
            'event': 'bindItem',
            'blocks': [
              {
                'op': 'ifElse',
                'args': ['=stringEquals(=getAtListMap(=arg:position, quem, mensagens), eu)'],
                'inside': [
                  {
                    'op': 'setVisible',
                    'args': ['bolha_eu', 'VISIBLE'],
                  },
                  {
                    'op': 'setVisible',
                    'args': ['bolha_ia', 'GONE'],
                  },
                  {
                    'op': 'setText',
                    'args': ['texto_eu', '=getAtListMap(=arg:position, texto, mensagens)'],
                  },
                  {
                    'op': 'setCornerRadiusView',
                    'args': ['texto_eu', '18', '#5B2B9E'],
                  },
                ],
                'otherwise': [
                  {
                    'op': 'setVisible',
                    'args': ['bolha_eu', 'GONE'],
                  },
                  {
                    'op': 'setVisible',
                    'args': ['bolha_ia', 'VISIBLE'],
                  },
                  {
                    'op': 'setText',
                    'args': ['texto_ia', '=getAtListMap(=arg:position, texto, mensagens)'],
                  },
                  {
                    'op': 'setCornerRadiusView',
                    'args': ['texto_ia', '18', '#EDE7F6'],
                  },
                ],
              },
            ],
          },
        ],
      },
    ],
  };

  /// Texto que vai no prompt da IA (lições + o exemplo em JSON compacto).
  static String get forPrompt =>
      '$lessons\n$toolLessons\n'
      'EXEMPLO COMPLETO no formato da resposta (siga a organização, não copie o tema; adapte ao pedido):\n'
      '${jsonEncode(chatApp)}';
}
