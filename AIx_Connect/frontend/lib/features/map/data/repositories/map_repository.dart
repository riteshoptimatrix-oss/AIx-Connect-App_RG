import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../models/map_models.dart';

class MapRepository {
  MapRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<MapContactsResult> fetchMapContacts({
    String? area,
    String? plotNo,
    String? query,
    double? userLat,
    double? userLng,
    double? radiusKm,
  }) async {
    final params = <String, String>{};
    if (area != null && area.trim().isNotEmpty) {
      params['area'] = area.trim();
    }
    if (plotNo != null && plotNo.trim().isNotEmpty) {
      params['plot_no'] = plotNo.trim();
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    if (userLat != null && userLng != null) {
      params['user_lat'] = userLat.toString();
      params['user_lng'] = userLng.toString();
    }
    if (radiusKm != null) {
      params['radius_km'] = radiusKm.toString();
    }

    final queryString = params.isEmpty
        ? ''
        : '?${Uri(queryParameters: params).query}';

    try {
      final json = await apiClient.get(
        '/map/contacts$queryString',
        requiresAuth: true,
      );
      return MapContactsResult.fromJson(json);
    } on ApiException catch (e) {
      // Fallback cleanly to /contacts if /map/contacts is not deployed yet
      if (e.statusCode == 404) {
        final fallbackJson = await apiClient.get(
          '/contacts',
          requiresAuth: true,
        );
        final rawItems = fallbackJson['items'];
        final items = rawItems is List
            ? rawItems
                .whereType<Map<String, dynamic>>()
                .map(MapContact.fromJson)
                .toList()
            : <MapContact>[];
        final areas = items
            .map((c) => c.area)
            .where((a) => a.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        final plots = items
            .map((c) => c.plotNo)
            .where((p) => p.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        return MapContactsResult(
          items: items,
          availableAreas: areas,
          availablePlots: plots,
          totalCount: items.length,
          geocodedCount: items.where((c) => c.hasCoordinates).length,
        );
      }
      rethrow;
    }
  }

  Future<int> enrichMissingLocations({bool runPlaywright = false}) async {
    final json = await apiClient.post(
      '/map/contacts/enrich?run_playwright=${runPlaywright ? 'true' : 'false'}',
      requiresAuth: true,
    );
    return (json['updated_count'] as num?)?.toInt() ?? 0;
  }

  Future<MapContact> locateContact(
    String contactId, {
    bool runPlaywright = true,
  }) async {
    final encodedId = Uri.encodeComponent(contactId);
    final json = await apiClient.post(
      '/map/contacts/$encodedId/locate?run_playwright=${runPlaywright ? 'true' : 'false'}',
      requiresAuth: true,
    );
    return MapContact.fromJson(json);
  }

  Future<MapContact> fetchSharedLead(String shareToken) async {
    final encoded = Uri.encodeComponent(shareToken.trim());
    final json = await apiClient.get(
      '/leads/shared/$encoded',
      requiresAuth: false,
    );
    return MapContact.fromJson(json);
  }

  Future<SavedScannedContact> saveSharedLead(String shareToken) async {
    final encoded = Uri.encodeComponent(shareToken.trim());
    final json = await apiClient.post(
      '/leads/shared/$encoded/save',
      requiresAuth: true,
    );
    return SavedScannedContact.fromJson(json);
  }

  Future<AskNetworkDirectoryResponse> askMyNetwork({
    required String query,
    String filterBy = 'all',
  }) async {
    final params = <String, String>{
      'q': query.trim(),
      'by': filterBy,
    };
    final qs = Uri(queryParameters: params).query;
    final json = await apiClient.get(
      '/network/ask?$qs',
      requiresAuth: true,
    );
    return AskNetworkDirectoryResponse.fromJson(json);
  }
}
