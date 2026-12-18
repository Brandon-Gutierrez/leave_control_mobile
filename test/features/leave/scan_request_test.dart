import 'dart:async';

import 'package:control_input_output/core/network/api_exceptions.dart';
import 'package:control_input_output/features/leave/models/qr_scan_result.dart';
import 'package:control_input_output/features/leave/presentation/scan_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../support/fake_leave_service.dart';

class _Camera extends MobileScannerController {
  _Camera() : super(autoStart: false);

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    value = value.copyWith(
      isInitialized: true,
      isRunning: true,
      size: const Size(480, 640),
    );
  }

  @override
  Future<void> stop() async {
    value = value.copyWith(isRunning: false);
  }

  @override
  Widget buildCameraView() => const SizedBox.expand();
}

class _Service extends FakeLeaveService {
  final requests = <Completer<QrScanResult>>[];

  @override
  Future<QrScanResult> scanQr(String qrData) {
    final request = Completer<QrScanResult>();
    requests.add(request);
    return request.future;
  }
}

void main() {
  testWidgets(
    'bloquea el QR hasta que se elija volver a escanear tras el error',
    (tester) async {
      final camera = _Camera();
      final service = _Service();
      await camera.start();
      await tester.pumpWidget(
        MaterialApp(
          home: ScanPage(controller: camera, leaveService: service),
        ),
      );
      await tester.pump();
      void detect() {
        tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
          const BarcodeCapture(barcodes: [Barcode(rawValue: 'Prado+QR')]),
        );
      }

      detect();
      detect();
      await tester.pump();
      expect(camera.value.isRunning, isFalse);
      expect(service.requests, hasLength(1));
      expect(find.text('Verificando ubicación y código...'), findsOneWidget);
      service.requests.single.completeError(ApiRequestException('QR vencido'));
      await tester.pump();
      await tester.pump();
      expect(camera.value.isRunning, isTrue);
      expect(find.text('QR vencido'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        detect();
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(service.requests, hasLength(1));
      await tester.tap(find.text('Volver a escanear'));
      await tester.pump();
      detect();
      detect();
      await tester.pump();
      expect(service.requests, hasLength(2));
      service.requests.last.completeError(ApiRequestException('Error'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
