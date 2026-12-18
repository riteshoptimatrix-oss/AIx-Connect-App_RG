import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../models/dashboard_models.dart';

class EndpointResult<T> {
  const EndpointResult._({
    this.data,
    this.isAvailable = true,
    this.errorMessage,
    this.isUnauthorized = false,
  });

  final T? data;
  final bool isAvailable;
  final String? errorMessage;
  final bool isUnauthorized;

  factory EndpointResult.success(T data) => EndpointResult._(data: data);

  factory EndpointResult.unavailable() =>
      const EndpointResult._(isAvailable: false);

  factory EndpointResult.error(
    String message, {
    bool isUnauthorized = false,
  }) =>
      EndpointResult._(
        errorMessage: message,
        isUnauthorized: isUnauthorized,
      );
}

class DashboardRepository {
  DashboardRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<EndpointResult<DashboardSummary>> fetchSummary() async {
    return _safeGet(
      '/dashboard/summary',
      (json) => DashboardSummary.fromJson(json),
    );
  }

  Future<EndpointResult<List<LeadItem>>> fetchLeads() async {
    return _safeGetList(
      '/leads/feed',
      (item) => LeadItem.fromJson(item),
    );
  }

  Future<EndpointResult<List<MeetingItem>>> fetchMeetings() async {
    return _safeGetList(
      '/meetings/upcoming',
      (item) => MeetingItem.fromJson(item),
    );
  }

  Future<EndpointResult<List<EventAlertItem>>> fetchEventsAndAlerts() async {
    return _safeGetList(
      '/events/alerts',
      (item) => EventAlertItem.fromJson(item),
    );
  }

  Future<EndpointResult<List<RecentContactItem>>> fetchRecentContacts() async {
    return _safeGetList(
      '/contacts/recent',
      (item) => RecentContactItem.fromJson(item),
    );
  }

  Future<EndpointResult<List<AreaLeadSnapshot>>> fetchAreaSnapshot() async {
    return _safeGetList(
      '/leads/areas',
      (item) => AreaLeadSnapshot.fromJson(item),
    );
  }

  Future<EndpointResult<bool>> connectLead(String leadId) async {
    final sanitizedId = Uri.encodeComponent(leadId.trim());
    try {
      await apiClient.post('/leads/$sanitizedId/connect', requiresAuth: true);
      return EndpointResult.success(true);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return EndpointResult.unavailable();
      }
      return EndpointResult.error(
        e.message,
        isUnauthorized: e.isUnauthorized,
      );
    }
  }

  Future<EndpointResult<bool>> importContacts() async {
    try {
      await apiClient.post('/contacts/import', requiresAuth: true);
      return EndpointResult.success(true);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return EndpointResult.unavailable();
      }
      return EndpointResult.error(
        e.message,
        isUnauthorized: e.isUnauthorized,
      );
    }
  }

  Future<EndpointResult<List<NetworkSearchResult>>> searchNetwork({
    required String query,
    required NetworkSearchFilter filter,
  }) async {
    final cleaned = query.trim();
    if (cleaned.isEmpty) {
      return EndpointResult.success(const []);
    }
    final encodedQuery = Uri.encodeQueryComponent(cleaned);
    final encodedFilter = Uri.encodeQueryComponent(filter.apiValue);
    return _safeGetList(
      '/network/search?q=$encodedQuery&by=$encodedFilter',
      (item) => NetworkSearchResult.fromJson(item),
    );
  }

  Future<EndpointResult<T>> _safeGet<T>(
    String path,
    T Function(Map<String, dynamic>) mapper,
  ) async {
    try {
      final json = await apiClient.get(path, requiresAuth: true);
      return EndpointResult.success(mapper(json));
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return EndpointResult.unavailable();
      }
      return EndpointResult.error(
        e.message,
        isUnauthorized: e.isUnauthorized,
      );
    }
  }

  Future<EndpointResult<List<T>>> _safeGetList<T>(
    String path,
    T Function(Map<String, dynamic>) mapper,
  ) async {
    try {
      final json = await apiClient.get(path, requiresAuth: true);
      final rawItems = json['items'];
      if (rawItems is List) {
        final parsed = rawItems
            .whereType<Map<String, dynamic>>()
            .map(mapper)
            .toList();
        return EndpointResult.success(parsed);
      }
      return EndpointResult.success(const []);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return EndpointResult.unavailable();
      }
      return EndpointResult.error(
        e.message,
        isUnauthorized: e.isUnauthorized,
      );
    }
  }
}
