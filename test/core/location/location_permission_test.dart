import 'dart:async';

import 'package:control_input_output/app/location_gate.dart';
import 'package:control_input_output/core/location/location_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _PhoneLocation extends GeolocatorPlatform {
  final status = StreamController<ServiceStatus>.broadcast();
  var enabled = true;

  @override
  Stream<ServiceStatus> getServiceStatusStream() => status.stream;

  var permission = LocationPermission.denied;
  var selection = LocationPermission.denied;
  var accuracy = LocationAccuracyStatus.precise;
  var prompts = 0;
  var precisionPrompts = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return permission = selection;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Future<LocationAccuracyStatus> requestTemporaryFullAccuracy({
    required String purposeKey,
  }) async {
    precisionPrompts++;
    return accuracy;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalPlatform = GeolocatorPlatform.instance;
  final gpsTimestamp = DateTime.utc(2026, 12, 17, 15);
  late _PhoneLocation phone;
  late StreamController<Position> source;
  late PositionFeed feed;

  LocationService service() =>
      LocationService(feed: feed, now: () => gpsTimestamp);

  final permissionError = throwsA(
    isA<LocationException>().having(
      (e) => e.message,
      'mensaje',
      contains('ajustes'),
    ),
  );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    phone = _PhoneLocation();
    GeolocatorPlatform.instance = phone;
    source = StreamController<Position>.broadcast();
    feed = PositionFeed(open: () => source.stream)..keepAlive();
    source.add(
      Position(
        latitude: -17.39,
        longitude: -66.15,
        timestamp: gpsTimestamp,
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() async {
    GeolocatorPlatform.instance = originalPlatform;
    feed.stop();
    await source.close();
    await phone.status.close();
  });

  testWidgets('exige ubicación al abrir y vuelve a comprobar al activarla', (
    tester,
  ) async {
    phone.enabled = false;
    phone.selection = LocationPermission.whileInUse;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => LocationGate(child: child!),
        home: const Scaffold(body: Text('Sesión')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Activar ubicación'), findsOneWidget);
    expect(find.text('Sesión'), findsNothing);
    expect(phone.prompts, 0);

    phone.enabled = true;
    // Simula un teléfono que no emite el cambio de estado del GPS.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Sesión'), findsOneWidget);
    expect(phone.prompts, 1);
    phone.enabled = false;
    phone.status.add(ServiceStatus.disabled);
    await tester.pumpAndSettle();
    expect(find.text('Activar ubicación'), findsOneWidget);
    expect(find.text('Sesión'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'pide permiso una vez y usa el permiso del teléfono en cada captura',
    () async {
      phone.selection = LocationPermission.whileInUse;

      final proofs = await Future.wait([
        service().capture(),
        service().capture(),
      ]);
      expect(proofs.map((proof) => proof.capturedAt), [
        gpsTimestamp,
        gpsTimestamp,
      ]);
      expect(phone.prompts, 1);

      phone.permission = LocationPermission.denied;
      await expectLater(service().capture(), permissionError);
      expect(phone.prompts, 1);

      phone.permission = LocationPermission.whileInUse;
      expect((await service().capture()).capturedAt, gpsTimestamp);
      expect(phone.prompts, 1);
    },
  );

  test(
    'si se deniega el permiso inicial, indica cómo activarlo en ajustes',
    () async {
      await expectLater(service().capture(), permissionError);
      await expectLater(service().capture(), permissionError);
      expect(phone.prompts, 1);
    },
  );

  test(
    'respeta el permiso de una instalación anterior y guía sobre la precisión',
    () async {
      phone.permission = LocationPermission.whileInUse;
      phone.accuracy = LocationAccuracyStatus.reduced;

      await expectLater(service().capture(), permissionError);
      expect(phone.prompts, 0);
      expect(phone.precisionPrompts, 0);

      phone.permission = LocationPermission.denied;
      await expectLater(service().capture(), permissionError);
      expect(phone.prompts, 0);
    },
  );
}
