import 'package:control_input_output/core/location/location_service.dart';
import 'package:control_input_output/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('conserva la edad del GPS aunque la API esté 40 segundos atrás', () {
    final sent = DateTime.utc(2026, 12, 18, 12, 38, 45, 900);
    final offset = measureClockOffset(
      'Fri, 18 Dec 2026 12:38:06 GMT',
      sent,
      sent.add(const Duration(milliseconds: 200)),
    );
    expect(offset, const Duration(seconds: -40));
    final capture = DateTime.utc(2026, 12, 18, 12, 38, 44);
    final proof = LocationProof(
      latitude: -17.39,
      longitude: -66.15,
      accuracyMeters: 8,
      capturedAt: capture,
      isMocked: false,
      vpnDetected: false,
    );
    expect(
      proof.toJson(clockOffset: offset!)['location_timestamp'],
      '2026-12-18T12:38:04.000Z',
    );
    expect(proof.capturedAt, capture);
    expect(measureClockOffset('sin fecha', sent, sent), isNull);
    expect(
      measureClockOffset(
        'Fri, 18 Dec 2026 12:38:06 GMT',
        sent,
        sent.add(const Duration(seconds: 10)),
      ),
      isNull,
    );
  });

  test('LocationProof serializa lo que el servidor valida', () {
    final proof = LocationProof(
      latitude: -17.3935,
      longitude: -66.157,
      accuracyMeters: 0,
      capturedAt: DateTime.utc(2026, 9, 25, 12),
      isMocked: false,
      vpnDetected: true,
    );
    final json = proof.toJson();
    expect(json['latitude'], -17.3935);
    expect(json['longitude'], -66.157);
    expect(json['accuracy_m'], greaterThan(0)); // el servidor exige > 0
    expect(json['location_timestamp'], '2026-09-25T12:00:00.000Z');
    expect(json['is_mocked'], false);
    expect(json['vpn_detected'], true);
  });
}
