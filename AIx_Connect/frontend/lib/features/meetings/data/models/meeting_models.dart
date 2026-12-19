class MeetingParticipantModel {
  const MeetingParticipantModel({
    required this.userId,
    required this.fullName,
    this.username = '',
    this.avatarUrl = '',
    this.status = 'PENDING',
    this.respondedAt,
  });

  final String userId;
  final String fullName;
  final String username;
  final String avatarUrl;
  final String status; // PENDING, ACCEPTED, DECLINED
  final DateTime? respondedAt;

  factory MeetingParticipantModel.fromJson(Map<String, dynamic> json) {
    return MeetingParticipantModel(
      userId: (json['user_id'] ?? '').toString(),
      fullName: (json['full_name'] ?? 'User').toString(),
      username: (json['username'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      status: (json['status'] ?? 'PENDING').toString(),
      respondedAt: json['responded_at'] is String
          ? DateTime.tryParse(json['responded_at'] as String)
          : null,
    );
  }
}

class MeetingModel {
  const MeetingModel({
    required this.id,
    required this.hostId,
    required this.hostName,
    this.hostUsername = '',
    this.hostAvatarUrl = '',
    required this.title,
    this.description = '',
    this.meetingType = 'online',
    this.locationOrLink = '',
    required this.scheduledAt,
    this.durationMinutes = 30,
    this.maxParticipants,
    this.status = 'scheduled',
    this.isHost = false,
    this.myInvitationStatus,
    this.pendingCount = 0,
    this.acceptedCount = 0,
    this.declinedCount = 0,
    this.participants = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String hostId;
  final String hostName;
  final String hostUsername;
  final String hostAvatarUrl;
  final String title;
  final String description;
  final String meetingType; // online, in_person
  final String locationOrLink;
  final DateTime scheduledAt;
  final int durationMinutes;
  final int? maxParticipants;
  final String status; // scheduled, rescheduled, cancelled
  final bool isHost;
  final String? myInvitationStatus; // PENDING, ACCEPTED, DECLINED
  final int pendingCount;
  final int acceptedCount;
  final int declinedCount;
  final List<MeetingParticipantModel> participants;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isCancelled => status == 'cancelled';
  bool get isOnline => meetingType == 'online';

  factory MeetingModel.fromJson(Map<String, dynamic> json) {
    final rawParts = json['participants'];
    return MeetingModel(
      id: (json['id'] ?? '').toString(),
      hostId: (json['host_id'] ?? '').toString(),
      hostName: (json['host_name'] ?? 'User').toString(),
      hostUsername: (json['host_username'] ?? '').toString(),
      hostAvatarUrl: (json['host_avatar_url'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      meetingType: (json['meeting_type'] ?? 'online').toString(),
      locationOrLink: (json['location_or_link'] ?? '').toString(),
      scheduledAt:
          DateTime.tryParse((json['scheduled_at'] ?? '').toString()) ??
              DateTime.now(),
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 30,
      maxParticipants: (json['max_participants'] as num?)?.toInt(),
      status: (json['status'] ?? 'scheduled').toString(),
      isHost: json['is_host'] as bool? ?? false,
      myInvitationStatus: json['my_invitation_status']?.toString(),
      pendingCount: (json['pending_count'] as num?)?.toInt() ?? 0,
      acceptedCount: (json['accepted_count'] as num?)?.toInt() ?? 0,
      declinedCount: (json['declined_count'] as num?)?.toInt() ?? 0,
      participants: rawParts is List
          ? rawParts
              .whereType<Map<String, dynamic>>()
              .map(MeetingParticipantModel.fromJson)
              .toList()
          : const [],
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
              DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
              DateTime.now(),
    );
  }
}
