import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/meeting_models.dart';
import '../../data/repositories/meetings_repository.dart';

class MeetingsProvider extends ChangeNotifier {
  MeetingsProvider({required MeetingsRepository repository})
      : _repository = repository;

  final MeetingsRepository _repository;

  List<MeetingModel> _meetings = const [];
  bool _isLoading = false;
  bool _isSaving = false;
  String? _errorMessage;

  List<MeetingModel> get meetings => _meetings;
  List<MeetingModel> get hostedMeetings =>
      _meetings.where((m) => m.isHost).toList();
  List<MeetingModel> get invitedMeetings =>
      _meetings.where((m) => !m.isHost).toList();
  bool get isLoading => _isLoading;
  bool get isSaving => _isSaving;
  String? get errorMessage => _errorMessage;

  void _upsert(MeetingModel meeting) {
    final idx = _meetings.indexWhere((m) => m.id == meeting.id);
    if (idx >= 0) {
      final copy = List<MeetingModel>.from(_meetings);
      copy[idx] = meeting;
      _meetings = copy;
    } else {
      _meetings = [meeting, ..._meetings];
    }
  }

  Future<void> loadMeetings({bool silent = false}) async {
    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }
    try {
      _meetings = await _repository.fetchMeetings();
      _errorMessage = null;
    } on ApiException catch (e) {
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Could not load meetings. Please try again.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<MeetingModel?> fetchDetail(String meetingId) async {
    try {
      final detail = await _repository.fetchMeetingDetail(meetingId);
      _upsert(detail);
      notifyListeners();
      return detail;
    } catch (_) {
      return null;
    }
  }

  Future<MeetingModel?> createMeeting({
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
    _isSaving = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final created = await _repository.createMeeting(
        title: title,
        description: description,
        meetingType: meetingType,
        locationOrLink: locationOrLink,
        scheduledAt: scheduledAt,
        durationMinutes: durationMinutes,
        maxParticipants: maxParticipants,
        invitedUserIds: invitedUserIds,
        inviteAllConnections: inviteAllConnections,
      );
      _upsert(created);
      _isSaving = false;
      notifyListeners();
      return created;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isSaving = false;
      notifyListeners();
      return null;
    } catch (_) {
      _errorMessage = 'Could not schedule meeting.';
      _isSaving = false;
      notifyListeners();
      return null;
    }
  }

  Future<MeetingModel?> inviteMore({
    required String meetingId,
    List<String> invitedUserIds = const [],
    bool inviteAllConnections = false,
  }) async {
    try {
      final updated = await _repository.inviteMore(
        meetingId: meetingId,
        invitedUserIds: invitedUserIds,
        inviteAllConnections: inviteAllConnections,
      );
      _upsert(updated);
      notifyListeners();
      return updated;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<MeetingModel?> respond({
    required String meetingId,
    required String status,
  }) async {
    try {
      final updated = await _repository.respondToInvitation(
        meetingId: meetingId,
        status: status,
      );
      _upsert(updated);
      notifyListeners();
      return updated;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<MeetingModel?> cancelMeeting(String meetingId) async {
    try {
      final updated = await _repository.cancelMeeting(meetingId);
      _upsert(updated);
      notifyListeners();
      return updated;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      return null;
    }
  }
}
