class AppConfig {
  AppConfig._();

  static const String _envApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const String defaultProductionApiBaseUrl =
      'https://aix-connect-app-rg.onrender.com/api/v1';

  static String get apiBaseUrl {
    if (_envApiBaseUrl.isNotEmpty) {
      return _envApiBaseUrl;
    }
    return defaultProductionApiBaseUrl;
  }

  static const Duration connectTimeout = Duration(seconds: 60);
}
