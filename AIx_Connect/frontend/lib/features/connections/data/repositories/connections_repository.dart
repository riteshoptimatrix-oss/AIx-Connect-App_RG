import '../../../../core/network/api_client.dart';
import '../models/connection_models.dart';

class ConnectionsRepository {
  ConnectionsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<String?> getAccessToken() => apiClient.secureStorage.getAccessToken();

  Future<DiscoverUsersResult> discoverUsers({
    String query = '',
    int limit = 20,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
    };
    if (query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final json = await apiClient.get('/connections/discover?$qs', requiresAuth: true);
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(PublicUserProfile.fromJson)
            .toList()
        : <PublicUserProfile>[];
    return DiscoverUsersResult(
      items: items,
      totalCount: (json['total_count'] as num?)?.toInt() ?? items.length,
      hasMore: json['has_more'] as bool? ?? false,
    );
  }

  Future<ConnectionsSummaryModel> fetchSummary() async {
    final json = await apiClient.get('/connections/summary', requiresAuth: true);
    return ConnectionsSummaryModel.fromJson(json);
  }

  Future<List<ConnectionItemModel>> fetchMyConnections({
    String query = '',
    int limit = 50,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
    };
    if (query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final json = await apiClient.get('/connections?$qs', requiresAuth: true);
    final raw = json['items'];
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(ConnectionItemModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<List<ConnectionRequestModel>> fetchReceivedRequests({
    int limit = 50,
    int offset = 0,
  }) async {
    final json = await apiClient.get(
      '/connections/requests/received?limit=$limit&offset=$offset',
      requiresAuth: true,
    );
    final raw = json['items'];
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(ConnectionRequestModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<List<ConnectionRequestModel>> fetchSentRequests({
    int limit = 50,
    int offset = 0,
  }) async {
    final json = await apiClient.get(
      '/connections/requests/sent?limit=$limit&offset=$offset',
      requiresAuth: true,
    );
    final raw = json['items'];
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(ConnectionRequestModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<ConnectionRequestActionResult> sendRequest(String receiverId) async {
    final json = await apiClient.post(
      '/connections/requests',
      body: {'receiver_id': receiverId},
      requiresAuth: true,
    );
    return ConnectionRequestActionResult.fromJson(json);
  }

  Future<ConnectionRequestActionResult> acceptRequest(String requestId) async {
    final encoded = Uri.encodeComponent(requestId);
    final json = await apiClient.post(
      '/connections/requests/$encoded/accept',
      requiresAuth: true,
    );
    return ConnectionRequestActionResult.fromJson(json);
  }

  Future<ConnectionRequestActionResult> rejectRequest(String requestId) async {
    final encoded = Uri.encodeComponent(requestId);
    final json = await apiClient.post(
      '/connections/requests/$encoded/reject',
      requiresAuth: true,
    );
    return ConnectionRequestActionResult.fromJson(json);
  }

  Future<ConnectionRequestActionResult> cancelRequest(String requestId) async {
    final encoded = Uri.encodeComponent(requestId);
    final json = await apiClient.delete(
      '/connections/requests/$encoded',
      requiresAuth: true,
    );
    return ConnectionRequestActionResult.fromJson(json);
  }

  Future<void> removeConnection(String otherUserId) async {
    final encoded = Uri.encodeComponent(otherUserId);
    await apiClient.delete('/connections/$encoded', requiresAuth: true);
  }

  Future<ChatConversationModel> openConversationWith(String otherUserId) async {
    final encoded = Uri.encodeComponent(otherUserId);
    final json = await apiClient.post(
      '/chat/conversations/with/$encoded',
      requiresAuth: true,
    );
    return ChatConversationModel.fromJson(json);
  }

  Future<List<ChatConversationModel>> listConversations() async {
    final json = await apiClient.get('/chat/conversations', requiresAuth: true);
    final raw = json['items'];
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(ChatConversationModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<ChatMessagesResult> fetchMessages(
    String conversationId, {
    int limit = 100,
  }) async {
    final encoded = Uri.encodeComponent(conversationId);
    final json = await apiClient.get(
      '/chat/conversations/$encoded/messages?limit=$limit',
      requiresAuth: true,
    );
    return ChatMessagesResult.fromJson(json);
  }

  Future<ChatMessageModel> sendMessage({
    required String conversationId,
    required String content,
  }) async {
    final encoded = Uri.encodeComponent(conversationId);
    final json = await apiClient.post(
      '/chat/conversations/$encoded/messages',
      body: {'content': content},
      requiresAuth: true,
    );
    return ChatMessageModel.fromJson(json);
  }

  Future<NotificationsListResult> fetchNotifications({
    bool unreadOnly = false,
    int limit = 50,
    int offset = 0,
  }) async {
    final json = await apiClient.get(
      '/notifications?unread_only=$unreadOnly&limit=$limit&offset=$offset',
      requiresAuth: true,
    );
    return NotificationsListResult.fromJson(json);
  }

  Future<NotificationMarkReadResult> markNotificationRead(
    String notificationId,
  ) async {
    final encoded = Uri.encodeComponent(notificationId);
    final json = await apiClient.post(
      '/notifications/$encoded/read',
      requiresAuth: true,
    );
    return NotificationMarkReadResult.fromJson(json);
  }

  Future<int> markAllNotificationsRead() async {
    final json = await apiClient.post(
      '/notifications/read-all',
      requiresAuth: true,
    );
    return (json['marked_count'] as num?)?.toInt() ?? 0;
  }
}
