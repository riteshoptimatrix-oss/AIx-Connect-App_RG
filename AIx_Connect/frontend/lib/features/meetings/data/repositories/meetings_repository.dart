import '../../../../core/network/api_client.dart';
import '../models/meeting_models.dart';

class MeetingsRepository {
  MeetingsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<MeetingModel>> fetchMeetings() async {
    final json = await apiClient.get('/meetings?limit=150', requiresAuth: true);
    final raw = json['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(MeetingModel.fromJson)
        .toList();
  }

  Future<MeetingModel> fetchMeetingDetail(String meetingId) async {
    final json = await apiClient.get('/meetings/$meetingId', requiresAuth: true);
    return MeetingModel.fromJson(json);
  }

  Future<MeetingModel> createMeeting({
    required String title,
    String description = '',
    String meetingType = 'online',
    String locationOrLink = '',
    required DateTime scheduledAt,
    int durationMinutes = 30,
    int? maxParticipants,
    List<String> invitedUserIds = const [],
    bool inviteAllConnections = false,
  }) async {
    final json = await apiClient.post(
      '/meetings',
      body: {
        'title': title.trim(),
        'description': description.trim(),
        'meeting_type': meetingType,
        'location_or_link': locationOrLink.trim(),
        'scheduled_at': scheduledAt.toUtc().toIso8601String(),
        'duration_minutes': durationMinutes,
        if (maxParticipants != null && maxParticipants > 0)
          'max_participants': maxParticipants,
        'invited_user_ids': invitedUserIds,
        'invite_all_connections': inviteAllConnections,
      },
      requiresAuth: true,
    );
    return MeetingModel.fromJson(json);
  }

  Future<MeetingModel> inviteMore({
    required String meetingId,
    List<String> invitedUserIds = const [],
    bool inviteAllConnections = false,
  }) async {
    final json = await apiClient.post(
      '/meetings/$meetingId/invite',
      body: {
        'invited_user_ids': invitedUserIds,
        'invite_all_connections': inviteAllConnections,
      },
      requiresAuth: true,
    );
    return MeetingModel.fromJson(json);
  }

  Future<MeetingModel> respondToInvitation({
    required String meetingId,
    required String status, // ACCEPTED or DECLINED
  }) async {
    final json = await apiClient.post(
      '/meetings/$meetingId/respond',
      body: {'status': status},
      requiresAuth: true,
    );
    return MeetingModel.fromJson(json);
  }

  Future<MeetingModel> cancelMeeting(String meetingId) async {
    final json = await apiClient.post(
      '/meetings/$meetingId/cancel',
      requiresAuth: true,
    );
    return MeetingModel.fromJson(json);
  }
}
