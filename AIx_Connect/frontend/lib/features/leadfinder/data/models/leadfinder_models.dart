import '../../../scan_card/data/models/scan_card_models.dart';

class UserLeadFinderStatus {
  const UserLeadFinderStatus({
    this.isEnabled = false,
    this.isConfigured = false,
    this.isAuthorized = false,
    this.connectionStatus = 'not_configured',
    this.lastSyncedAt,
    this.userLeadsCount = 0,
    this.enrichmentInProgress = false,
    this.enrichmentTotal = 0,
    this.enrichmentCompleted = 0,
    this.enrichmentUpdated = 0,
    this.enrichmentCurrentLead = '',
    this.enrichmentError,
    this.message = '',
  });

  final bool isEnabled;
  final bool isConfigured;
  final bool isAuthorized;
  final String connectionStatus;
  final DateTime? lastSyncedAt;
  final int userLeadsCount;
  final bool enrichmentInProgress;
  final int enrichmentTotal;
  final int enrichmentCompleted;
  final int enrichmentUpdated;
  final String enrichmentCurrentLead;
  final String? enrichmentError;
  final String message;

  bool get hasAccess => isConfigured && isEnabled && isAuthorized;

  factory UserLeadFinderStatus.fromJson(Map<String, dynamic> json) {
    return UserLeadFinderStatus(
      isEnabled: json['is_enabled'] as bool? ?? false,
      isConfigured: json['is_configured'] as bool? ?? false,
      isAuthorized: json['is_authorized'] as bool? ?? false,
      connectionStatus:
          (json['connection_status'] ?? 'not_configured').toString(),
      lastSyncedAt: json['last_synced_at'] is String
          ? DateTime.tryParse(json['last_synced_at'] as String)
          : null,
      userLeadsCount: (json['user_leads_count'] as num?)?.toInt() ?? 0,
      enrichmentInProgress: json['enrichment_in_progress'] as bool? ?? false,
      enrichmentTotal: (json['enrichment_total'] as num?)?.toInt() ?? 0,
      enrichmentCompleted: (json['enrichment_completed'] as num?)?.toInt() ?? 0,
      enrichmentUpdated: (json['enrichment_updated'] as num?)?.toInt() ?? 0,
      enrichmentCurrentLead:
          (json['enrichment_current_lead'] ?? '').toString(),
      enrichmentError: json['enrichment_error']?.toString(),
      message: (json['message'] ?? '').toString(),
    );
  }
}

class UserLeadFinderSyncResult {
  const UserLeadFinderSyncResult({
    this.success = true,
    this.message = '',
    this.totalFetched = 0,
    this.importedCount = 0,
    this.updatedCount = 0,
    this.skippedCount = 0,
    this.geocodedCount = 0,
    this.invalidCount = 0,
    this.totalUserLeads = 0,
    this.enrichmentQueuedCount = 0,
    this.syncedAt,
    this.items = const [],
  });

  final bool success;
  final String message;
  final int totalFetched;
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final int geocodedCount;
  final int invalidCount;
  final int totalUserLeads;
  final int enrichmentQueuedCount;
  final DateTime? syncedAt;
  final List<SavedScannedContact> items;

  factory UserLeadFinderSyncResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return UserLeadFinderSyncResult(
      success: json['success'] as bool? ?? true,
      message: (json['message'] ?? '').toString(),
      totalFetched: (json['total_fetched'] as num?)?.toInt() ?? 0,
      importedCount: (json['imported_count'] as num?)?.toInt() ?? 0,
      updatedCount: (json['updated_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      geocodedCount: (json['geocoded_count'] as num?)?.toInt() ?? 0,
      invalidCount: (json['invalid_count'] as num?)?.toInt() ?? 0,
      totalUserLeads: (json['total_user_leads'] as num?)?.toInt() ?? 0,
      enrichmentQueuedCount:
          (json['enrichment_queued_count'] as num?)?.toInt() ?? 0,
      syncedAt: json['synced_at'] is String
          ? DateTime.tryParse(json['synced_at'] as String)
          : null,
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(SavedScannedContact.fromJson)
              .toList()
          : const [],
    );
  }
}
