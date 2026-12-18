import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import 'api_exceptions.dart';

/// Interpreta las respuestas y los fallos del backend.
abstract final class ApiResponses {
  /// Acepta cualquier código de estado: el backend siempre devuelve un JSON
  /// con un mensaje entendible (incluso en 5xx), así que se procesa en vez de
  /// dejar que Dio lo convierta en una excepción genérica.
  static final Options acceptAnyStatus = Options(
    validateStatus: (status) => true,
  );

  /// Lanza [SessionExpiredException] si el backend respondió 401.
  static void throwIfUnauthorized(Response response) {
    if (response.statusCode == 401) {
      final data = response.data;
      final message = data is Map ? data['message'] as String? : null;
      throw message == null || message == 'Unauthenticated.'
          ? SessionExpiredException()
          : SessionExpiredException(message);
    }
  }

  /// Convierte un fallo de red (sin respuesta del servidor) en un mensaje
  /// claro según el motivo, en vez de uno genérico igual para todos los casos.
  static ApiRequestException networkError(DioException e) {
    final cause = e.error;
    if (cause is ApiRequestException) return cause;
    if (cause is CookieManagerLoadException ||
        cause is CookieManagerSaveException) {
      return ApiRequestException(
        'No se pudo acceder a la sesión guardada en este teléfono.',
      );
    }
    if (cause is SocketException &&
        cause.message.contains('Failed host lookup')) {
      return ApiRequestException(
        'El teléfono no pudo resolver el nombre del servidor de COMTECO (DNS).',
      );
    }
    if (cause is FormatException) {
      return ApiRequestException(
        'La respuesta de Salidas Temporales tiene un formato inválido.',
      );
    }
    if (cause is HttpException) {
      return ApiRequestException(
        'La conexión HTTP con Salidas Temporales se interrumpió.',
      );
    }
    if (e.type == DioExceptionType.badCertificate || e.error is TlsException) {
      return ApiRequestException(
        'No se pudo verificar la conexión segura con Salidas Temporales.',
      );
    }
    final message = switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => 'Salidas Temporales tardó demasiado en responder. Verifica el acceso a la red de COMTECO e inténtalo de nuevo.',
      DioExceptionType.connectionError => 'No se pudo conectar con Salidas Temporales. Verifica que tu red tenga acceso al servidor de COMTECO.',
      _ =>
        'No se pudo completar la solicitud. Referencia: ${e.type.name} / ${cause.runtimeType}.',
    };
    return ApiRequestException(message);
  }

  /// Extrae el mensaje que envía el backend en una respuesta de error, si lo
  /// trae; si no, usa [fallback].
  static ApiRequestException responseError(Response response, String fallback) {
    final data = response.data;
    final message = data is Map ? data['message'] as String? : null;
    final code = data is Map ? data['code'] as String? : null;
    return ApiRequestException(message ?? fallback, code: code);
  }
}
