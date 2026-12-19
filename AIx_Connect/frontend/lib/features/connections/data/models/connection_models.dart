class PublicUserProfile {
  const PublicUserProfile({
    required this.id,
    required this.fullName,
    this.username = '',
    this.email = '',
    this.headline = '',
    this.company = '',
    this.avatarUrl = '',
    this.relationshipStatus = 'NONE',
    this.requestId,
    this.connectionId,
  });

  final String id;
  final String fullName;
  final String username;
  final String email;
  final String headline;
  final String company;
  final String avatarUrl;
  final String relationshipStatus; // NONE, PENDING_SENT, PENDING_RECEIVED, CONNECTED
  final String? requestId;
  final String? connectionId;

  bool get isConnected => relationshipStatus == 'CONNECTED';
  bool get isPendingSent => relationshipStatus == 'PENDING_SENT';
  bool get isPendingReceived => relationshipStatus == 'PENDING_RECEIVED';

  PublicUserProfile copyWith({
    String? relationshipStatus,
    String? requestId,
    String? connectionId,
  }) {
    return PublicUserProfile(
      id: id,
      fullName: fullName,
      username: username,
      email: email,
      headline: headline,
      company: company,
      avatarUrl: avatarUrl,
      relationshipStatus: relationshipStatus ?? this.relationshipStatus,
      requestId: requestId ?? this.requestId,
      connectionId: connectionId ?? this.connectionId,
    );
  }

  factory PublicUserProfile.fromJson(Map<String, dynamic> json) {
    return PublicUserProfile(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      relationshipStatus: (json['relationship_status'] ?? 'NONE').toString(),
      requestId: json['request_id']?.toString(),
      connectionId: json['connection_id']?.toString(),
    );
  }
}

class DiscoverUsersResult {
  const DiscoverUsersResult({
    required this.items,
    required this.totalCount,
    required this.hasMore,
  });

  final List<PublicUserProfile> items;
  final int totalCount;
  final bool hasMore;
}

class ConnectionRequestModel {
  const ConnectionRequestModel({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.user,
  });

  final String id;
  final String senderId;
  final String receiverId;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final PublicUserProfile user;

  factory ConnectionRequestModel.fromJson(Map<String, dynamic> json) {
    return ConnectionRequestModel(
      id: (json['id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      receiverId: (json['receiver_id'] ?? '').toString(),
      status: (json['status'] ?? 'PENDING').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
      user: PublicUserProfile.fromJson(
        (json['user'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

class ConnectionItemModel {
  const ConnectionItemModel({
    required this.id,
    required this.connectedAt,
    required this.user,
  });

  final String id;
  final DateTime connectedAt;
  final PublicUserProfile user;

  factory ConnectionItemModel.fromJson(Map<String, dynamic> json) {
    return ConnectionItemModel(
      id: (json['id'] ?? '').toString(),
      connectedAt:
          DateTime.tryParse((json['connected_at'] ?? '').toString()) ??
          DateTime.now(),
      user: PublicUserProfile.fromJson(
        (json['user'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

class ConnectionsSummaryModel {
  const ConnectionsSummaryModel({
    this.connectionsCount = 0,
    this.receivedPendingCount = 0,
    this.sentPendingCount = 0,
  });

  final int connectionsCount;
  final int receivedPendingCount;
  final int sentPendingCount;

  factory ConnectionsSummaryModel.fromJson(Map<String, dynamic> json) {
    return ConnectionsSummaryModel(
      connectionsCount: (json['connections_count'] as num?)?.toInt() ?? 0,
      receivedPendingCount:
          (json['received_pending_count'] as num?)?.toInt() ?? 0,
      sentPendingCount: (json['sent_pending_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ConnectionRequestActionResult {
  const ConnectionRequestActionResult({
    required this.message,
    required this.status,
    required this.requestId,
    this.connectionId,
    this.user,
  });

  final String message;
  final String status;
  final String requestId;
  final String? connectionId;
  final PublicUserProfile? user;

  factory ConnectionRequestActionResult.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    return ConnectionRequestActionResult(
      message: (json['message'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      requestId: (json['request_id'] ?? '').toString(),
      connectionId: json['connection_id']?.toString(),
      user: rawUser is Map<String, dynamic>
          ? PublicUserProfile.fromJson(rawUser)
          : null,
    );
  }
}

class ChatMessageModel {
  const ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.receiverId,
    required this.content,
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String receiverId;
  final String content;
  final DateTime createdAt;
  final DateTime? readAt;

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: (json['id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      receiverId: (json['receiver_id'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      readAt: json['read_at'] != null
          ? DateTime.tryParse(json['read_at'].toString())
          : null,
    );
  }
}

class ChatConversationModel {
  const ChatConversationModel({
    required this.id,
    required this.participants,
    required this.otherUser,
    this.lastMessageText = '',
    this.lastMessageSenderId = '',
    this.lastMessageAt,
    this.unreadCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final List<String> participants;
  final PublicUserProfile otherUser;
  final String lastMessageText;
  final String lastMessageSenderId;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ChatConversationModel.fromJson(Map<String, dynamic> json) {
    final rawParts = json['participants'];
    return ChatConversationModel(
      id: (json['id'] ?? '').toString(),
      participants: rawParts is List
          ? rawParts.map((e) => e.toString()).toList()
          : const [],
      otherUser: PublicUserProfile.fromJson(
        (json['other_user'] as Map<String, dynamic>?) ?? const {},
      ),
      lastMessageText: (json['last_message_text'] ?? '').toString(),
      lastMessageSenderId: (json['last_message_sender_id'] ?? '').toString(),
      lastMessageAt: json['last_message_at'] != null
          ? DateTime.tryParse(json['last_message_at'].toString())
          : null,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class ChatMessagesResult {
  const ChatMessagesResult({
    required this.conversation,
    required this.items,
  });

  final ChatConversationModel conversation;
  final List<ChatMessageModel> items;

  factory ChatMessagesResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return ChatMessagesResult(
      conversation: ChatConversationModel.fromJson(
        (json['conversation'] as Map<String, dynamic>?) ?? const {},
      ),
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(ChatMessageModel.fromJson)
              .toList()
          : const [],
    );
  }
}

class AppNotificationModel {
  const AppNotificationModel({
    required this.id,
    required this.recipientId,
    required this.senderId,
    required this.senderName,
    this.senderUsername = '',
    this.senderAvatarUrl = '',
    required this.type,
    required this.title,
    this.messagePreview = '',
    this.conversationId,
    this.requestId,
    this.connectionId,
    this.eventId,
    this.eventTitle = '',
    this.eventLocation = '',
    this.eventCoverUrl = '',
    this.meetingId,
    this.meetingTitle = '',
    this.meetingScheduledAt,
    this.meetingDurationMinutes,
    this.meetingLocationOrLink = '',
    this.meetingType = '',
    this.isRead = false,
    this.readAt,
    required this.createdAt,
  });

  final String id;
  final String recipientId;
  final String senderId;
  final String senderName;
  final String senderUsername;
  final String senderAvatarUrl;
  final String type; // new_message, connection_request, connection_accepted, connection_rejected
  final String title;
  final String messagePreview;
  final String? conversationId;
  final String? requestId;
  final String? connectionId;
  final String? eventId;
  final String eventTitle;
  final String eventLocation;
  final String eventCoverUrl;
  final String? meetingId;
  final String meetingTitle;
  final DateTime? meetingScheduledAt;
  final int? meetingDurationMinutes;
  final String meetingLocationOrLink;
  final String meetingType;
  final bool isRead;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isMessageNotification => type == 'new_message';
  bool get isConnectionRequestNotification => type == 'connection_request';
  bool get isAcceptedNotification => type == 'connection_accepted';
  bool get isRejectedNotification => type == 'connection_rejected';
  bool get isEventNotification => type == 'new_event';
  bool get isMeetingInviteNotification => type == 'meeting_invite';
  bool get isMeetingNotification =>
      type == 'meeting_invite' ||
      type == 'meeting_rsvp' ||
      type == 'meeting_updated' ||
      type == 'meeting_cancelled';

  AppNotificationModel copyWith({bool? isRead, DateTime? readAt}) {
    return AppNotificationModel(
      id: id,
      recipientId: recipientId,
      senderId: senderId,
      senderName: senderName,
      senderUsername: senderUsername,
      senderAvatarUrl: senderAvatarUrl,
      type: type,
      title: title,
      messagePreview: messagePreview,
      conversationId: conversationId,
      requestId: requestId,
      connectionId: connectionId,
      eventId: eventId,
      eventTitle: eventTitle,
      eventLocation: eventLocation,
      eventCoverUrl: eventCoverUrl,
      meetingId: meetingId,
      meetingTitle: meetingTitle,
      meetingScheduledAt: meetingScheduledAt,
      meetingDurationMinutes: meetingDurationMinutes,
      meetingLocationOrLink: meetingLocationOrLink,
      meetingType: meetingType,
      isRead: isRead ?? this.isRead,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt,
    );
  }

  factory AppNotificationModel.fromJson(Map<String, dynamic> json) {
    return AppNotificationModel(
      id: (json['id'] ?? '').toString(),
      recipientId: (json['recipient_id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      senderName: (json['sender_name'] ?? 'User').toString(),
      senderUsername: (json['sender_username'] ?? '').toString(),
      senderAvatarUrl: (json['sender_avatar_url'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      messagePreview: (json['message_preview'] ?? '').toString(),
      conversationId: json['conversation_id']?.toString(),
      requestId: json['request_id']?.toString(),
      connectionId: json['connection_id']?.toString(),
      eventId: json['event_id']?.toString(),
      eventTitle: (json['event_title'] ?? '').toString(),
      eventLocation: (json['event_location'] ?? '').toString(),
      eventCoverUrl: (json['event_cover_url'] ?? '').toString(),
      meetingId: json['meeting_id']?.toString(),
      meetingTitle: (json['meeting_title'] ?? '').toString(),
      meetingScheduledAt: json['meeting_scheduled_at'] != null
          ? DateTime.tryParse(json['meeting_scheduled_at'].toString())
          : null,
      meetingDurationMinutes:
          (json['meeting_duration_minutes'] as num?)?.toInt(),
      meetingLocationOrLink: (json['meeting_location_or_link'] ?? '').toString(),
      meetingType: (json['meeting_type'] ?? '').toString(),
      isRead: json['is_read'] as bool? ?? false,
      readAt: json['read_at'] != null
          ? DateTime.tryParse(json['read_at'].toString())
          : null,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class NotificationsListResult {
  const NotificationsListResult({
    required this.items,
    this.unreadCount = 0,
    this.totalCount = 0,
  });

  final List<AppNotificationModel> items;
  final int unreadCount;
  final int totalCount;

  factory NotificationsListResult.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    final items = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(AppNotificationModel.fromJson)
            .toList()
        : <AppNotificationModel>[];
    return NotificationsListResult(
      items: items,
      unreadCount: (json['unread_count'] as num?)?.toInt() ??
          items.where((n) => !n.isRead).length,
      totalCount: (json['total_count'] as num?)?.toInt() ?? items.length,
    );
  }
}

class NotificationMarkReadResult {
  const NotificationMarkReadResult({
    required this.notification,
    required this.unreadCount,
  });

  final AppNotificationModel notification;
  final int unreadCount;

  factory NotificationMarkReadResult.fromJson(Map<String, dynamic> json) {
    return NotificationMarkReadResult(
      notification: AppNotificationModel.fromJson(
        (json['notification'] as Map<String, dynamic>?) ?? const {},
      ),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
    );
  }
}
