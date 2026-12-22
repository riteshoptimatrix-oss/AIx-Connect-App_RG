import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../data/models/connection_models.dart';
import '../../data/repositories/connections_repository.dart';

class ConnectionsProvider extends ChangeNotifier {
  ConnectionsProvider({
    required this.repository,
    this.enableRealtime = true,
  });

  final ConnectionsRepository repository;
  final bool enableRealtime;

  List<PublicUserProfile> _discoverUsers = const [];
  bool _hasMoreDiscover = false;
  bool _isLoadingDiscover = false;
  bool _isLoadingMoreDiscover = false;
  String _searchQuery = '';

  List<ConnectionItemModel> _connections = const [];
  List<ConnectionRequestModel> _receivedRequests = const [];
  List<ConnectionRequestModel> _sentRequests = const [];
  ConnectionsSummaryModel _summary = const ConnectionsSummaryModel();

  List<AppNotificationModel> _notifications = const [];
  int _unreadNotificationCount = 0;
  bool _isLoadingNotifications = false;
  bool _notificationsLoaded = false;

  bool _isLoadingData = false;
  bool _hasLoaded = false;
  bool _sessionExpired = false;
  String? _errorMessage;

  final Set<String> _busyUserIds = <String>{};
  final Set<String> _busyRequestIds = <String>{};
  final Map<String, ChatConversationModel> _conversationCache =
      <String, ChatConversationModel>{};
  final Map<String, Future<ChatConversationModel?>> _openConversationInFlight =
      <String, Future<ChatConversationModel?>>{};
  String? _lastOpenConversationError;
  int? _lastOpenConversationStatusCode;

  WebSocketChannel? _wsChannel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;

  final StreamController<ChatMessageModel> _incomingMessageController =
      StreamController<ChatMessageModel>.broadcast();
  final StreamController<String> _removedConnectionController =
      StreamController<String>.broadcast();
  final StreamController<AppNotificationModel> _incomingNotificationController =
      StreamController<AppNotificationModel>.broadcast();

  Stream<ChatMessageModel> get incomingMessages =>
      _incomingMessageController.stream;
  Stream<String> get removedConnections => _removedConnectionController.stream;
  Stream<AppNotificationModel> get incomingNotifications =>
      _incomingNotificationController.stream;

  List<PublicUserProfile> get discoverUsers => _discoverUsers;
  bool get hasMoreDiscover => _hasMoreDiscover;
  bool get isLoadingDiscover => _isLoadingDiscover;
  bool get isLoadingMoreDiscover => _isLoadingMoreDiscover;
  String get searchQuery => _searchQuery;

  List<ConnectionItemModel> get connections => _connections;
  List<ConnectionRequestModel> get receivedRequests => _receivedRequests;
  List<ConnectionRequestModel> get sentRequests => _sentRequests;
  ConnectionsSummaryModel get summary => _summary;

  List<AppNotificationModel> get notifications => _notifications;
  int get unreadNotificationCount => _unreadNotificationCount;
  bool get isLoadingNotifications => _isLoadingNotifications;
  bool get notificationsLoaded => _notificationsLoaded;
  int get unreadMessageNotificationCount => _notifications
      .where((n) => !n.isRead && n.isMessageNotification)
      .length;

  bool get isLoadingData => _isLoadingData;
  bool get hasLoaded => _hasLoaded;
  bool get sessionExpired => _sessionExpired;
  String? get errorMessage => _errorMessage;

  int get receivedPendingCount => _summary.receivedPendingCount;

  bool isUserBusy(String userId) => _busyUserIds.contains(userId);
  bool isRequestBusy(String requestId) => _busyRequestIds.contains(requestId);
  bool isOpeningConversation(String userId) =>
      _openConversationInFlight.containsKey(userId);
  ChatConversationModel? getCachedConversation(String otherUserId) =>
      _conversationCache[otherUserId];
  String? get lastOpenConversationError => _lastOpenConversationError;
  int? get lastOpenConversationStatusCode => _lastOpenConversationStatusCode;

  Future<void> initialize() async {
    await Future.wait([
      refreshAll(force: !_hasLoaded),
      searchUsers(query: _searchQuery, reset: true),
      loadNotifications(silent: true),
    ]);
    await connectRealtime();
  }

  Future<void> connectRealtime() async {
    if (!enableRealtime || _disposed) return;
    if (_wsChannel != null) return;

    try {
      final token = await repository.getAccessToken();
      if (token == null || token.isEmpty || _disposed) return;

      final uri = Uri.parse(
        '${AppConfig.webSocketUrl}?token=${Uri.encodeComponent(token)}',
      );
      final channel = WebSocketChannel.connect(uri);
      _wsChannel = channel;

      _wsSub = channel.stream.listen(
        _handleRealtimeEvent,
        onDone: _scheduleReconnect,
        onError: (_) => _scheduleReconnect(),
      );

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _wsChannel?.sink.add('ping');
        } catch (_) {}
      });
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;
    _pingTimer?.cancel();
    _pingTimer = null;

    if (_disposed || !enableRealtime) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed) {
        connectRealtime();
      }
    });
  }

  void disconnectRealtime() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;
  }

  @visibleForTesting
  void processRealtimeMessage(dynamic raw) => _handleRealtimeEvent(raw);

  void _handleRealtimeEvent(dynamic raw) {
    if (raw is! String || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = (decoded['type'] ?? '').toString();
      final payload =
          (decoded['payload'] as Map<String, dynamic>?) ?? const {};

      if (type == 'chat_message') {
        _incomingMessageController.add(ChatMessageModel.fromJson(payload));
      } else if (type == 'notification_created') {
        final rawNotif = payload['notification'];
        if (rawNotif is Map<String, dynamic>) {
          final notif = AppNotificationModel.fromJson(rawNotif);
          if (notif.id.isNotEmpty &&
              !_notifications.any((existing) => existing.id == notif.id)) {
            _notifications = [notif, ..._notifications];
          }
          _unreadNotificationCount = (payload['unread_count'] as num?)?.toInt() ??
              _notifications.where((n) => !n.isRead).length;
          _notificationsLoaded = true;
          _incomingNotificationController.add(notif);
          unawaited(LocalNotificationService.instance.showAppNotification(notif));
          notifyListeners();
        }
      } else if (type == 'notification_read') {
        final notifId = (payload['notification_id'] ?? '').toString();
        if (notifId.isNotEmpty) {
          _notifications = _notifications
              .map((n) => n.id == notifId ? n.copyWith(isRead: true) : n)
              .toList();
        }
        _unreadNotificationCount = (payload['unread_count'] as num?)?.toInt() ??
            _notifications.where((n) => !n.isRead).length;
        notifyListeners();
      } else if (type == 'notifications_all_read') {
        _notifications =
            _notifications.map((n) => n.copyWith(isRead: true)).toList();
        _unreadNotificationCount = 0;
        notifyListeners();
      } else if (type == 'connection_removed') {
        final otherId = (payload['other_user_id'] ?? '').toString();
        final removedBy = (payload['removed_by'] ?? '').toString();
        if (otherId.isNotEmpty) {
          _conversationCache.remove(otherId);
          _removedConnectionController.add(otherId);
        }
        if (removedBy.isNotEmpty) {
          _conversationCache.remove(removedBy);
          _removedConnectionController.add(removedBy);
        }
        refreshAll(force: true);
        searchUsers(query: _searchQuery, reset: true);
      } else if (type == 'connection_request_received' ||
          type == 'connection_accepted' ||
          type == 'connection_rejected' ||
          type == 'connection_cancelled') {
        refreshAll(force: true);
        searchUsers(query: _searchQuery, reset: true);
      }
    } catch (_) {}
  }

  Future<void> refreshAll({bool force = true}) async {
    if (_isLoadingData && !force) return;
    _isLoadingData = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      final results = await Future.wait([
        repository.fetchSummary(),
        repository.fetchMyConnections(),
        repository.fetchReceivedRequests(),
        repository.fetchSentRequests(),
      ]);
      _summary = results[0] as ConnectionsSummaryModel;
      _connections = results[1] as List<ConnectionItemModel>;
      _receivedRequests = results[2] as List<ConnectionRequestModel>;
      _sentRequests = results[3] as List<ConnectionRequestModel>;
      final activeIds = _connections.map((c) => c.user.id).toSet();
      _conversationCache.removeWhere((id, _) => !activeIds.contains(id));
      _hasLoaded = true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to load connections right now.';
    } finally {
      _isLoadingData = false;
      notifyListeners();
    }
  }

  Future<void> refreshSummaryQuietly() async {
    try {
      _summary = await repository.fetchSummary();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadNotifications({bool silent = false}) async {
    if (_isLoadingNotifications) return;
    if (!silent) {
      _isLoadingNotifications = true;
      notifyListeners();
    }
    try {
      final res = await repository.fetchNotifications();
      _notifications = res.items;
      _unreadNotificationCount = res.unreadCount;
      _notificationsLoaded = true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      if (!silent) _errorMessage = e.message;
    } catch (_) {
      if (!silent) {
        _errorMessage = 'Unable to load notifications right now.';
      }
    } finally {
      _isLoadingNotifications = false;
      notifyListeners();
    }
  }

  Future<void> markNotificationRead(String notificationId) async {
    final idx = _notifications.indexWhere((n) => n.id == notificationId);
    if (idx >= 0 && _notifications[idx].isRead) return;

    try {
      final res = await repository.markNotificationRead(notificationId);
      _notifications = _notifications
          .map((n) => n.id == notificationId ? res.notification : n)
          .toList();
      _unreadNotificationCount = res.unreadCount;
      notifyListeners();
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'Could not mark notification as read.';
      notifyListeners();
    }
  }

  Future<void> markAllNotificationsRead() async {
    if (_unreadNotificationCount == 0 &&
        _notifications.every((n) => n.isRead)) {
      return;
    }
    try {
      await repository.markAllNotificationsRead();
      final now = DateTime.now().toUtc();
      _notifications = _notifications
          .map((n) => n.copyWith(isRead: true, readAt: n.readAt ?? now))
          .toList();
      _unreadNotificationCount = 0;
      notifyListeners();
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'Could not mark all notifications as read.';
      notifyListeners();
    }
  }

  Future<void> searchUsers({String? query, bool reset = true}) async {
    if (query != null) {
      _searchQuery = query.trim();
    }
    if (reset) {
      _isLoadingDiscover = true;
    } else {
      if (_isLoadingMoreDiscover || !_hasMoreDiscover) return;
      _isLoadingMoreDiscover = true;
    }
    _errorMessage = null;
    notifyListeners();

    try {
      final offset = reset ? 0 : _discoverUsers.length;
      final res = await repository.discoverUsers(
        query: _searchQuery,
        limit: 20,
        offset: offset,
      );
      if (reset) {
        _discoverUsers = res.items;
      } else {
        final existingIds = _discoverUsers.map((u) => u.id).toSet();
        _discoverUsers = [
          ..._discoverUsers,
          ...res.items.where((u) => !existingIds.contains(u.id)),
        ];
      }
      _hasMoreDiscover = res.hasMore;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to search users right now.';
    } finally {
      _isLoadingDiscover = false;
      _isLoadingMoreDiscover = false;
      notifyListeners();
    }
  }

  Future<ConnectionRequestActionResult?> sendRequest(String targetUserId) async {
    if (_busyUserIds.contains(targetUserId)) return null;
    _busyUserIds.add(targetUserId);
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await repository.sendRequest(targetUserId);
      if (res.status == 'ACCEPTED') {
        await refreshAll(force: true);
        _discoverUsers = _discoverUsers
            .map(
              (u) => u.id == targetUserId
                  ? u.copyWith(
                      relationshipStatus: 'CONNECTED',
                      connectionId: res.connectionId,
                    )
                  : u,
            )
            .toList();
      } else {
        _discoverUsers = _discoverUsers
            .map(
              (u) => u.id == targetUserId
                  ? u.copyWith(
                      relationshipStatus: 'PENDING_SENT',
                      requestId: res.requestId,
                    )
                  : u,
            )
            .toList();
        await refreshAll(force: true);
      }
      return res;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Could not send connection request.';
      return null;
    } finally {
      _busyUserIds.remove(targetUserId);
      notifyListeners();
    }
  }

  Future<bool> acceptRequest(String requestId) async {
    if (_busyRequestIds.contains(requestId)) return false;
    _busyRequestIds.add(requestId);
    _errorMessage = null;
    notifyListeners();

    try {
      await repository.acceptRequest(requestId);
      await Future.wait([
        refreshAll(force: true),
        searchUsers(query: _searchQuery, reset: true),
      ]);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Failed to accept connection request.';
      return false;
    } finally {
      _busyRequestIds.remove(requestId);
      notifyListeners();
    }
  }

  Future<bool> rejectRequest(String requestId) async {
    if (_busyRequestIds.contains(requestId)) return false;
    _busyRequestIds.add(requestId);
    _errorMessage = null;
    notifyListeners();

    try {
      await repository.rejectRequest(requestId);
      await Future.wait([
        refreshAll(force: true),
        searchUsers(query: _searchQuery, reset: true),
      ]);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Failed to reject connection request.';
      return false;
    } finally {
      _busyRequestIds.remove(requestId);
      notifyListeners();
    }
  }

  Future<bool> cancelSentRequest(String requestId) async {
    if (_busyRequestIds.contains(requestId)) return false;
    _busyRequestIds.add(requestId);
    _errorMessage = null;
    notifyListeners();

    try {
      await repository.cancelRequest(requestId);
      await Future.wait([
        refreshAll(force: true),
        searchUsers(query: _searchQuery, reset: true),
      ]);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Failed to cancel connection request.';
      return false;
    } finally {
      _busyRequestIds.remove(requestId);
      notifyListeners();
    }
  }

  Future<bool> removeConnection(String otherUserId) async {
    if (_busyUserIds.contains(otherUserId)) return false;
    _busyUserIds.add(otherUserId);
    _errorMessage = null;
    notifyListeners();

    try {
      await repository.removeConnection(otherUserId);
      _conversationCache.remove(otherUserId);
      await Future.wait([
        refreshAll(force: true),
        searchUsers(query: _searchQuery, reset: true),
      ]);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Failed to remove connection.';
      return false;
    } finally {
      _busyUserIds.remove(otherUserId);
      notifyListeners();
    }
  }

  Future<ChatConversationModel?> openConversationWith(
    String otherUserId, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = _conversationCache[otherUserId];
      if (cached != null) return cached;
    }

    final existing = _openConversationInFlight[otherUserId];
    if (existing != null) {
      return existing;
    }

    final future = () async {
      _lastOpenConversationStatusCode = null;
      _lastOpenConversationError = null;
      try {
        final conv = await repository.openConversationWith(otherUserId);
        _conversationCache[otherUserId] = conv;
        return conv;
      } on ApiException catch (e) {
        if (e.isUnauthorized) _sessionExpired = true;
        _errorMessage = e.message;
        _lastOpenConversationError = e.message;
        _lastOpenConversationStatusCode = e.statusCode;
        notifyListeners();
        return null;
      } catch (_) {
        const msg = 'Unable to open private conversation.';
        _errorMessage = msg;
        _lastOpenConversationError = msg;
        notifyListeners();
        return null;
      } finally {
        _openConversationInFlight.remove(otherUserId);
      }
    }();

    _openConversationInFlight[otherUserId] = future;
    return future;
  }

  @override
  void dispose() {
    _disposed = true;
    disconnectRealtime();
    _incomingMessageController.close();
    _removedConnectionController.close();
    _incomingNotificationController.close();
    super.dispose();
  }
}
