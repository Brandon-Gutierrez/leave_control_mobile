import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android entrega los avisos aunque el proceso de Flutter esté cerrado.
abstract final class LeaveReminders {
  static const _channel = MethodChannel('control_input_output/leave_reminders');
  static int _revision = 0;

  /// Evita que una consulta anterior a un retorno vuelva a programar avisos.
  static int beginStatusCheck() => ++_revision;

  static Future<void> syncStatus({
    required int revision,
    required bool isOutside,
    required DateTime? leftAt,
    required DateTime serverNow,
  }) async {
    if (revision != _revision) return;
    if (!isOutside) return _send('clear');
    if (leftAt == null) return;
    await _send('sync', {
      'leftAt': leftAt.millisecondsSinceEpoch,
      'elapsedMs': serverNow.difference(leftAt).inMilliseconds,
    });
  }

  static Future<void> confirmed() {
    ++_revision;
    return _send('confirmed');
  }

  static Future<void> clear() {
    ++_revision;
    return _send('clear');
  }

  static Future<void> _send(
    String method, [
    Map<String, Object>? arguments,
  ]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      debugPrint('Avisos de salida: ${error.code}');
    } on MissingPluginException {
      // También se ejecuta en las pruebas de Flutter sin el proceso Android.
    }
  }
}
