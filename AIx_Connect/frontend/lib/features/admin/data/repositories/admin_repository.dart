import 'dart:typed_data';

import '../../../../core/network/api_client.dart';
import '../models/admin_models.dart';

class AdminRepository {
  AdminRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<AdminDashboardData> fetchDashboard() async {
    final json = await apiClient.get('/admin/dashboard', requiresAuth: true);
    return AdminDashboardData.fromJson(json);
  }

  Future<({List<AdminUserListItem> items, int totalCount})> fetchUsers({
    String query = '',
    String userType = '',
    bool? isActive,
    int? limit,
  }) async {
    final params = <String, String>{};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    if (userType.isNotEmpty && userType != 'all') {
      params['user_type'] = userType;
    }
    if (isActive != null) params['is_active'] = isActive ? 'true' : 'false';
    if (limit != null) params['limit'] = limit.toString();
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/admin/users$qs', requiresAuth: true);
    final raw = json['items'];
    return (
      items: raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map(AdminUserListItem.fromJson)
              .toList()
          : const <AdminUserListItem>[],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
    );
  }

  Future<AdminUserListItem> createUser({
    required String fullName,
    required String email,
    required String password,
    String username = '',
    String headline = '',
    String company = '',
    String businessName = '',
    String role = 'user',
    String userType = 'explorer',
    bool isActive = true,
  }) async {
    final json = await apiClient.post(
      '/admin/users',
      body: {
        'full_name': fullName.trim(),
        'email': email.trim(),
        'password': password,
        'username': username.trim(),
        'headline': headline.trim(),
        'company': company.trim(),
        'business_name': businessName.trim(),
        'role': role,
        'user_type': userType,
        'is_active': isActive,
      },
      requiresAuth: true,
    );
    return AdminUserListItem.fromJson(json);
  }

  Future<AdminUserListItem> updateUser(
    String userId, {
    String? fullName,
    String? email,
    String? username,
    String? headline,
    String? company,
    String? businessName,
    String? role,
    String? userType,
    bool? isActive,
    String? password,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final body = <String, dynamic>{};
    if (fullName != null) body['full_name'] = fullName.trim();
    if (email != null) body['email'] = email.trim();
    if (username != null) body['username'] = username.trim();
    if (headline != null) body['headline'] = headline.trim();
    if (company != null) body['company'] = company.trim();
    if (businessName != null) body['business_name'] = businessName.trim();
    if (role != null) body['role'] = role;
    if (userType != null) body['user_type'] = userType;
    if (isActive != null) body['is_active'] = isActive;
    if (password != null && password.trim().isNotEmpty) {
      body['password'] = password.trim();
    }
    final json = await apiClient.patch(
      '/admin/users/$encoded',
      body: body,
      requiresAuth: true,
    );
    return AdminUserListItem.fromJson(json);
  }

  Future<void> deleteUser(String userId) async {
    final encoded = Uri.encodeComponent(userId);
    await apiClient.delete('/admin/users/$encoded', requiresAuth: true);
  }

  Future<AdminUserListItem> updateUserStatus(
    String userId, {
    required bool isActive,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.patch(
      '/admin/users/$encoded/status',
      body: {'is_active': isActive},
      requiresAuth: true,
    );
    return AdminUserListItem.fromJson(json);
  }

  Future<AdminUserListItem> updateUserLeadfinderAccess(
    String userId, {
    required bool hasAccess,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.patch(
      '/admin/users/$encoded/leadfinder-access',
      body: {'has_access': hasAccess},
      requiresAuth: true,
    );
    return AdminUserListItem.fromJson(json);
  }

  Future<AdminActivityLogsResult> fetchLogs({
    String query = '',
    String action = '',
    String module = '',
    String status = '',
  }) async {
    final params = <String, String>{};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    if (action.isNotEmpty && action != 'all') params['action'] = action;
    if (module.isNotEmpty && module != 'all') params['module'] = module;
    if (status.isNotEmpty && status != 'all') params['status'] = status;
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/admin/logs$qs', requiresAuth: true);
    return AdminActivityLogsResult.fromJson(json);
  }

  Future<Uint8List> exportLogsCsv({
    String query = '',
    String action = '',
    String module = '',
    String status = '',
  }) async {
    final params = <String, String>{};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    if (action.isNotEmpty && action != 'all') params['action'] = action;
    if (module.isNotEmpty && module != 'all') params['module'] = module;
    if (status.isNotEmpty && status != 'all') params['status'] = status;
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    return apiClient.getBytes('/admin/logs/export$qs', requiresAuth: true);
  }

  Future<AdminContactsResult> fetchContacts({
    String query = '',
    bool? isScannedCard,
  }) async {
    final params = <String, String>{};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    if (isScannedCard != null) {
      params['is_scanned_card'] = isScannedCard ? 'true' : 'false';
    }
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/admin/contacts$qs', requiresAuth: true);
    return AdminContactsResult.fromJson(json);
  }

  Future<void> deleteContact(String contactId) async {
    final encoded = Uri.encodeComponent(contactId);
    await apiClient.delete('/admin/contacts/$encoded', requiresAuth: true);
  }

  Future<List<AdminCategoryItem>> fetchCategories() async {
    final json = await apiClient.get('/admin/categories', requiresAuth: true);
    final raw = json['items'];
    return raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(AdminCategoryItem.fromJson)
            .toList()
        : const [];
  }

  Future<AdminCategoryItem> createCategory({
    required String name,
    List<String> keywords = const [],
    int sortOrder = 50,
    bool isEnabled = true,
  }) async {
    final json = await apiClient.post(
      '/admin/categories',
      body: {
        'name': name.trim(),
        'keywords': keywords,
        'sort_order': sortOrder,
        'is_enabled': isEnabled,
      },
      requiresAuth: true,
    );
    return AdminCategoryItem.fromJson(json);
  }

  Future<AdminCategoryItem> updateCategory(
    String slug, {
    String? name,
    List<String>? keywords,
    bool? isEnabled,
  }) async {
    final encoded = Uri.encodeComponent(slug);
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name.trim();
    if (keywords != null) body['keywords'] = keywords;
    if (isEnabled != null) body['is_enabled'] = isEnabled;
    final json = await apiClient.patch(
      '/admin/categories/$encoded',
      body: body,
      requiresAuth: true,
    );
    return AdminCategoryItem.fromJson(json);
  }

  Future<void> deleteCategory(String slug) async {
    final encoded = Uri.encodeComponent(slug);
    await apiClient.delete('/admin/categories/$encoded', requiresAuth: true);
  }

  Future<AdminConnectionsMonitorData> fetchConnectionsMonitor() async {
    final json = await apiClient.get('/admin/connections', requiresAuth: true);
    return AdminConnectionsMonitorData.fromJson(json);
  }

  Future<AdminMediaResult> fetchMedia({
    String query = '',
    String mediaType = '',
  }) async {
    final params = <String, String>{};
    if (query.trim().isNotEmpty) params['q'] = query.trim();
    if (mediaType.isNotEmpty && mediaType != 'all') {
      params['media_type'] = mediaType;
    }
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/admin/media$qs', requiresAuth: true);
    return AdminMediaResult.fromJson(json);
  }

  Future<void> deleteMedia(String mediaId) async {
    final encoded = Uri.encodeComponent(mediaId);
    await apiClient.delete('/admin/media/$encoded', requiresAuth: true);
  }

  Future<int> sendBroadcast({
    required String audience,
    required String title,
    required String body,
    String? targetUserId,
  }) async {
    final json = await apiClient.post(
      '/admin/notifications/broadcast',
      body: {
        'audience': audience,
        'title': title.trim(),
        'body': body.trim(),
        if (targetUserId != null && targetUserId.isNotEmpty)
          'target_user_id': targetUserId,
      },
      requiresAuth: true,
    );
    return (json['sent_count'] as num?)?.toInt() ?? 0;
  }

  Future<AdminMessagesStatsData> fetchMessagesStats() async {
    final json = await apiClient.get(
      '/admin/messages/stats',
      requiresAuth: true,
    );
    return AdminMessagesStatsData.fromJson(json);
  }

  Future<AdminSystemHealthData> fetchSystemHealth() async {
    final json = await apiClient.get(
      '/admin/system/health',
      requiresAuth: true,
    );
    return AdminSystemHealthData.fromJson(json);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await apiClient.post(
      '/admin/settings/change-password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
      requiresAuth: true,
    );
  }

  Future<AdminLeadFinderConfigData> fetchLeadFinderConfig() async {
    final json = await apiClient.get(
      '/admin/integrations/leadfinder',
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<AdminLeadFinderConfigData> updateUserLeadFinderKey(
    String userId, {
    String? apiKey,
    required bool isEnabled,
    bool validateConnection = true,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final body = <String, dynamic>{
      'is_enabled': isEnabled,
      'validate_connection': validateConnection,
    };
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      body['api_key'] = apiKey.trim();
    }
    final json = await apiClient.put(
      '/admin/integrations/leadfinder/users/$encoded',
      body: body,
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<AdminLeadFinderConfigData> validateUserLeadFinderKey(
    String userId, {
    String? apiKey,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final body = <String, dynamic>{};
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      body['api_key'] = apiKey.trim();
    }
    final json = await apiClient.post(
      '/admin/integrations/leadfinder/users/$encoded/validate',
      body: body,
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<({String message, AdminLeadFinderConfigData config})>
      triggerUserLeadFinderSync(String userId) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.post(
      '/admin/integrations/leadfinder/users/$encoded/sync',
      requiresAuth: true,
    );
    final rawCfg = json['config'];
    return (
      message: (json['message'] ?? 'Sync completed.').toString(),
      config: rawCfg is Map<String, dynamic>
          ? AdminLeadFinderConfigData.fromJson(rawCfg)
          : await fetchLeadFinderConfig(),
    );
  }

  Future<AdminLeadFinderConfigData> deleteUserLeadFinderKey(
    String userId,
  ) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.delete(
      '/admin/integrations/leadfinder/users/$encoded',
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<AdminLeadFinderConfigData> fetchEasyAdServerConfig() async {
    final json = await apiClient.get(
      '/admin/integrations/easyadserver',
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<AdminLeadFinderConfigData> updateUserEasyAdServerKey(
    String userId, {
    String? apiKey,
    required bool isEnabled,
    bool validateConnection = true,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final body = <String, dynamic>{
      'is_enabled': isEnabled,
      'validate_connection': validateConnection,
    };
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      body['api_key'] = apiKey.trim();
    }
    final json = await apiClient.put(
      '/admin/integrations/easyadserver/users/$encoded',
      body: body,
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<AdminLeadFinderConfigData> validateUserEasyAdServerKey(
    String userId, {
    String? apiKey,
  }) async {
    final encoded = Uri.encodeComponent(userId);
    final body = <String, dynamic>{};
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      body['api_key'] = apiKey.trim();
    }
    final json = await apiClient.post(
      '/admin/integrations/easyadserver/users/$encoded/validate',
      body: body,
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }

  Future<({String message, AdminLeadFinderConfigData config})>
      triggerUserEasyAdServerSync(String userId) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.post(
      '/admin/integrations/easyadserver/users/$encoded/sync',
      requiresAuth: true,
    );
    final rawCfg = json['config'];
    return (
      message: (json['message'] ?? 'Sync completed.').toString(),
      config: rawCfg is Map<String, dynamic>
          ? AdminLeadFinderConfigData.fromJson(rawCfg)
          : await fetchEasyAdServerConfig(),
    );
  }

  Future<AdminLeadFinderConfigData> deleteUserEasyAdServerKey(
    String userId,
  ) async {
    final encoded = Uri.encodeComponent(userId);
    final json = await apiClient.delete(
      '/admin/integrations/easyadserver/users/$encoded',
      requiresAuth: true,
    );
    return AdminLeadFinderConfigData.fromJson(json);
  }
}
