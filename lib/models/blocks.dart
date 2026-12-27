import 'app_project.dart';
import 'sketchware_pro_blocks.dart';

/// Blocos visuais (estilo "peças de encaixar"). Os nomes de operação (op) seguem os do
/// formato .swb para que projetos importados sejam reconhecidos; textos e código Java são
/// deste app.
///
/// Tipos: ' ' comando, 'c' com 1 encaixe, 'e' com 2 encaixes (então/senão), 'f' finaliza,
///        's' texto, 'd' número, 'b' verdadeiro/falso.
/// Parâmetros no spec: %s texto, %d número, %b condição, %s.inputOnly código cru,
///        `%m.tipo` escolha (componente, variável, tela, cor...).
class BlockDef {
  const BlockDef(this.category, this.op, this.spec, this.type, this.java);
  final String category;
  final String op;
  final String spec;
  final String type;
  final String java;

  bool get isReporter => type == 's' || type == 'd' || type == 'b';
  bool get hasSub1 => type == 'c' || type == 'e';
  bool get hasSub2 => type == 'e';

  /// Tokens de parâmetro na ordem.
  List<String> get params => specToken.allMatches(spec).map((m) => m.group(0)!.substring(1)).toList();

  static final specToken = RegExp(r'%(?:s\.[A-Za-z]+|m\.[A-Za-z0-9_]+|[sdb])');
}

// As duas marcas guardam na própria peça a animação e o lugar certo dela: tocar de novo no meio do
// caminho recomeça sem deixar a peça torta.
const _animarJava = '''{
    final View _av = {0};
    final float[] _ae = {1};
    final float _ad = _av.getResources().getDisplayMetrics().density;
    final Object _ao = _av.getTag(0x7E0A0001);
    // o encolher ao tocar do botão mexe na mesma escala: volta ao normal, sai durante o efeito e é devolvido no fim
    _av.setPressed(false);
    _av.jumpDrawablesToCurrentState();
    float[] _ap = new float[] {_av.getAlpha(), _av.getTranslationX(), _av.getTranslationY(), _av.getScaleX(), _av.getScaleY(), _av.getRotation()};
    if (_ao instanceof android.animation.AnimatorSet && ((android.animation.AnimatorSet) _ao).isStarted()) {
        ((android.animation.AnimatorSet) _ao).cancel();
        _ap = (float[]) _av.getTag(0x7E0A0002);
    }
    _av.setTag(0x7E0A0002, _ap);
    final android.animation.StateListAnimator _sla = _av.getStateListAnimator();
    _av.setStateListAnimator(null);
    android.animation.ObjectAnimator _a1 = android.animation.ObjectAnimator.ofPropertyValuesHolder(_av,
        android.animation.PropertyValuesHolder.ofFloat("translationX", _ap[1] + _ae[0] * _ad, _ap[1]),
        android.animation.PropertyValuesHolder.ofFloat("translationY", _ap[2] + _ae[1] * _ad, _ap[2]),
        android.animation.PropertyValuesHolder.ofFloat("scaleX", _ap[3] * _ae[2], _ap[3]),
        android.animation.PropertyValuesHolder.ofFloat("scaleY", _ap[4] * _ae[2], _ap[4]),
        android.animation.PropertyValuesHolder.ofFloat("rotation", _ap[5] + _ae[3], _ap[5]));
    android.animation.ObjectAnimator _a2 = android.animation.ObjectAnimator.ofFloat(_av, "alpha", _ap[0] * _ae[4], _ap[0]);
    _a1.setInterpolator({4});
    if ({5}) {
        _a1.setRepeatCount(-1);
        _a1.setRepeatMode(2);
        _a2.setRepeatCount(-1);
        _a2.setRepeatMode(2);
    }
    _av.setTranslationX(_ap[1] + _ae[0] * _ad);
    _av.setTranslationY(_ap[2] + _ae[1] * _ad);
    _av.setScaleX(_ap[3] * _ae[2]);
    _av.setScaleY(_ap[4] * _ae[2]);
    _av.setRotation(_ap[5] + _ae[3]);
    _av.setAlpha(_ap[0] * _ae[4]);
    android.animation.AnimatorSet _as = new android.animation.AnimatorSet();
    _as.playTogether(_a1, _a2);
    _as.setDuration(Math.max(1, (long) ({2})));
    _as.setStartDelay(Math.max(0, (long) ({3})));
    _av.setTag(0x7E0A0001, _as);
    _as.addListener(new android.animation.AnimatorListenerAdapter() {
        @Override
        public void onAnimationEnd(android.animation.Animator _an) {
            _av.setStateListAnimator(_sla);
        }
    });
    _as.start();
}''';

const _pararJava = '''{
    final View _av = {0};
    final Object _ao = _av.getTag(0x7E0A0001);
    if (_ao instanceof android.animation.AnimatorSet && ((android.animation.AnimatorSet) _ao).isStarted()) {
        ((android.animation.AnimatorSet) _ao).cancel();
        final float[] _ap = (float[]) _av.getTag(0x7E0A0002);
        _av.setAlpha(_ap[0]);
        _av.setTranslationX(_ap[1]);
        _av.setTranslationY(_ap[2]);
        _av.setScaleX(_ap[3]);
        _av.setScaleY(_ap[4]);
        _av.setRotation(_ap[5]);
    }
}''';

// o degradê precisa da largura do texto, que só existe depois de desenhar a tela
const _textoDegradeJava = '''{
    final TextView _tv = {0};
    final int _t1 = {1}, _t2 = {2};
    _tv.setTextColor(_t1);
    _tv.post(new Runnable() {
        @Override
        public void run() {
            if (_tv.getLayout() == null) return;
            float _x0 = _tv.getWidth(), _x1 = 0;
            for (int _i = 0; _i < _tv.getLayout().getLineCount(); _i++) {
                _x0 = Math.min(_x0, _tv.getLayout().getLineLeft(_i));
                _x1 = Math.max(_x1, _tv.getLayout().getLineRight(_i));
            }
            _tv.getPaint().setShader(_t1 == _t2 || _x1 <= _x0 ? null : new android.graphics.LinearGradient(_x0, 0, _x1, 0, _t1, _t2, android.graphics.Shader.TileMode.CLAMP));
            _tv.invalidate();
        }
    });
}''';

/// Operação interna: grupo de blocos vindo da coleção (a paleta devolve, o editor desfaz o grupo).
const collectionGroupOp = '__colecao';

// mesma ordem da paleta do Sketchware Pro: Variable, List, Control, Operator, Math, File, View, Component
const blockCategories = <String, int>{
  'Variáveis': 0xFFEE7D16,
  'Listas': 0xFFCC5B22,
  'Controle': 0xFFE1A92A,
  'Operadores': 0xFF5CB722,
  'Matemática': 0xFF23B9A9,
  'Arquivos': 0xFFA1887F,
  'Views': 0xFF4A6CD4,
  'Componentes': 0xFF2CA5E2,
  'Internet': 0xFF00897B,
};

int blockColor(BlockDef? d) => d == null
    ? 0xFF9E9E9E
    : blockCategories[d.category] ??
        (d.category == myBlocksCategory ? myBlocksColor : (d.category == moreBlocksCategory ? moreBlocksColor : 0xFF9E9E9E));

// {0},{1}.. = parâmetros; {s1}/{s2} = blocos encaixados; {u} = número único.
const blockDefs = <BlockDef>[
  // ---------------- Controle
  BlockDef('Controle', 'if', 'se %b então', 'c', 'if ({0}) {\n{s1}}'),
  BlockDef('Controle', 'ifElse', 'se %b então, senão', 'e', 'if ({0}) {\n{s1}} else {\n{s2}}'),
  BlockDef('Controle', 'repeat', 'repetir %d vezes', 'c', 'for (int _r{u} = 0; _r{u} < (int)({0}); _r{u}++) {\n{s1}}'),
  BlockDef('Controle', 'forever', 'repetir enquanto %b', 'c', 'while ({0}) {\n{s1}}'),
  BlockDef('Controle', 'break', 'parar repetição', 'f', 'break;'),
  // só dentro de More Blocks (a paleta mostra o certo para o tipo do bloco; o Java confere)
  BlockDef(moreBlocksCategory, 'funcReturnBool', 'devolver %b', 'f', 'if (true) return {0};'),
  BlockDef(moreBlocksCategory, 'funcReturnNum', 'devolver %d', 'f', 'if (true) return {0};'),
  BlockDef(moreBlocksCategory, 'funcReturnStr', 'devolver %s', 'f', 'if (true) return {0};'),
  BlockDef(moreBlocksCategory, 'funcReturnVoid', 'sair do More Block', 'f', 'if (true) return;'),
  BlockDef('Controle', 'finishActivity', 'fechar tela', 'f', 'finish();'),
  // Firebase (Realtime Database e Auth): mesmo nome e mesmo código do Sketchware, pelo FirebaseLite (sem biblioteca)
  BlockDef('Componentes', 'firebaseAdd', '%m.firebase gravar na chave %s o mapa %m.varMap', ' ', '{0}.child({1}).updateChildren({2});'),
  BlockDef('Componentes', 'firebasePush', '%m.firebase adicionar com chave nova o mapa %m.varMap', ' ', '{0}.push().updateChildren({1});'),
  BlockDef('Componentes', 'firebaseGetPushKey', 'chave nova de %m.firebase', 's', '{0}.push().getKey()'),
  BlockDef('Componentes', 'firebaseDelete', '%m.firebase apagar a chave %s', ' ', '{0}.child({1}).removeValue();'),
  BlockDef('Componentes', 'firebaseGetChildren', '%m.firebase ler os itens para %m.listMap e então', 'c',
      '{0}.addListenerForSingleValueEvent(new ValueEventListener() {\n@Override\npublic void onDataChange(DataSnapshot _dataSnapshot) {\n{1} = new ArrayList<>();\ntry {\nGenericTypeIndicator<HashMap<String, Object>> _ind = new GenericTypeIndicator<HashMap<String, Object>>() {};\nfor (DataSnapshot _data : _dataSnapshot.getChildren()) {\nHashMap<String, Object> _map = _data.getValue(_ind);\n{1}.add(_map);\n}\n} catch (Exception _e) {\n_e.printStackTrace();\n}\n{s1}\n}\n@Override\npublic void onCancelled(DatabaseError _databaseError) {\n}\n});'),
  BlockDef('Componentes', 'firebaseStartListen', '%m.firebase começar a acompanhar', ' ', '{0}.addChildEventListener(_{0}_child_listener);'),
  BlockDef('Componentes', 'firebaseStopListen', '%m.firebase parar de acompanhar', ' ', '{0}.removeEventListener(_{0}_child_listener);'),
  BlockDef('Componentes', 'firebaseauthCreateUser', '%m.firebaseauth criar conta com e-mail %s e senha %s', ' ',
      '{0}.createUserWithEmailAndPassword({1}, {2}).addOnCompleteListener(_{0}_create_user_listener);'),
  BlockDef('Componentes', 'firebaseauthSignInUser', '%m.firebaseauth entrar com e-mail %s e senha %s', ' ',
      '{0}.signInWithEmailAndPassword({1}, {2}).addOnCompleteListener(_{0}_sign_in_listener);'),
  BlockDef('Componentes', 'firebaseauthSignInAnonymously', '%m.firebaseauth entrar sem conta (anônimo)', ' ',
      '{0}.signInAnonymously().addOnCompleteListener(_{0}_sign_in_listener);'),
  BlockDef('Componentes', 'firebaseauthResetPassword', '%m.firebaseauth enviar e-mail de nova senha para %s', ' ',
      '{0}.sendPasswordResetEmail({1}).addOnCompleteListener(_{0}_reset_password_listener);'),
  BlockDef('Componentes', 'firebaseauthIsLoggedIn', 'usuário entrou (Firebase)', 'b', '(FirebaseAuth.getInstance().getCurrentUser() != null)'),
  BlockDef('Componentes', 'firebaseauthGetCurrentUser', 'e-mail do usuário (Firebase)', 's',
      '(FirebaseAuth.getInstance().getCurrentUser() != null ? FirebaseAuth.getInstance().getCurrentUser().getEmail() : "")'),
  BlockDef('Componentes', 'firebaseauthGetUid', 'id do usuário (Firebase)', 's',
      '(FirebaseAuth.getInstance().getCurrentUser() != null ? FirebaseAuth.getInstance().getCurrentUser().getUid() : "")'),
  BlockDef('Componentes', 'firebaseauthSignOutUser', 'sair da conta (Firebase)', ' ', 'FirebaseAuth.getInstance().signOut();'),
  BlockDef('Componentes', 'firebaseauthSendEmailVerification', '%m.firebaseauth enviar e-mail de verificação', ' ',
      '{0}.sendEmailVerification().addOnCompleteListener(_{0}_email_verification_listener);'),
  BlockDef('Componentes', 'firebaseauthIsEmailVerified', 'e-mail verificado (Firebase)', 'b',
      '(FirebaseAuth.getInstance().getCurrentUser() != null && FirebaseAuth.getInstance().getCurrentUser().isEmailVerified())'),
  BlockDef('Componentes', 'firebaseauthReloadUser', '%m.firebaseauth atualizar dados da conta', ' ', '{0}.reloadUser();'),
  BlockDef('Componentes', 'firebaseauthUpdateEmail', '%m.firebaseauth mudar e-mail para %s', ' ',
      '{0}.updateEmail({1}).addOnCompleteListener(_{0}_update_email_listener);'),
  BlockDef('Componentes', 'firebaseauthUpdatePassword', '%m.firebaseauth mudar senha para %s', ' ',
      '{0}.updatePassword({1}).addOnCompleteListener(_{0}_update_password_listener);'),
  BlockDef('Componentes', 'firebaseauthUpdateProfile', '%m.firebaseauth mudar nome %s e foto (url) %s', ' ',
      '{0}.updateProfile({1}, {2}).addOnCompleteListener(_{0}_update_profile_listener);'),
  BlockDef('Componentes', 'firebaseauthDeleteUser', '%m.firebaseauth apagar a conta', ' ', '{0}.deleteUser().addOnCompleteListener(_{0}_delete_user_listener);'),
  BlockDef('Componentes', 'firebaseauthGetDisplayName', 'nome do usuário (Firebase)', 's',
      '(FirebaseAuth.getInstance().getCurrentUser() != null ? FirebaseAuth.getInstance().getCurrentUser().getDisplayName() : "")'),
  BlockDef('Componentes', 'firebaseauthGetPhotoUrl', 'foto do usuário (Firebase)', 's',
      '(FirebaseAuth.getInstance().getCurrentUser() != null ? FirebaseAuth.getInstance().getCurrentUser().getPhotoUrl() : "")'),
  // Firebase Storage (como no Sketchware: upload path/name, download url/path, delete url)
  BlockDef('Componentes', 'firebasestorageUploadFile', '%m.firebasestorage enviar arquivo do caminho %s com o nome %s', ' ', '{0}.upload({1}, {2});'),
  BlockDef('Componentes', 'firebasestorageDownloadFile', '%m.firebasestorage baixar url %s para o caminho %s', ' ', '{0}.download({1}, {2});'),
  BlockDef('Componentes', 'firebasestorageDelete', '%m.firebasestorage apagar url %s', ' ', '{0}.delete({1});'),
  // Giroscópio, Bluetooth e localização (mesmos ops e parâmetros do Sketchware Pro)
  BlockDef('Componentes', 'camerastarttakepicture', '%m.camera tirar foto', ' ', 'startActivityForResult({0}, _REQ_{0});'),
  BlockDef('Componentes', 'gyroscopeStartListen', '%m.gyroscope ligar sensor', ' ',
      '{0}.registerListener(_{0}_sensor_listener, {0}.getDefaultSensor(android.hardware.Sensor.TYPE_GAME_ROTATION_VECTOR), android.hardware.SensorManager.SENSOR_DELAY_NORMAL);'),
  BlockDef('Componentes', 'gyroscopeStopListen', '%m.gyroscope desligar sensor', ' ', '{0}.unregisterListener(_{0}_sensor_listener);'),
  BlockDef('Componentes', 'bluetoothConnectReadyConnection', '%m.bluetoothconnect esperar conexão com a tag %s', ' ',
      '{0}.readyConnection(_{0}_bluetooth_connection_listener, {1});'),
  BlockDef('Componentes', 'bluetoothConnectReadyConnectionToUuid', '%m.bluetoothconnect esperar conexão no uuid %s com a tag %s', ' ',
      '{0}.readyConnection(_{0}_bluetooth_connection_listener, {1}, {2});'),
  BlockDef('Componentes', 'bluetoothConnectStartConnection', '%m.bluetoothconnect conectar ao endereço %s com a tag %s', ' ',
      '{0}.startConnection(_{0}_bluetooth_connection_listener, {1}, {2});'),
  BlockDef('Componentes', 'bluetoothConnectStartConnectionToUuid', '%m.bluetoothconnect conectar no uuid %s e endereço %s com a tag %s', ' ',
      '{0}.startConnection(_{0}_bluetooth_connection_listener, {1}, {2}, {3});'),
  BlockDef('Componentes', 'bluetoothConnectStopConnection', '%m.bluetoothconnect parar conexão com a tag %s', ' ',
      '{0}.stopConnection(_{0}_bluetooth_connection_listener, {1});'),
  BlockDef('Componentes', 'bluetoothConnectSendData', '%m.bluetoothconnect enviar %s com a tag %s', ' ',
      '{0}.sendData(_{0}_bluetooth_connection_listener, {1}, {2});'),
  BlockDef('Componentes', 'bluetoothConnectIsBluetoothEnabled', '%m.bluetoothconnect aparelho tem Bluetooth', 'b', '{0}.isBluetoothEnabled()'),
  BlockDef('Componentes', 'bluetoothConnectIsBluetoothActivated', '%m.bluetoothconnect Bluetooth está ligado', 'b', '{0}.isBluetoothActivated()'),
  BlockDef('Componentes', 'bluetoothConnectActivateBluetooth', '%m.bluetoothconnect ligar o Bluetooth', ' ', '{0}.activateBluetooth();'),
  BlockDef('Componentes', 'bluetoothConnectGetPairedDevices', '%m.bluetoothconnect aparelhos pareados para %m.listMap', ' ', '{0}.getPairedDevices({1});'),
  BlockDef('Componentes', 'bluetoothConnectGetRandomUuid', '%m.bluetoothconnect uuid aleatório', 's', '{0}.getRandomUUID()'),
  BlockDef('Componentes', 'locationManagerRequestLocationUpdates', '%m.locationmanager pedir localização tipo %m.providerType a cada %d ms e %d metros', ' ',
      'if (Build.VERSION.SDK_INT < 23 || checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == android.content.pm.PackageManager.PERMISSION_GRANTED) {\n'
      '{0}.requestLocationUpdates(android.location.LocationManager.{1}, (long)({2}), (float)({3}), _{0}_location_listener);\n}'),
  BlockDef('Componentes', 'locationManagerRemoveUpdates', '%m.locationmanager parar localização', ' ', '{0}.removeUpdates(_{0}_location_listener);'),
  BlockDef('Componentes', 'openDrawer', 'abrir menu lateral', ' ', '_drawer.openDrawer(androidx.core.view.GravityCompat.START);'),
  BlockDef('Componentes', 'closeDrawer', 'fechar menu lateral', ' ', '_drawer.closeDrawer(androidx.core.view.GravityCompat.START);'),
  BlockDef('Componentes', 'isDrawerOpen', 'menu lateral está aberto', 'b', '_drawer.isDrawerOpen(androidx.core.view.GravityCompat.START)'),
  // blocos extras do Sketchware Pro (mesmo nome de op, para os projetos importados funcionarem)
  BlockDef('Controle', 'tryCatch', 'tentar', 'e', 'try {\n{s1}} catch (Exception e) {\n{s2}}'),
  BlockDef('Controle', 'isEmpty', '%s está vazio', 'b', '{0}.isEmpty()'),
  BlockDef('Controle', 'continue', 'pular para a próxima volta', 'f', 'continue;'),
  // ---------------- Variáveis
  BlockDef('Variáveis', 'setVarBoolean', 'definir %m.varBool para %b', ' ', '{0} = {1};'),
  BlockDef('Variáveis', 'setVarInt', 'definir %m.varInt para %d', ' ', '{0} = {1};'),
  BlockDef('Variáveis', 'increaseInt', '%m.varInt aumentar 1', ' ', '{0}++;'),
  BlockDef('Variáveis', 'decreaseInt', '%m.varInt diminuir 1', ' ', '{0}--;'),
  BlockDef('Variáveis', 'setVarString', 'definir %m.varStr para %s', ' ', '{0} = {1};'),
  BlockDef('Variáveis', 'mapCreateNew', '%m.varMap criar novo mapa', ' ', '{0} = new HashMap<String, Object>();'),
  BlockDef('Variáveis', 'mapPut', '%m.varMap colocar chave %s valor %s', ' ', '{0}.put({1}, {2});'),
  BlockDef('Variáveis', 'mapGet', '%m.varMap obter chave %s', 's', 'String.valueOf({0}.get({1}))'),
  BlockDef('Variáveis', 'mapContainKey', '%m.varMap contém chave %s', 'b', '{0}.containsKey({1})'),
  BlockDef('Variáveis', 'mapRemoveKey', '%m.varMap remover chave %s', ' ', '{0}.remove({1});'),
  BlockDef('Variáveis', 'mapSize', 'tamanho de %m.varMap', 'd', '{0}.size()'),
  BlockDef('Variáveis', 'mapIsEmpty', '%m.varMap está vazio', 'b', '{0}.isEmpty()'),
  BlockDef('Variáveis', 'mapClear', '%m.varMap limpar', ' ', '{0}.clear();'),
  BlockDef('Variáveis', 'mapGetAllKeys', '%m.varMap todas as chaves para %m.listStr', ' ', '{1}.clear();\n{1}.addAll({0}.keySet());'),
  // ---------------- Listas
  BlockDef('Listas', 'addListInt', 'adicionar %d em %m.listInt', ' ', '{1}.add((double)({0}));'),
  BlockDef('Listas', 'addListStr', 'adicionar %s em %m.listStr', ' ', '{1}.add({0});'),
  BlockDef('Listas', 'addListMap', 'adicionar chave %s valor %s em %m.listMap', ' ',
      '{\n    HashMap<String, Object> _m{u} = new HashMap<String, Object>();\n    _m{u}.put({0}, {1});\n    {2}.add(_m{u});\n}'),
  BlockDef('Listas', 'addMapToList', 'adicionar %m.varMap em %m.listMap', ' ', '{1}.add({0});'),
  BlockDef('Listas', 'insertListStr', 'inserir %s na posição %d de %m.listStr', ' ', '{2}.add((int)({1}), {0});'),
  BlockDef('Listas', 'getAtListInt', 'número na posição %d de %m.listInt', 'd', '{1}.get((int)({0}))'),
  BlockDef('Listas', 'getAtListStr', 'texto na posição %d de %m.listStr', 's', '{1}.get((int)({0}))'),
  BlockDef('Listas', 'getAtListMap', 'valor na posição %d chave %s de %m.listMap', 's', 'String.valueOf({2}.get((int)({0})).get({1}))'),
  BlockDef('Listas', 'getMapInList', 'pegar posição %d de %m.listMap para %m.varMap', ' ', '{2} = {1}.get((int)({0}));'),
  BlockDef('Listas', 'setListMap', 'definir chave %s valor %s na posição %d de %m.listMap', ' ', '{3}.get((int)({2})).put({0}, {1});'),
  BlockDef('Listas', 'indexListStr', 'posição de %s em %m.listStr', 'd', '{1}.indexOf({0})'),
  BlockDef('Listas', 'containListStr', '%m.listStr contém %s', 'b', '{0}.contains({1})'),
  BlockDef('Listas', 'containListMap', '%m.listMap posição %d tem a chave %s', 'b', '{0}.get((int)({1})).containsKey({2})'),
  BlockDef('Listas', 'lengthList', 'tamanho de %m.list', 'd', '{0}.size()'),
  BlockDef('Listas', 'deleteList', 'remover posição %d de %m.list', ' ', '{1}.remove((int)({0}));'),
  BlockDef('Listas', 'clearList', 'limpar %m.list', ' ', '{0}.clear();'),
  BlockDef('Listas', 'insertListInt', 'inserir %d na posição %d de %m.listInt', ' ', '{2}.add((int)({1}), Double.valueOf({0}));'),
  BlockDef('Listas', 'insertListMap', 'inserir chave %s valor %s na posição %d de %m.listMap', ' ',
      '{\nHashMap<String, Object> _novo{u} = new HashMap<String, Object>();\n_novo{u}.put({0}, {1});\n{3}.add((int)({2}), _novo{u});\n}'),
  BlockDef('Listas', 'insertMapToList', 'inserir %m.varMap na posição %d de %m.listMap', ' ', '{2}.add((int)({1}), {0});'),
  BlockDef('Listas', 'indexListInt', 'posição de %d em %m.listInt', 'd', '(double) {1}.indexOf(Double.valueOf({0}))'),
  BlockDef('Listas', 'containListInt', '%m.listInt contém %d', 'b', '{0}.contains(Double.valueOf({1}))'),
  BlockDef('Listas', 'stringSplitToList', 'dividir %s pelo regex %s em %m.listStr', ' ', '{2}.clear();\n{2}.addAll(Arrays.asList({0}.split({1})));'),
  BlockDef('Listas', 'listAddAll', '%m.listStr adicionar tudo de %m.listStr', ' ', '{0}.addAll({1});'),
  BlockDef('Listas', 'GsonListTojsonString', '%m.list para JSON', 's', 'new org.json.JSONArray({0}).toString()'),
  // ---------------- Operadores
  BlockDef('Operadores', 'true', 'verdadeiro', 'b', 'true'),
  BlockDef('Operadores', 'false', 'falso', 'b', 'false'),
  BlockDef('Operadores', '<', '%d < %d', 'b', '({0} < {1})'),
  BlockDef('Operadores', '=', '%d = %d', 'b', '({0} == {1})'),
  BlockDef('Operadores', '>', '%d > %d', 'b', '({0} > {1})'),
  BlockDef('Operadores', '&&', '%b e %b', 'b', '({0} && {1})'),
  BlockDef('Operadores', '||', '%b ou %b', 'b', '({0} || {1})'),
  BlockDef('Operadores', 'not', 'não %b', 'b', '!({0})'),
  BlockDef('Operadores', 'stringEquals', '%s igual a %s', 'b', '{0}.equals({1})'),
  BlockDef('Operadores', 'stringContains', '%s contém %s', 'b', '{0}.contains({1})'),
  BlockDef('Operadores', 'stringJoin', 'juntar %s com %s', 's', '({0} + {1})'),
  BlockDef('Operadores', 'stringLength', 'tamanho do texto %s', 'd', '{0}.length()'),
  BlockDef('Operadores', 'stringIndex', 'posição de %s em %s', 'd', '{1}.indexOf({0})'),
  BlockDef('Operadores', 'stringSub', 'pedaço de %s de %d até %d', 's', '{0}.substring((int)({1}), (int)({2}))'),
  BlockDef('Operadores', 'stringReplace', 'em %s trocar %s por %s', 's', '{0}.replace({1}, {2})'),
  BlockDef('Operadores', 'trim', 'tirar espaços de %s', 's', '{0}.trim()'),
  BlockDef('Operadores', 'toUpperCase', 'maiúsculas %s', 's', '{0}.toUpperCase()'),
  BlockDef('Operadores', 'toLowerCase', 'minúsculas %s', 's', '{0}.toLowerCase()'),
  BlockDef('Operadores', 'toNumber', 'para número %s', 'd', '_num({0})'),
  BlockDef('Operadores', 'toString', 'para texto %d sem decimal', 's', 'String.valueOf((long)({0}))'),
  BlockDef('Operadores', 'toStringWithDecimal', 'para texto %d', 's', 'String.valueOf({0})'),
  BlockDef('Operadores', 'toStringFormat', '%d no formato %s', 's', 'new java.text.DecimalFormat({1}).format({0})'),
  BlockDef('Operadores', 'strToMap', 'JSON %s para %m.varMap', ' ', '{1} = _jsonMap({0});'),
  BlockDef('Operadores', 'strToListMap', 'JSON %s para %m.listMap', ' ', '{1}.clear();\n{1}.addAll(_jsonListMap({0}));'),
  BlockDef('Operadores', 'mapToStr', '%m.varMap para JSON', 's', 'new org.json.JSONObject({0}).toString()'),
  BlockDef('Operadores', 'listMapToStr', '%m.listMap para JSON', 's', '_listMapJson({0})'),
  BlockDef('Operadores', 'stringLastIndex', 'última posição de %s em %s', 'd', '(double) {1}.lastIndexOf({0})'),
  BlockDef('Operadores', 'stringReplaceFirst', 'em %s trocar o primeiro %s por %s', 's', '{0}.replaceFirst({1}, {2})'),
  BlockDef('Operadores', 'ternaryString', '%b ? %s : %s', 's', '({0} ? {1} : {2})'),
  BlockDef('Operadores', 'ternaryNumber', '%b ? %d : %d', 'd', '({0} ? (double)({1}) : (double)({2}))'),
  BlockDef('Operadores', 'strParseInteger', 'número inteiro de %s', 'd', '(double) Integer.parseInt({0}.trim())'),
  BlockDef('Operadores', 'stringSubSingle', 'pedaço de %s a partir de %d', 's', '{0}.substring((int)({1}))'),
  BlockDef('Operadores', 'stringReplaceAll', 'em %s trocar todos (regex) %s por %s', 's', '{0}.replaceAll({1}, {2})'),
  // bloco verde do Sketchware Pro: adicionar código Java direto (no fim dos Operadores, como lá)
  BlockDef('Operadores', 'addSourceDirectly', 'adicionar código direto %s.inputOnly', ' ', '{0}'),
  BlockDef('Operadores', 'asdBoolean', 'código direto (lógico) %s.inputOnly', 'b', '({0})'),
  BlockDef('Operadores', 'asdNumber', 'código direto (número) %s.inputOnly', 'd', '({0})'),
  BlockDef('Operadores', 'asdString', 'código direto (texto) %s.inputOnly', 's', '({0})'),
  // código direto no lugar de um componente (Sketchware Pro, tipo "v": ex. c_txt de um BottomSheet):
  // aparece só com o nome, como no Sketchware, e não vai para a paleta
  BlockDef('Operadores', 'asdView', '%s.inputOnly', 's', '{0}'),
  // ---------------- Internet (como o RequestNetwork do Sketchware, sem biblioteca)
  BlockDef('Internet', 'httpRequest', 'internet método %s url %s corpo %s cabeçalhos %s ao responder', 'c',
      '_internet({0}, {1}, {2}, {3}, new _Resposta() {\n@Override\npublic void ok(final String _resposta, final double _codigo, final String _erro) {\n{s1}}\n});'),
  BlockDef('Internet', 'httpResponse', 'resposta da internet', 's', '_resposta'),
  BlockDef('Internet', 'httpCode', 'código da resposta', 'd', '_codigo'),
  BlockDef('Internet', 'httpError', 'erro da internet', 's', '_erro'),
  BlockDef('Internet', 'httpOk', 'internet deu certo', 'b', '(_erro.isEmpty())'),
  BlockDef('Internet', 'jsonValue', 'do JSON %s pegar %s', 's', '_jsonValor({0}, {1})'),
  BlockDef('Internet', 'jsonQuote', 'texto %s em JSON', 's', 'org.json.JSONObject.quote({0})'),
  BlockDef('Internet', 'urlEncode', 'codificar para url %s', 's', '_urlCod({0})'),
  // ---------------- Matemática
  BlockDef('Matemática', '+', '%d + %d', 'd', '({0} + {1})'),
  BlockDef('Matemática', '-', '%d - %d', 'd', '({0} - {1})'),
  BlockDef('Matemática', '*', '%d × %d', 'd', '({0} * {1})'),
  BlockDef('Matemática', '/', '%d ÷ %d', 'd', '({0} / {1})'),
  BlockDef('Matemática', '%', 'resto de %d ÷ %d', 'd', '({0} % {1})'),
  BlockDef('Matemática', 'random', 'sortear de %d até %d', 'd', '_sortear({0}, {1})'),
  BlockDef('Matemática', 'mathAbs', 'absoluto de %d', 'd', 'Math.abs({0})'),
  BlockDef('Matemática', 'mathRound', 'arredondar %d', 'd', '(double) Math.round({0})'),
  BlockDef('Matemática', 'mathCeil', 'arredondar pra cima %d', 'd', 'Math.ceil({0})'),
  BlockDef('Matemática', 'mathFloor', 'arredondar pra baixo %d', 'd', 'Math.floor({0})'),
  BlockDef('Matemática', 'mathSqrt', 'raiz quadrada de %d', 'd', 'Math.sqrt({0})'),
  BlockDef('Matemática', 'mathPow', '%d elevado a %d', 'd', 'Math.pow({0}, {1})'),
  BlockDef('Matemática', 'mathMin', 'menor entre %d e %d', 'd', 'Math.min({0}, {1})'),
  BlockDef('Matemática', 'mathMax', 'maior entre %d e %d', 'd', 'Math.max({0}, {1})'),
  BlockDef('Matemática', 'mathGetDip', 'dp para pixels %d', 'd', '_dp({0})'),
  BlockDef('Matemática', 'mathGetDisplayWidth', 'largura da tela (px)', 'd', 'getResources().getDisplayMetrics().widthPixels'),
  BlockDef('Matemática', 'mathGetDisplayHeight', 'altura da tela (px)', 'd', 'getResources().getDisplayMetrics().heightPixels'),
  BlockDef('Matemática', 'mathPi', 'π (pi)', 'd', 'Math.PI'),
  BlockDef('Matemática', 'mathE', 'e (número de Euler)', 'd', 'Math.E'),
  BlockDef('Matemática', 'mathSin', 'seno de %d', 'd', 'Math.sin({0})'),
  BlockDef('Matemática', 'mathCos', 'cosseno de %d', 'd', 'Math.cos({0})'),
  BlockDef('Matemática', 'mathTan', 'tangente de %d', 'd', 'Math.tan({0})'),
  BlockDef('Matemática', 'mathAsin', 'arco seno de %d', 'd', 'Math.asin({0})'),
  BlockDef('Matemática', 'mathAcos', 'arco cosseno de %d', 'd', 'Math.acos({0})'),
  BlockDef('Matemática', 'mathAtan', 'arco tangente de %d', 'd', 'Math.atan({0})'),
  BlockDef('Matemática', 'mathExp', 'e elevado a %d', 'd', 'Math.exp({0})'),
  BlockDef('Matemática', 'mathLog', 'logaritmo natural de %d', 'd', 'Math.log({0})'),
  BlockDef('Matemática', 'mathLog10', 'logaritmo base 10 de %d', 'd', 'Math.log10({0})'),
  BlockDef('Matemática', 'mathToRadian', '%d graus em radianos', 'd', 'Math.toRadians({0})'),
  BlockDef('Matemática', 'mathToDegree', '%d radianos em graus', 'd', 'Math.toDegrees({0})'),
  BlockDef('Matemática', 'currentTime', 'hora atual em ms', 'd', '(double) System.currentTimeMillis()'),
  // ---------------- Views
  BlockDef('Views', 'setText', '%m.textview definir texto %s', ' ', '{0}.setText({1});'),
  BlockDef('Views', 'getText', 'texto de %m.textview', 's', '{0}.getText().toString()'),
  BlockDef('Views', 'setTextColor', '%m.textview cor do texto %m.color', ' ', '{0}.setTextColor({1});'),
  BlockDef('Views', 'setTextSize', '%m.textview tamanho do texto %d', ' ', '{0}.setTextSize((float)({1}));'),
  BlockDef('Views', 'setHint', '%m.edittext definir dica %s', ' ', '{0}.setHint({1});'),
  BlockDef('Views', 'EditTextShowError', '%m.edittext mostrar erro %s', ' ', '{0}.setError({1});'),
  BlockDef('Views', 'setBgColor', '%m.view cor de fundo %m.color', ' ', '{0}.setBackgroundColor({1});'),
  BlockDef('Views', 'setVisible', '%m.view visibilidade %m.visible', ' ', '{0}.setVisibility(View.{1});'),
  BlockDef('Views', 'setEnable', '%m.view ativado %b', ' ', '{0}.setEnabled({1});'),
  BlockDef('Views', 'getEnable', '%m.view está ativado', 'b', '{0}.isEnabled()'),
  BlockDef('Views', 'setChecked', '%m.checkbox marcar %b', ' ', '{0}.setChecked({1});'),
  BlockDef('Views', 'getChecked', '%m.checkbox está marcado', 'b', '{0}.isChecked()'),
  BlockDef('Views', 'setAlpha', '%m.view transparência %d', ' ', '{0}.setAlpha((float)({1}));'),
  BlockDef('Views', 'getAlpha', 'transparência de %m.view', 'd', '(double) {0}.getAlpha()'),
  BlockDef('Views', 'setRotate', '%m.view girar %d graus', ' ', '{0}.setRotation((float)({1}));'),
  BlockDef('Views', 'setTranslationX', '%m.view deslocar X %d', ' ', '{0}.setTranslationX((float)({1}));'),
  BlockDef('Views', 'setTranslationY', '%m.view deslocar Y %d', ' ', '{0}.setTranslationY((float)({1}));'),
  BlockDef('Views', 'setScaleX', '%m.view escala X %d', ' ', '{0}.setScaleX((float)({1}));'),
  BlockDef('Views', 'setScaleY', '%m.view escala Y %d', ' ', '{0}.setScaleY((float)({1}));'),
  BlockDef('Views', 'requestFocus', '%m.view pedir foco', ' ', '{0}.requestFocus();'),
  BlockDef('Views', 'listSetData', '%m.listview mostrar itens de %m.listStr', ' ',
      '{0}_itens.clear();\n{0}_itens.addAll({1});\n{0}_adapter.notifyDataSetChanged();'),
  BlockDef('Views', 'listRefresh', '%m.listview atualizar', ' ', '((BaseAdapter) {0}.getAdapter()).notifyDataSetChanged();'),
  BlockDef('Views', 'listSetCustomViewData', '%m.listview mostrar dados personalizados de %m.listMap', ' ',
      '{0}_dados = {1};\n{0}.setAdapter({0}_custom);'),
  BlockDef('Views', 'webViewLoadUrl', '%m.webview carregar URL %s.url', ' ', '{0}.loadUrl(_url({1}));'),
  BlockDef('Views', 'webViewGetUrl', 'URL atual de %m.webview', 's', 'String.valueOf({0}.getUrl())'),
  BlockDef('Views', 'webViewGoBack', '%m.webview voltar página', ' ', 'if ({0}.canGoBack()) {0}.goBack();'),
  BlockDef('Views', 'webViewReload', '%m.webview recarregar', ' ', '{0}.reload();'),
  BlockDef('Views', 'setImage', '%m.imageview mostrar imagem %m.resource', ' ', '{0}.setImageResource(R.drawable.{1});'),
  BlockDef('Views', 'setColorFilter', '%m.imageview pintar com cor %m.color', ' ', '{0}.setColorFilter({1});'),
  BlockDef('Views', 'seekBarSetProgress', '%m.seekbar definir valor %d', ' ', '{0}.setProgress((int)({1}));'),
  BlockDef('Views', 'seekBarGetProgress', 'valor de %m.seekbar', 'd', '(double) {0}.getProgress()'),
  BlockDef('Views', 'seekBarSetMax', '%m.seekbar definir máximo %d', ' ', '{0}.setMax((int)({1}));'),
  BlockDef('Views', 'seekBarGetMax', 'máximo de %m.seekbar', 'd', '(double) {0}.getMax()'),
  BlockDef('Views', 'progressBarSetIndeterminate', '%m.progressbar girando sem parar %b', ' ', '{0}.setIndeterminate({1});'),
  BlockDef('Views', 'spnSetData', '%m.spinner mostrar itens de %m.listStr', ' ',
      '{0}_itens.clear();\n{0}_itens.addAll({1});\n{0}_adapter.notifyDataSetChanged();'),
  BlockDef('Views', 'spnRefresh', '%m.spinner atualizar', ' ', '{0}_adapter.notifyDataSetChanged();'),
  BlockDef('Views', 'spnSetSelection', '%m.spinner escolher posição %d', ' ', '{0}.setSelection((int)({1}));'),
  BlockDef('Views', 'spnGetSelection', 'posição escolhida em %m.spinner', 'd', '(double) {0}.getSelectedItemPosition()'),
  BlockDef('Views', 'viewOnClick', 'quando tocar em %m.view', 'c',
      '{0}.setOnClickListener(new View.OnClickListener() {\n    @Override public void onClick(View _view) {\n{s1}    }\n});'),
  BlockDef('Views', 'setClickable', '%m.view pode tocar %b', ' ', '{0}.setClickable({1});'),
  BlockDef('Views', 'setHintTextColor', '%m.edittext cor da dica %m.color', ' ', '{0}.setHintTextColor({1});'),
  BlockDef('Views', 'autoComSetData', '%m.actv sugestões %m.listStr', ' ',
      '{0}.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_dropdown_item_1line, {1}));'),
  BlockDef('Views', 'multiAutoComSetData', '%m.mactv sugestões %m.listStr', ' ',
      '{0}.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_dropdown_item_1line, {1}));'),
  BlockDef('Views', 'setThreshold', '%m.mactv sugerir após %d letras', ' ', '{0}.setThreshold((int) {1});'),
  BlockDef('Views', 'setTokenizer', '%m.mactv separar por vírgula', ' ', '{0}.setTokenizer(new MultiAutoCompleteTextView.CommaTokenizer());'),
  BlockDef('Views', 'videoviewSetVideoUri', '%m.videoview vídeo %s', ' ', '{0}.setVideoURI(Uri.parse({1}));'),
  BlockDef('Views', 'videoviewStart', '%m.videoview tocar', ' ', '{0}.start();'),
  BlockDef('Views', 'videoviewPause', '%m.videoview pausar', ' ', '{0}.pause();'),
  BlockDef('Views', 'videoviewStop', '%m.videoview parar', ' ', '{0}.stopPlayback();'),
  BlockDef('Views', 'videoviewIsPlaying', '%m.videoview está tocando', 'b', '{0}.isPlaying()'),
  BlockDef('Views', 'videoviewCanPause', '%m.videoview pode pausar', 'b', '{0}.canPause()'),
  BlockDef('Views', 'videoviewCanSeekForward', '%m.videoview pode avançar', 'b', '{0}.canSeekForward()'),
  BlockDef('Views', 'videoviewCanSeekBackward', '%m.videoview pode voltar', 'b', '{0}.canSeekBackward()'),
  BlockDef('Views', 'videoviewGetDuration', '%m.videoview duração (ms)', 'd', '(double) {0}.getDuration()'),
  BlockDef('Views', 'videoviewGetCurrentPosition', '%m.videoview posição (ms)', 'd', '(double) {0}.getCurrentPosition()'),
  BlockDef('Views', 'videoviewSeekTo', '%m.videoview ir para %d ms', ' ', '{0}.seekTo((int) {1});'),
  BlockDef('Views', 'tabLayoutAddTab', '%m.tablayout adicionar aba %s', ' ', '{0}.addTab({0}.newTab().setText({1}));'),
  BlockDef('Views', 'tabLayoutSelectTab', '%m.tablayout escolher aba %d', ' ',
      '{ com.google.android.material.tabs.TabLayout.Tab _t = {0}.getTabAt((int) {1}); if (_t != null) _t.select(); }'),
  BlockDef('Views', 'tabLayoutGetSelected', '%m.tablayout aba escolhida', 'd', '(double) {0}.getSelectedTabPosition()'),
  BlockDef('Views', 'tabLayoutRemoveAll', '%m.tablayout remover todas as abas', ' ', '{0}.removeAllTabs();'),
  BlockDef('Views', 'bottomNavAddItem', '%m.bottomnavigation adicionar item %d.id %s.título', ' ',
      '{0}.getMenu().add(0, (int) {1}, (int) {1}, {2}).setIcon(android.R.drawable.ic_menu_view);'),
  BlockDef('Views', 'bottomNavSelect', '%m.bottomnavigation escolher item %d.id', ' ', '{0}.setSelectedItemId((int) {1});'),
  BlockDef('Views', 'bottomNavGetSelected', '%m.bottomnavigation item escolhido', 'd', '(double) {0}.getSelectedItemId()'),
  BlockDef('Views', 'swipeRefreshSetRefreshing', '%m.swiperefreshlayout atualizando %b', ' ', '{0}.setRefreshing({1});'),
  BlockDef('Views', 'swipeRefreshIsRefreshing', '%m.swiperefreshlayout está atualizando', 'b', '{0}.isRefreshing()'),
  BlockDef('Views', 'textInputSetError', '%m.textinputlayout mostrar erro %s', ' ',
      '{ String _e = {1}; ViewParent _p = {0}.getParent(); '
      'while (_p != null && !(_p instanceof com.google.android.material.textfield.TextInputLayout)) _p = _p.getParent(); '
      'if (_p != null) ((com.google.android.material.textfield.TextInputLayout) _p).setError(_e.isEmpty() ? null : _e); }'),
  BlockDef('Views', 'searchviewSetQuery', '%m.searchview texto da busca %s', ' ', '{0}.setQuery({1}, false);'),
  BlockDef('Views', 'searchviewGetQuery', '%m.searchview texto da busca', 's', '{0}.getQuery().toString()'),
  BlockDef('Views', 'setTypeface', '%m.textview fonte %m.font estilo %m.typeface', ' ', '{0}.setTypeface(_fonte({1}), {2});'),
  BlockDef('Views', 'setBgResource', '%m.view fundo com imagem %m.resource', ' ', '{0}.setBackgroundResource(R.drawable.{1}); {0}.setBackgroundTintList(null);'),
  BlockDef('Views', 'setImageFilePath', '%m.imageview mostrar foto do arquivo %s', ' ', '{0}.setImageBitmap(_fotoDoArquivo({1}));'),
  BlockDef('Views', 'setThumbResource', '%m.switch imagem da bolinha %m.resource', ' ', '{0}.setThumbResource(R.drawable.{1});'),
  BlockDef('Views', 'setTrackResource', '%m.switch imagem do trilho %m.resource', ' ', '{0}.setTrackResource(R.drawable.{1});'),
  BlockDef('Views', 'getRotate', 'rotação de %m.view', 'd', '(double) {0}.getRotation()'),
  BlockDef('Views', 'getScaleX', 'escala X de %m.view', 'd', '(double) {0}.getScaleX()'),
  BlockDef('Views', 'getScaleY', 'escala Y de %m.view', 'd', '(double) {0}.getScaleY()'),
  BlockDef('Views', 'getTranslationX', 'deslocamento X de %m.view', 'd', '(double) {0}.getTranslationX()'),
  BlockDef('Views', 'getTranslationY', 'deslocamento Y de %m.view', 'd', '(double) {0}.getTranslationY()'),
  BlockDef('Views', 'getLocationX', 'posição X na tela de %m.view', 'd', '_posNaTela({0}, 0)'),
  BlockDef('Views', 'getLocationY', 'posição Y na tela de %m.view', 'd', '_posNaTela({0}, 1)'),
  BlockDef('Views', 'listSmoothScrollTo', '%m.listview rolar até a posição %d', ' ', '{0}.smoothScrollToPosition((int)({1}));'),
  BlockDef('Views', 'listSetItemChecked', '%m.listview marcar posição %d %b', ' ', '{0}.setItemChecked((int)({1}), {2});'),
  BlockDef('Views', 'listGetCheckedPosition', 'posição marcada em %m.listview', 'd', '(double) {0}.getCheckedItemPosition()'),
  BlockDef('Views', 'listGetCheckedCount', 'quantos marcados em %m.listview', 'd', '(double) {0}.getCheckedItemCount()'),
  BlockDef('Views', 'listGetCheckedPositions', 'posições marcadas de %m.listview para %m.listInt', ' ', '{1}.clear();\n_posicoesMarcadas({0}, {1});'),
  BlockDef('Views', 'webViewCanGoBack', '%m.webview pode voltar', 'b', '{0}.canGoBack()'),
  BlockDef('Views', 'webViewCanGoForward', '%m.webview pode avançar', 'b', '{0}.canGoForward()'),
  BlockDef('Views', 'webViewGoForward', '%m.webview avançar página', ' ', 'if ({0}.canGoForward()) {0}.goForward();'),
  BlockDef('Views', 'webViewStopLoading', '%m.webview parar de carregar', ' ', '{0}.stopLoading();'),
  BlockDef('Views', 'webViewClearCache', '%m.webview limpar cache', ' ', '{0}.clearCache(true);'),
  BlockDef('Views', 'webViewClearHistory', '%m.webview limpar histórico', ' ', '{0}.clearHistory();'),
  BlockDef('Views', 'webViewZoomIn', '%m.webview aumentar zoom', ' ', '{0}.zoomIn();'),
  BlockDef('Views', 'webViewZoomOut', '%m.webview diminuir zoom', ' ', '{0}.zoomOut();'),
  BlockDef('Views', 'webViewSetCacheMode', '%m.webview modo de cache %m.cacheMode', ' ', '{0}.getSettings().setCacheMode(WebSettings.{1});'),
  BlockDef('Views', 'fabIcon', 'FAB imagem %m.resource', ' ', 'if (_fab != null) _fab.setImageResource(R.drawable.{0});'),
  BlockDef('Views', 'fabVisibility', 'FAB %m.fabVisible', ' ', 'if (_fab != null) _fab.setVisibility(View.{0});'),
  // aparência (Sketchware Pro): os números são em pixels, como lá
  // setBackgroundTintList(null): no tema Material o botão pinta qualquer fundo com a cor do app, e o degradê sumia
  BlockDef('Views', 'setCornerRadiusView', '%m.view cantos arredondados %d cor %m.color', ' ', '{0}.setBackground(_fundo((int)({1}), 0, 0, {2})); {0}.setBackgroundTintList(null);'),
  BlockDef('Views', 'setRadiusAndStrokeView', '%m.view cantos %d borda %d cor da borda %m.color fundo %m.color', ' ',
      '{0}.setBackground(_fundo((int)({1}), (int)({2}), {3}, {4})); {0}.setBackgroundTintList(null);'),
  BlockDef('Views', 'setStrokeView', '%m.view borda %d cor da borda %m.color fundo %m.color', ' ', '{0}.setBackground(_fundo(0, (int)({1}), {2}, {3})); {0}.setBackgroundTintList(null);'),
  BlockDef('Views', 'setGradientBackground', '%m.view degradê de %m.color até %m.color', ' ',
      '{0}.setBackground(new GradientDrawable(GradientDrawable.Orientation.BR_TL, new int[] {{1}, {2}})); {0}.setBackgroundTintList(null);'),
  // animações do Criador: o código é inteiro (sem ajudantes), para ir igual para o Sketchware Pro
  BlockDef('Views', 'animarEfeito', '%m.view animar efeito %m.efeitoAnim duração %d ms atraso %d ms curva %m.curvaAnim repetir sempre %b', ' ', _animarJava),
  BlockDef('Views', 'pararEfeito', '%m.view parar animação', ' ', _pararJava),
  BlockDef('Views', 'textoDegrade', '%m.textview degradê no texto de %m.color até %m.color', ' ', _textoDegradeJava),
  BlockDef('Views', 'setElevation', '%m.view sombra (elevação) %d', ' ', '{0}.setElevation((float)({1}));'),
  BlockDef('Views', 'performClick', '%m.view simular toque', ' ', '{0}.performClick();'),
  BlockDef('Views', 'checkViewVisibility', 'visibilidade de %m.view é %m.visible', 'b', '({0}.getVisibility() == View.{1})'),
  BlockDef('Views', 'setImageUrl', '%m.imageview mostrar imagem da URL %s', ' ', '_imagemDaUrl({0}, {1});'),
  BlockDef('Views', 'setImageIdentifier', '%m.imageview mostrar imagem pelo nome %s', ' ',
      '{0}.setImageResource(getResources().getIdentifier({1}, "drawable", getPackageName()));'),
  BlockDef('Views', 'setCardBackgroundColor', '%m.cardview cor do cartão %m.color', ' ', '_corDoFundo({0}, {1});'),
  BlockDef('Views', 'setCardRadius', '%m.cardview cantos do cartão %d', ' ', '_cantosDoFundo({0}, (int)({1}));'),
  BlockDef('Views', 'setCardElevation', '%m.cardview sombra do cartão %d', ' ', '{0}.setElevation((float)({1}));'),
  BlockDef('Views', 'gridSetNumColumns', '%m.gridview colunas %d', ' ', '{0}.setNumColumns((int)({1}));'),
  BlockDef('Views', 'gridSetVerticalSpacing', '%m.gridview espaço vertical %d', ' ', '{0}.setVerticalSpacing((int)({1}));'),
  BlockDef('Views', 'gridSetHorizontalSpacing', '%m.gridview espaço horizontal %d', ' ', '{0}.setHorizontalSpacing((int)({1}));'),
  BlockDef('Views', 'ListViewAddHeader', '%m.listview adicionar cabeçalho %m.view dados %s selecionável %b', ' ', 'if ((View) {0} instanceof ListView) ((ListView) (View) {0}).addHeaderView({1}, {2}, {3});'),
  // listas com Custom View (RecyclerView, ViewPager, GridView), como no Sketchware Pro
  BlockDef('Views', 'spnSetCustomViewData', '%m.spinner mostrar dados personalizados de %m.listMap', ' ', '{0}_dados = {1};\n{0}.setAdapter({0}_custom);'),
  BlockDef('Views', 'gridSetCustomViewData', '%m.gridview mostrar dados personalizados de %m.listMap', ' ', '{0}_dados = {1};\n{0}.setAdapter({0}_custom);'),
  BlockDef('Views', 'gridSetColumnWidth', '%m.gridview largura da coluna %d', ' ', '{0}.setColumnWidth((int)({1}));'),
  BlockDef('Views', 'gridSetStretchMode', '%m.gridview esticar %m.gridstretchmode', ' ', '{0}.setStretchMode(GridView.{1});'),
  BlockDef('Views', 'recyclerSetCustomViewData', '%m.recyclerview mostrar dados personalizados de %m.listMap', ' ', '{0}_dados = {1};\n{0}.setAdapter({0}_custom);'),
  BlockDef('Views', 'recyclerSetLayoutManager', '%m.recyclerview lista vertical', ' ', '{0}.setLayoutManager(new androidx.recyclerview.widget.LinearLayoutManager(this));'),
  BlockDef('Views', 'recyclerSetLayoutManagerHorizontal', '%m.recyclerview lista horizontal', ' ',
      '{0}.setLayoutManager(new androidx.recyclerview.widget.LinearLayoutManager(this, androidx.recyclerview.widget.LinearLayoutManager.HORIZONTAL, false));'),
  BlockDef('Views', 'recyclerSetLayoutManagerGrid', '%m.recyclerview grade com %d colunas', ' ',
      '{0}.setLayoutManager(new androidx.recyclerview.widget.GridLayoutManager(this, Math.max(1, (int)({1}))));'),
  BlockDef('Views', 'recyclerSetHasFixedSize', '%m.recyclerview tamanho fixo %b', ' ', '{0}.setHasFixedSize({1});'),
  BlockDef('Views', 'recyclerSmoothScrollToPosition', '%m.recyclerview rolar até a posição %d', ' ', '{0}.smoothScrollToPosition((int)({1}));'),
  BlockDef('Views', 'recyclerScrollToPositionWithOffset', '%m.recyclerview ir para a posição %d deslocamento %d', ' ',
      'if ({0}.getLayoutManager() instanceof androidx.recyclerview.widget.LinearLayoutManager) ((androidx.recyclerview.widget.LinearLayoutManager) {0}.getLayoutManager()).scrollToPositionWithOffset((int)({1}), (int)({2}));'),
  BlockDef('Views', 'recyclerRefresh', '%m.recyclerview atualizar', ' ', 'if ({0}.getAdapter() != null) {0}.getAdapter().notifyDataSetChanged();'),
  BlockDef('Views', 'setRecyclerViewLayoutParams', 'tamanho do item largura %m.LayoutParam altura %m.LayoutParam', ' ',
      '_view.setLayoutParams(new androidx.recyclerview.widget.RecyclerView.LayoutParams(ViewGroup.LayoutParams.{0}, ViewGroup.LayoutParams.{1}));'),
  BlockDef('Views', 'pagerSetCustomViewData', '%m.viewpager mostrar dados personalizados de %m.listMap', ' ', '{0}_dados = {1};\n{0}.setAdapter({0}_custom);'),
  BlockDef('Views', 'pagerSetCurrentItem', '%m.viewpager ir para a página %d', ' ', '{0}.setCurrentItem((int)({1}));'),
  BlockDef('Views', 'pagerGetCurrentItem', 'página atual de %m.viewpager', 'd', '(double) {0}.getCurrentItem()'),
  BlockDef('Views', 'pagerSetOffscreenPageLimit', '%m.viewpager manter %d páginas carregadas', ' ', '{0}.setOffscreenPageLimit((int)({1}));'),
  BlockDef('Views', 'pagerGetOffscreenPageLimit', 'páginas carregadas de %m.viewpager', 'd', '(double) {0}.getOffscreenPageLimit()'),
  BlockDef('Views', 'ViewPagerNotifyOnDtatChange', '%m.viewpager atualizar', ' ', '{0}_custom.notifyDataSetChanged();'),
  BlockDef('Views', 'pagerSetFragmentAdapter', '%m.viewpager mostrar as telas de %m.fragmentAdapter quantidade %d', ' ',
      '{1}.setTabCount((int)({2}));\n{0}.setAdapter({1});'),
  BlockDef('Views', 'fragmentShow', '%m.view mostrar dentro dele a tela %m.fragment', ' ',
      '_fragmentos().beginTransaction().replace({0}.getId(), new {1}()).commitAllowingStateLoss();'),
  // o "if (true)" deixa pôr outros blocos depois sem o Java reclamar de código que nunca roda
  BlockDef('Views', 'returnTitle', 'devolver título %s', ' ', 'if (true) return {0};'),
  BlockDef('Views', 'returnFragment', 'devolver Fragment %m.fragment', ' ', 'if (true) return new {0}();'),
  BlockDef('Componentes', 'dialogFragmentShow', 'abrir a janela %m.dialogFragment', ' ', 'new {0}().show(_fragmentos(), "{0}");'),
  // PatternLock (desenho de senha)
  BlockDef('Views', 'patternToString', '%m.patternview desenho %m.listStr em texto', 's', 'criador.widget.PatternLockUtils.patternToString({0}, {1})'),
  BlockDef('Views', 'patternToMD5', '%m.patternview desenho %m.listStr em MD5', 's', 'criador.widget.PatternLockUtils.patternToMD5({0}, {1})'),
  BlockDef('Views', 'patternToSha1', '%m.patternview desenho %m.listStr em SHA1', 's', 'criador.widget.PatternLockUtils.patternToSha1({0}, {1})'),
  BlockDef('Views', 'patternSetDotCount', '%m.patternview pontos por linha %d', ' ', '{0}.setDotCount((int)({1}));'),
  BlockDef('Views', 'patternSetNormalStateColor', '%m.patternview cor dos pontos %m.color', ' ', '{0}.setNormalStateColor({1});'),
  BlockDef('Views', 'patternSetCorrectStateColor', '%m.patternview cor do desenho %m.color', ' ', '{0}.setCorrectStateColor({1});'),
  BlockDef('Views', 'patternSetWrongStateColor', '%m.patternview cor do desenho errado %m.color', ' ', '{0}.setWrongStateColor({1});'),
  BlockDef('Views', 'patternSetViewMode', '%m.patternview mostrar como %m.patternviewmode', ' ',
      '{0}.setViewMode(criador.widget.PatternLockView.PatternViewMode.{1});'),
  BlockDef('Views', 'patternLockClear', '%m.patternview limpar desenho', ' ', '{0}.clearPattern();'),
  // Área de desenho
  BlockDef('Views', 'drawPadColor', '%m.drawpad cor do traço %m.color', ' ', 'DesenhoView.of({0}).setCor({1});'),
  BlockDef('Views', 'drawPadWidth', '%m.drawpad espessura do traço %d', ' ', 'DesenhoView.of({0}).setEspessura({1});'),
  BlockDef('Views', 'drawPadEraser', '%m.drawpad borracha %b', ' ', 'DesenhoView.of({0}).setBorracha({1});'),
  BlockDef('Views', 'drawPadMirror', '%m.drawpad simetria %b', ' ', 'DesenhoView.of({0}).setSimetria({1});'),
  BlockDef('Views', 'drawPadGrid', '%m.drawpad grade %b', ' ', 'DesenhoView.of({0}).setGrade({1});'),
  BlockDef('Views', 'drawPadUndo', '%m.drawpad desfazer traço', ' ', 'DesenhoView.of({0}).desfazer();'),
  BlockDef('Views', 'drawPadRedo', '%m.drawpad refazer traço', ' ', 'DesenhoView.of({0}).refazer();'),
  BlockDef('Views', 'drawPadClear', '%m.drawpad limpar desenho', ' ', 'DesenhoView.of({0}).limpar();'),
  BlockDef('Views', 'drawPadOpen', '%m.drawpad abrir imagem %s', ' ', 'DesenhoView.of({0}).abrirImagem({1});'),
  BlockDef('Views', 'drawPadSave', '%m.drawpad salvar PNG em %s', ' ', 'DesenhoView.of({0}).salvarPng({1});'),
  BlockDef('Views', 'drawPadEmpty', '%m.drawpad está vazio', 'b', 'DesenhoView.of({0}).vazio()'),
  // YouTube: pelo "quando estiver pronto", o vídeo troca também depois de aberto (o "ao ficar pronto" só avisa uma vez)
  BlockDef('Views', 'YTPVLifecycle', '%m.youtubeview pausar junto com a tela', ' ', 'getLifecycle().addObserver({0});'),
  BlockDef('Views', 'YTPVSetListener', '%m.youtubeview preparar o vídeo %s', 'c',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        youTubePlayer.cueVideo(_videoId({1}), 0);\n{s1}    }\n});'),
  BlockDef('Views', 'YTPVSetListenerAutoplay', '%m.youtubeview tocar o vídeo %s', 'c',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        youTubePlayer.loadVideo(_videoId({1}), 0);\n{s1}    }\n});'),
  BlockDef('Views', 'ytPlay', '%m.youtubeview continuar o vídeo', ' ',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        youTubePlayer.play();\n    }\n});'),
  BlockDef('Views', 'ytPause', '%m.youtubeview pausar o vídeo', ' ',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        youTubePlayer.pause();\n    }\n});'),
  BlockDef('Views', 'ytSeek', '%m.youtubeview ir para o segundo %d', ' ',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        youTubePlayer.seekTo((float)({1}));\n    }\n});'),
  BlockDef('Views', 'ytMute', '%m.youtubeview sem som %b', ' ',
      '{0}.getYouTubePlayerWhenReady(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.YouTubePlayerCallback() {\n'
          '    @Override public void onYouTubePlayer(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer) {\n'
          '        if ({1}) youTubePlayer.mute(); else youTubePlayer.unMute();\n    }\n});'),
  BlockDef('Views', 'ytOnEnd', '%m.youtubeview quando o vídeo acabar', 'c',
      '{0}.addYouTubePlayerListener(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.AbstractYouTubePlayerListener() {\n'
          '    @Override public void onStateChange(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer, com.pierfrancescosoffritti.androidyoutubeplayer.core.player.PlayerConstants.PlayerState _estado) {\n'
          '        if (_estado != com.pierfrancescosoffritti.androidyoutubeplayer.core.player.PlayerConstants.PlayerState.ENDED) return;\n{s1}    }\n});'),
  BlockDef('Views', 'ytOnError', '%m.youtubeview quando o vídeo não puder tocar', 'c',
      '{0}.addYouTubePlayerListener(new com.pierfrancescosoffritti.androidyoutubeplayer.core.player.listeners.AbstractYouTubePlayerListener() {\n'
          '    @Override public void onError(com.pierfrancescosoffritti.androidyoutubeplayer.core.player.YouTubePlayer youTubePlayer, com.pierfrancescosoffritti.androidyoutubeplayer.core.player.PlayerConstants.PlayerError _erro) {\n{s1}    }\n});'),
  BlockDef('Views', 'ytVideoId', 'id do vídeo do YouTube %s', 's', r'''(" " + {0}.trim()).replaceAll("(?s)^.*(?:youtu[.]be/|[?&]v=|/shorts/|/embed/|/live/)([A-Za-z0-9_-]{11,11}).*$", "$1").trim()'''),
  BlockDef('Views', 'ytThumb', 'capa do vídeo do YouTube %s', 's', r'''("https://img.youtube.com/vi/" + (" " + {0}.trim()).replaceAll("(?s)^.*(?:youtu[.]be/|[?&]v=|/shorts/|/embed/|/live/)([A-Za-z0-9_-]{11,11}).*$", "$1").trim() + "/hqdefault.jpg")'''),
  BlockDef('Views', 'setupWithViewPager', '%m.tablayout ligar com %m.viewpager', ' ', '{0}.setupWithViewPager({1});'),
  // menu da barra do app (onCreateOptionsMenu)
  BlockDef('Views', 'menuAddItem', 'menu adicionar id %d título %s', ' ', 'menu.add(0, (int)({0}), 0, {1});'),
  BlockDef('Views', 'menuAddSubmenu', 'menu adicionar %m.submenu título %s', 'c', 'SubMenu {0} = menu.addSubMenu({1});\n{s1}'),
  BlockDef('Views', 'submenuAddItem', '%m.submenu adicionar id %d título %s', ' ', '{0}.add(0, (int)({1}), 0, {2});'),
  BlockDef('Views', 'menuClear', 'limpar menu', ' ', 'menu.clear();'),
  BlockDef('Views', 'webviewGetProgress', 'progresso de %m.webview', 'd', '(double) {0}.getProgress()'),
  // ---------------- Componentes
  BlockDef('Componentes', 'doToast', 'mensagem rápida %s', ' ', 'Toast.makeText(getApplicationContext(), {0}, Toast.LENGTH_SHORT).show();'),
  BlockDef('Componentes', 'copyToClipboard', 'copiar %s', ' ',
      '((android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("texto", {0}));'),
  BlockDef('Componentes', 'intentSetScreen', '%m.intent definir tela %m.activity', ' ', '{0}.setClass(getApplicationContext(), {1}.class);'),
  BlockDef('Componentes', 'intentPutExtra', '%m.intent extra chave %s valor %s', ' ', '{0}.putExtra({1}, {2});'),
  BlockDef('Componentes', 'intentSetAction', '%m.intent ação %m.intentAction', ' ', '{0}.setAction({1});'),
  BlockDef('Componentes', 'intentSetData', '%m.intent dados %s.intentData', ' ', '{0}.setData(Uri.parse({1}));'),
  BlockDef('Componentes', 'startActivity', 'abrir %m.intent', ' ', 'startActivity({0});'),
  BlockDef('Componentes', 'intentGetString', 'extra recebido %s', 's', '_extra({0})'),
  BlockDef('Componentes', 'fileGetData', '%m.file valor da chave %s', 's', '{0}.getString({1}, "")'),
  BlockDef('Componentes', 'fileSetData', '%m.file salvar chave %s valor %s', ' ', '{0}.edit().putString({1}, {2}).apply();'),
  BlockDef('Componentes', 'fileRemoveData', '%m.file remover chave %s', ' ', '{0}.edit().remove({1}).apply();'),
  BlockDef('Componentes', 'calendarGetNow', '%m.calendar pegar agora', ' ', '{0} = Calendar.getInstance();'),
  BlockDef('Componentes', 'calendarAdd', '%m.calendar somar %m.calendarField valor %d', ' ', '{0}.add(Calendar.{1}, (int)({2}));'),
  BlockDef('Componentes', 'calendarSet', '%m.calendar definir %m.calendarField valor %d', ' ', '{0}.set(Calendar.{1}, (int)({2}));'),
  BlockDef('Componentes', 'calendarFormat', '%m.calendar no formato %s', 's', 'new java.text.SimpleDateFormat({1}).format({0}.getTime())'),
  BlockDef('Componentes', 'calendarGetTime', '%m.calendar em ms', 'd', '(double) {0}.getTimeInMillis()'),
  BlockDef('Componentes', 'calendarSetTime', '%m.calendar definir ms %d', ' ', '{0}.setTimeInMillis((long)({1}));'),
  BlockDef('Componentes', 'calendarDiff', 'diferença %m.calendar - %m.calendar', 'd', '(double)({0}.getTimeInMillis() - {1}.getTimeInMillis())'),
  BlockDef('Componentes', 'vibratorAction', '%m.vibrator vibrar %d ms', ' ', '{0}.vibrate((long)({1}));'),
  BlockDef('Componentes', 'timerAfter', '%m.timer depois de %d ms', 'c',
      '{0} = new TimerTask() {\n    @Override public void run() {\n        runOnUiThread(new Runnable() {\n            @Override public void run() {\n{s1}            }\n        });\n    }\n};\n_timer.schedule({0}, (long)({1}));'),
  BlockDef('Componentes', 'timerEvery', '%m.timer depois de %d ms, a cada %d ms', 'c',
      '{0} = new TimerTask() {\n    @Override public void run() {\n        runOnUiThread(new Runnable() {\n            @Override public void run() {\n{s1}            }\n        });\n    }\n};\n_timer.scheduleAtFixedRate({0}, (long)({1}), (long)({2}));'),
  BlockDef('Componentes', 'timerCancel', '%m.timer cancelar', ' ', 'if ({0} != null) {0}.cancel();'),
  BlockDef('Componentes', 'dialogSetTitle', '%m.dialog título %s', ' ', '{0}.setTitle({1});'),
  BlockDef('Componentes', 'dialogSetMessage', '%m.dialog mensagem %s', ' ', '{0}.setMessage({1});'),
  BlockDef('Componentes', 'dialogOkButton', '%m.dialog botão OK %s ao tocar', 'c',
      '{0}.setPositiveButton({1}, new DialogInterface.OnClickListener() {\n    @Override public void onClick(DialogInterface _d, int _w) {\n{s1}    }\n});'),
  BlockDef('Componentes', 'dialogCancelButton', '%m.dialog botão Cancelar %s ao tocar', 'c',
      '{0}.setNegativeButton({1}, new DialogInterface.OnClickListener() {\n    @Override public void onClick(DialogInterface _d, int _w) {\n{s1}    }\n});'),
  BlockDef('Componentes', 'dialogNeutralButton', '%m.dialog botão neutro %s ao tocar', 'c',
      '{0}.setNeutralButton({1}, new DialogInterface.OnClickListener() {\n    @Override public void onClick(DialogInterface _d, int _w) {\n{s1}    }\n});'),
  BlockDef('Componentes', 'dialogShow', '%m.dialog mostrar', ' ', '{0}.create().show();'),
  BlockDef('Componentes', 'setTitle', 'título da tela %s', ' ', 'setTitle({0});'),
  BlockDef('Componentes', 'intentSetFlags', '%m.intent opção %m.intentFlags', ' ', '{0}.setFlags(Intent.FLAG_ACTIVITY_{1});'),
  BlockDef('Componentes', 'hideKeyboard', 'esconder teclado', ' ', '_teclado(false);'),
  BlockDef('Componentes', 'showKeyboard', 'mostrar teclado', ' ', '_teclado(true);'),
  BlockDef('Componentes', 'intentSetType', '%m.intent tipo %s', ' ', '{0}.setType({1});'),
  BlockDef('Componentes', 'intentRemoveExtra', '%m.intent remover extra %s', ' ', '{0}.removeExtra({1});'),
  BlockDef('Componentes', 'intentHasExtra', 'tela recebeu o extra %s', 'b', 'getIntent().hasExtra({0})'),
  BlockDef('Componentes', 'startActivityWithChooser', 'abrir %m.intent com escolha de app %s', ' ', 'startActivity(Intent.createChooser({0}, {1}));'),
  BlockDef('Componentes', 'fileContainsData', '%m.file tem a chave %s', 'b', '{0}.contains({1})'),
  // MediaPlayer (música/som longo)
  BlockDef('Componentes', 'mediaplayerCreate', '%m.mediaplayer carregar som %m.sound', ' ',
      'if ({0} != null) {0}.release();\n{0} = MediaPlayer.create(getApplicationContext(), R.raw.{1});'),
  BlockDef('Componentes', 'mediaplayerStart', '%m.mediaplayer tocar', ' ', 'if ({0} != null) {0}.start();'),
  BlockDef('Componentes', 'mediaplayerPause', '%m.mediaplayer pausar', ' ', 'if ({0} != null && {0}.isPlaying()) {0}.pause();'),
  BlockDef('Componentes', 'mediaplayerSeek', '%m.mediaplayer ir para %d ms', ' ', 'if ({0} != null) {0}.seekTo((int)({1}));'),
  BlockDef('Componentes', 'mediaplayerGetCurrent', 'posição atual (ms) de %m.mediaplayer', 'd', '({0} == null ? 0 : (double) {0}.getCurrentPosition())'),
  BlockDef('Componentes', 'mediaplayerGetDuration', 'duração (ms) de %m.mediaplayer', 'd', '({0} == null ? 0 : (double) {0}.getDuration())'),
  BlockDef('Componentes', 'mediaplayerIsPlaying', '%m.mediaplayer está tocando', 'b', '({0} != null && {0}.isPlaying())'),
  BlockDef('Componentes', 'mediaplayerSetLooping', '%m.mediaplayer repetir sem parar %b', ' ', 'if ({0} != null) {0}.setLooping({1});'),
  BlockDef('Componentes', 'mediaplayerIsLooping', '%m.mediaplayer está repetindo', 'b', '({0} != null && {0}.isLooping())'),
  BlockDef('Componentes', 'mediaplayerReset', '%m.mediaplayer reiniciar', ' ', 'if ({0} != null) {0}.reset();'),
  BlockDef('Componentes', 'mediaplayerRelease', '%m.mediaplayer liberar', ' ', 'if ({0} != null) {\n    {0}.release();\n    {0} = null;\n}'),
  // SoundPool (efeitos curtos)
  BlockDef('Componentes', 'soundpoolCreate', '%m.soundpool criar com até %d sons ao mesmo tempo', ' ',
      '{0} = new SoundPool((int)({1}), AudioManager.STREAM_MUSIC, 0);'),
  BlockDef('Componentes', 'soundpoolLoad', 'id do som: %m.soundpool carregar %m.sound', 'd', '(double) {0}.load(getApplicationContext(), R.raw.{1}, 1)'),
  BlockDef('Componentes', 'soundpoolStreamPlay', 'id da reprodução: %m.soundpool tocar som %d repetir %d vez(es)', 'd',
      '(double) {0}.play((int)({1}), 1.0f, 1.0f, 1, (int)({2}), 1.0f)'),
  BlockDef('Componentes', 'soundpoolStreamStop', '%m.soundpool parar reprodução %d', ' ', '{0}.stop((int)({1}));'),
  // ObjectAnimator (animação)
  BlockDef('Componentes', 'objectanimatorSetTarget', '%m.objectanimator animar %m.view', ' ', '{0}.setTarget({1});'),
  BlockDef('Componentes', 'objectanimatorSetProperty', '%m.objectanimator propriedade %m.animatorproperty', ' ', '{0}.setPropertyName("{1}");'),
  BlockDef('Componentes', 'objectanimatorSetValue', '%m.objectanimator até o valor %d', ' ', '{0}.setFloatValues((float)({1}));'),
  BlockDef('Componentes', 'objectanimatorSetFromTo', '%m.objectanimator de %d até %d', ' ', '{0}.setFloatValues((float)({1}), (float)({2}));'),
  BlockDef('Componentes', 'objectanimatorSetDuration', '%m.objectanimator duração %d ms', ' ', '{0}.setDuration((long)({1}));'),
  BlockDef('Componentes', 'objectanimatorSetRepeatMode', '%m.objectanimator modo de repetir %m.aniRepeatMode', ' ', '{0}.setRepeatMode(ValueAnimator.{1});'),
  BlockDef('Componentes', 'objectanimatorSetRepeatCount', '%m.objectanimator repetir %d vez(es)', ' ', '{0}.setRepeatCount((int)({1}));'),
  BlockDef('Componentes', 'objectanimatorSetInterpolator', '%m.objectanimator movimento %m.aniInterpolator', ' ', '{0}.setInterpolator({1});'),
  BlockDef('Componentes', 'objectanimatorStart', '%m.objectanimator começar', ' ', '{0}.start();'),
  BlockDef('Componentes', 'objectanimatorCancel', '%m.objectanimator cancelar', ' ', '{0}.cancel();'),
  BlockDef('Componentes', 'objectanimatorIsRunning', '%m.objectanimator está rodando', 'b', '{0}.isRunning()'),
  // TextToSpeech (falar)
  BlockDef('Componentes', 'textToSpeechSpeak', '%m.tts falar %s', ' ', '{0}.speak({1}, TextToSpeech.QUEUE_ADD, null);'),
  BlockDef('Componentes', 'textToSpeechSetPitch', '%m.tts tom da voz %d', ' ', '{0}.setPitch((float)({1}));'),
  BlockDef('Componentes', 'textToSpeechSetSpeechRate', '%m.tts velocidade da voz %d', ' ', '{0}.setSpeechRate((float)({1}));'),
  BlockDef('Componentes', 'textToSpeechIsSpeaking', '%m.tts está falando', 'b', '{0}.isSpeaking()'),
  BlockDef('Componentes', 'textToSpeechStop', '%m.tts parar de falar', ' ', '{0}.stop();'),
  BlockDef('Componentes', 'textToSpeechShutdown', '%m.tts desligar', ' ', '{0}.shutdown();'),
  // SpeechToText (ouvir)
  BlockDef('Componentes', 'speechToTextStartListening', '%m.stt começar a ouvir', ' ',
      'if (_podeOuvir()) {\n    Intent _fala{u} = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);\n    _fala{u}.putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, getPackageName());\n    _fala{u}.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);\n    _fala{u}.putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault());\n    {0}.startListening(_fala{u});\n}'),
  BlockDef('Componentes', 'speechToTextStopListening', '%m.stt parar de ouvir', ' ', '{0}.stopListening();'),
  BlockDef('Componentes', 'speechToTextShutdown', '%m.stt desligar', ' ', '{0}.cancel();\n{0}.destroy();'),
  // RequestNetwork (internet, como o do Sketchware)
  BlockDef('Componentes', 'requestnetworkSetParams', '%m.requestnetwork parâmetros %m.varMap tipo %m.requestType', ' ',
      '{0}.setParams({1}, RequestNetworkController.{2});'),
  BlockDef('Componentes', 'requestnetworkSetHeaders', '%m.requestnetwork cabeçalhos %m.varMap', ' ', '{0}.setHeaders({1});'),
  BlockDef('Componentes', 'requestnetworkStartRequestNetwork', '%m.requestnetwork pedir método %m.method url %s tag %s', ' ',
      '{0}.startRequestNetwork({1}, {2}, {3}, _{0}_request_listener);'),
  // FilePicker (escolher arquivos)
  BlockDef('Componentes', 'filepickerstartpickfiles', '%m.filepicker escolher arquivos', ' ', 'startActivityForResult({0}, _REQ_{0});'),
  // ---------------- Arquivos
  BlockDef('Arquivos', 'getExternalStorageDir', 'pasta do armazenamento', 's', 'Environment.getExternalStorageDirectory().getAbsolutePath()'),
  BlockDef('Arquivos', 'getPackageDataDir', 'pasta de dados do app', 's', 'getExternalFilesDir(null).getAbsolutePath()'),
  BlockDef('Arquivos', 'fileutilread', 'ler arquivo %s', 's', '_lerArquivo({0})'),
  BlockDef('Arquivos', 'fileutilwrite', 'escrever %s no arquivo %s', ' ', '_escreverArquivo({1}, {0});'),
  BlockDef('Arquivos', 'fileutilisexist', 'existe %s', 'b', 'new java.io.File({0}).exists()'),
  BlockDef('Arquivos', 'fileutilisfile', '%s é arquivo', 'b', 'new java.io.File({0}).isFile()'),
  BlockDef('Arquivos', 'fileutilisdir', '%s é pasta', 'b', 'new java.io.File({0}).isDirectory()'),
  BlockDef('Arquivos', 'fileutilmakedir', 'criar pasta %s', ' ', 'new java.io.File({0}).mkdirs();'),
  BlockDef('Arquivos', 'fileutildelete', 'apagar %s', ' ', '_apagar(new java.io.File({0}));'),
  BlockDef('Arquivos', 'fileutillength', 'tamanho do arquivo %s', 'd', '(double) new java.io.File({0}).length()'),
  BlockDef('Arquivos', 'fileutilGetLastSegmentPath', 'nome do arquivo em %s', 's', 'new java.io.File({0}).getName()'),
  BlockDef('Arquivos', 'fileutilEndsWith', '%s termina com %s', 'b', '{0}.endsWith({1})'),
  BlockDef('Arquivos', 'fileutilcopy', 'copiar arquivo %s para %s', ' ', '_escreverArquivo({1}, _lerArquivo({0}));'),
  BlockDef('Arquivos', 'fileutilmove', 'mover arquivo %s para %s', ' ', 'new java.io.File({0}).renameTo(new java.io.File({1}));'),
  BlockDef('Arquivos', 'fileutillistdir', 'arquivos da pasta %s para %m.listStr', ' ', '{1}.clear();\n_listarPasta({0}, {1});'),
  BlockDef('Arquivos', 'getPublicDir', 'pasta pública %m.directoryType', 's', 'Environment.getExternalStoragePublicDirectory(Environment.{0}).getAbsolutePath()'),
  BlockDef('Arquivos', 'fileutilStartsWith', '%s começa com %s', 'b', '{0}.startsWith({1})'),
  BlockDef('Arquivos', 'getJpegRotate', 'rotação da foto JPEG %s', 'd', '_rotacaoJpeg({0})'),
  // ---- blocos do núcleo do Sketchware Pro (a/a/a/Fx.java) que faltavam ----
  BlockDef('Arquivos', 'resizeBitmapFileRetainRatio', 'redimensionar imagem mantendo proporção de %s para %s tamanho máx %d', ' ',
      'FileUtil.resizeBitmapFileRetainRatio({0}, {1}, (int)({2}));'),
  BlockDef('Arquivos', 'resizeBitmapFileToSquare', 'redimensionar imagem quadrada de %s para %s tamanho máx %d', ' ',
      'FileUtil.resizeBitmapFileToSquare({0}, {1}, (int)({2}));'),
  BlockDef('Arquivos', 'resizeBitmapFileToCircle', 'imagem em círculo de %s para %s', ' ', 'FileUtil.resizeBitmapFileToCircle({0}, {1});'),
  BlockDef('Arquivos', 'resizeBitmapFileWithRoundedBorder', 'imagem com cantos redondos de %s para %s arredondar %d', ' ',
      'FileUtil.resizeBitmapFileWithRoundedBorder({0}, {1}, (int)({2}));'),
  // mesma ordem do Pro: o 3º campo vai como altura e o 4º como largura
  BlockDef('Arquivos', 'cropBitmapFileFromCenter', 'cortar imagem no centro de %s para %s largura %d altura %d', ' ',
      'FileUtil.cropBitmapFileFromCenter({0}, {1}, (int)({3}), (int)({2}));'),
  BlockDef('Arquivos', 'rotateBitmapFile', 'girar imagem de %s para %s ângulo %d', ' ', 'FileUtil.rotateBitmapFile({0}, {1}, (float)({2}));'),
  BlockDef('Arquivos', 'scaleBitmapFile', 'escalar imagem de %s para %s x %d y %d', ' ', 'FileUtil.scaleBitmapFile({0}, {1}, (float)({2}), (float)({3}));'),
  BlockDef('Arquivos', 'skewBitmapFile', 'inclinar imagem de %s para %s x %d y %d', ' ', 'FileUtil.skewBitmapFile({0}, {1}, (float)({2}), (float)({3}));'),
  BlockDef('Arquivos', 'setBitmapFileColorFilter', 'filtro de cor na imagem de %s para %s cor %m.color', ' ',
      'FileUtil.setBitmapFileColorFilter({0}, {1}, {2});'),
  BlockDef('Arquivos', 'setBitmapFileBrightness', 'brilho da imagem de %s para %s valor %d', ' ',
      'FileUtil.setBitmapFileBrightness({0}, {1}, (float)({2}));'),
  BlockDef('Arquivos', 'setBitmapFileContrast', 'contraste da imagem de %s para %s valor %d', ' ',
      'FileUtil.setBitmapFileContrast({0}, {1}, (float)({2}));'),
  BlockDef('Views', 'calendarViewGetDate', '%m.calendarview data (ms)', 'd', '{0}.getDate()'),
  BlockDef('Views', 'calendarViewSetDate', '%m.calendarview mudar data %d ms', ' ', '{0}.setDate((long)({1}), true, true);'),
  BlockDef('Views', 'calendarViewSetMinDate', '%m.calendarview data mínima %d ms', ' ', '{0}.setMinDate((long)({1}));'),
  BlockDef('Views', 'calnedarViewSetMaxDate', '%m.calendarview data máxima %d ms', ' ', '{0}.setMaxDate((long)({1}));'),
  BlockDef('Operadores', 'getResStr', 'texto do recurso R.string. %s.inputOnly', 's', 'getString(R.string.{0})'),
  BlockDef('Componentes', 'fileSetFileName', '%m.file usar o arquivo %s', ' ', '{0} = getApplicationContext().getSharedPreferences({1}, Activity.MODE_PRIVATE);'),
  BlockDef('Views', 'fabSize', 'FAB tamanho %m.fabsize', ' ',
      'if (_fab != null) { int _t{u} = (int) (("MINI".equals("{0}") ? 40 : 56) * getResources().getDisplayMetrics().density); '
          '_fab.getLayoutParams().width = _t{u}; _fab.getLayoutParams().height = _t{u}; _fab.requestLayout(); }'),
  // no Pro abre o DatePickerFragment (AndroidX); aqui abre o DatePickerDialog do componente, sem biblioteca
  BlockDef('Componentes', 'datePickerDialogShow', 'DatePickerDialog mostrar', ' ', '_datePickerDialogShow();'),
  // BottomSheet: um layout da tela (extra = id dele) abre num painel que sobe de baixo
  BlockDef('Componentes', 'bottomSheetShow', '%m.bottomsheet mostrar', ' ', '{0}.show();'),
  BlockDef('Componentes', 'bottomSheetDismiss', '%m.bottomsheet fechar', ' ', '{0}.dismiss();'),
  BlockDef('Componentes', 'bottomSheetSetCancelable', '%m.bottomsheet fecha ao tocar fora %b', ' ',
      '{0}.setCancelable({1});\n{0}.setCanceledOnTouchOutside({1});'),
  BlockDef('Componentes', 'bottomSheetIsShowing', '%m.bottomsheet está aberto?', 'b', '{0}.isShowing()'),
  // Menu flutuante (mod menu): bolinha arrastável que abre um layout da tela (extra = id|apps)
  BlockDef('Componentes', 'floatingMenuShow', '%m.floatingmenu mostrar', ' ', '{0}.show();'),
  BlockDef('Componentes', 'floatingMenuHide', '%m.floatingmenu esconder', ' ', '{0}.hide();'),
  BlockDef('Componentes', 'floatingMenuExpand', '%m.floatingmenu abrir painel', ' ', '{0}.expand();'),
  BlockDef('Componentes', 'floatingMenuCollapse', '%m.floatingmenu fechar painel', ' ', '{0}.collapse();'),
  BlockDef('Componentes', 'floatingMenuSetText', '%m.floatingmenu texto da bolinha %s', ' ', '{0}.setBubbleText({1});'),
  BlockDef('Componentes', 'floatingMenuSetColor', '%m.floatingmenu cor da bolinha %m.color', ' ', '{0}.setBubbleColor({1});'),
  BlockDef('Componentes', 'floatingMenuIsShowing', '%m.floatingmenu está na tela?', 'b', '{0}.isShowing()'),
  BlockDef('Componentes', 'floatingMenuIsOpen', '%m.floatingmenu painel aberto?', 'b', '{0}.isOpen()'),
  // blocos de comando do Pro: não viram código no lugar, mudam o resto do app (manifesto, campos, onCreate)
  BlockDef('Componentes', 'addPermission', 'Permissão: pedir %m.Permission', ' ', ''),
  BlockDef('Componentes', 'removePermission', 'Permissão: tirar %m.Permission', ' ', ''),
  BlockDef('Componentes', 'addCustomVariable', 'Variável Java: declarar %s.inputOnly', ' ', ''),
  BlockDef('Componentes', 'addInitializer', 'Ao abrir: código inicial %s.inputOnly', ' ', ''),
  // Command Block do Pro injeta o código numa referência do Java; aqui o código de dentro fica no lugar do bloco
  BlockDef('Operadores', 'CommandBlockJava', 'Java Command Block: reference %s distance %d frontend %d backend %d command %m.Command', 'c', '{s1}'),
  BlockDef('Operadores', 'CommandBlockXML', 'XML Command Block: reference %s distance %d frontend %d backend %d command %m.Command xml name %s.inputOnly', 'c', ''),
];

/// Blocos do YouTube que o Sketchware Pro não tem (vão no .swb como blocos personalizados).
const youtubeOwnOps = {'ytPlay', 'ytPause', 'ytSeek', 'ytMute', 'ytOnEnd', 'ytOnError', 'ytVideoId', 'ytThumb'};

final blockDefByOp = {for (final d in blockDefs) d.op: d};

/// Categoria dos blocos criados pelo usuário/IA.
const myBlocksCategory = 'Meus blocos';
const myBlocksColor = 0xFF8A55D7;

/// Blocos personalizados do projeto aberto (registrados por [useProjectBlocks]).
final customBlockDefs = <String, BlockDef>{};

/// Bloco novo criado pelo usuário ou pela IA (fica salvo no projeto).
/// Java usa {0}, {1}... para os parâmetros e {s1} para os blocos de dentro (tipo 'c').
class CustomBlock {
  CustomBlock({required this.name, required this.spec, this.type = ' ', this.java = '', this.color = myBlocksColor});
  String name; // vira o op (ex.: mostrarAlerta)
  String spec; // ex.: 'alerta título %s mensagem %s'
  String type; // ' ', 'c', 's', 'd', 'b'
  String java;
  int color;

  /// Nome ao criar aqui (os importados do Sketchware podem ter espaços).
  static final simpleName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,40}$');
  static final validName = RegExp(r'^[^\s"\\{}%][^"\\\n{}%]{0,60}$');
  static const types = {' ': 'Comando', 'c': 'Com encaixe (blocos dentro)', 's': 'Valor texto', 'd': 'Valor número', 'b': 'Condição'};

  BlockDef get def => BlockDef(myBlocksCategory, name, spec, type, java);

  factory CustomBlock.fromJson(Map<String, dynamic> j) => CustomBlock(
        name: '${j['name'] ?? ''}',
        spec: '${j['spec'] ?? ''}',
        type: types.containsKey(j['type']) ? '${j['type']}' : ' ',
        java: '${j['java'] ?? ''}',
        color: (j['color'] as num?)?.toInt() ?? myBlocksColor,
      );
  Map<String, dynamic> toJson() => {'name': name, 'spec': spec, 'type': type, 'java': java, 'color': color};

  /// Problema na definição (null = ok).
  String? get problem {
    if (!validName.hasMatch(name)) return 'Nome: use letras, números e _ (começando com letra).';
    if (blockDefByOp.containsKey(name) || name == 'getVar' || name == 'getArg' || name == 'javaOff') {
      return 'Já existe um bloco "$name".';
    }
    if (spec.trim().isEmpty) return 'Escreva o texto do bloco.';
    if (java.trim().isEmpty) return 'Escreva o código Java.';
    final n = def.params.length;
    for (final m in RegExp(r'\{(\d+)\}').allMatches(java)) {
      if (int.parse(m.group(1)!) >= n) return 'O código usa {${m.group(1)}}, mas o bloco só tem $n parâmetro(s).';
    }
    if (type == 'c' && !java.contains('{s1}')) return 'Bloco com encaixe precisa de {s1} no código.';
    return null;
  }
}

final _customColors = <String, int>{};

/// Cor escolhida para um bloco personalizado (null = não é personalizado).
int? customBlockColor(String op) => customBlockDefs.containsKey(op) ? (_customColors[op] ?? myBlocksColor) : null;

/// Registra os blocos personalizados do projeto (chame ao abrir/gerar).
void useProjectBlocks(List<CustomBlock> list) {
  customBlockDefs
    ..clear()
    ..addAll({for (final c in list) if (!blockDefByOp.containsKey(c.name)) c.name: c.def});
  _customColors
    ..clear()
    ..addAll({for (final c in list) c.name: c.color});
}

BlockDef? findBlockDef(String op) => blockDefByOp[op] ?? customBlockDefs[op] ?? sketchwareProBlockDefs[op];

/// Blocos extras do Sketchware Pro (lista oficial, ver sketchware_pro_blocks.dart) que o Criador
/// reconhece ao importar. O código Java é o mesmo do Sketchware Pro (formato %s → {0}, {1}…).
final Map<String, BlockDef> sketchwareProBlockDefs = {
  for (final (op, cat, spec, type, code, _) in sketchwareProExtraBlocks)
    if (code.isNotEmpty && type != 'h') op: BlockDef(cat, op, spec, _swType(type), swFormatToJava(code, BlockDef.specToken.allMatches(spec).length, _swType(type))),
};

String _swType(String t) => switch (t) {
      'v' || 'p' || 'l' || 'a' => 's', // view, objeto, lista e mapa entram como valor (código cru)
      '' => ' ',
      _ => t,
    };

/// Código no formato do Sketchware Pro (String.format: %s, %1$s, %%) → modelo do Criador ({0}, {1}, {s1}, {s2}).
String swFormatToJava(String code, int params, String type) {
  var seq = 0;
  return code.replaceAllMapped(RegExp(r'%%|%(\d+)\$s|%s'), (m) {
    if (m.group(0) == '%%') return '%';
    final i = m.group(1) != null ? int.parse(m.group(1)!) - 1 : seq++;
    if (i < params) return '{$i}';
    if (i == params && (type == 'c' || type == 'e')) return '{s1}';
    return type == 'e' && i == params + 1 ? '{s2}' : '';
  });
}

/// Parâmetro de "More Block": %s.nome, %d.nome, %b.nome, %m.tipo.nome.
final moreBlockParam = RegExp(r'%(m\.[A-Za-z0-9_]+|[sdb])\.([A-Za-z0-9_]+)');

/// Texto do More Block sem os nomes dos parâmetros ("mostrar %s.texto" -> "mostrar %s").
String moreBlockSpec(String spec) => spec.replaceAllMapped(moreBlockParam, (m) => '%${m.group(1)}');

const moreBlocksCategory = 'More Blocks';

/// Marca na lista de argumentos de um evento: "estou no corpo de um More Block que devolve X" ('' = nada).
const funcReturnMarker = '@return:';

/// O que o More Block devolve, se a lista de argumentos for do corpo de um (null = não é More Block).
String? funcReturnOf(List<String> args) {
  for (final a in args) {
    if (a.startsWith(funcReturnMarker)) return a.substring(funcReturnMarker.length);
  }
  return null;
}

/// Argumentos de verdade (sem a marca do More Block).
List<String> realArgs(List<String> args) => [for (final a in args) if (!a.startsWith(funcReturnMarker)) a];
const moreBlocksColor = 0xFF8A55D7;

/// Um bloco colocado no projeto.
class Block {
  Block({required this.op, List<Object?>? params, this.spec = '', this.type = '', List<AppAction>? sub1, List<AppAction>? sub2})
      : params = params ?? [],
        sub1 = sub1 ?? [],
        sub2 = sub2 ?? [];

  String op;

  /// Cada item é String (valor digitado) ou Block (bloco de valor encaixado).
  List<Object?> params;

  /// Para blocos importados sem definição aqui (mostrados como "não suportado") e para
  /// getVar/getArg (o nome fica no spec).
  String spec;
  String type;
  List<AppAction> sub1;
  List<AppAction> sub2;

  BlockDef? get def =>
      findBlockDef(op) ??
      (op == 'definedFunc' ? BlockDef(moreBlocksCategory, 'definedFunc', moreBlockSpec(spec), type.trim().isEmpty ? ' ' : type.trim(), '') : null);

  /// Nome do More Block chamado (primeira palavra do texto).
  String get funcName => spec.trim().split(RegExp(r'\s+')).first;
  String get blockType => def?.type ?? type;
  String get blockSpec => def?.spec ?? spec;

  /// Texto mostrado na peça: a tradução do usuário, se houver (o código não muda).
  String get shownSpec => op == 'definedFunc' ? blockSpec : blockLabel(op, blockSpec);

  factory Block.of(BlockDef d) => Block(op: d.op, params: [for (final t in d.params) _defaultValue(t)]);

  /// Chamada de um More Block (spec com nomes, ex.: "tamanho %m.view.alvo %d.largura").
  factory Block.func(String spec, {String returns = ''}) {
    final type = returns.isEmpty ? ' ' : returns;
    final d = BlockDef(moreBlocksCategory, 'definedFunc', moreBlockSpec(spec), type, '');
    return Block(op: 'definedFunc', spec: spec, type: type, params: [for (final t in d.params) _defaultValue(t)]);
  }

  /// "devolver" dentro de um More Block que devolve valor ([returns] = b, d ou s).
  factory Block.funcReturn(String returns) => switch (returns) {
        'b' => Block(op: 'funcReturnBool', params: ['true']),
        'd' => Block(op: 'funcReturnNum', params: ['0']),
        's' => Block(op: 'funcReturnStr', params: ['']),
        _ => Block(op: 'funcReturnVoid'),
      };

  /// Valor de um campo vazio do tipo [t] (ex.: depois de tirar o bloco que estava encaixado nele).
  static String emptyParam(String t) => _defaultValue(t);

  static String _defaultValue(String t) => switch (t) {
        'd' => '0',
        'b' => 'true',
        'm.visible' => 'VISIBLE',
        'm.color' => '0xFF000000',
        'm.calendarField' => 'DAY_OF_MONTH',
        'm.intentAction' => 'ACTION_VIEW',
        _ => '',
      };

  /// Bloco de valor para ler uma variável.
  factory Block.variable(String name, String type) => Block(op: 'getVar', spec: name, type: type);

  factory Block.fromJson(Map<String, dynamic> j) => Block(
        op: '${j['op'] ?? ''}',
        spec: '${j['spec'] ?? ''}',
        type: '${j['type'] ?? ''}',
        params: [
          for (final p in (j['p'] as List? ?? const []))
            p is Map ? Block.fromJson(Map<String, dynamic>.from(p)) : (p == null ? '' : '$p'),
        ],
        sub1: _acts(j['s1']),
        sub2: _acts(j['s2']),
      );

  static List<AppAction> _acts(Object? v) =>
      (v as List? ?? const []).whereType<Map>().map((m) => AppAction.fromJson(Map<String, dynamic>.from(m))).toList();

  Map<String, dynamic> toJson() => {
        'op': op,
        if (spec.isNotEmpty) 'spec': spec,
        if (type.isNotEmpty) 'type': type,
        if (params.isNotEmpty) 'p': [for (final p in params) p is Block ? p.toJson() : p],
        if (sub1.isNotEmpty) 's1': sub1.map((a) => a.toJson()).toList(),
        if (sub2.isNotEmpty) 's2': sub2.map((a) => a.toJson()).toList(),
      };

  Block copy() => Block.fromJson(toJson());

  /// Texto do bloco com os valores (para mostrar).
  String render() {
    if (op == 'getVar' || op == 'getArg') return spec;
    final sp = shownSpec;
    if (sp.isEmpty) return op;
    var i = 0;
    return sp.replaceAllMapped(BlockDef.specToken, (m) {
      final v = i < params.length ? params[i] : null;
      i++;
      if (v is Block) return '(${v.render()})';
      final s = '${v ?? ''}';
      return s.isEmpty ? '[ ]' : '[$s]';
    });
  }
}

/// Formato da peça de valor [b]: 's' texto (retângulo), 'd' número (arredondado), 'b' condição (losango); '' se não é valor.
String reporterKind(Block b) {
  final t = b.blockType.trim();
  return t == 's' || t == 'd' || t == 'b' ? t : '';
}

/// O campo [tok] (%s, %d, %b...) aceita a peça de valor [b]? Como no Sketchware, só quando o formato é o mesmo:
/// retângulo no campo de texto, arredondado no de número, losango no de condição. Campos de escolha (setinha)
/// e de código cru não recebem peças.
bool slotAccepts(String tok, Block b) {
  final k = reporterKind(b);
  if (k.isEmpty || tok.startsWith('m.') || tok == 's.inputOnly') return false;
  if (tok == 'b' || tok == 'd') return k == tok;
  return tok.startsWith('s') && k == 's';
}

/// [inner] é [outer] ou está encaixado dentro dele (não dá para pôr uma peça dentro dela mesma).
bool blockContains(Block outer, Block inner) {
  if (identical(outer, inner)) return true;
  for (final p in outer.params) {
    if (p is Block && blockContains(p, inner)) return true;
  }
  return false;
}

/// Variáveis, listas e componentes (não visuais) de uma tela.
enum VarKind {
  boolean('Verdadeiro/falso', 'varBool', 'b'),
  number('Número', 'varInt', 'd'),
  string('Texto', 'varStr', 's'),
  map('Mapa', 'varMap', ''),
  listNum('Lista de números', 'listInt', ''),
  listStr('Lista de textos', 'listStr', ''),
  listMap('Lista de mapas', 'listMap', ''),
  intent('Intent (abrir tela)', 'intent', ''),
  file('Dados salvos (SharedPreferences)', 'file', ''),
  dialog('Diálogo', 'dialog', ''),
  timer('Temporizador', 'timer', ''),
  calendar('Calendário', 'calendar', ''),
  vibrator('Vibração', 'vibrator', ''),
  mediaPlayer('MediaPlayer (música)', 'mediaplayer', ''),
  soundPool('SoundPool (efeitos sonoros)', 'soundpool', ''),
  objectAnimator('ObjectAnimator (animação)', 'objectanimator', ''),
  textToSpeech('TextToSpeech (falar texto)', 'tts', ''),
  speechToText('SpeechToText (ouvir voz)', 'stt', ''),
  requestNetwork('RequestNetwork (internet)', 'requestnetwork', ''),
  filePicker('FilePicker (escolher arquivos)', 'filepicker', ''),
  firebase('Firebase Database (banco online)', 'firebase', ''),
  firebaseAuth('Firebase Auth (login)', 'firebaseauth', ''),
  firebaseStorage('Firebase Storage (arquivos online)', 'firebasestorage', ''),
  gyroscope('Giroscópio (sensor de rotação)', 'gyroscope', ''),
  bluetooth('BluetoothConnect (Bluetooth)', 'bluetoothconnect', ''),
  locationManager('LocationManager (localização)', 'locationmanager', ''),
  camera('Camera (tirar foto)', 'camera', ''),
  progressDialog('ProgressDialog (carregando)', 'progressdialog', ''),
  datePickerDialog('DatePickerDialog (escolher data)', 'datepickerdialog', ''),
  timePickerDialog('TimePickerDialog (escolher hora)', 'timepickerdialog', ''),
  bottomSheet('BottomSheet (painel de baixo)', 'bottomsheet', ''),
  floatingMenu('Menu flutuante (mod menu)', 'floatingmenu', ''),
  fragmentAdapter('FragmentAdapter (páginas com Fragments)', 'fragmentAdapter', ''),
  custom('Declaração Java', 'custom', '');

  const VarKind(this.label, this.menu, this.reporter);
  final String label;
  final String menu; // %m.<menu>
  final String reporter; // tipo do bloco de leitura ('' = não tem)

  static VarKind from(Object? v) => VarKind.values.firstWhere((k) => k.name == v, orElse: () => VarKind.string);

  /// Componentes (não-visuais) com eventos próprios, como no Sketchware.
  List<VarEvent> get events => switch (this) {
        VarKind.objectAnimator => const [
            VarEvent('onAnimationStart', 'Ao começar a animação'),
            VarEvent('onAnimationEnd', 'Ao terminar a animação'),
            VarEvent('onAnimationCancel', 'Ao cancelar a animação'),
          ],
        VarKind.speechToText => const [
            VarEvent('onSpeechResult', 'Ao entender a fala', {'result': ('_result', 's')}),
            VarEvent('onSpeechError', 'Ao dar erro ao ouvir', {'errorMessage': ('_errorMessage', 's')}),
          ],
        VarKind.requestNetwork => const [
            VarEvent('onResponse', 'Ao receber a resposta',
                {'tag': ('_tag', 's'), 'response': ('_response', 's'), 'responseHeaders': ('_responseHeaders', '')}),
            VarEvent('onErrorResponse', 'Ao dar erro de internet', {'tag': ('_tag', 's'), 'message': ('_message', 's')}),
          ],
        VarKind.filePicker => const [
            VarEvent('onFilesPicked', 'Ao escolher arquivos', {'filePath': ('_filePath', '')}),
            VarEvent('onFilesPickedCancel', 'Ao cancelar a escolha'),
          ],
        VarKind.firebase => const [
            VarEvent('onChildAdded', 'Ao chegar um item novo', {'childKey': ('_childKey', 's'), 'childValue': ('_childValue', '')}),
            VarEvent('onChildChanged', 'Ao mudar um item', {'childKey': ('_childKey', 's'), 'childValue': ('_childValue', '')}),
            VarEvent('onChildRemoved', 'Ao apagar um item', {'childKey': ('_childKey', 's'), 'childValue': ('_childValue', '')}),
            VarEvent('onCancelled', 'Ao dar erro no banco', {'errorCode': ('_errorCode', 'd'), 'errorMessage': ('_errorMessage', 's')}),
          ],
        VarKind.firebaseAuth => const [
            VarEvent('onCreateUserComplete', 'Ao terminar de criar a conta', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onSignInUserComplete', 'Ao terminar de entrar', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onResetPasswordEmailSent', 'Ao enviar o e-mail de nova senha', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onEmailVerificationSent', 'Ao enviar o e-mail de verificação', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onUpdateEmailComplete', 'Ao terminar de mudar o e-mail', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onUpdatePasswordComplete', 'Ao terminar de mudar a senha', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onUpdateProfileComplete', 'Ao terminar de mudar nome/foto', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onDeleteUserComplete', 'Ao terminar de apagar a conta', {'success': ('_success', 'b'), 'errorMessage': ('_errorMessage', 's')}),
          ],
        VarKind.gyroscope => const [
            VarEvent('onSensorChanged', 'Ao girar o aparelho', {'x': ('_x', 'd'), 'y': ('_y', 'd'), 'z': ('_z', 'd')}),
          ],
        VarKind.bluetooth => const [
            VarEvent('onConnected', 'Ao conectar', {'tag': ('_tag', 's'), 'deviceData': ('_deviceData', '')}),
            VarEvent('onDataReceived', 'Ao receber dados', {'tag': ('_tag', 's'), 'data': ('_data', 's')}),
            VarEvent('onDataSent', 'Ao enviar dados', {'tag': ('_tag', 's'), 'data': ('_data', 's')}),
            VarEvent('onConnectionError', 'Ao dar erro na conexão',
                {'tag': ('_tag', 's'), 'connectionState': ('_connectionState', 's'), 'errorMessage': ('_errorMessage', 's')}),
            VarEvent('onConnectionStopped', 'Ao parar a conexão', {'tag': ('_tag', 's')}),
          ],
        VarKind.locationManager => const [
            VarEvent('onLocationChanged', 'Ao mudar a localização', {'lat': ('_lat', 'd'), 'lng': ('_lng', 'd'), 'acc': ('_acc', 'd')}),
          ],
        VarKind.camera => const [
            VarEvent('onPictureTaken', 'Ao tirar a foto', {'filePath': ('_filePath', 's')}),
            VarEvent('onPictureTakenCancel', 'Ao cancelar a foto'),
          ],
        VarKind.datePickerDialog => const [
            VarEvent('onDateSet', 'Ao escolher a data', {'year': ('_year', 'd'), 'month': ('_month', 'd'), 'day': ('_day', 'd')}),
          ],
        VarKind.timePickerDialog => const [
            VarEvent('onTimeSet', 'Ao escolher a hora', {'hour': ('_hour', 'd'), 'minute': ('_minute', 'd')}),
          ],
        VarKind.fragmentAdapter => const [
            VarEvent('onTabAdded', 'Título de cada página (use "devolver título")', {'position': ('_position', 'd'), '@titulo': ('', '')}),
            VarEvent('onFragmentAdded', 'Fragment de cada página (use "devolver Fragment")', {'position': ('_position', 'd'), '@fragment': ('', '')}),
          ],
        VarKind.bottomSheet => const [VarEvent('onDismiss', 'Ao fechar o painel')],
        VarKind.floatingMenu => const [VarEvent('onOpen', 'Ao abrir o menu'), VarEvent('onClose', 'Ao fechar o menu')],
        VarKind.firebaseStorage => const [
            VarEvent('onUploadProgress', 'Ao enviar (progresso)', {'progressValue': ('_progressValue', 'd')}),
            VarEvent('onDownloadProgress', 'Ao baixar (progresso)', {'progressValue': ('_progressValue', 'd')}),
            VarEvent('onUploadSuccess', 'Ao terminar de enviar', {'downloadUrl': ('_downloadUrl', 's')}),
            VarEvent('onDownloadSuccess', 'Ao terminar de baixar', {'totalByteCount': ('_totalByteCount', 'd')}),
            VarEvent('onDeleteSuccess', 'Ao apagar o arquivo'),
            VarEvent('onFailure', 'Ao dar erro no Storage', {'message': ('_message', 's')}),
          ],
        _ => const [],
      };

  bool get isFirebase => this == VarKind.firebase || this == VarKind.firebaseAuth || this == VarKind.firebaseStorage;

  /// É um componente (aparece em "Componentes" e não como variável comum).
  bool get isComponent => index >= VarKind.intent.index && this != VarKind.custom;
}

/// Evento de um componente não-visual: nome no Sketchware, rótulo e parâmetros (nome -> variável Java, tipo).
class VarEvent {
  const VarEvent(this.name, this.label, [this.args = const {}]);
  final String name;
  final String label;
  final Map<String, (String, String)> args;
}

class ScreenVar {
  ScreenVar({required this.kind, required this.name, this.extra = '', Map<String, List<AppAction>>? events}) : events = events ?? {};
  VarKind kind;
  String name;
  String extra; // file: nome do arquivo; filePicker: tipo (mime); custom: declaração completa
  /// Eventos do componente (nome do evento do Sketchware -> blocos).
  final Map<String, List<AppAction>> events;

  factory ScreenVar.fromJson(Map<String, dynamic> j) => ScreenVar(
        kind: VarKind.from(j['kind']),
        name: '${j['name'] ?? ''}',
        extra: '${j['extra'] ?? ''}',
        events: {
          for (final e in ((j['events'] as Map?) ?? const {}).entries)
            '${e.key}': [for (final a in (e.value as List? ?? const [])) AppAction.fromJson(Map<String, dynamic>.from(a as Map))],
        },
      );
  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'name': name,
        if (extra.isNotEmpty) 'extra': extra,
        if (events.values.any((l) => l.isNotEmpty))
          'events': {for (final e in events.entries) if (e.value.isNotEmpty) e.key: [for (final a in e.value) a.toJson()]},
      };

  static final validName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,40}$');

  /// Declaração do campo na Activity.
  String get declaration => switch (kind) {
        VarKind.boolean => 'private boolean $name = false;',
        VarKind.number => 'private double $name = 0;',
        VarKind.string => 'private String $name = "";',
        VarKind.map => 'private HashMap<String, Object> $name = new HashMap<String, Object>();',
        VarKind.listNum => 'private ArrayList<Double> $name = new ArrayList<Double>();',
        VarKind.listStr => 'private ArrayList<String> $name = new ArrayList<String>();',
        VarKind.listMap => 'private ArrayList<HashMap<String, Object>> $name = new ArrayList<HashMap<String, Object>>();',
        VarKind.intent => 'private Intent $name = new Intent();',
        VarKind.file => 'private SharedPreferences $name;',
        VarKind.dialog => 'private AlertDialog.Builder $name;',
        VarKind.timer => 'private TimerTask $name;',
        VarKind.calendar => 'private Calendar $name = Calendar.getInstance();',
        VarKind.vibrator => 'private Vibrator $name;',
        VarKind.mediaPlayer => 'private MediaPlayer $name;',
        VarKind.soundPool => 'private SoundPool $name;',
        VarKind.objectAnimator => 'private ObjectAnimator $name = new ObjectAnimator();',
        VarKind.textToSpeech => 'private TextToSpeech $name;',
        VarKind.speechToText => 'private SpeechRecognizer $name;',
        VarKind.requestNetwork => 'private RequestNetwork $name;\n    private RequestNetwork.RequestListener _${name}_request_listener;',
        VarKind.filePicker => 'private Intent $name = new Intent(Intent.ACTION_GET_CONTENT);\n    private final int _REQ_$name = ${reqCode(name)};'
            '\n    public final int REQ_CD_${name.toUpperCase()} = _REQ_$name;',
        VarKind.firebase => 'private DatabaseReference $name = FirebaseDatabase.getInstance().getReference(${_q(extra)});'
            '\n    private ChildEventListener _${name}_child_listener;',
        VarKind.firebaseAuth => 'private FirebaseAuth $name = FirebaseAuth.getInstance();'
            '\n    private OnCompleteListener<AuthResult> _${name}_create_user_listener;'
            '\n    private OnCompleteListener<AuthResult> _${name}_sign_in_listener;'
            '\n    private OnCompleteListener<Void> _${name}_reset_password_listener;'
            '\n    private OnCompleteListener<Void> _${name}_email_verification_listener;'
            '\n    private OnCompleteListener<Void> _${name}_update_email_listener;'
            '\n    private OnCompleteListener<Void> _${name}_update_password_listener;'
            '\n    private OnCompleteListener<Void> _${name}_update_profile_listener;'
            '\n    private OnCompleteListener<Void> _${name}_delete_user_listener;',
        VarKind.firebaseStorage => 'private StorageReference $name = FirebaseStorage.getInstance().getReference(${_q(extra)});',
        VarKind.camera => 'private Intent $name = new Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE);\n    private final int _REQ_$name = ${reqCode(name)};'
            '\n    public final int REQ_CD_${name.toUpperCase()} = _REQ_$name;',
        VarKind.gyroscope => 'private android.hardware.SensorManager $name;\n    private android.hardware.SensorEventListener _${name}_sensor_listener;',
        VarKind.bluetooth => 'private BluetoothConnect $name;\n    private BluetoothConnect.BluetoothConnectionListener _${name}_bluetooth_connection_listener;',
        VarKind.locationManager => 'private android.location.LocationManager $name;\n    private android.location.LocationListener _${name}_location_listener;',
        VarKind.progressDialog => 'private ProgressDialog $name;',
        VarKind.datePickerDialog => 'private DatePickerDialog.OnDateSetListener _${name}_listener;',
        VarKind.timePickerDialog => 'private TimePickerDialog $name;\n    private TimePickerDialog.OnTimeSetListener _${name}_listener;',
        VarKind.bottomSheet => 'private android.app.Dialog $name;',
        VarKind.floatingMenu => 'private FloatingMenu $name;',
        VarKind.fragmentAdapter => 'private $adapterClass $name;',
        VarKind.custom => extra.trim().endsWith(';') ? extra.trim() : '${extra.trim()};',
      };

  /// Classe do adaptador de Fragments, com o mesmo nome do Sketchware Pro (pager -> PagerFragmentAdapter).
  String get adapterClass => '${name[0].toUpperCase()}${name.substring(1)}FragmentAdapter';

  /// Inicialização no onCreate (antes da lógica).
  String? get init => switch (kind) {
        VarKind.file => '$name = getSharedPreferences(${_q(extra.isEmpty ? name : extra)}, MODE_PRIVATE);',
        VarKind.dialog => '$name = new AlertDialog.Builder(this);',
        VarKind.vibrator => '$name = (Vibrator) getSystemService(VIBRATOR_SERVICE);',
        VarKind.progressDialog => '$name = new ProgressDialog(this);',
        VarKind.textToSpeech => '$name = new TextToSpeech(getApplicationContext(), null);',
        VarKind.speechToText => '$name = SpeechRecognizer.createSpeechRecognizer(this);',
        VarKind.requestNetwork => '$name = new RequestNetwork(this);',
        VarKind.gyroscope => '$name = (android.hardware.SensorManager) getSystemService(SENSOR_SERVICE);',
        VarKind.bluetooth => '$name = new BluetoothConnect(this);\n'
            'if (Build.VERSION.SDK_INT >= 31 && checkSelfPermission("android.permission.BLUETOOTH_CONNECT") != android.content.pm.PackageManager.PERMISSION_GRANTED) {\n'
            '    requestPermissions(new String[] {"android.permission.BLUETOOTH_CONNECT", "android.permission.BLUETOOTH_SCAN"}, 7002);\n'
            '}',
        VarKind.locationManager => '$name = (android.location.LocationManager) getSystemService(LOCATION_SERVICE);\n'
            'if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != android.content.pm.PackageManager.PERMISSION_GRANTED) {\n'
            '    requestPermissions(new String[] {android.Manifest.permission.ACCESS_FINE_LOCATION, android.Manifest.permission.ACCESS_COARSE_LOCATION}, 7003);\n'
            '}',
        VarKind.filePicker => '$name.setType(${_q(mime)});\n$name.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);',
        _ => null,
      };

  /// BottomSheet / menu flutuante: id do layout da tela que vira o painel.
  String get panelId => extra.split('|').first.trim();

  /// Menu flutuante por cima de outros apps (extra "id|apps").
  bool get overApps => extra.split('|').skip(1).any((x) => x.trim().toLowerCase() == 'apps');

  /// Tipo de arquivo do FilePicker (ex.: image/*). Vazio = qualquer.
  String get mime {
    final m = extra.replaceAll(';', '').trim();
    return RegExp(r'^[a-z*]+/[A-Za-z0-9.+*-]+$').hasMatch(m) ? m : '*/*';
  }

  /// Código do pedido do FilePicker (fixo pelo nome).
  static int reqCode(String name) => 100 + name.codeUnits.fold(0, (a, c) => (a * 31 + c) % 900);

  static String _q(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
}


// ---------------------------------------------------------------------------
// Tradução dos blocos: o usuário troca o texto que aparece na peça (ex.: inglês → português).
// Só muda a exibição; os encaixes (%s, %d, %b, %m.…) têm de ficar iguais e na mesma ordem.
// ---------------------------------------------------------------------------
final Map<String, String> blockLabels = {};

List<String> specTokens(String spec) => BlockDef.specToken.allMatches(spec).map((m) => m.group(0)!).toList();

/// null se a tradução serve para o bloco; senão, o motivo.
String? checkBlockLabel(String original, String label) {
  if (label.trim().isEmpty) return 'Escreva o texto.';
  final a = specTokens(original), b = specTokens(label);
  if (a.length != b.length) return 'Precisa ter os mesmos ${a.length} encaixe(s): ${a.join(' ')}';
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return 'Os encaixes têm de ficar na mesma ordem: ${a.join(' ')}';
  }
  return null;
}

String blockLabel(String op, String spec) {
  final t = blockLabels[op];
  if (t == null || checkBlockLabel(spec, t) != null) return spec;
  return t;
}

const _enPt = <String, String>{
  'set': 'definir', 'get': 'obter', 'to': 'para', 'path': 'caminho', 'file': 'arquivo', 'files': 'arquivos', 'dir': 'pasta',
  'directory': 'pasta', 'folder': 'pasta', 'copy': 'copiar', 'move': 'mover', 'rename': 'renomear', 'delete': 'excluir',
  'read': 'ler', 'write': 'escrever', 'exists': 'existe', 'exist': 'existe', 'is': 'é', 'list': 'lista', 'add': 'adicionar',
  'remove': 'remover', 'clear': 'limpar', 'length': 'tamanho', 'size': 'tamanho', 'of': 'de', 'at': 'em', 'index': 'posição',
  'position': 'posição', 'key': 'chave', 'value': 'valor', 'string': 'texto', 'number': 'número', 'text': 'texto',
  'color': 'cor', 'show': 'mostrar', 'hide': 'esconder', 'visible': 'visível', 'visibility': 'visibilidade', 'enabled': 'ativado',
  'enable': 'ativar', 'disable': 'desativar', 'repeat': 'repetir', 'forever': 'sempre', 'if': 'se', 'then': 'então',
  'else': 'senão', 'and': 'e', 'or': 'ou', 'not': 'não', 'true': 'verdadeiro', 'false': 'falso', 'random': 'sortear',
  'from': 'de', 'with': 'com', 'when': 'quando', 'start': 'iniciar', 'stop': 'parar', 'open': 'abrir', 'close': 'fechar',
  'image': 'imagem', 'button': 'botão', 'background': 'fundo', 'width': 'largura', 'height': 'altura', 'title': 'título',
  'message': 'mensagem', 'contains': 'contém', 'replace': 'substituir', 'new': 'novo', 'create': 'criar', 'make': 'criar',
  'current': 'atual', 'time': 'tempo', 'date': 'data', 'the': 'o', 'into': 'em', 'in': 'em', 'on': 'em', 'for': 'para',
  'each': 'cada', 'item': 'item', 'items': 'itens', 'break': 'parar laço', 'return': 'retornar', 'call': 'chamar',
  'save': 'salvar', 'load': 'carregar', 'data': 'dados', 'name': 'nome', 'url': 'url', 'link': 'link', 'download': 'baixar',
  'upload': 'enviar', 'send': 'enviar', 'share': 'compartilhar', 'toast': 'aviso', 'dialog': 'diálogo', 'timer': 'temporizador',
  'after': 'depois de', 'every': 'a cada', 'cancel': 'cancelar', 'play': 'tocar', 'pause': 'pausar', 'sound': 'som',
  'vibrate': 'vibrar', 'check': 'verificar', 'checked': 'marcado', 'selected': 'selecionado', 'select': 'selecionar',
  'all': 'todos', 'first': 'primeiro', 'last': 'último', 'insert': 'inserir', 'sort': 'ordenar', 'ascending': 'crescente',
  'descending': 'decrescente', 'reverse': 'inverter', 'join': 'juntar', 'split': 'dividir', 'trim': 'aparar', 'lower': 'minúsculas',
  'upper': 'maiúsculas', 'case': '', 'equals': 'igual a', 'empty': 'vazio', 'null': 'nulo', 'map': 'mapa', 'keys': 'chaves',
  'values': 'valores', 'view': 'view', 'focus': 'foco', 'request': 'pedir', 'rotate': 'girar', 'scale': 'escala',
  'alpha': 'transparência', 'degrees': 'graus', 'activity': 'tela', 'screen': 'tela', 'finish': 'fechar', 'intent': 'intent',
  'extra': 'extra', 'package': 'pacote', 'external': 'externo', 'storage': 'armazenamento', 'my': 'meu', 'is_file': 'é arquivo',
};

/// Tradução automática simples (palavra por palavra) do texto de um bloco em inglês.
/// Não mexe nos encaixes. O usuário revisa depois.
String autoTranslateSpec(String spec) {
  final out = StringBuffer();
  var last = 0;
  String words(String t) => t.replaceAllMapped(RegExp(r"[A-Za-z_]+"), (m) {
        final w = m.group(0)!;
        final pt = _enPt[w.toLowerCase()];
        if (pt == null) return w;
        if (w.length > 1 && w[0] == w[0].toUpperCase() && w.substring(1) == w.substring(1).toLowerCase()) {
          return pt.isEmpty ? pt : pt[0].toUpperCase() + pt.substring(1);
        }
        return pt;
      }).replaceAll(RegExp(r' {2,}'), ' ');
  for (final m in BlockDef.specToken.allMatches(spec)) {
    out.write(words(spec.substring(last, m.start)));
    out.write(m.group(0));
    last = m.end;
  }
  out.write(words(spec.substring(last)));
  return out.toString().trim();
}

/// Parece inglês? (tem palavras do dicionário que não existem em português)
bool looksEnglish(String spec) {
  final t = spec.replaceAll(BlockDef.specToken, ' ').toLowerCase();
  const pt = {'e', 'se', 'em', 'de', 'para', 'item', 'url', 'link', 'view', 'extra', 'intent', 'data', 'map', 'a', 'o'};
  return RegExp(r'[a-z_]+').allMatches(t).any((m) => _enPt.containsKey(m.group(0)) && !pt.contains(m.group(0)));
}
