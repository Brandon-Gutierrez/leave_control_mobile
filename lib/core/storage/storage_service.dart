import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guarda el identificador del dispositivo y si ya se solicitó la ubicación.
/// El teléfono conserva el permiso real y el servidor entrega los datos de la
/// persona en cada pantalla.
class StorageService {
  final _storage = const FlutterSecureStorage();
  static const _keyDeviceId = 'device_id';
  static const _keyLocationPermissionRequested =
      'location_permission_requested';

  /// Claves de versiones anteriores, que guardaban el token de Comteco, el
  /// nombre y el item de la persona.
  static const _legacyKeys = ['token', 'item', 'name'];

  //Eliminar lo que versiones anteriores guardaron de la persona (token de
  //Comteco, nombre e item). Es seguro repetirlo.
  Future<void> purgeLegacyIdentity() async {
    for (final key in _legacyKeys) {
      await _storage.delete(key: key);
    }
  }

  // Al reinstalar, Android puede restaurar las preferencias sin la clave
  // original. Solo se reemplaza el valor ilegible en la siguiente escritura.
  // Un error temporal del sistema no debe cambiar la identidad del teléfono.
  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } on PlatformException catch (error) {
      final details = error.details.toString();
      if (error.code == 'Exception encountered' &&
          error.message == 'read' &&
          (details.contains('BadPaddingException') ||
              details.contains('AEADBadTagException') ||
              details.contains('IllegalBlockSizeException') ||
              details.contains('KeyPermanentlyInvalidatedException') ||
              details.contains('Failed to unwrap key'))) {
        return null;
      }
      rethrow;
    }
  }

  Future<String?> getDeviceId() => _read(_keyDeviceId);

  //Guardar el identificador de dispositivo generado la primera vez
  Future<void> saveDeviceId(String deviceId) async {
    await _storage.write(key: _keyDeviceId, value: deviceId);
  }

  Future<bool> hasRequestedLocationPermission() async {
    return await _read(_keyLocationPermissionRequested) == 'true';
  }

  Future<void> rememberLocationPermissionRequest() async {
    await _storage.write(key: _keyLocationPermissionRequested, value: 'true');
  }
}
