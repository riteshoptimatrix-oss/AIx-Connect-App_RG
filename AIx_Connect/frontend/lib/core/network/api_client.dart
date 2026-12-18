import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config/app_config.dart';
import '../storage/secure_storage_service.dart';
import 'api_exception.dart';

class MultipartFileData {
  const MultipartFileData({
    required this.filename,
    required this.bytes,
    this.contentType,
  });

  final String filename;
  final Uint8List bytes;
  final MediaType? contentType;
}

class ApiClient {
  ApiClient({
    required this.secureStorage,
    http.Client? httpClient,
    String? baseUrl,
  }) : _httpClient = httpClient ?? http.Client(),
       _baseUrl = baseUrl ?? AppConfig.apiBaseUrl;

  final SecureStorageService secureStorage;
  final http.Client _httpClient;
  final String _baseUrl;

  Future<Map<String, dynamic>> get(
    String path, {
    bool requiresAuth = false,
  }) async {
    return _send(method: 'GET', path: path, requiresAuth: requiresAuth);
  }

  Future<Uint8List> getBytes(
    String path, {
    bool requiresAuth = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{};
    if (requiresAuth) {
      final token = await secureStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    try {
      final response = await _httpClient
          .get(uri, headers: headers)
          .timeout(AppConfig.connectTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      Map<String, dynamic> decoded = <String, dynamic>{};
      if (response.body.isNotEmpty) {
        try {
          final raw = jsonDecode(response.body);
          if (raw is Map<String, dynamic>) {
            decoded = raw;
          }
        } catch (_) {}
      }
      throw ApiException(
        message: _extractErrorMessage(decoded, response.statusCode),
        statusCode: response.statusCode,
        isUnauthorized: response.statusCode == 401,
      );
    } on TimeoutException {
      throw const ApiException(
        message: 'Connection timed out. Please check your server and try again.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const ApiException(
        message: 'Unable to reach the server. Please check your connection.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw const ApiException(
        message: 'Network error occurred while downloading file.',
        isNetworkError: true,
      );
    }
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = false,
  }) async {
    return _send(
      method: 'POST',
      path: path,
      body: body,
      requiresAuth: requiresAuth,
    );
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = false,
  }) async {
    return _send(
      method: 'PUT',
      path: path,
      body: body,
      requiresAuth: requiresAuth,
    );
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = false,
  }) async {
    return _send(
      method: 'PATCH',
      path: path,
      body: body,
      requiresAuth: requiresAuth,
    );
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    bool requiresAuth = false,
  }) async {
    return _send(
      method: 'DELETE',
      path: path,
      requiresAuth: requiresAuth,
    );
  }

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required Map<String, MultipartFileData> files,
    Map<String, String>? fields,
    bool requiresAuth = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final request = http.MultipartRequest('POST', uri);
    request.headers['Accept'] = 'application/json';
    if (fields != null && fields.isNotEmpty) {
      request.fields.addAll(fields);
    }

    if (requiresAuth) {
      final token = await secureStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
    }

    for (final entry in files.entries) {
      request.files.add(
        http.MultipartFile.fromBytes(
          entry.key,
          entry.value.bytes,
          filename: entry.value.filename,
          contentType: entry.value.contentType,
        ),
      );
    }

    try {
      final streamed = await _httpClient
          .send(request)
          .timeout(const Duration(seconds: 90));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 90));
      return _handleResponse(response);
    } on TimeoutException {
      throw const ApiException(
        message: 'OCR request timed out. Please try again.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const ApiException(
        message: 'Unable to reach the server. Please check your connection.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw const ApiException(
        message: 'Network error occurred while uploading card images.',
        isNetworkError: true,
      );
    }
  }

  Future<Map<String, dynamic>> _send({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    bool requiresAuth = false,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (requiresAuth) {
      final token = await secureStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    try {
      late final http.Response response;
      if (method == 'GET') {
        response = await _httpClient
            .get(uri, headers: headers)
            .timeout(AppConfig.connectTimeout);
      } else if (method == 'POST') {
        response = await _httpClient
            .post(
              uri,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(AppConfig.connectTimeout);
      } else if (method == 'PUT') {
        response = await _httpClient
            .put(
              uri,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(AppConfig.connectTimeout);
      } else if (method == 'PATCH') {
        response = await _httpClient
            .patch(
              uri,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(AppConfig.connectTimeout);
      } else if (method == 'DELETE') {
        response = await _httpClient
            .delete(uri, headers: headers)
            .timeout(AppConfig.connectTimeout);
      } else {
        throw ApiException(message: 'Unsupported HTTP method: $method');
      }

      return _handleResponse(response);
    } on TimeoutException {
      throw const ApiException(
        message: 'Connection timed out. Please check your server and try again.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const ApiException(
        message: 'Unable to reach the server. Please check your connection.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw const ApiException(
        message: 'Network error occurred while communicating with the server.',
        isNetworkError: true,
      );
    }
  }

  Map<String, dynamic> _handleResponse(http.Response response) {
    Map<String, dynamic> decoded = <String, dynamic>{};
    if (response.body.isNotEmpty) {
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      } catch (_) {
        // Non-JSON response body
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final message = _extractErrorMessage(decoded, response.statusCode);
    throw ApiException(
      message: message,
      statusCode: response.statusCode,
      isUnauthorized: response.statusCode == 401,
    );
  }

  String _extractErrorMessage(Map<String, dynamic> body, int statusCode) {
    final detail = body['detail'];
    if (detail is String && detail.isNotEmpty) {
      return detail;
    }
    if (detail is List && detail.isNotEmpty) {
      final first = detail.first;
      if (first is Map<String, dynamic> && first['msg'] is String) {
        return first['msg'] as String;
      }
    }
    if (body['message'] is String && (body['message'] as String).isNotEmpty) {
      return body['message'] as String;
    }
    if (statusCode == 401) {
      return 'Your session is invalid or has expired. Please sign in again.';
    }
    if (statusCode == 409) {
      return 'An account with this email already exists.';
    }
    if (statusCode >= 500) {
      return 'Server error ($statusCode). Please try again later.';
    }
    return 'Request failed with status $statusCode.';
  }
}
