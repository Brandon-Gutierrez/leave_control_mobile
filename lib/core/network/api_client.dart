import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import '../config/api_routes.dart';
import '../storage/device_service.dart';
import 'api_exceptions.dart';

/// Cliente HTTP único de la app. Guarda la cookie de sesión de Laravel en
/// disco (no solo en memoria): si no se persiste, cada reinicio de la app
/// pierde la cookie y obliga a iniciar sesión de nuevo aunque el usuario no
/// haya cerrado sesión.
class ApiClient {
  late final Dio dio;

  /// Se resuelve cuando la cookie de sesión guardada en disco ya está
  /// cargada y lista para usarse. `main()` la espera antes de decidir la
  /// pantalla inicial, para no disparar la primera petición sin cookie.
  late final Future<void> ready;

  PersistCookieJar? _cookieJar;
  CookieManager? _cookieManager;
  final DeviceService _deviceService = DeviceService();
  Duration _clockOffset = Duration.zero;

  Duration get clockOffset => _clockOffset;
  DateTime serverNow() => DateTime.now().add(_clockOffset);

  static final ApiClient _instance = ApiClient._internal();

  factory ApiClient() => _instance;

  ApiClient._internal() {
    dio = Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Accept': 'application/json',
          'ngrok-skip-browser-warning': 'true',
          // El backend decide qué roles entran según la aplicación: en la
          // móvil, ADMIN y EMPLOYEE.
          'X-Client-Platform': 'mobile',
        },
      ),
    );

    if (ApiConfig.trustedCertificate.isNotEmpty) {
      final context = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(
          base64Decode(ApiConfig.trustedCertificate),
        );
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient(context: context),
      );
    }

    // El backend exige el encabezado DeviceId en TODAS las peticiones (no
    // solo en el login): cada cuenta queda vinculada a un único teléfono.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            options.headers['DeviceId'] = await _deviceService.getDeviceId();
          } catch (error) {
            final operation =
                error is PlatformException && error.message == 'write'
                ? 'guardar'
                : 'leer';
            handler.reject(
              DioException(
                requestOptions: options,
                error: ApiRequestException(
                  'No se pudo $operation el identificador seguro del teléfono. '
                  'Desbloquea el teléfono y vuelve a intentarlo.',
                ),
              ),
            );
            return;
          }
          options.extra['sentAt'] = DateTime.now().toUtc();
          handler.next(options);
        },
        onResponse: (response, handler) {
          // La API valida la hora del GPS y emite el vencimiento del QR
          // con su propio reloj. Aprovechamos sus respuestas HTTPS.
          final sentAt = response.requestOptions.extra['sentAt'];
          final dates = response.headers[HttpHeaders.dateHeader];
          if (sentAt is DateTime &&
              response.realUri.scheme == 'https' &&
              response.realUri.origin == Uri.parse(ApiConfig.baseUrl).origin &&
              dates != null &&
              dates.length == 1 &&
              response.headers[HttpHeaders.ageHeader] == null) {
            final offset = measureClockOffset(
              dates.single,
              sentAt,
              DateTime.now().toUtc(),
            );
            if (offset != null) _clockOffset = offset;
          }
          handler.next(response);
        },
      ),
    );

    // Las cookies se gestionan siempre, pero esperando a que el disco esté
    // leído: si la primera petición (el login) saliera antes, la cookie de
    // sesión no se guardaría y la primera pantalla fallaría con 401.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path == ApiRoutes.deviceCode) {
            handler.next(options);
            return;
          }
          await ready;
          unawaited(_cookieManager!.onRequest(options, handler));
        },
        onResponse: (response, handler) async {
          if (response.requestOptions.path == ApiRoutes.deviceCode) {
            handler.next(response);
            return;
          }
          await ready;
          unawaited(_cookieManager!.onResponse(response, handler));
        },
        onError: (error, handler) async {
          if (error.requestOptions.path == ApiRoutes.deviceCode) {
            handler.next(error);
            return;
          }
          await ready;
          unawaited(_cookieManager!.onError(error, handler));
        },
      ),
    );

    ready = _initCookieJar();
  }

  Future<void> _initCookieJar() async {
    final dir = await getApplicationDocumentsDirectory();
    final cookieJar = PersistCookieJar(
      ignoreExpires: true,
      storage: FileStorage('${dir.path}/.cookies/'),
    );
    _cookieJar = cookieJar;
    _cookieManager = CookieManager(cookieJar, ignoreInvalidCookies: true);
  }

  /// Elimina la cookie de sesión guardada.
  Future<void> clearSession() async {
    await ready;
    await _cookieJar?.deleteAll();
  }
}

/// Estima el desfase a mitad del viaje de red. Las respuestas lentas o con
/// fecha inválida no reemplazan la última medición válida.
Duration? measureClockOffset(String date, DateTime sent, DateTime received) {
  final elapsed = received.difference(sent);
  if (elapsed.isNegative || elapsed > const Duration(seconds: 5)) return null;
  try {
    final midpoint = sent.add(elapsed ~/ 2);
    return HttpDate.parse(date).difference(midpoint);
  } on HttpException {
    return null;
  } on FormatException {
    return null;
  }
}
