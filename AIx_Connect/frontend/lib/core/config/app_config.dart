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

  static String get publicBaseUrl {
    final base = apiBaseUrl;
    if (base.endsWith('/api/v1')) {
      return base.substring(0, base.length - '/api/v1'.length);
    }
    return base;
  }

  static String resolveUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return '$publicBaseUrl$trimmed';
    }
    return '$publicBaseUrl/$trimmed';
  }

  static String get webSocketUrl {
    final base = apiBaseUrl;
    if (base.startsWith('https://')) {
      return 'wss://${base.substring('https://'.length)}/ws';
    }
    if (base.startsWith('http://')) {
      return 'ws://${base.substring('http://'.length)}/ws';
    }
    return '$base/ws';
  }

  static const Duration connectTimeout = Duration(seconds: 60);
}
