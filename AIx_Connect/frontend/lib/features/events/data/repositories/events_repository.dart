import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import '../../../../core/network/api_client.dart';
import '../models/event_models.dart';

class EventsRepository {
  EventsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<EventModel>> fetchEvents({bool mapOnly = false}) async {
    final path = mapOnly ? '/events?map_only=true&limit=150' : '/events?limit=150';
    final json = await apiClient.get(path, requiresAuth: true);
    final rawItems = json['items'];
    if (rawItems is! List) return const [];
    return rawItems
        .whereType<Map<String, dynamic>>()
        .map(EventModel.fromJson)
        .toList();
  }

  Future<EventModel> fetchEventById(String eventId) async {
    final json = await apiClient.get('/events/$eventId', requiresAuth: true);
    return EventModel.fromJson(json);
  }

  Future<EventModel> createEvent({
    required String title,
    String description = '',
    String locationText = '',
    double? latitude,
    double? longitude,
    DateTime? startAt,
    DateTime? endAt,
    String visibility = 'connections',
    bool publish = true,
    Uint8List? coverBytes,
    String? coverFilename,
    String coverContentType = 'image/jpeg',
  }) async {
    final fields = <String, String>{
      'title': title.trim(),
      'description': description.trim(),
      'location_text': locationText.trim(),
      'visibility': visibility,
      'publish': publish ? 'true' : 'false',
      if (latitude != null) 'latitude': latitude.toString(),
      if (longitude != null) 'longitude': longitude.toString(),
      if (startAt != null) 'start_at': startAt.toUtc().toIso8601String(),
      if (endAt != null) 'end_at': endAt.toUtc().toIso8601String(),
    };

    final files = <String, MultipartFileData>{};
    if (coverBytes != null && coverBytes.isNotEmpty) {
      files['cover_image'] = MultipartFileData(
        filename: coverFilename?.isNotEmpty == true ? coverFilename! : 'cover.jpg',
        bytes: coverBytes,
        contentType: MediaType.parse(coverContentType),
      );
    }

    final json = await apiClient.postMultipart(
      '/events',
      fields: fields,
      files: files,
      requiresAuth: true,
    );
    return EventModel.fromJson(json);
  }

  Future<void> deleteEvent(String eventId) async {
    await apiClient.delete('/events/$eventId', requiresAuth: true);
  }
}
