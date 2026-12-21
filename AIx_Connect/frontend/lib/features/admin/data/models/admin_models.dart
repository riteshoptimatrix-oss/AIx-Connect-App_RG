class AdminTopSearchItem {
  const AdminTopSearchItem({required this.query, required this.count});

  final String query;
  final int count;

  factory AdminTopSearchItem.fromJson(Map<String, dynamic> json) {
    return AdminTopSearchItem(
      query: (json['query'] ?? '').toString(),
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminRecentUserItem {
  const AdminRecentUserItem({
    required this.id,
    required this.fullName,
    required this.email,
    this.username = '',
    this.role = 'user',
    this.userType,
    this.isActive = true,
    this.businessProfileCompleted = false,
    required this.createdAt,
  });

  final String id;
  final String fullName;
  final String email;
  final String username;
  final String role;
  final String? userType;
  final bool isActive;
  final bool businessProfileCompleted;
  final DateTime createdAt;

  factory AdminRecentUserItem.fromJson(Map<String, dynamic> json) {
    return AdminRecentUserItem(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      role: (json['role'] ?? 'user').toString(),
      userType: json['user_type']?.toString(),
      isActive: json['is_active'] as bool? ?? true,
      businessProfileCompleted:
          json['business_profile_completed'] as bool? ?? false,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminDashboardData {
  const AdminDashboardData({
    this.totalUsers = 0,
    this.activeUsers = 0,
    this.blockedUsers = 0,
    this.explorersCount = 0,
    this.businessOwnersCount = 0,
    this.completedBusinessProfiles = 0,
    this.newUsers7d = 0,
    this.totalContacts = 0,
    this.scannedCardsCount = 0,
    this.manualContactsCount = 0,
    this.geocodedContactsCount = 0,
    this.totalConnections = 0,
    this.pendingRequestsCount = 0,
    this.totalConversations = 0,
    this.totalMessages = 0,
    this.totalNotifications = 0,
    this.totalMediaFiles = 0,
    this.totalMediaBytes = 0,
    this.totalLogs = 0,
    this.recentUsers = const [],
    this.topSearches = const [],
  });

  final int totalUsers;
  final int activeUsers;
  final int blockedUsers;
  final int explorersCount;
  final int businessOwnersCount;
  final int completedBusinessProfiles;
  final int newUsers7d;
  final int totalContacts;
  final int scannedCardsCount;
  final int manualContactsCount;
  final int geocodedContactsCount;
  final int totalConnections;
  final int pendingRequestsCount;
  final int totalConversations;
  final int totalMessages;
  final int totalNotifications;
  final int totalMediaFiles;
  final int totalMediaBytes;
  final int totalLogs;
  final List<AdminRecentUserItem> recentUsers;
  final List<AdminTopSearchItem> topSearches;

  String get formattedMediaSize => formatBytes(totalMediaBytes);

  factory AdminDashboardData.fromJson(Map<String, dynamic> json) {
    final rawUsers = json['recent_users'];
    final rawSearches = json['top_searches'];
    return AdminDashboardData(
      totalUsers: (json['total_users'] as num?)?.toInt() ?? 0,
      activeUsers: (json['active_users'] as num?)?.toInt() ?? 0,
      blockedUsers: (json['blocked_users'] as num?)?.toInt() ?? 0,
      explorersCount: (json['explorers_count'] as num?)?.toInt() ?? 0,
      businessOwnersCount:
          (json['business_owners_count'] as num?)?.toInt() ?? 0,
      completedBusinessProfiles:
          (json['completed_business_profiles'] as num?)?.toInt() ?? 0,
      newUsers7d: (json['new_users_7d'] as num?)?.toInt() ?? 0,
      totalContacts: (json['total_contacts'] as num?)?.toInt() ?? 0,
      scannedCardsCount: (json['scanned_cards_count'] as num?)?.toInt() ?? 0,
      manualContactsCount:
          (json['manual_contacts_count'] as num?)?.toInt() ?? 0,
      geocodedContactsCount:
          (json['geocoded_contacts_count'] as num?)?.toInt() ?? 0,
      totalConnections: (json['total_connections'] as num?)?.toInt() ?? 0,
      pendingRequestsCount:
          (json['pending_requests_count'] as num?)?.toInt() ?? 0,
      totalConversations: (json['total_conversations'] as num?)?.toInt() ?? 0,
      totalMessages: (json['total_messages'] as num?)?.toInt() ?? 0,
      totalNotifications: (json['total_notifications'] as num?)?.toInt() ?? 0,
      totalMediaFiles: (json['total_media_files'] as num?)?.toInt() ?? 0,
      totalMediaBytes: (json['total_media_bytes'] as num?)?.toInt() ?? 0,
      totalLogs: (json['total_logs'] as num?)?.toInt() ?? 0,
      recentUsers: rawUsers is List
          ? rawUsers
              .whereType<Map<String, dynamic>>()
              .map(AdminRecentUserItem.fromJson)
              .toList()
          : const [],
      topSearches: rawSearches is List
          ? rawSearches
              .whereType<Map<String, dynamic>>()
              .map(AdminTopSearchItem.fromJson)
              .toList()
          : const [],
    );
  }
}

class AdminUserListItem {
  const AdminUserListItem({
    required this.id,
    required this.fullName,
    required this.email,
    this.username = '',
    this.headline = '',
    this.company = '',
    this.role = 'user',
    this.userType,
    this.businessProfileCompleted = false,
    this.businessName = '',
    this.isActive = true,
    this.contactsCount = 0,
    this.connectionsCount = 0,
    this.mediaCount = 0,
    this.hasLeadfinderAccess = false,
    this.leadfinderLeadsCount = 0,
    this.leadfinderApiKeyMasked = '',
    this.leadfinderConnectionStatus = 'not_configured',
    required this.createdAt,
  });

  final String id;
  final String fullName;
  final String email;
  final String username;
  final String headline;
  final String company;
  final String role;
  final String? userType;
  final bool businessProfileCompleted;
  final String businessName;
  final bool isActive;
  final int contactsCount;
  final int connectionsCount;
  final int mediaCount;
  final bool hasLeadfinderAccess;
  final int leadfinderLeadsCount;
  final String leadfinderApiKeyMasked;
  final String leadfinderConnectionStatus;
  final DateTime createdAt;

  AdminUserListItem copyWith({
    bool? isActive,
    bool? hasLeadfinderAccess,
    int? leadfinderLeadsCount,
    String? leadfinderApiKeyMasked,
    String? leadfinderConnectionStatus,
  }) {
    return AdminUserListItem(
      id: id,
      fullName: fullName,
      email: email,
      username: username,
      headline: headline,
      company: company,
      role: role,
      userType: userType,
      businessProfileCompleted: businessProfileCompleted,
      businessName: businessName,
      isActive: isActive ?? this.isActive,
      contactsCount: contactsCount,
      connectionsCount: connectionsCount,
      mediaCount: mediaCount,
      hasLeadfinderAccess: hasLeadfinderAccess ?? this.hasLeadfinderAccess,
      leadfinderLeadsCount: leadfinderLeadsCount ?? this.leadfinderLeadsCount,
      leadfinderApiKeyMasked:
          leadfinderApiKeyMasked ?? this.leadfinderApiKeyMasked,
      leadfinderConnectionStatus:
          leadfinderConnectionStatus ?? this.leadfinderConnectionStatus,
      createdAt: createdAt,
    );
  }

  factory AdminUserListItem.fromJson(Map<String, dynamic> json) {
    return AdminUserListItem(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      role: (json['role'] ?? 'user').toString(),
      userType: json['user_type']?.toString(),
      businessProfileCompleted:
          json['business_profile_completed'] as bool? ?? false,
      businessName: (json['business_name'] ?? '').toString(),
      isActive: json['is_active'] as bool? ?? true,
      contactsCount: (json['contacts_count'] as num?)?.toInt() ?? 0,
      connectionsCount: (json['connections_count'] as num?)?.toInt() ?? 0,
      mediaCount: (json['media_count'] as num?)?.toInt() ?? 0,
      hasLeadfinderAccess: json['has_leadfinder_access'] as bool? ?? false,
      leadfinderLeadsCount:
          (json['leadfinder_leads_count'] as num?)?.toInt() ?? 0,
      leadfinderApiKeyMasked:
          (json['leadfinder_api_key_masked'] ?? '').toString(),
      leadfinderConnectionStatus:
          (json['leadfinder_connection_status'] ?? 'not_configured').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminActivityLogItem {
  const AdminActivityLogItem({
    required this.id,
    this.userId,
    this.userEmail = '',
    this.userName = '',
    required this.action,
    required this.module,
    this.status = 'success',
    this.detail = '',
    this.ipAddress = '',
    required this.createdAt,
  });

  final String id;
  final String? userId;
  final String userEmail;
  final String userName;
  final String action;
  final String module;
  final String status;
  final String detail;
  final String ipAddress;
  final DateTime createdAt;

  factory AdminActivityLogItem.fromJson(Map<String, dynamic> json) {
    return AdminActivityLogItem(
      id: (json['id'] ?? '').toString(),
      userId: json['user_id']?.toString(),
      userEmail: (json['user_email'] ?? '').toString(),
      userName: (json['user_name'] ?? '').toString(),
      action: (json['action'] ?? '').toString(),
      module: (json['module'] ?? '').toString(),
      status: (json['status'] ?? 'success').toString(),
      detail: (json['detail'] ?? '').toString(),
      ipAddress: (json['ip_address'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminActivityLogsResult {
  const AdminActivityLogsResult({
    this.items = const [],
    this.totalCount = 0,
    this.availableActions = const [],
    this.availableModules = const [],
  });

  final List<AdminActivityLogItem> items;
  final int totalCount;
  final List<String> availableActions;
  final List<String> availableModules;

  factory AdminActivityLogsResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final rawActions = json['available_actions'];
    final rawModules = json['available_modules'];
    return AdminActivityLogsResult(
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(AdminActivityLogItem.fromJson)
              .toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      availableActions: rawActions is List
          ? rawActions.map((e) => e.toString()).toList()
          : const [],
      availableModules: rawModules is List
          ? rawModules.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class AdminContactItem {
  const AdminContactItem({
    required this.id,
    required this.userId,
    this.ownerName = '',
    this.ownerEmail = '',
    required this.fullName,
    this.company = '',
    this.phoneNumbers = const [],
    this.email = '',
    this.area = '',
    this.plotNo = '',
    this.isScannedCard = false,
    this.hasCoordinates = false,
    this.mapUrl = '',
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String ownerName;
  final String ownerEmail;
  final String fullName;
  final String company;
  final List<String> phoneNumbers;
  final String email;
  final String area;
  final String plotNo;
  final bool isScannedCard;
  final bool hasCoordinates;
  final String mapUrl;
  final DateTime createdAt;

  factory AdminContactItem.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phone_numbers'];
    return AdminContactItem(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      ownerName: (json['owner_name'] ?? '').toString(),
      ownerEmail: (json['owner_email'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      phoneNumbers: rawPhones is List
          ? rawPhones.map((e) => e.toString()).toList()
          : const [],
      email: (json['email'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      plotNo: (json['plot_no'] ?? '').toString(),
      isScannedCard: json['is_scanned_card'] as bool? ?? false,
      hasCoordinates: json['has_coordinates'] as bool? ?? false,
      mapUrl: (json['map_url'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminContactsResult {
  const AdminContactsResult({
    this.items = const [],
    this.totalCount = 0,
    this.scannedCount = 0,
    this.manualCount = 0,
    this.geocodedCount = 0,
  });

  final List<AdminContactItem> items;
  final int totalCount;
  final int scannedCount;
  final int manualCount;
  final int geocodedCount;

  factory AdminContactsResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return AdminContactsResult(
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(AdminContactItem.fromJson)
              .toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      scannedCount: (json['scanned_count'] as num?)?.toInt() ?? 0,
      manualCount: (json['manual_count'] as num?)?.toInt() ?? 0,
      geocodedCount: (json['geocoded_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminCategoryItem {
  const AdminCategoryItem({
    required this.slug,
    required this.name,
    this.keywords = const [],
    this.sortOrder = 0,
    this.isEnabled = true,
  });

  final String slug;
  final String name;
  final List<String> keywords;
  final int sortOrder;
  final bool isEnabled;

  factory AdminCategoryItem.fromJson(Map<String, dynamic> json) {
    final rawKw = json['keywords'];
    return AdminCategoryItem(
      slug: (json['slug'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      keywords: rawKw is List ? rawKw.map((e) => e.toString()).toList() : const [],
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      isEnabled: json['is_enabled'] as bool? ?? true,
    );
  }
}

class AdminConnectionsMonitorData {
  const AdminConnectionsMonitorData({
    this.totalConnections = 0,
    this.pendingRequests = 0,
    this.acceptedRequests = 0,
    this.rejectedRequests = 0,
    this.cancelledRequests = 0,
    this.topSearches = const [],
  });

  final int totalConnections;
  final int pendingRequests;
  final int acceptedRequests;
  final int rejectedRequests;
  final int cancelledRequests;
  final List<AdminTopSearchItem> topSearches;

  factory AdminConnectionsMonitorData.fromJson(Map<String, dynamic> json) {
    final rawSearches = json['top_searches'];
    return AdminConnectionsMonitorData(
      totalConnections: (json['total_connections'] as num?)?.toInt() ?? 0,
      pendingRequests: (json['pending_requests'] as num?)?.toInt() ?? 0,
      acceptedRequests: (json['accepted_requests'] as num?)?.toInt() ?? 0,
      rejectedRequests: (json['rejected_requests'] as num?)?.toInt() ?? 0,
      cancelledRequests: (json['cancelled_requests'] as num?)?.toInt() ?? 0,
      topSearches: rawSearches is List
          ? rawSearches
              .whereType<Map<String, dynamic>>()
              .map(AdminTopSearchItem.fromJson)
              .toList()
          : const [],
    );
  }
}

class AdminMediaItem {
  const AdminMediaItem({
    required this.id,
    required this.ownerUserId,
    this.ownerName = '',
    this.ownerEmail = '',
    required this.title,
    required this.mediaType,
    required this.filename,
    required this.contentType,
    required this.fileSize,
    this.visibility = 'network',
    required this.downloadPath,
    required this.createdAt,
  });

  final String id;
  final String ownerUserId;
  final String ownerName;
  final String ownerEmail;
  final String title;
  final String mediaType;
  final String filename;
  final String contentType;
  final int fileSize;
  final String visibility;
  final String downloadPath;
  final DateTime createdAt;

  String get formattedSize => formatBytes(fileSize);

  factory AdminMediaItem.fromJson(Map<String, dynamic> json) {
    return AdminMediaItem(
      id: (json['id'] ?? '').toString(),
      ownerUserId: (json['owner_user_id'] ?? '').toString(),
      ownerName: (json['owner_name'] ?? '').toString(),
      ownerEmail: (json['owner_email'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      mediaType: (json['media_type'] ?? 'other').toString(),
      filename: (json['filename'] ?? 'file').toString(),
      contentType:
          (json['content_type'] ?? 'application/octet-stream').toString(),
      fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
      visibility: (json['visibility'] ?? 'network').toString(),
      downloadPath: (json['download_path'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminMediaResult {
  const AdminMediaResult({
    this.items = const [],
    this.totalCount = 0,
    this.totalBytes = 0,
    this.countsByType = const {},
  });

  final List<AdminMediaItem> items;
  final int totalCount;
  final int totalBytes;
  final Map<String, int> countsByType;

  String get formattedTotalSize => formatBytes(totalBytes);

  factory AdminMediaResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final rawCounts = json['counts_by_type'];
    return AdminMediaResult(
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(AdminMediaItem.fromJson)
              .toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      countsByType: rawCounts is Map
          ? rawCounts.map(
              (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
            )
          : const {},
    );
  }
}

class AdminMessagesStatsData {
  const AdminMessagesStatsData({
    this.totalConversations = 0,
    this.totalMessages = 0,
    this.messagesLast24h = 0,
    this.messagesLast7d = 0,
    this.activeParticipants7d = 0,
    this.note = '',
  });

  final int totalConversations;
  final int totalMessages;
  final int messagesLast24h;
  final int messagesLast7d;
  final int activeParticipants7d;
  final String note;

  factory AdminMessagesStatsData.fromJson(Map<String, dynamic> json) {
    return AdminMessagesStatsData(
      totalConversations: (json['total_conversations'] as num?)?.toInt() ?? 0,
      totalMessages: (json['total_messages'] as num?)?.toInt() ?? 0,
      messagesLast24h: (json['messages_last_24h'] as num?)?.toInt() ?? 0,
      messagesLast7d: (json['messages_last_7d'] as num?)?.toInt() ?? 0,
      activeParticipants7d:
          (json['active_participants_7d'] as num?)?.toInt() ?? 0,
      note: (json['note'] ?? '').toString(),
    );
  }
}

class AdminSystemHealthData {
  const AdminSystemHealthData({
    this.databaseStatus = 'unknown',
    this.environment = '',
    this.appVersion = '',
    this.collectionCounts = const {},
    this.services = const {},
  });

  final String databaseStatus;
  final String environment;
  final String appVersion;
  final Map<String, int> collectionCounts;
  final Map<String, bool> services;

  factory AdminSystemHealthData.fromJson(Map<String, dynamic> json) {
    final rawCols = json['collection_counts'];
    final rawSvcs = json['services'];
    return AdminSystemHealthData(
      databaseStatus: (json['database_status'] ?? 'unknown').toString(),
      environment: (json['environment'] ?? '').toString(),
      appVersion: (json['app_version'] ?? '').toString(),
      collectionCounts: rawCols is Map
          ? rawCols.map(
              (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
            )
          : const {},
      services: rawSvcs is Map
          ? rawSvcs.map((k, v) => MapEntry(k.toString(), v == true))
          : const {},
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

class AdminLeadFinderSyncSummary {
  const AdminLeadFinderSyncSummary({
    this.totalFetched = 0,
    this.importedCount = 0,
    this.updatedCount = 0,
    this.skippedCount = 0,
    this.geocodedCount = 0,
    this.invalidCount = 0,
    this.durationMs = 0,
  });

  final int totalFetched;
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final int geocodedCount;
  final int invalidCount;
  final int durationMs;

  factory AdminLeadFinderSyncSummary.fromJson(Map<String, dynamic> json) {
    return AdminLeadFinderSyncSummary(
      totalFetched: (json['total_fetched'] as num?)?.toInt() ?? 0,
      importedCount: (json['imported_count'] as num?)?.toInt() ?? 0,
      updatedCount: (json['updated_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      geocodedCount: (json['geocoded_count'] as num?)?.toInt() ?? 0,
      invalidCount: (json['invalid_count'] as num?)?.toInt() ?? 0,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminLeadFinderSyncLogItem {
  const AdminLeadFinderSyncLogItem({
    required this.id,
    required this.triggerType,
    this.triggeredByEmail = '',
    this.targetUserId,
    this.targetUserEmail = '',
    required this.status,
    this.connectionStatus = '',
    this.totalFetched = 0,
    this.importedCount = 0,
    this.updatedCount = 0,
    this.skippedCount = 0,
    this.geocodedCount = 0,
    this.errorMessage = '',
    this.durationMs = 0,
    required this.createdAt,
  });

  final String id;
  final String triggerType;
  final String triggeredByEmail;
  final String? targetUserId;
  final String targetUserEmail;
  final String status;
  final String connectionStatus;
  final int totalFetched;
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final int geocodedCount;
  final String errorMessage;
  final int durationMs;
  final DateTime createdAt;

  factory AdminLeadFinderSyncLogItem.fromJson(Map<String, dynamic> json) {
    return AdminLeadFinderSyncLogItem(
      id: (json['id'] ?? '').toString(),
      triggerType: (json['trigger_type'] ?? 'sync').toString(),
      triggeredByEmail: (json['triggered_by_email'] ?? '').toString(),
      targetUserId: json['target_user_id']?.toString(),
      targetUserEmail: (json['target_user_email'] ?? '').toString(),
      status: (json['status'] ?? 'success').toString(),
      connectionStatus: (json['connection_status'] ?? '').toString(),
      totalFetched: (json['total_fetched'] as num?)?.toInt() ?? 0,
      importedCount: (json['imported_count'] as num?)?.toInt() ?? 0,
      updatedCount: (json['updated_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      geocodedCount: (json['geocoded_count'] as num?)?.toInt() ?? 0,
      errorMessage: (json['error_message'] ?? '').toString(),
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdminUserLeadFinderKeyItem {
  const AdminUserLeadFinderKeyItem({
    required this.userId,
    this.userFullName = '',
    this.userEmail = '',
    this.userIsActive = true,
    this.hasApiKey = false,
    this.apiKeyMasked = '',
    this.isEnabled = false,
    this.connectionStatus = 'not_configured',
    this.lastError = '',
    this.lastValidatedAt,
    this.lastSyncedAt,
    this.syncedLeadsCount = 0,
    this.lastSyncSummary,
    this.updatedAt,
  });

  final String userId;
  final String userFullName;
  final String userEmail;
  final bool userIsActive;
  final bool hasApiKey;
  final String apiKeyMasked;
  final bool isEnabled;
  final String connectionStatus;
  final String lastError;
  final DateTime? lastValidatedAt;
  final DateTime? lastSyncedAt;
  final int syncedLeadsCount;
  final AdminLeadFinderSyncSummary? lastSyncSummary;
  final DateTime? updatedAt;

  String get statusLabel {
    switch (connectionStatus) {
      case 'connected':
        return 'Connected';
      case 'invalid_api_key':
        return 'Invalid API Key';
      case 'connection_failed':
        return 'Connection Failed';
      case 'disabled':
        return 'Integration Disabled';
      default:
        return 'Not Configured';
    }
  }

  factory AdminUserLeadFinderKeyItem.fromJson(Map<String, dynamic> json) {
    final rawSummary = json['last_sync_summary'];
    return AdminUserLeadFinderKeyItem(
      userId: (json['user_id'] ?? '').toString(),
      userFullName: (json['user_full_name'] ?? '').toString(),
      userEmail: (json['user_email'] ?? '').toString(),
      userIsActive: json['user_is_active'] as bool? ?? true,
      hasApiKey: json['has_api_key'] as bool? ?? false,
      apiKeyMasked: (json['api_key_masked'] ?? '').toString(),
      isEnabled: json['is_enabled'] as bool? ?? false,
      connectionStatus:
          (json['connection_status'] ?? 'not_configured').toString(),
      lastError: (json['last_error'] ?? '').toString(),
      lastValidatedAt: json['last_validated_at'] is String
          ? DateTime.tryParse(json['last_validated_at'] as String)
          : null,
      lastSyncedAt: json['last_synced_at'] is String
          ? DateTime.tryParse(json['last_synced_at'] as String)
          : null,
      syncedLeadsCount: (json['synced_leads_count'] as num?)?.toInt() ?? 0,
      lastSyncSummary: rawSummary is Map<String, dynamic>
          ? AdminLeadFinderSyncSummary.fromJson(rawSummary)
          : null,
      updatedAt: json['updated_at'] is String
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
    );
  }
}

class AdminLeadFinderConfigData {
  const AdminLeadFinderConfigData({
    this.provider = 'leadfinder_agent',
    this.isEnabled = false,
    this.hasApiKey = false,
    this.apiKeyMasked = '',
    this.allowAllUsers = false,
    this.allowedUserEmails = const [],
    this.connectionStatus = 'not_configured',
    this.lastError = '',
    this.lastValidatedAt,
    this.lastSyncedAt,
    this.cachedLeadsCount = 0,
    this.totalConfiguredUsers = 0,
    this.enabledUsersCount = 0,
    this.connectedUsersCount = 0,
    this.totalSyncedLeadsCount = 0,
    this.lastSyncSummary,
    this.userConfigs = const [],
    this.recentLogs = const [],
  });

  final String provider;
  final bool isEnabled;
  final bool hasApiKey;
  final String apiKeyMasked;
  final bool allowAllUsers;
  final List<String> allowedUserEmails;
  final String connectionStatus;
  final String lastError;
  final DateTime? lastValidatedAt;
  final DateTime? lastSyncedAt;
  final int cachedLeadsCount;
  final int totalConfiguredUsers;
  final int enabledUsersCount;
  final int connectedUsersCount;
  final int totalSyncedLeadsCount;
  final AdminLeadFinderSyncSummary? lastSyncSummary;
  final List<AdminUserLeadFinderKeyItem> userConfigs;
  final List<AdminLeadFinderSyncLogItem> recentLogs;

  String get statusLabel {
    switch (connectionStatus) {
      case 'connected':
        return 'Connected';
      case 'invalid_api_key':
        return 'Invalid API Key';
      case 'connection_failed':
        return 'Connection Failed';
      case 'disabled':
        return 'Integration Disabled';
      default:
        return 'Not Configured';
    }
  }

  AdminUserLeadFinderKeyItem? findUserConfig(String userId) {
    for (final item in userConfigs) {
      if (item.userId == userId) return item;
    }
    return null;
  }

  factory AdminLeadFinderConfigData.fromJson(Map<String, dynamic> json) {
    final rawAllowed = json['allowed_user_emails'];
    final rawSummary = json['last_sync_summary'];
    final rawUserConfigs = json['user_configs'];
    final rawLogs = json['recent_logs'];
    return AdminLeadFinderConfigData(
      provider: (json['provider'] ?? 'leadfinder_agent').toString(),
      isEnabled: json['is_enabled'] as bool? ?? false,
      hasApiKey: json['has_api_key'] as bool? ?? false,
      apiKeyMasked: (json['api_key_masked'] ?? '').toString(),
      allowAllUsers: json['allow_all_users'] as bool? ?? false,
      allowedUserEmails: rawAllowed is List
          ? rawAllowed.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      connectionStatus:
          (json['connection_status'] ?? 'not_configured').toString(),
      lastError: (json['last_error'] ?? '').toString(),
      lastValidatedAt: json['last_validated_at'] is String
          ? DateTime.tryParse(json['last_validated_at'] as String)
          : null,
      lastSyncedAt: json['last_synced_at'] is String
          ? DateTime.tryParse(json['last_synced_at'] as String)
          : null,
      cachedLeadsCount: (json['cached_leads_count'] as num?)?.toInt() ?? 0,
      totalConfiguredUsers:
          (json['total_configured_users'] as num?)?.toInt() ?? 0,
      enabledUsersCount: (json['enabled_users_count'] as num?)?.toInt() ?? 0,
      connectedUsersCount:
          (json['connected_users_count'] as num?)?.toInt() ?? 0,
      totalSyncedLeadsCount:
          (json['total_synced_leads_count'] as num?)?.toInt() ?? 0,
      lastSyncSummary: rawSummary is Map<String, dynamic>
          ? AdminLeadFinderSyncSummary.fromJson(rawSummary)
          : null,
      userConfigs: rawUserConfigs is List
          ? rawUserConfigs
              .whereType<Map<String, dynamic>>()
              .map(AdminUserLeadFinderKeyItem.fromJson)
              .toList()
          : const [],
      recentLogs: rawLogs is List
          ? rawLogs
              .whereType<Map<String, dynamic>>()
              .map(AdminLeadFinderSyncLogItem.fromJson)
              .toList()
          : const [],
    );
  }
}
