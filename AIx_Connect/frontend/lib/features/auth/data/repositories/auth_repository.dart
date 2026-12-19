import 'dart:convert';
import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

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

  Future<List<BusinessCategoryModel>> fetchBusinessCategories() async {
    try {
      final json = await apiClient.get('/profile/business-categories');
      final rawItems = json['items'];
      if (rawItems is List && rawItems.isNotEmpty) {
        return rawItems
            .whereType<Map<String, dynamic>>()
            .map(BusinessCategoryModel.fromJson)
            .where((c) => c.name.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return BusinessCategoryModel.defaultCategories;
  }

  Future<UserModel> updateUserType(String userType) async {
    final json = await apiClient.put(
      '/profile/user-type',
      body: {'user_type': userType},
      requiresAuth: true,
    );
    final user = UserModel.fromJson(json);
    await secureStorage.saveUserJson(jsonEncode(user.toJson()));
    return user;
  }

  Future<UserModel> saveBusinessProfile(BusinessProfileModel profile) async {
    final json = await apiClient.put(
      '/profile/business',
      body: profile.toJson(),
      requiresAuth: true,
    );
    final user = UserModel.fromJson(json);
    await secureStorage.saveUserJson(jsonEncode(user.toJson()));
    return user;
  }

  Future<UserModel> uploadAvatar({
    required Uint8List bytes,
    required String filename,
    required String contentType,
  }) async {
    final parsedType = MediaType.parse(contentType);
    final json = await apiClient.postMultipart(
      '/profile/avatar',
      files: {
        'file': MultipartFileData(
          filename: filename,
          bytes: bytes,
          contentType: parsedType,
        ),
      },
      requiresAuth: true,
    );
    final user = UserModel.fromJson(json);
    await secureStorage.saveUserJson(jsonEncode(user.toJson()));
    return user;
  }

  Future<UserModel> removeAvatar() async {
    final json = await apiClient.delete(
      '/profile/avatar',
      requiresAuth: true,
    );
    final user = UserModel.fromJson(json);
    await secureStorage.saveUserJson(jsonEncode(user.toJson()));
    return user;
  }

  Future<void> _persistSession(AuthResponseModel authResponse) async {
    await Future.wait([
      secureStorage.saveAccessToken(authResponse.accessToken),
      secureStorage.saveUserJson(jsonEncode(authResponse.user.toJson())),
    ]);
  }
}
