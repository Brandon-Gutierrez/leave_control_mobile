/// Configuración de conexión con el backend.
abstract final class ApiConfig {
  /// URL del backend. Se puede sobrescribir al compilar:
  /// flutter run --dart-define=API_BASE_URL=https://mi-api
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://comtecoticket.duckdns.org:8443',
  );

  /// Certificado público PEM en Base64 para las compilaciones que lo requieren.
  static const String trustedCertificate = String.fromEnvironment(
    'API_CERTIFICATE_BASE64',
  );
}
