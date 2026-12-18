import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _accessTokenKey = 'aix_connect_access_token';
  static const String _userJsonKey = 'aix_connect_user_json';

  final FlutterSecureStorage _storage;

  Future<void> saveAccessToken(String token) async {
    await _storage.write(key: _accessTokenKey, value: token);
  }

  Future<String?> getAccessToken() async {
    return _storage.read(key: _accessTokenKey);
  }

  Future<void> saveUserJson(String userJson) async {
    await _storage.write(key: _userJsonKey, value: userJson);
  }

  Future<String?> getUserJson() async {
    return _storage.read(key: _userJsonKey);
  }

  Future<void> clearSession() async {
    await Future.wait([
      _storage.delete(key: _accessTokenKey),
      _storage.delete(key: _userJsonKey),
    ]);
  }
}
