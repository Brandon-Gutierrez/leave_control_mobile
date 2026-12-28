import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../storage/storage_service.dart';

/// Ubicación capturada con las señales que el servidor usa para validarla.
class LocationProof {
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;

  /// El sistema marcó la posición como simulada (GPS falso).
  final bool isMocked;

  /// El dispositivo tiene una conexión VPN activa.
  final bool vpnDetected;

  const LocationProof({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
    required this.isMocked,
    required this.vpnDetected,
  });

  Map<String, dynamic> toJson({Duration clockOffset = Duration.zero}) => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyMeters < 0.1 ? 0.1 : accuracyMeters,
    'location_timestamp': capturedAt.toUtc().add(clockOffset).toIso8601String(),
    'is_mocked': isMocked,
    'vpn_detected': vpnDetected,
  };
}

/// Cómo está la ubicación del teléfono, para avisarlo en el escáner.
enum LocationReadiness {
  /// El GPS está encendido pero aún no hay una lectura reciente y precisa.
  searching,

  /// Hay una lectura reciente y lo bastante precisa para validar la salida.
  ready,

  /// El GPS está apagado o la app no tiene permiso de ubicación.
  off,
}

enum LocationIssue {
  serviceDisabled,
  permissionDenied,
  permissionBlocked,
  precision,
  unavailable,
}

/// Se lanza cuando no se puede obtener una ubicación confiable.
class LocationException implements Exception {
  final String message;
  final LocationIssue issue;
  LocationException(this.message, {this.issue = LocationIssue.unavailable});
  bool get gpsDisabled => issue == LocationIssue.serviceDisabled;

  @override
  String toString() => message;
}

/// Flujo de posiciones compartido por toda la app. Se enciende "en caliente"
/// (al abrir el escáner) para que, al escanear, el GPS ya tenga una lectura
/// precisa, y se apaga solo tras un rato sin uso para no gastar batería.
class PositionFeed {
  /// Abre el flujo de posiciones del sistema (inyectable en pruebas).
  final Stream<Position> Function() open;

  /// Tiempo sin pedir posiciones tras el cual el flujo se apaga.
  final Duration idleTimeout;

  PositionFeed({
    required this.open,
    this.idleTimeout = const Duration(seconds: 90),
  });

  static final PositionFeed shared = PositionFeed(
    open: () => Geolocator.getPositionStream(
      locationSettings: switch (defaultTargetPlatform) {
        TargetPlatform.android => AndroidSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 1),
        ),
        TargetPlatform.iOS => AppleSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
          pauseLocationUpdatesAutomatically: false,
        ),
        _ => const LocationSettings(accuracy: LocationAccuracy.best),
      },
    ),
  );

  final StreamController<Position> _updates = StreamController.broadcast();
  StreamSubscription<Position>? _subscription;
  Timer? _idleTimer;

  /// Última posición recibida (puede ser vieja: quien la use debe revisarla).
  Position? latest;

  Stream<Position> get updates => _updates.stream;

  /// Enciende el flujo si hace falta y reinicia el temporizador de apagado.
  void keepAlive() {
    _subscription ??= open().listen(
      (position) {
        latest = position;
        _updates.add(position);
      },
      // La siguiente solicitud vuelve a abrir el flujo si falló el proveedor.
      onError: (_) => stop(),
      onDone: stop,
    );
    _idleTimer?.cancel();
    _idleTimer = Timer(idleTimeout, stop);
  }

  void stop() {
    _idleTimer?.cancel();
    _idleTimer = null;
    _subscription?.cancel();
    _subscription = null;
    latest = null;
  }
}

/// Captura la posición del usuario y detecta ubicación simulada y VPN.
class LocationService {
  /// Precisión con la que se deja de esperar (el servidor rechaza más de 30 m).
  static const goodAccuracyMeters = 30.0;
  static const _maxClockLead = Duration(seconds: 5);
  static final _storage = StorageService();
  static Future<LocationPermission>? _permissionCheck;

  final PositionFeed _feed;
  final DateTime Function() _now;

  /// Tiempo máximo esperando una lectura precisa antes de usar la mejor que haya.
  final Duration maxWait;

  /// Una lectura más vieja que esto se descarta: al encender el GPS el teléfono
  /// suele entregar primero la última posición conocida, que puede estar lejos.
  final Duration maxReadingAge;

  /// Si la app puede usar la ubicación ahora (GPS encendido y con permiso).
  final Future<bool> Function() _canUseLocation;

  LocationService({
    PositionFeed? feed,
    DateTime Function()? now,
    Future<bool> Function()? canUseLocation,
    this.maxWait = const Duration(seconds: 15),
    this.maxReadingAge = const Duration(seconds: 5),
  }) : _feed = feed ?? PositionFeed.shared,
       _now = now ?? DateTime.now,
       _canUseLocation = canUseLocation ?? _systemCanUseLocation;

  static Future<bool> _systemCanUseLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    return _isGranted(await Geolocator.checkPermission());
  }

  static bool _isGranted(LocationPermission permission) =>
      permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;

  static Future<LocationPermission> _permissionForCapture({
    bool requestAgain = false,
  }) async {
    final pending = _permissionCheck;
    if (pending != null) return pending;

    final check = _checkOrRequestPermission(requestAgain: requestAgain);
    _permissionCheck = check;
    try {
      return await check;
    } finally {
      _permissionCheck = null;
    }
  }

  static Future<LocationPermission> _checkOrRequestPermission({
    required bool requestAgain,
  }) async {
    final permission = await Geolocator.checkPermission();
    // Solo vuelve a mostrar la solicitud cuando el usuario lo pide.
    if (requestAgain && permission == LocationPermission.denied) {
      return Geolocator.requestPermission();
    }
    if (await _storage.hasRequestedLocationPermission()) {
      return permission;
    }

    if (permission == LocationPermission.unableToDetermine) return permission;
    // Adopta también el permiso concedido con una versión anterior de la app.
    await _storage.rememberLocationPermissionRequest();
    if (permission == LocationPermission.denied) {
      return Geolocator.requestPermission();
    }
    return permission;
  }

  /// Solicita el permiso por una acción explícita del usuario.
  Future<void> requestLocationPermission() async {
    final permission = await _permissionForCapture(requestAgain: true);
    if (permission == LocationPermission.deniedForever) {
      throw LocationException(
        'Permite la ubicación mientras usas Salidas Temporales desde los ajustes de la app.',
        issue: LocationIssue.permissionBlocked,
      );
    }
  }

  /// iOS no informa de VPN a través de connectivity_plus: se consulta al código nativo.
  static const _vpnChannel = MethodChannel('control_input_output/vpn');

  Future<void> ensureAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationException(
        'Activa la ubicación (GPS) de tu teléfono para continuar.',
        issue: LocationIssue.serviceDisabled,
      );
    }

    final permission = await _permissionForCapture();
    if (!_isGranted(permission)) {
      throw LocationException(
        permission == LocationPermission.deniedForever
            ? 'Permite la ubicación mientras usas Salidas Temporales desde los ajustes de la app.'
            : permission == LocationPermission.unableToDetermine
            ? 'No se pudo determinar el permiso. Revisa la ubicación en los ajustes de la app.'
            : 'Permite la ubicación mientras usas Salidas Temporales para continuar.',
        issue:
            permission == LocationPermission.deniedForever ||
                permission == LocationPermission.unableToDetermine
            ? LocationIssue.permissionBlocked
            : LocationIssue.permissionDenied,
      );
    }

    await _ensurePreciseLocation();
  }

  Future<LocationProof> capture() async {
    final startedAt = _now();
    await ensureAccess();
    final vpn = await _isVpnActive();
    if (vpn) {
      throw LocationException(
        'Desactiva la VPN para validar tu ubicación e intenta nuevamente.',
      );
    }

    final position = await acquirePosition(since: startedAt);

    if (position.isMocked) {
      throw LocationException(
        'Se detectó una ubicación simulada (GPS falso). Desactívala para continuar.',
      );
    }

    return LocationProof(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      capturedAt: position.timestamp,
      isMocked: position.isMocked,
      vpnDetected: vpn,
    );
  }

  /// Enciende el GPS en segundo plano (p. ej. al abrir el escáner) para que la
  /// lectura precisa ya esté lista cuando se escanee. No pide permisos ni
  /// muestra nada: si el GPS está apagado o no hay permiso, no hace nada.
  /// Devuelve si el GPS quedó encendido.
  Future<bool> warmUp() async {
    try {
      if (!await _canUseLocation()) return false;
      _feed.keepAlive();
      return true;
    } catch (_) {
      // Es solo una optimización: capture() vuelve a validarlo todo.
      return false;
    }
  }

  /// Estado de la ubicación mientras alguien escucha: enciende el GPS y lo
  /// mantiene encendido, y avisa cuando ya hay una lectura utilizable, cuando
  /// aún la busca y cuando el teléfono no tiene la ubicación disponible. Solo
  /// emite cuando el estado cambia. Al dejar de escuchar se apaga el
  /// seguimiento (el GPS se apaga solo tras un rato sin uso).
  Stream<LocationReadiness> readiness({
    Duration every = const Duration(seconds: 2),
  }) {
    late final StreamController<LocationReadiness> controller;
    StreamSubscription<Position>? updates;
    Timer? ticker;
    LocationReadiness? last;
    var checking = false;
    var available = false;

    void emit(LocationReadiness value) {
      if (controller.isClosed || value == last) return;
      last = value;
      controller.add(value);
    }

    LocationReadiness fromFeed() {
      final p = _feed.latest;
      return p != null && _isFresh(p) && p.accuracy <= goodAccuracyMeters
          ? LocationReadiness.ready
          : LocationReadiness.searching;
    }

    Future<void> refresh() async {
      if (checking) return;
      checking = true;
      try {
        available = await warmUp();
        emit(available ? fromFeed() : LocationReadiness.off);
      } finally {
        checking = false;
      }
    }

    controller = StreamController<LocationReadiness>(
      onListen: () {
        updates = _feed.updates.listen((_) {
          if (available) emit(fromFeed());
        });
        ticker = Timer.periodic(every, (_) => refresh());
        refresh();
      },
      onCancel: () async {
        ticker?.cancel();
        await updates?.cancel();
      },
    );
    return controller.stream;
  }

  bool _isFresh(Position position) {
    final age = _now().difference(position.timestamp);
    return age >= -_maxClockLead && age <= maxReadingAge;
  }

  /// Espera una lectura reciente y precisa (≤ [goodAccuracyMeters]) hasta
  /// [maxWait]. Pasado ese tiempo usa la mejor lectura reciente que haya, para
  /// que el servidor decida con lo que se tiene. Descarta lecturas viejas.
  Future<Position> acquirePosition({DateTime? since}) async {
    _feed.keepAlive();

    final done = Completer<void>();
    final candidates = <Position>[];

    void consider(Position p) {
      if (since != null && p.timestamp.isBefore(since)) return;
      if (!_isFresh(p)) return;
      candidates.add(p);
      if (p.accuracy <= goodAccuracyMeters && !done.isCompleted) {
        done.complete();
      }
    }

    final cached = _feed.latest;
    if (cached != null) consider(cached);
    final subscription = _feed.updates.listen(consider);
    final timer = Timer(maxWait, () {
      if (!done.isCompleted) done.complete();
    });
    try {
      await done.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
    }

    // Incluso una lectura válida al inicio puede vencer mientras esperamos.
    candidates.removeWhere((position) => !_isFresh(position));
    if (candidates.isEmpty) {
      throw LocationException(
        'No se pudo obtener tu ubicación. Sal a un lugar abierto e intenta nuevamente.',
      );
    }
    return candidates.reduce(
      (best, p) => p.accuracy < best.accuracy ? p : best,
    );
  }

  /// Android e iOS permiten conceder solo la ubicación aproximada.
  Future<void> _ensurePreciseLocation() async {
    final LocationAccuracyStatus accuracy;
    try {
      accuracy = await Geolocator.getLocationAccuracy();
    } catch (_) {
      // Si no se puede consultar, se sigue: el servidor valida la precisión.
      return;
    }
    if (accuracy == LocationAccuracyStatus.reduced) {
      throw LocationException(
        'Activa la ubicación precisa para esta app en los ajustes del teléfono y vuelve a intentar.',
        issue: LocationIssue.precision,
      );
    }
  }

  Future<bool> _isVpnActive() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        return await _vpnChannel.invokeMethod<bool>('isVpnActive') ?? false;
      } on PlatformException {
        return false;
      } on MissingPluginException {
        return false;
      }
    }
    try {
      final results = await Connectivity().checkConnectivity();
      return results.contains(ConnectivityResult.vpn);
    } catch (_) {
      return false;
    }
  }
}
