import 'dart:convert';
import 'dart:io';

import 'package:control_input_output/core/device/device_code_service.dart';
import 'package:control_input_output/core/network/api_client.dart';
import 'package:control_input_output/core/storage/device_service.dart';
import 'package:control_input_output/core/storage/storage_service.dart';
import 'package:control_input_output/features/auth/data/auth_service.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// El cliente simulado de flutter_test devuelve 400 sin abrir el socket.
class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final values = <String, String>{};
  final unreadable = <String>{};
  late String failure;
  late int writes;

  setUp(() {
    values.clear();
    unreadable.clear();
    failure = 'javax.crypto.BadPaddingException: error';
    writes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final key = call.arguments['key'] as String;
      switch (call.method) {
        case 'read':
          if (unreadable.contains(key)) {
            throw PlatformException(
              code: 'Exception encountered',
              message: 'read',
              details: failure,
            );
          }
          return values[key];
        case 'write':
          writes++;
          unreadable.remove(key);
          values[key] = call.arguments['value'] as String;
          return null;
        default:
          throw StateError('Operación inesperada: ${call.method}');
      }
    });
  });

  test('la actualización conserva el identificador sin reescribirlo', () async {
    values['device_id'] = 'a' * 64;
    expect(await DeviceService().getDeviceId(), values['device_id']);
    expect(writes, 0);
  });

  test(
    'la instalación nueva genera un solo ID aunque se consulte en paralelo',
    () async {
      final service = DeviceService();
      final ids = await Future.wait([
        service.getDeviceId(),
        service.getDeviceId(),
      ]);
      expect(ids.toSet(), hasLength(1));
      expect(ids.first, matches(r'^[0-9a-f]{64}$'));
      expect(writes, 1);
    },
  );

  test('un fallo temporal del almacén no cambia la vinculación', () async {
    unreadable.add('device_id');
    failure = 'UserNotAuthenticatedException';
    final service = DeviceService();
    await expectLater(service.getDeviceId(), throwsA(isA<PlatformException>()));
    expect(writes, 0);
    unreadable.clear();
    values['device_id'] = 'b' * 64;
    expect(await service.getDeviceId(), 'b' * 64);
  });

  test('recuperar el permiso ilegible no borra el ID válido', () async {
    values['device_id'] = 'c' * 64;
    unreadable.add('location_permission_requested');
    final storage = StorageService();
    expect(await storage.hasRequestedLocationPermission(), isFalse);
    await storage.rememberLocationPermissionRequest();
    expect(await storage.hasRequestedLocationPermission(), isTrue);
    expect(await storage.getDeviceId(), 'c' * 64);
  });

  test('tras restaurar datos ilegibles llegan el POST de login y la consulta del código al servidor local', () async {
    final dir = await Directory.systemTemp.createTemp('salidas_reinstall');
    addTearDown(() => dir.delete(recursive: true));
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    final ids = <String?>[];
    server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      ids.add(request.headers.value('DeviceId'));
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode(
          request.method == 'POST'
              ? {'message': 'Petición recibida'}
              : {'code': 'TEST-1234', 'linked': false},
        ),
      );
      await request.response.close();
    });
    final dio = ApiClient().dio;
    final originalUrl = dio.options.baseUrl;
    final originalAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () =>
          _LoopbackHttp().createHttpClient(null)..findProxy = (_) => 'DIRECT',
    );
    addTearDown(() {
      dio.httpClientAdapter.close(force: true);
      dio.httpClientAdapter = originalAdapter;
      dio.options.baseUrl = originalUrl;
    });
    dio.options.baseUrl = 'http://127.0.0.1:${server.port}';
    unreadable.add('device_id');
    expect(
      await AuthService().login('prueba', 'simulada'),
      'Petición recibida',
    );
    expect((await DeviceCodeService().fetch())?.code, 'TEST-1234');
    expect(requests, ['POST /api/auth/login', 'GET /api/device/code']);
    expect(ids.first, matches(r'^[0-9a-f]{64}$'));
    expect(ids.last, ids.first);
    expect(writes, 1);
  });
}
