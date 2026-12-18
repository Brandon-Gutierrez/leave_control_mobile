import 'package:control_input_output/core/notifications/leave_reminders.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('control_input_output/leave_reminders');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  final leftAt = DateTime.utc(2026, 12, 18, 13);
  final now = leftAt.add(const Duration(minutes: 6));

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> sync(int revision, {bool isOutside = true}) =>
      LeaveReminders.syncStatus(
        revision: revision,
        isOutside: isOutside,
        leftAt: isOutside ? leftAt : null,
        serverNow: now,
      );

  test('avisa a Android al confirmar una salida', () async {
    await LeaveReminders.confirmed();
    expect(calls.single.method, 'confirmed');
  });

  test('sincroniza con la hora de salida que devuelve el servidor', () async {
    await sync(LeaveReminders.beginStatusCheck());
    expect(calls.single.method, 'sync');
    expect(calls.single.arguments, {
      'leftAt': leftAt.millisecondsSinceEpoch,
      'elapsedMs': const Duration(minutes: 6).inMilliseconds,
    });
  });

  test('cancela al detectar un retorno en la próxima consulta', () async {
    await sync(LeaveReminders.beginStatusCheck(), isOutside: false);
    expect(calls.single.method, 'clear');
  });

  test(
    'una respuesta anterior al retorno no vuelve a activar los avisos',
    () async {
      final pending = LeaveReminders.beginStatusCheck();
      await LeaveReminders.clear();
      await sync(pending);
      expect(calls.single.method, 'clear');
    },
  );

  test('una consulta antigua tampoco sobrescribe otra más reciente', () async {
    final stale = LeaveReminders.beginStatusCheck();
    await sync(LeaveReminders.beginStatusCheck());
    await sync(stale, isOutside: false);
    expect(calls.single.method, 'sync');
  });
}
