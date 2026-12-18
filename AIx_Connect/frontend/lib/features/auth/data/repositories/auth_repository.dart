import 'dart:convert';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/storage/secure_storage_service.dart';
import '../models/auth_response_model.dart';
import '../models/user_model.dart';

class AuthRepository {
  AuthRepository({
    required this.apiClient,
    required this.secureStorage,
  });

  final ApiClient apiClient;
  final SecureStorageService secureStorage;

  Future<AuthResponseModel> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final json = await apiClient.post(
      '/auth/register',
      body: {
        'full_name': fullName.trim(),
        'email': email.trim().toLowerCase(),
        'password': password,
      },
    );
    final authResponse = AuthResponseModel.fromJson(json);
    await _persistSession(authResponse);
    return authResponse;
  }

  Future<AuthResponseModel> login({
    required String email,
    required String password,
  }) async {
    final json = await apiClient.post(
      '/auth/login',
      body: {
        'email': email.trim().toLowerCase(),
        'password': password,
      },
    );
    final authResponse = AuthResponseModel.fromJson(json);
    await _persistSession(authResponse);
    return authResponse;
  }

  Future<UserModel?> restoreSession() async {
    final token = await secureStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final json = await apiClient.get('/auth/me', requiresAuth: true);
      final user = UserModel.fromJson(json);
      await secureStorage.saveUserJson(jsonEncode(user.toJson()));
      return user;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await secureStorage.clearSession();
        return null;
      }
      rethrow;
    }
  }

  Future<void> logout() async {
    try {
      final token = await secureStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        await apiClient.post('/auth/logout', requiresAuth: true);
      }
    } catch (_) {
      // Always clear local credentials even if server is unreachable or token already expired.
    } finally {
      await secureStorage.clearSession();
    }
  }

  Future<void> _persistSession(AuthResponseModel authResponse) async {
    await Future.wait([
      secureStorage.saveAccessToken(authResponse.accessToken),
      secureStorage.saveUserJson(jsonEncode(authResponse.user.toJson())),
    ]);
  }
}
