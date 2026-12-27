import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import 'ai_app_builder.dart';
import 'ai_wiring.dart';
import 'codegen.dart';

/// Uma API de busca que o Criador sabe ligar num app: endereço, onde está a lista na resposta
/// e de onde vem cada campo (`{caminho.no.json}`).
class ApiEntry {
  const ApiEntry(this.id, this.name, this.about, this.url, this.list, this.fields,
      {this.keySite = '', this.note = '', this.keyId = '', this.first = '', this.next = '', this.needsCode = ''});
  final String id;
  final String name;

  /// Para que serve (a IA escolhe por aqui).
  final String about;

  /// `{q}` = termo buscado; `{key}` = chave do criador.
  final String url;

  /// Caminho da lista na resposta ("" = a resposta toda; ".*" no fim = os valores de um objeto).
  final String list;

  /// titulo, subtitulo, detalhe, capa (endereço da imagem) e link.
  final Map<String, String> fields;

  /// Onde pegar a chave grátis ("" = funciona sem chave).
  final String keySite;

  /// Aviso honesto sobre a API (dados de exemplo, idioma…).
  final String note;

  /// APIs do mesmo site dividem a chave ("" = o próprio id).
  final String keyId;

  /// Listas em páginas: `{pag}` no endereço começa em [first]; [next] diz a próxima:
  /// "+1" soma na atual, ou o caminho do código da próxima página na resposta.
  final String first;
  final String next;

  /// O que vai em `{q}` não é um termo digitado, e sim um código que outra tela manda ("" = busca normal).
  final String needsCode;

  bool get paged => next.isNotEmpty && url.contains('{pag}');
  bool get searches => url.contains('{q}') && needsCode.isEmpty;
  bool get needsKey => url.contains('{key}');
}

/// Falta de chave num app pronto: qual API, em que tela e o bloco que guarda a chave.
class ApiKeySlot {
  ApiKeySlot(this.name, this.site, this.blocks);
  final String name;
  final String site;
  final List<Block> blocks;

  String get value => '${blocks.first.params[1]}';
  set value(String v) {
    for (final b in blocks) {
      b.params[1] = v.trim();
    }
  }
}

/// Liga o app que a IA criou a uma API: a IA só diz qual API e em que tela; os blocos (buscar, ler a
/// resposta, mostrar a lista, abrir o detalhe) quem monta é o Criador, sempre do mesmo jeito.
/// Tudo sai em RequestNetwork, More Block e dois blocos personalizados, que o Sketchware Pro também entende.
class ApiApps {
  ApiApps._();

  static const catalog = <ApiEntry>[
    ApiEntry('filmes', 'TMDB (filmes)', 'filmes, cinema, catálogo tipo streaming: título, capa, sinopse em português, nota',
        'https://api.themoviedb.org/3/search/movie?api_key={key}&language=pt-BR&query={q}&page={pag}', 'results',
        {'titulo': '{title}', 'subtitulo': 'Nota {vote_average}', 'detalhe': '{overview}', 'capa': 'https://image.tmdb.org/t/p/w342{poster_path}', 'link': 'https://www.themoviedb.org/movie/{id}'},
        keySite: 'https://www.themoviedb.org/settings/api', first: '1', next: '+1', note: 'Mostra dados e capas; não traz o filme para assistir.'),
    ApiEntry('series', 'TVMaze (séries)', 'séries e programas de TV, sem chave',
        'https://api.tvmaze.com/search/shows?q={q}', '',
        {'titulo': '{show.name}', 'subtitulo': '{show.premiered}', 'detalhe': '{show.summary}', 'capa': '{show.image.medium}', 'link': '{show.url}', 'codigo': '{show.id}'},
        note: 'Textos em inglês.'),
    ApiEntry('episodios', 'TVMaze (episódios)', 'temporadas e episódios de UMA série, na tela que abre ao tocar numa série da API "series"; sem chave',
        'https://api.tvmaze.com/shows/{q}/episodes', '',
        {'titulo': '{name}', 'subtitulo': 'Temporada {season}, episódio {number}', 'detalhe': '{summary}', 'capa': '{image.medium}', 'link': '{url}'},
        needsCode: 'o código da série', note: 'Textos em inglês.'),
    ApiEntry('apps', 'App Store da Apple (aplicativos)', 'loja de aplicativos tipo Play Store: nome, ícone, empresa, descrição',
        'https://itunes.apple.com/search?media=software&country=BR&limit=30&term={q}', 'results',
        {'titulo': '{trackName}', 'subtitulo': '{artistName}', 'detalhe': '{description}', 'capa': '{artworkUrl100}', 'link': '{trackViewUrl}'},
        note: 'O Google não tem API pública da Play Store; os apps vêm da loja da Apple.'),
    ApiEntry('musicas', 'iTunes (músicas)', 'músicas, artistas e álbuns, sem chave',
        'https://itunes.apple.com/search?media=music&entity=song&country=BR&limit=30&term={q}', 'results',
        {'titulo': '{trackName}', 'subtitulo': '{artistName}', 'detalhe': '{collectionName}', 'capa': '{artworkUrl100}', 'link': '{trackViewUrl}'}),
    ApiEntry('podcasts', 'iTunes (podcasts)', 'podcasts, sem chave',
        'https://itunes.apple.com/search?media=podcast&country=BR&limit=30&term={q}', 'results',
        {'titulo': '{collectionName}', 'subtitulo': '{artistName}', 'detalhe': '{primaryGenreName}', 'capa': '{artworkUrl100}', 'link': '{collectionViewUrl}'}),
    ApiEntry('videos', 'YouTube', 'vídeos do YouTube, canais, aulas, clipes',
        'https://www.googleapis.com/youtube/v3/search?part=snippet&type=video&maxResults=25&regionCode=BR&q={q}&pageToken={pag}&key={key}', 'items',
        {'titulo': '{snippet.title}', 'subtitulo': '{snippet.channelTitle}', 'detalhe': '{snippet.description}', 'capa': '{snippet.thumbnails.medium.url}', 'link': 'https://www.youtube.com/watch?v={id.videoId}', 'codigo': '{id.videoId}'},
        keySite: 'https://console.cloud.google.com/apis/library/youtube.googleapis.com', next: 'nextPageToken',
        note: 'A cota grátis do YouTube é de 100 buscas por dia para o app todo (cada página conta uma).'),
    ApiEntry('videos_em_alta', 'YouTube (populares)', 'vídeos populares no Brasil, para a tela inicial de um app de vídeos (lista fixa, sem busca)',
        'https://www.googleapis.com/youtube/v3/videos?part=snippet&chart=mostPopular&maxResults=25&regionCode=BR&pageToken={pag}&key={key}', 'items',
        {'titulo': '{snippet.title}', 'subtitulo': '{snippet.channelTitle}', 'detalhe': '{snippet.description}', 'capa': '{snippet.thumbnails.medium.url}', 'link': 'https://www.youtube.com/watch?v={id}', 'codigo': '{id}'},
        keySite: 'https://console.cloud.google.com/apis/library/youtube.googleapis.com', keyId: 'videos', next: 'nextPageToken'),
    ApiEntry('videos_playlist', 'YouTube (playlist)', 'vídeos de uma playlist ou de um canal só (app de um canal, curso, aulas); gasta muito menos cota que "videos"',
        'https://www.googleapis.com/youtube/v3/playlistItems?part=snippet&maxResults=50&playlistId={q}&pageToken={pag}&key={key}', 'items',
        {'titulo': '{snippet.title}', 'subtitulo': '{snippet.videoOwnerChannelTitle}', 'detalhe': '{snippet.description}', 'capa': '{snippet.thumbnails.medium.url}', 'link': 'https://www.youtube.com/watch?v={snippet.resourceId.videoId}', 'codigo': '{snippet.resourceId.videoId}'},
        keySite: 'https://console.cloud.google.com/apis/library/youtube.googleapis.com', keyId: 'videos', next: 'nextPageToken', needsCode: 'o código da playlist'),
    ApiEntry('comentarios', 'YouTube (comentários)', 'comentários de UM vídeo, na tela que abre ao tocar num vídeo das APIs do YouTube',
        'https://www.googleapis.com/youtube/v3/commentThreads?part=snippet&textFormat=plainText&order=relevance&maxResults=50&videoId={q}&pageToken={pag}&key={key}', 'items',
        {'titulo': '{snippet.topLevelComment.snippet.authorDisplayName}', 'subtitulo': '{snippet.topLevelComment.snippet.likeCount} curtidas', 'detalhe': '{snippet.topLevelComment.snippet.textDisplay}', 'capa': '{snippet.topLevelComment.snippet.authorProfileImageUrl}'},
        keySite: 'https://console.cloud.google.com/apis/library/youtube.googleapis.com', keyId: 'videos', next: 'nextPageToken', needsCode: 'o código do vídeo', note: 'Só mostra; não envia comentário.'),
    ApiEntry('jogos', 'RAWG (jogos)', 'games de computador, console e celular: nome, capa, nota, lançamento',
        'https://api.rawg.io/api/games?key={key}&page_size=30&page={pag}&search={q}', 'results',
        {'titulo': '{name}', 'subtitulo': 'Nota {rating}', 'detalhe': 'Lançamento: {released}', 'capa': '{background_image}', 'link': 'https://rawg.io/games/{slug}'},
        keySite: 'https://rawg.io/apidocs', first: '1', next: '+1', note: 'O plano grátis pede um link para rawg.io no app.'),
    ApiEntry('produtos', 'DummyJSON (produtos de exemplo)', 'loja, mercado, catálogo de produtos quando o criador ainda não tem uma API dele',
        'https://dummyjson.com/products/search?limit=30&skip={pag}&q={q}', 'products',
        {'titulo': '{title}', 'subtitulo': r'US$ {price}', 'detalhe': '{description}', 'capa': '{thumbnail}'},
        first: '0', next: '+30', note: 'Produtos de exemplo, em inglês; troque o endereço pela API da sua loja.'),
    ApiEntry('livros', 'Open Library (livros)', 'livros, biblioteca, autores, sem chave',
        'https://openlibrary.org/search.json?limit=30&fields=key,title,author_name,first_publish_year,cover_i&page={pag}&q={q}', 'docs',
        {'titulo': '{title}', 'subtitulo': '{author_name.0}', 'detalhe': 'Publicado em {first_publish_year}', 'capa': 'https://covers.openlibrary.org/b/id/{cover_i}-M.jpg', 'link': 'https://openlibrary.org{key}'},
        first: '1', next: '+1'),
    ApiEntry('receitas', 'TheMealDB (receitas)', 'receitas e comida, com foto e modo de preparo',
        'https://www.themealdb.com/api/json/v1/1/search.php?s={q}', 'meals',
        {'titulo': '{strMeal}', 'subtitulo': '{strCategory}', 'detalhe': '{strInstructions}', 'capa': '{strMealThumb}', 'link': '{strSource}'},
        note: 'Receitas em inglês; usa a chave de teste, e para publicar o app o site pede uma chave de apoiador.'),
    ApiEntry('animes', 'Jikan (animes)', 'animes, sem chave',
        'https://api.jikan.moe/v4/anime?limit=25&page={pag}&q={q}', 'data',
        {'titulo': '{title}', 'subtitulo': 'Nota {score}', 'detalhe': '{synopsis}', 'capa': '{images.jpg.image_url}', 'link': '{url}'},
        first: '1', next: '+1', note: 'Textos em inglês.'),
    ApiEntry('noticias', 'GNews (notícias)', 'notícias em português por assunto',
        'https://gnews.io/api/v4/search?lang=pt&country=br&max=10&q={q}&apikey={key}', 'articles',
        {'titulo': '{title}', 'subtitulo': '{source.name}', 'detalhe': '{description}', 'capa': '{image}', 'link': '{url}'},
        keySite: 'https://gnews.io/register'),
    ApiEntry('clima', 'OpenWeather (clima)', 'previsão do tempo, temperatura por cidade',
        'https://api.openweathermap.org/data/2.5/weather?units=metric&lang=pt_br&q={q}&appid={key}', '',
        {'titulo': '{name}', 'subtitulo': '{main.temp} °C', 'detalhe': '{weather.0.description}, umidade {main.humidity}%', 'capa': 'https://openweathermap.org/img/wn/{weather.0.icon}@2x.png'},
        keySite: 'https://home.openweathermap.org/api_keys'),
    ApiEntry('cep', 'BrasilAPI (CEP)', 'endereço pelo CEP, cadastro com endereço, entrega',
        'https://brasilapi.com.br/api/cep/v2/{q}', '',
        {'titulo': '{street}', 'subtitulo': '{neighborhood}', 'detalhe': '{city} - {state}'}),
    ApiEntry('cnpj', 'BrasilAPI (CNPJ)', 'dados de empresa pelo CNPJ (só números)',
        'https://brasilapi.com.br/api/cnpj/v1/{q}', '',
        {'titulo': '{razao_social}', 'subtitulo': '{descricao_situacao_cadastral}', 'detalhe': '{municipio} - {uf}'}),
    ApiEntry('moedas', 'AwesomeAPI (cotações)', 'painel/dashboard de dólar, euro e bitcoin em reais (lista fixa, sem busca)',
        'https://economia.awesomeapi.com.br/json/last/USD-BRL,EUR-BRL,GBP-BRL,BTC-BRL', '*',
        {'titulo': '{name}', 'subtitulo': r'R$ {bid}', 'detalhe': 'Variação {pctChange}%'},
        note: 'Sem chave há um limite de consultas por internet; se passar, a API avisa.'),
    ApiEntry('wikipedia', 'Wikipédia', 'enciclopédia, estudo, pessoas, lugares, qualquer assunto em português',
        'https://pt.wikipedia.org/w/rest.php/v1/search/page?limit=30&q={q}', 'pages',
        {'titulo': '{title}', 'subtitulo': '{description}', 'detalhe': '{excerpt}', 'capa': 'https:{thumbnail.url}', 'link': 'https://pt.wikipedia.org/wiki/{key}'}),
    ApiEntry('imagens', 'Openverse (imagens livres)', 'galeria, fotos, papéis de parede, casas, decoração',
        'https://api.openverse.org/v1/images/?format=json&page_size=20&page={pag}&q={q}', 'results',
        {'titulo': '{title}', 'subtitulo': '{creator}', 'detalhe': 'Licença {license}', 'capa': '{thumbnail}', 'link': '{foreign_landing_url}'},
        first: '1', next: '+1', note: 'Busca melhor em inglês.'),
    ApiEntry('github', 'GitHub (projetos)', 'repositórios e projetos de código',
        'https://api.github.com/search/repositories?per_page=30&page={pag}&q={q}', 'items',
        {'titulo': '{full_name}', 'subtitulo': '{language}', 'detalhe': '{description}', 'capa': '{owner.avatar_url}', 'link': '{html_url}'},
        first: '1', next: '+1'),
  ];

  static ApiEntry? byId(String id) => catalog.where((e) => e.id == id.trim()).firstOrNull;

  static const fieldNames = ['titulo', 'subtitulo', 'detalhe', 'capa', 'link'];

  /// Regras que vão no pedido do "Criar app com IA".
  static String get forPrompt => '''
APP LIGADO À INTERNET ("apis"):
- Decida pelo pedido: se o app precisa buscar dados de fora (filmes, vídeos, jogos, loja de apps, produtos, músicas, livros,
  receitas, notícias, clima, CEP, cotações, imagens…), ligue uma API em "apis", mesmo que o criador não escreva "API".
  Se o app trabalha só com dados do próprio usuário (lista de tarefas, calculadora, controle da casa, painel com números
  dele), deixe "apis": [] e use dados salvos. Um app pode ter várias APIs, uma por tela ou lista.
- Você NÃO monta os blocos da busca: o Criador cria sozinho o RequestNetwork, o More Block de buscar, os blocos que leem a
  resposta, as mensagens de "Buscando…"/"Nada encontrado"/erro e o toque no item. Não ponha logic no botão de buscar, nem dados de
  exemplo ou bindItem na lista ligada à API. Desenhe só o visual: campo, botão, lista com itemLayout e a Custom View do item.
- Cada item de "apis": screen = tela; api = id da lista abaixo, ou "outra"; input = id do campo de busca; button = id do botão;
  list = id da lista (recycler, list ou grid); first = busca feita ao abrir a tela (ex.: "batman"; "" = nenhuma);
  detail = tela que abre ao tocar no item ("" = abre o link do item);
  fields = [{target: id do widget na Custom View do item (ou na tela detail), value: campo}].
- Campos que toda API da lista entrega: ${fieldNames.join(', ')} ("capa" vai em image). Também pode ser um texto com {caminho.do.json}.
- Tela que depende do item tocado: APIs marcadas "precisa do código" não têm campo de busca. Ligue uma delas na tela detail com
  first = "{codigo}" (o código do item tocado chega sozinho) e input/button "". Exemplos: series -> tela da série com "episodios";
  videos -> tela do vídeo com o player youtube e "comentarios" embaixo. Use isso para o app ficar completo, não só uma lista.
- "videos_playlist" numa tela normal: first = o código que o criador passou no pedido (PL…; para um canal com código UC…, troque o
  começo UC por UU). Se ele não passou, deixe first "" e avise no summary; NUNCA invente um código.
- App de vídeos: tela inicial com "videos_em_alta" ou "videos_playlist" e a busca "videos" em outra tela, porque a busca tem cota pequena.
- O Criador também põe sozinho: carregar mais itens no fim da lista e mostrar a última busca guardada quando falta internet.
  Não faça botão "Carregar mais", paginação nem cache.
- api "outra": só para uma API pública que você conhece bem ou a API do próprio criador. Preencha url com {q} no lugar do termo e
  {key} no lugar da chave, listPath = caminho da lista no JSON ("" = resposta inteira) e fields com {caminho}. Só GET.
  Se a API divide a lista em páginas numeradas (1, 2, 3…), ponha {pag} no lugar do número.
  Em API da lista deixe url e listPath "".
- NUNCA escreva uma chave de API: use {key}. O Criador pede a chave ao criador e mostra onde pegar.
- API "videos" + componente youtube na tela detail: o Criador já toca o vídeo do item tocado. Não ponha blocos de tocar nela.
- No summary diga qual API usou, se precisa de chave e o aviso dela, se houver.
APIs prontas (id | para quê | chave | aviso):
${catalog.map((e) => '${e.id} | ${e.name}: ${e.about} | ${e.needsKey ? 'precisa de chave grátis' : 'sem chave'}${e.needsCode.isEmpty ? '' : ' | precisa do código'}${e.note.isEmpty ? '' : ' | ${e.note}'}').join('\n')}''';

  // ---------------------------------------------------------------------------
  // Blocos personalizados (vão para "Meus blocos" e para o .swb)
  // ---------------------------------------------------------------------------
  static CustomBlock urlBlock() => CustomBlock(
        name: 'apiEndereco',
        spec: 'endereço da API %s buscando %s chave %s',
        type: 's',
        java: '{0}.replace("{q}", android.net.Uri.encode({1})).replace("{key}", android.net.Uri.encode({2}))',
      );

  static CustomBlock readBlock() => CustomBlock(
        name: 'apiLerLista',
        spec: 'ler resposta da API %s lista em %s campos %s para %m.listMap aviso em %m.varStr',
        java: r'''
{
    {3}.clear();
    {4} = "";
    try {
        Object _raiz = new org.json.JSONTokener({0}).nextValue();
        if (_raiz instanceof String) throw new Exception();
        Object _no = _raiz;
        boolean _valores = false;
        for (String _k : {1}.split("[.]")) {
            if (_k.isEmpty()) continue;
            if (_k.equals("*")) { _valores = true; break; }
            if (_no instanceof org.json.JSONObject) _no = ((org.json.JSONObject) _no).opt(_k);
            else if (_no instanceof org.json.JSONArray) _no = ((org.json.JSONArray) _no).opt(Integer.parseInt(_k));
        }
        org.json.JSONArray _itens = new org.json.JSONArray();
        if (_no instanceof org.json.JSONArray) {
            _itens = (org.json.JSONArray) _no;
        } else if (_no instanceof org.json.JSONObject && _valores) {
            java.util.Iterator<String> _chaves = ((org.json.JSONObject) _no).keys();
            while (_chaves.hasNext()) _itens.put(((org.json.JSONObject) _no).opt(_chaves.next()));
        } else if (_no instanceof org.json.JSONObject) {
            _itens.put(_no);
        }
        java.util.regex.Pattern _marca = java.util.regex.Pattern.compile("[{]([^{}]+)[}]");
        for (int _i = 0; _i < _itens.length(); _i++) {
            java.util.HashMap<String, Object> _linha = new java.util.HashMap<String, Object>();
            boolean _tem = false;
            for (String _campo : {2}.split("[|]")) {
                int _igual = _campo.indexOf("=");
                if (_igual < 1) continue;
                java.util.regex.Matcher _m = _marca.matcher(_campo.substring(_igual + 1));
                StringBuffer _texto = new StringBuffer();
                boolean _falta = false;
                while (_m.find()) {
                    Object _v = _itens.opt(_i);
                    for (String _p : _m.group(1).split("[.]")) {
                        if (_v instanceof org.json.JSONObject) _v = ((org.json.JSONObject) _v).opt(_p);
                        else if (_v instanceof org.json.JSONArray) _v = ((org.json.JSONArray) _v).opt(Integer.parseInt(_p));
                        else _v = null;
                    }
                    String _s = _v == null || _v == org.json.JSONObject.NULL ? "" : String.valueOf(_v);
                    if (_s.isEmpty()) _falta = true;
                    else _tem = true;
                    if (!_s.startsWith("http") && (_s.contains("</") || _s.contains("<br") || _s.matches("(?s).*&#?[A-Za-z0-9]+;.*"))) _s = android.text.Html.fromHtml(_s).toString().trim();
                    _m.appendReplacement(_texto, java.util.regex.Matcher.quoteReplacement(_s));
                }
                _m.appendTail(_texto);
                _linha.put(_campo.substring(0, _igual), _falta ? "" : _texto.toString());
            }
            if (_tem) {3}.add(_linha);
        }
        if ({3}.isEmpty()) {
            {4} = "Nada encontrado.";
            if (_raiz instanceof org.json.JSONObject) {
                for (String _k : new String[] {"message", "status_message", "detail", "error", "errors"}) {
                    Object _e = ((org.json.JSONObject) _raiz).opt(_k);
                    if (_e instanceof org.json.JSONObject) _e = ((org.json.JSONObject) _e).opt("message");
                    if (_e instanceof org.json.JSONArray) _e = ((org.json.JSONArray) _e).opt(0);
                    if (_e instanceof String && !((String) _e).isEmpty()) { {4} = "A API respondeu: " + _e; break; }
                }
            }
        }
    } catch (Exception _erroApi) {
        {4} = "A resposta da API não veio como esperado.";
    }
}'''
            .trim(),
      );

  static const _nothing = 'Nada encontrado.';

  /// Junta a página que chegou na lista da tela e descobre a próxima ("" = acabou).
  static CustomBlock pageBlock() => CustomBlock(
        name: 'apiJuntarPagina',
        spec: 'juntar página %m.listMap em %m.listMap próxima em %m.varStr regra %s resposta %s página %s primeira %s aviso em %m.varStr',
        java: r'''
{
    boolean _primeira = {5}.equals({6});
    if (_primeira) {1}.clear();
    {1}.addAll({0});
    String _proxima = "";
    if (!{0}.isEmpty()) {
        try {
            if ({3}.startsWith("+")) {
                _proxima = String.valueOf(Integer.parseInt({5}) + Integer.parseInt({3}.substring(1)));
            } else {
                Object _no = new org.json.JSONObject({4});
                for (String _k : {3}.split("[.]")) _no = _no instanceof org.json.JSONObject ? ((org.json.JSONObject) _no).opt(_k) : null;
                if (_no != null && _no != org.json.JSONObject.NULL) _proxima = String.valueOf(_no);
            }
        } catch (Exception _erroPagina) {
            _proxima = "";
        }
    } else if (!_primeira && {7}.equals("'''
            .trim() +
            _nothing +
            r'''")) {
        {7} = "";
    }
    {2} = _proxima;
}''',
      );

  /// Guarda a resposta no celular (até 20 buscas) para mostrar quando faltar internet.
  static CustomBlock saveBlock() => CustomBlock(
        name: 'apiGuardarBusca',
        spec: 'guardar resposta da API %s da busca %s',
        java: r'''
{
    String _guardar = {0};
    if (_guardar.length() < 300000) {
        SharedPreferences _guardadas = getSharedPreferences("api_guardadas", 0);
        SharedPreferences.Editor _editor = _guardadas.edit();
        if (_guardadas.getAll().size() >= 20 && !_guardadas.contains({1})) _editor.clear();
        _editor.putString({1}, System.currentTimeMillis() + "\n" + _guardar).apply();
    }
}'''
            .trim(),
      );

  /// Lê o que [saveBlock] guardou; depois de 7 dias não vale mais.
  static CustomBlock loadBlock() => CustomBlock(
        name: 'apiLerGuardada',
        spec: 'ler a busca guardada %s em %m.varStr',
        java: r'''
{
    {1} = "";
    String _guardada = getSharedPreferences("api_guardadas", 0).getString({0}, "");
    int _fim = _guardada.indexOf("\n");
    if (_fim > 0 && System.currentTimeMillis() - Long.parseLong(_guardada.substring(0, _fim)) < 7L * 24 * 60 * 60 * 1000) {
        {1} = _guardada.substring(_fim + 1);
    }
}'''
            .trim(),
      );

  // ---------------------------------------------------------------------------
  // Montagem
  // ---------------------------------------------------------------------------
  static const _dataOps = {
    CompType.list: 'listSetCustomViewData',
    CompType.grid: 'gridSetCustomViewData',
    CompType.recycler: 'recyclerSetCustomViewData',
  };
  static const _pics = {CompType.image, CompType.circleImage};
  static const _texts = {CompType.text, CompType.button, CompType.materialButton};
  static const _inputs = {CompType.input, CompType.autoComplete, CompType.multiAutoComplete, CompType.textInput};

  static AppAction _do(String op, List<Object?> params, {List<AppAction> then = const [], List<AppAction> other = const []}) {
    final b = Block(op: op, params: params);
    b.sub1.addAll(then);
    b.sub2.addAll(other);
    return AppAction.ofBlock(b);
  }

  static Block _val(String op, List<Object?> params) => Block(op: op, params: params);
  static Block _var(String name) => Block(op: 'getVar', spec: name, type: 's');
  static Block _arg(String name, String type) => Block(op: 'getArg', spec: name, type: type);

  static String _id(String v) => v.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');

  /// Nome livre na tela (ids, variáveis e More Blocks viram campos/métodos da mesma classe).
  static String _free(AppProject p, AppScreen s, String base) {
    final used = {
      for (final c in s.all) c.id,
      for (final v in s.vars) v.name,
      for (final f in s.funcs) f.name,
      for (final v in p.customViews) ...v.all.map((c) => c.id),
    };
    var n = base, i = 2;
    while (used.contains(n)) {
      n = '$base${i++}';
    }
    return n;
  }

  /// Lista de componentes (da tela ou de um layout) onde [c] está.
  static List<AppComponent>? _siblings(List<AppComponent> l, AppComponent c) {
    if (l.contains(c)) return l;
    for (final x in l) {
      final r = _siblings(x.children, c);
      if (r != null) return r;
    }
    return null;
  }

  /// Chave escrita no endereço vira {key} (a IA não deve escrever, mas às vezes inventa uma).
  static String _hideUrlKey(String url) => url.replaceAllMapped(
      RegExp(r'([?&](?:api_?key|key|token|access_token|appid|apikey)=)([^&{]+)', caseSensitive: false), (m) => '${m[1]}{key}');

  /// Liga ao projeto as APIs que a IA pediu ("apis" da resposta). [known]: o projeto antes do pedido, no Assistente.
  static void connect(AppProject p, Object? raw, List<String> notes, {AppProject? known}) {
    final seen = <String>{}; // projeto em partes: duas respostas podem pedir a mesma busca
    final all = (raw as List? ?? const []).whereType<Map>().toList();
    // as que dependem do item tocado vão por último: a tela delas já existe e já recebe os dados
    bool late(Map m) => byId('${m['api'] ?? ''}')?.needsCode.isNotEmpty ?? false;
    for (final m in [...all.where((m) => !late(m)), ...all.where(late)]) {
      if (known != null && !seen.add(jsonEncode(m))) continue;
      final api = byId('${m['api'] ?? ''}') ?? _custom(m, notes);
      if (api != null) _connect(p, api, m, notes, known);
    }
  }

  static ApiEntry? _custom(Map m, List<String> notes) {
    final url = _hideUrlKey('${m['url'] ?? ''}'.trim());
    final uri = Uri.tryParse(url.replaceAll(RegExp(r'[{}]'), ''));
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      notes.add('API "${m['api'] ?? ''}" ignorada: a IA não deu um endereço válido.');
      return null;
    }
    if (uri.scheme == 'http') notes.add('API ${uri.host}: o endereço é http; o Android só deixa abrir com android:usesCleartextTraffic="true" no manifesto.');
    final fields = <String, String>{};
    for (final f in (m['fields'] as List? ?? const []).whereType<Map>()) {
      final v = '${f['value'] ?? ''}'.replaceAll('|', ' ').trim();
      if (v.contains('{')) fields[_id('${f['target'] ?? ''}')] = v;
    }
    if (fields.isEmpty) {
      notes.add('API ${uri.host} ignorada: a IA não disse quais campos mostrar.');
      return null;
    }
    // identificador curto a partir do site (api.exemplo.com -> exemplo)
    final parts = uri.host.split('.').where((x) => !const {'www', 'api'}.contains(x)).toList();
    var id = _id(parts.isEmpty ? 'api' : parts.first);
    if (!RegExp(r'^[a-z]').hasMatch(id)) id = 'api_$id';
    return ApiEntry(id, uri.host, '', url, '${m['listPath'] ?? ''}'.trim(), fields, first: '1', next: url.contains('{pag}') ? '+1' : '');
  }

  static void _connect(AppProject p, ApiEntry api, Map m, List<String> notes, AppProject? known) {
    final wantedScreen = p.screen(AiAppBuilder.screenNameOf('${m['screen'] ?? ''}'));
    // "{codigo}": a busca usa o que a tela anterior mandou do item tocado
    final fromItem = RegExp(r'^\{(\w+)\}$').firstMatch('${m['first'] ?? ''}'.trim())?.group(1);
    if (fromItem != null && wantedScreen == null) {
      notes.add('API ${api.name} ignorada: a tela "${m['screen'] ?? ''}" não existe.');
      return;
    }
    final s = wantedScreen ?? p.screen('main') ?? p.screens.first;
    if (fromItem != null && !_sends(p, fromItem)) {
      notes.add('${s.name}: nenhuma tela manda "$fromItem" para a API ${api.name}. Ligue essa tela no toque de uma lista com API.');
    }

    // projeto que já existe: a mesma busca não entra duas vezes na mesma lista
    final had = known?.screen(s.name)?.vars.where((v) => v.kind == VarKind.requestNetwork && RegExp('^api_${api.id}\\d*\$').hasMatch(v.name)) ?? const <ScreenVar>[];
    final target = _id('${m['list'] ?? ''}');
    if (had.any((v) => target.isEmpty || jsonEncode(v.toJson()).contains('"$target"'))) {
      notes.add('${s.name}: a busca na API ${api.name} já estava ligada; ficou como estava.');
      return;
    }

    // lista: a que a IA indicou ou uma nova no fim da tela
    var list = s.all.where((c) => c.id == _id('${m['list'] ?? ''}') && !c.isIncluded && _dataOps.containsKey(c.type)).firstOrNull;
    if (list == null) {
      list = AppComponent(id: _free(p, s, 'lista_${api.id}'), type: CompType.recycler, width: 'match');
      s.components.add(list);
    }
    final data = _dataOps[list.type]!;
    // a API manda nesta lista: dados de exemplo que a IA ligou nela saem
    s.onOpen.removeWhere((a) => a.block?.op == data && '${a.block!.params.firstOrNull}' == list!.id);
    list.items = '';

    // campos extras que a IA pediu com caminho próprio ("{caminho}")
    final fields = {...api.fields};
    final wanted = <String, String>{}; // widget -> campo
    for (final f in (m['fields'] as List? ?? const []).whereType<Map>()) {
      final target = _id('${f['target'] ?? ''}');
      final v = '${f['value'] ?? ''}'.trim();
      if (target.isEmpty) continue;
      if (fields.containsKey(v)) {
        wanted[target] = v;
      } else if (v.contains('{')) {
        fields[target] = v.replaceAll('|', ' ');
        wanted[target] = target;
      }
    }

    // Custom View do item
    var item = list.itemLayout.isEmpty ? null : p.customView(list.itemLayout);
    if (item == null || !item.all.any((c) => _texts.contains(c.type) || _pics.contains(c.type))) {
      item = _itemView(p, api, fields);
      list.itemLayout = item.name;
    }
    p.link();

    // campo e botão de busca
    AppComponent? input, button;
    if (api.searches && fromItem == null) {
      input = s.all.where((c) => c.id == _id('${m['input'] ?? ''}') && _inputs.contains(c.type)).firstOrNull;
      button = s.all.where((c) => c.id == _id('${m['button'] ?? ''}') && !c.isIncluded && c != input).firstOrNull;
      final at = _siblings(s.components, list) ?? s.components;
      if (input == null) {
        input = AppComponent(id: _free(p, s, 'busca_${api.id}'), type: CompType.input, hint: 'Buscar…', width: 'match');
        at.insert(at.indexOf(list).clamp(0, at.length), input);
      }
      if (button == null) {
        button = AppComponent(id: _free(p, s, 'btn_buscar_${api.id}'), type: CompType.button, text: 'Buscar', color: 0xFFFFFFFF, width: 'match');
        final near = _siblings(s.components, input) ?? s.components;
        near.insert(near.indexOf(input) + 1, button);
      }
    }
    final around = _siblings(s.components, list) ?? s.components;
    final state = AppComponent(id: _free(p, s, 'aviso_${api.id}'), type: CompType.text, text: '', textSize: 14, align: 'center', color: 0xFF757575, width: 'match');
    around.insert(around.indexOf(list), state);

    // blocos personalizados
    for (final c in [urlBlock(), readBlock(), saveBlock(), loadBlock(), if (api.paged) pageBlock()]) {
      p.customBlocks.removeWhere((x) => x.name == c.name);
      p.customBlocks.add(c);
    }

    // componentes e variáveis
    String add(VarKind k, String base) {
      final n = _free(p, s, base);
      s.vars.add(ScreenVar(kind: k, name: n));
      return n;
    }

    final net = add(VarKind.requestNetwork, 'api_${api.id}');
    final rows = add(VarKind.listMap, 'resultados_${api.id}');
    final msg = add(VarKind.string, 'texto_${api.id}');
    final last = add(VarKind.string, 'termo_${api.id}');
    final key = api.needsKey ? add(VarKind.string, '$keyPrefix${api.keyId.isEmpty ? api.id : api.keyId}') : null;
    final saved = add(VarKind.string, 'guardada_${api.id}');
    // páginas: a que chegou agora, o código da próxima ("" = não tem) e o da que foi pedida
    final page = api.paged ? add(VarKind.listMap, 'pagina_${api.id}') : rows;
    final next = api.paged ? add(VarKind.string, 'proxima_${api.id}') : '';
    final asked = api.paged ? add(VarKind.string, 'pedida_${api.id}') : '';

    // More Block "buscar"
    final fn = _free(p, s, 'buscar_${api.id}');
    AppAction say(Object text) => _do('setText', [state.id, text]);
    AppAction show(bool on) => _do('setVisible', [state.id, on ? 'VISIBLE' : 'GONE']);
    // cada pedido leva a busca e a página: resposta atrasada de outra busca não entra na lista
    Block tag() => !api.paged ? _var(last) : _val('stringJoin', [_val('stringJoin', [_var(last), '#']), _var(asked)]);
    Block saveAs() => _val('stringJoin', ['${api.id}:', _var(last)]);
    AppAction ask() => _do('requestnetworkStartRequestNetwork', [
          net,
          'GET',
          _val('apiEndereco', [api.paged ? _val('stringReplace', [api.url, '{pag}', _var(asked)]) : api.url, _var(last), key == null ? '' : _var(key)]),
          tag(),
        ]);
    final search = [
      _do('setVarString', [last, _arg('termo', 's')]),
      if (api.paged) ...[
        _do('setVarString', [asked, api.first]),
        _do('setVarString', [next, '']),
      ],
      say(api.searches ? 'Buscando…' : 'Carregando…'),
      ask(),
    ];
    var start = search;
    if (key != null) {
      start = [
        _do('ifElse', [_val('stringEquals', [_var(key), ''])],
            then: [say('Falta a chave da API ${api.name}. Coloque no bloco "definir $key" ao abrir a tela.')], other: start),
      ];
    }
    if (api.needsCode.isNotEmpty || fromItem != null) {
      final what = api.needsCode.isEmpty ? 'o termo da busca' : api.needsCode;
      start = [
        _do('ifElse', [_val('stringEquals', [_arg('termo', 's'), ''])],
            then: [say(fromItem == null ? 'Falta $what. Coloque no bloco "$fn" ao abrir a tela.' : 'Falta $what: abra esta tela tocando num item da lista.')], other: start),
      ];
    }
    s.funcs.add(ScreenFunc(name: fn, spec: '$fn %s.termo', actions: [show(true), ...start]));
    AppAction call(Object term) => AppAction.ofBlock(Block(op: 'definedFunc', spec: '$fn %s.termo', type: ' ', params: [term]));

    // carregar mais: lista que rola sozinha pede ao chegar no fim; dentro de uma tela que rola ela já mostra tudo, então vai um botão
    AppAction? callMore;
    AppComponent? moreButton;
    if (api.paged) {
      final more = _free(p, s, 'mais_${api.id}');
      s.funcs.add(ScreenFunc(name: more, spec: more, actions: [
        _do('if', [_val('not', [_val('stringEquals', [_var(next), ''])])], then: [
          _do('setVarString', [asked, _var(next)]),
          _do('setVarString', [next, '']),
          ask(),
        ]),
      ]));
      callMore = AppAction.ofBlock(Block(op: 'definedFunc', spec: more, type: ' ', params: []));
      if (_scrolls(s, list)) {
        moreButton = AppComponent(id: _free(p, s, 'btn_mais_${api.id}'), type: CompType.button, text: 'Carregar mais', color: 0xFFFFFFFF, width: 'match');
        around.insert(around.indexOf(list) + 1, moreButton);
        moreButton.events[EventType.click] = [_do('setVisible', [moreButton.id, 'GONE']), callMore];
        s.funcs.firstWhere((f) => f.name == fn).actions.insert(0, _do('setVisible', [moreButton.id, 'GONE']));
        s.onOpen.add(_do('setVisible', [moreButton.id, 'GONE']));
      }
    }
    final refresh = switch (list.type) {
      CompType.recycler => _do('recyclerRefresh', [list.id]),
      CompType.list => _do('listRefresh', [list.id]),
      _ => _do('addSourceDirectly', ['((BaseAdapter) ${list.id}.getAdapter()).notifyDataSetChanged();']),
    };
    final showMore = [
      if (moreButton != null)
        _do('if', [_val('not', [_val('stringEquals', [_var(next), ''])])], then: [_do('setVisible', [moreButton.id, 'VISIBLE'])]),
    ];

    // resposta: só a da última busca vale (uma busca antiga pode chegar depois)
    final paths = fields.entries.map((e) => '${e.key}=${e.value}').join('|');
    AppAction read(Object from) => _do('apiLerLista', [from, api.list, paths, page, msg]);
    AppAction draw() => _do(data, [list!.id, rows]);
    Block isFirst() => _val('stringEquals', [_var(asked), api.first]);
    final save = _do('if', [_val('stringEquals', [_var(msg), ''])], then: [_do('apiGuardarBusca', [_arg('response', 's'), saveAs()])]);
    final offline = [
      _do('apiLerGuardada', [saveAs(), saved]),
      _do('ifElse', [_val('stringEquals', [_var(saved), ''])], then: [
        say('Não deu para buscar. Confira a internet e tente de novo.'),
      ], other: [
        read(_var(saved)),
        if (api.paged) ...[
          _do('apiJuntarPagina', [page, rows, next, api.next, _var(saved), _var(asked), api.first, msg]),
          _do('setVarString', [next, '']),
        ],
        say('Sem internet. Esta é a última busca guardada.'),
        draw(),
      ]),
      show(true),
    ];
    s.vars.firstWhere((v) => v.name == net).events
      ..['onResponse'] = [
        _do('if', [_val('stringEquals', [_arg('tag', 's'), tag()])], then: [
          read(_arg('response', 's')),
          if (api.paged) ...[
            _do('if', [isFirst()], then: [save]),
            _do('apiJuntarPagina', [page, rows, next, api.next, _arg('response', 's'), _var(asked), api.first, msg]),
          ] else
            save,
          say(_var(msg)),
          _do('ifElse', [_val('stringEquals', [_var(msg), ''])], then: [show(false)], other: [show(true)]),
          if (api.paged) _do('ifElse', [isFirst()], then: [draw()], other: [refresh]) else draw(),
          ...showMore,
        ]),
      ]
      ..['onErrorResponse'] = [
        _do('if', [_val('stringEquals', [_arg('tag', 's'), tag()])], then: [
          if (api.paged)
            _do('ifElse', [isFirst()], then: offline, other: [
              // a página volta a ficar pendente: dá para tentar de novo
              _do('setVarString', [next, _var(asked)]),
              _do('doToast', ['Não deu para carregar mais. Confira a internet.']),
              ...showMore,
            ])
          else
            ...offline,
        ]),
      ];

    // botão buscar
    if (input != null && button != null) {
      final typed = _val('trim', [_val('getText', [input.id])]);
      button.events[EventType.click] = [
        _do('ifElse', [_val('stringEquals', [typed, ''])], then: [
          _do('doToast', ['Digite o que quer buscar.']),
        ], other: [
          _do('hideKeyboard', []),
          call(typed.copy()),
        ]),
      ];
    }

    // cada item: textos, capa e toque
    final pos = _arg('position', 'd');
    Block cell(String f) => _val('getAtListMap', [pos.copy(), f, rows]);
    final bind = _fill(item, wanted, fields, cell);
    if (bind.isEmpty) notes.add('${s.name}: a Custom View ${item.name} não tem onde mostrar os dados da API.');
    final tap = <AppAction>[];
    var detailName = AiAppBuilder.screenNameOf('${m['detail'] ?? ''}');
    if (detailName == s.name) detailName = '';
    if (detailName.isNotEmpty || fields.containsKey('link')) {
      final it = s.vars.where((v) => v.kind == VarKind.intent).firstOrNull?.name ?? add(VarKind.intent, 'intent');
      if (detailName.isNotEmpty) {
        final d = p.screen(detailName) ?? _detailScreen(p, detailName, fields);
        connectDetail(p, d, wanted, fields);
        tap.addAll([
          for (final f in fields.keys) _do('intentPutExtra', [it, f, cell(f)]),
          _do('intentSetScreen', [it, d.name]),
          _do('startActivity', [it]),
        ]);
      } else {
        // variável própria: o Intent que abre telas não pode ficar com a ação "ver link"
        tap.add(_openLink(add(VarKind.intent, 'abrir_link'), () => cell('link')));
      }
      final root = item.components.first;
      bind.add(_do('viewOnClick', [root.id], then: tap));
    }
    if (callMore != null && moreButton == null) {
      final atEnd = _val('=', [_arg('position', 'd'), _val('-', [_val('lengthList', [rows]), '1'])]);
      bind.add(_do('if', [atEnd], then: [callMore]));
    }
    list.events[EventType.bindItem] = bind;

    // ao abrir a tela
    if (key != null) s.onOpen.insert(0, _do('setVarString', [key, '']));
    final laid = s.onOpen.any((a) => (a.block?.op.startsWith('recyclerSetLayoutManager') ?? false) && '${a.block!.params.first}' == list!.id);
    if (list.type == CompType.recycler && !laid) s.onOpen.add(_do('recyclerSetLayoutManager', [list.id]));
    s.onOpen.add(show(false));
    final first = '${m['first'] ?? ''}'.trim();
    if (fromItem != null) {
      s.onOpen.add(call(_val('intentGetString', [fromItem])));
    } else if (api.needsCode.isNotEmpty) {
      s.onOpen.add(call(first));
    } else if (!api.searches) {
      s.onOpen.add(call('todos'));
    } else if (first.isNotEmpty) {
      s.onOpen.add(call(first));
    }

    notes.add('${s.name}: ligado à API ${api.name}${key == null ? ' (sem chave)' : ' (precisa de uma chave grátis)'}.${api.note.isEmpty ? '' : ' ${api.note}'}');
  }

  /// Alguma tela já manda [field] ao abrir outra?
  static bool _sends(AppProject p, String field) => p.screens.any((s) => jsonEncode(s.toJson()).contains(RegExp('"intentPutExtra".{0,120}"${RegExp.escape(field)}"')));

  /// A lista está dentro de algo que rola (a tela toda ou um ScrollView)?
  static bool _scrolls(AppScreen s, AppComponent list) {
    if (CodeGen.rootScrolls(s)) return true;
    bool inside(List<AppComponent> l, bool scroll) => l.any((c) => c == list ? scroll : inside(c.children, scroll || c.type == CompType.scrollV));
    return inside(s.components, false);
  }

  static AppAction _openLink(String intent, Block Function() link) => _do('ifElse', [_val('stringEquals', [link(), ''])], then: [
        _do('doToast', ['Este item não tem link.']),
      ], other: [
        _do('intentSetAction', [intent, 'ACTION_VIEW']),
        _do('intentSetData', [intent, link()]),
        _do('startActivity', [intent]),
      ]);

  static final _aboutId = RegExp(r'desc|sinopse|sobre|resumo|detalhe|about');
  static final _linkButton = RegExp(r'\b(instalar|install|baixar|download|abrir|open|assistir|watch|ouvir|play|comprar|buy|site|link|saiba mais|ver (no|na|mais))\b');

  /// Tela de detalhe: mostra os campos que a lista mandou e liga o botão principal ("Instalar", "Assistir"…) ao link do item.
  @visibleForTesting
  static void connectDetail(AppProject p, AppScreen d, Map<String, String> wanted, Map<String, String> fields) {
    final here = {
      for (final e in wanted.entries)
        // na lista cabe só o subtítulo; aqui o texto de descrição mostra a descrição inteira
        e.key: e.value == 'subtitulo' && fields.containsKey('detalhe') && _aboutId.hasMatch(e.key) ? 'detalhe' : e.value,
    };
    d.onOpen.addAll(_fill(d, here, fields, (f) => _val('intentGetString', [f])));
    if (!fields.containsKey('link')) return;
    // player do YouTube: toca o vídeo do item tocado (o link traz o id)
    final yt = '${fields['link']}'.contains('youtu') ? d.all.where((c) => c.type == CompType.youtube && !c.isIncluded).firstOrNull : null;
    if (yt != null) {
      yt.text = '';
      d.onOpen
        ..removeWhere((a) => AiWiring.playOps.contains(a.block?.op) && '${a.block!.params.firstOrNull}' == yt.id)
        ..add(_do('YTPVSetListenerAutoplay', [yt.id, _val('intentGetString', ['link'])]));
    }
    for (final c in d.all.where((c) => !c.isIncluded && const {CompType.button, CompType.materialButton}.contains(c.type))) {
      final now = c.events[EventType.click] ?? const <AppAction>[];
      // só se a IA deixou vazio ou com uma mensagem de faz de conta ("Instalando…")
      if (!now.every((a) => a.type == ActionType.toast || a.block?.op == 'doToast')) continue;
      if (!_linkButton.hasMatch('${c.text} ${c.id.replaceAll('_', ' ')}'.toLowerCase())) continue;
      final web = _free(p, d, 'abrir_link');
      d.vars.add(ScreenVar(kind: VarKind.intent, name: web));
      c.events[EventType.click] = [_openLink(web, () => _val('intentGetString', ['link']))];
      return;
    }
  }

  /// Blocos que põem os campos nos widgets de [v]: primeiro o que a IA indicou, depois pelo nome do id
  /// e, se não achar nenhum, pela ordem (título, subtítulo, detalhe).
  static List<AppAction> _fill(AppScreen v, Map<String, String> wanted, Map<String, String> fields, Block Function(String f) from) {
    final out = <AppAction>[];
    final done = <String>{}, used = <String>{};
    void put(AppComponent c, String f) {
      if (!done.add(c.id)) return;
      used.add(f);
      out.add(_do(_pics.contains(c.type) ? 'setImageUrl' : 'setText', [c.id, from(f)]));
    }

    final comps = v.all.where((c) => !c.isIncluded && (_pics.contains(c.type) || c.type == CompType.text)).toList();
    bool fits(AppComponent c, String f) => _pics.contains(c.type) == (f == 'capa');
    for (final c in comps) {
      final f = wanted[c.id];
      if (f != null && (fits(c, f) || !api0.contains(f))) put(c, f);
    }
    const alike = {
      'titulo': ['titulo', 'nome', 'title'],
      'subtitulo': ['subtitulo', 'preco', 'autor', 'artista', 'canal', 'nota', 'ano', 'valor'],
      'detalhe': ['detalhe', 'descricao', 'sinopse', 'resumo', 'texto'],
      'capa': ['capa', 'foto', 'imagem', 'poster', 'icone'],
    };
    for (final e in alike.entries) {
      if (!fields.containsKey(e.key) || used.contains(e.key)) continue;
      final c = comps.where((c) => !done.contains(c.id) && fits(c, e.key) && e.value.any((w) => c.id == w || c.id.startsWith('${w}_') || c.id.endsWith('_$w'))).firstOrNull;
      if (c != null) put(c, e.key);
    }
    // a capa não achou a imagem pelo nome (ex.: "app_icon"): vai na primeira que está vazia
    if (fields.containsKey('capa') && !used.contains('capa')) {
      final c = comps.where((c) => _pics.contains(c.type) && !done.contains(c.id) && c.text.isEmpty).firstOrNull;
      if (c != null) put(c, 'capa');
    }
    if (out.where((a) => a.block!.op == 'setText').isEmpty) {
      for (final f in alike.keys.where(fields.containsKey)) {
        final c = comps.where((c) => !done.contains(c.id) && fits(c, f)).firstOrNull;
        if (c != null) put(c, f);
      }
    }
    return out;
  }

  /// Campos padrão das APIs da lista.
  static const api0 = {'titulo', 'subtitulo', 'detalhe', 'capa', 'link', 'codigo'};

  static String _freeLayout(AppProject p, String base) {
    var n = base, i = 2;
    while (p.screen(n) != null || p.customView(n) != null) {
      n = '$base${i++}';
    }
    return n;
  }

  /// Item padrão: cartão com capa à esquerda e três textos.
  static AppScreen _itemView(AppProject p, ApiEntry api, Map<String, String> fields) {
    final own = fields.keys.where((k) => !api0.contains(k));
    final v = AppScreen(name: _freeLayout(p, 'item_${api.id}'), title: api.name);
    String id(String base) => '${base}_${api.id}';
    v.components.add(AppComponent(id: id('cartao'), type: CompType.card, width: 'match', padding: 8, children: [
      AppComponent(id: id('linha'), type: CompType.linearH, width: 'match', children: [
        if (fields.containsKey('capa')) AppComponent(id: id('capa'), type: CompType.image, height: 96, width: '72'),
        AppComponent(id: id('textos'), type: CompType.linearV, weight: 1, children: [
          if (fields.containsKey('titulo')) AppComponent(id: id('titulo'), type: CompType.text, bold: true),
          if (fields.containsKey('subtitulo')) AppComponent(id: id('subtitulo'), type: CompType.text, textSize: 13, color: 0xFF757575),
          if (fields.containsKey('detalhe')) AppComponent(id: id('detalhe'), type: CompType.text, textSize: 13, lines: 3),
          if (!fields.containsKey('titulo'))
            for (final k in own) AppComponent(id: k, type: CompType.text, textSize: 14),
        ]),
      ]),
    ]));
    p.customViews.add(v);
    return v;
  }

  /// Tela de detalhe que a IA citou e não desenhou.
  static AppScreen _detailScreen(AppProject p, String name, Map<String, String> fields) {
    final s = AppScreen(name: name, title: 'Detalhes')..rootScroll = true;
    s.components.addAll([
      if (fields.containsKey('capa')) AppComponent(id: 'capa', type: CompType.image, height: 260, width: 'match'),
      if (fields.containsKey('titulo')) AppComponent(id: 'titulo', type: CompType.text, textSize: 22, bold: true),
      if (fields.containsKey('subtitulo')) AppComponent(id: 'subtitulo', type: CompType.text, textSize: 15, color: 0xFF757575),
      if (fields.containsKey('detalhe')) AppComponent(id: 'detalhe', type: CompType.text, textSize: 15),
      for (final k in fields.keys.where((k) => !api0.contains(k))) AppComponent(id: k, type: CompType.text, textSize: 15),
    ]);
    p.screens.add(s);
    p.link();
    return s;
  }

  // ---------------------------------------------------------------------------
  // Chaves
  // ---------------------------------------------------------------------------
  static const keyPrefix = 'chave_api_';

  /// Chaves de API que o app usa (o criador preenche; ficam só no projeto dele).
  static List<ApiKeySlot> keysOf(AppProject p) {
    final by = <String, List<Block>>{};
    for (final s in p.screens) {
      for (final a in s.onOpen) {
        final b = a.block;
        if (b != null && b.op == 'setVarString' && b.params.length > 1 && '${b.params[0]}'.startsWith(keyPrefix) && b.params[1] is String) {
          by.putIfAbsent('${b.params[0]}'.substring(keyPrefix.length).replaceFirst(RegExp(r'\d+$'), ''), () => []).add(b);
        }
      }
    }
    return [for (final e in by.entries) ApiKeySlot(byId(e.key)?.name ?? e.key, byId(e.key)?.keySite ?? '', e.value)];
  }

  static final _keyValue = RegExp('($keyPrefix\\w+(?:\\\\*"\\s*,\\s*\\\\*"|\\s*=\\s*\\\\*"))([^"\\\\]{4,})');

  /// Troca as chaves de API do projeto por marcas antes de o texto ir para a IA. Devolve o texto e marca -> chave.
  static (String, Map<String, String>) hideKeys(String text) {
    final marks = <String, String>{};
    for (final m in _keyValue.allMatches(text)) {
      final v = m.group(2)!;
      if (!marks.containsValue(v)) marks['CHAVE_OCULTA_${marks.length + 1}'] = v;
    }
    var out = text;
    marks.forEach((k, v) => out = out.replaceAll(v, k));
    return (out, marks);
  }

  /// Devolve as chaves ao lugar na resposta da IA.
  static Object? restoreKeys(Object? v, Map<String, String> marks) {
    if (marks.isEmpty) return v;
    if (v is String) {
      var t = v;
      // da maior para a menor: CHAVE_OCULTA_1 não pode pegar o começo de CHAVE_OCULTA_10
      for (final k in marks.keys.toList().reversed) {
        t = t.replaceAll(k, marks[k]!);
      }
      return t;
    }
    if (v is List) return [for (final x in v) restoreKeys(x, marks)];
    if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': restoreKeys(e.value, marks)};
    return v;
  }
}
