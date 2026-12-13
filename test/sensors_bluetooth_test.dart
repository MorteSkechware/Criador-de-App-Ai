import 'dart:io';

import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

/// Giroscópio, Bluetooth e localização (componentes do Sketchware Pro que não precisam de biblioteca).
Map<String, dynamic> _app() => {
  'name': 'Sensores',
  'screens': [
    {
      'name': 'main',
      'title': 'Sensores',
      'components': [
        {'id': 'info', 'type': 'text', 'text': ''},
        {'id': 'ligar', 'type': 'button', 'text': 'Ligar'},
      ],
      'vars': [
        {'kind': 'gyroscope', 'name': 'giro', 'extra': ''},
        {'kind': 'bluetooth', 'name': 'bt', 'extra': ''},
        {'kind': 'locationManager', 'name': 'gps', 'extra': ''},
        {'kind': 'listMap', 'name': 'pareados', 'extra': ''},
        {'kind': 'camera', 'name': 'cam', 'extra': ''},
      ],
      'onOpenBlocks': [
        {'op': 'gyroscopeStartListen', 'args': ['giro']},
        {'op': 'locationManagerRequestLocationUpdates', 'args': ['gps', 'GPS_PROVIDER', '1000', '5']},
      ],
      'logic': [
        {
          'target': 'ligar',
          'event': 'click',
          'blocks': [
            {
              'op': 'if',
              'args': ['=not(=bluetoothConnectIsBluetoothActivated(bt))'],
              'inside': [
                {'op': 'bluetoothConnectActivateBluetooth', 'args': ['bt']},
              ],
            },
            {'op': 'bluetoothConnectGetPairedDevices', 'args': ['bt', 'pareados']},
            {'op': 'bluetoothConnectStartConnection', 'args': ['bt', '00:11:22:33:44:55', 'carro']},
            {'op': 'bluetoothConnectSendData', 'args': ['bt', 'F', 'carro']},
            {'op': 'bluetoothConnectReadyConnectionToUuid', 'args': ['bt', '=bluetoothConnectGetRandomUuid(bt)', 'chat']},
            {'op': 'bluetoothConnectStopConnection', 'args': ['bt', 'carro']},
            {'op': 'gyroscopeStopListen', 'args': ['giro']},
            {'op': 'camerastarttakepicture', 'args': ['cam']},
            {'op': 'locationManagerRemoveUpdates', 'args': ['gps']},
          ],
        },
        {
          'target': 'giro',
          'event': 'onSensorChanged',
          'blocks': [
            {'op': 'setText', 'args': ['info', '=toString(=arg:x)']},
          ],
        },
        {
          'target': 'bt',
          'event': 'onDataReceived',
          'blocks': [
            {'op': 'setText', 'args': ['info', '=arg:data']},
          ],
        },
        {
          'target': 'bt',
          'event': 'onConnectionError',
          'blocks': [
            {'op': 'setText', 'args': ['info', '=arg:errorMessage']},
          ],
        },
        {
          'target': 'cam',
          'event': 'onPictureTaken',
          'blocks': [
            {'op': 'setText', 'args': ['info', '=arg:filePath']},
          ],
        },
        {
          'target': 'gps',
          'event': 'onLocationChanged',
          'blocks': [
            {'op': 'setText', 'args': ['info', '=toString(=arg:lat)']},
          ],
        },
      ],
    },
  ],
};

void main() {
  test('giroscópio, Bluetooth, localização e câmera geram Java, permissões e o BluetoothConnect.java', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_app(), notes: notes);
    expect(notes, isEmpty);
    final s = p.screen('main')!;
    expect(s.vars.map((v) => v.kind), containsAll([VarKind.gyroscope, VarKind.bluetooth, VarKind.locationManager]));
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final java = files.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('_bt_bluetooth_connection_listener = new BluetoothConnect.BluetoothConnectionListener()'));
    expect(java, contains('gps.requestLocationUpdates(android.location.LocationManager.GPS_PROVIDER'));
    expect(java, contains('_giro_sensor_listener = new android.hardware.SensorEventListener()'));
    expect(files.keys.any((k) => k.endsWith('BluetoothConnect.java')), isTrue);
    expect(java, contains('startActivityForResult(cam, _REQ_cam);'));
    expect(java, contains('final String _filePath = _caminho;'));
    final manifest = files['AndroidManifest.xml'] as String;
    expect(manifest, contains('android.permission.BLUETOOTH_CONNECT'));
    expect(manifest, contains('android.permission.ACCESS_FINE_LOCATION'));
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
