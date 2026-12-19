class EventModel {
  const EventModel({
    required this.id,
    required this.creatorId,
    required this.creatorName,
    this.creatorUsername = '',
    this.creatorAvatarUrl = '',
    required this.title,
    this.description = '',
    this.locationText = '',
    this.area = '',
    this.latitude,
    this.longitude,
    this.startAt,
    this.endAt,
    this.coverImageUrl = '',
    this.visibility = 'connections',
    this.status = 'published',
    this.publishedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String creatorId;
  final String creatorName;
  final String creatorUsername;
  final String creatorAvatarUrl;
  final String title;
  final String description;
  final String locationText;
  final String area;
  final double? latitude;
  final double? longitude;
  final DateTime? startAt;
  final DateTime? endAt;
  final String coverImageUrl;
  final String visibility;
  final String status;
  final DateTime? publishedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasCoordinates => latitude != null && longitude != null;
  bool get hasCoverImage => coverImageUrl.trim().isNotEmpty;

  factory EventModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseOptDate(dynamic v) =>
        v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

    double? parseOptDouble(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    return EventModel(
      id: (json['id'] ?? '').toString(),
      creatorId: (json['creator_id'] ?? '').toString(),
      creatorName: (json['creator_name'] ?? 'User').toString(),
      creatorUsername: (json['creator_username'] ?? '').toString(),
      creatorAvatarUrl: (json['creator_avatar_url'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      locationText: (json['location_text'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      latitude: parseOptDouble(json['latitude']),
      longitude: parseOptDouble(json['longitude']),
      startAt: parseOptDate(json['start_at']),
      endAt: parseOptDate(json['end_at']),
      coverImageUrl: (json['cover_image_url'] ?? '').toString(),
      visibility: (json['visibility'] ?? 'connections').toString(),
      status: (json['status'] ?? 'published').toString(),
      publishedAt: parseOptDate(json['published_at']),
      createdAt: parseOptDate(json['created_at']) ?? DateTime.now(),
      updatedAt: parseOptDate(json['updated_at']) ?? DateTime.now(),
    );
  }
}
