import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/event_models.dart';
import '../../data/repositories/events_repository.dart';

class EventsProvider extends ChangeNotifier {
  EventsProvider({required EventsRepository repository})
      : _repository = repository;

  final EventsRepository _repository;

  List<EventModel> _events = const [];
  bool _isLoading = false;
  bool _isCreating = false;
  String? _errorMessage;

  List<EventModel> get events => _events;
  List<EventModel> get mapEvents =>
      _events.where((e) => e.hasCoordinates && e.status == 'published').toList();
  bool get isLoading => _isLoading;
  bool get isCreating => _isCreating;
  String? get errorMessage => _errorMessage;

  Future<void> loadEvents({bool silent = false}) async {
    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }
    try {
      _events = await _repository.fetchEvents();
      _errorMessage = null;
    } on ApiException catch (e) {
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Could not load events. Please try again.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<EventModel?> getEventById(String eventId) async {
    try {
      final fetched = await _repository.fetchEventById(eventId);
      final idx = _events.indexWhere((e) => e.id == fetched.id);
      if (idx >= 0) {
        final copy = List<EventModel>.from(_events);
        copy[idx] = fetched;
        _events = copy;
      } else {
        _events = [fetched, ..._events];
      }
      notifyListeners();
      return fetched;
    } catch (_) {
      return null;
    }
  }

  Future<EventModel?> createEvent({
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
    _isCreating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final created = await _repository.createEvent(
        title: title,
        description: description,
        locationText: locationText,
        latitude: latitude,
        longitude: longitude,
        startAt: startAt,
        endAt: endAt,
        visibility: visibility,
        publish: publish,
        coverBytes: coverBytes,
        coverFilename: coverFilename,
        coverContentType: coverContentType,
      );
      _events = [created, ..._events];
      _isCreating = false;
      notifyListeners();
      return created;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isCreating = false;
      notifyListeners();
      return null;
    } catch (_) {
      _errorMessage = 'Could not create event. Please try again.';
      _isCreating = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> deleteEvent(String eventId) async {
    try {
      await _repository.deleteEvent(eventId);
      _events = _events.where((e) => e.id != eventId).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Could not delete event.';
      notifyListeners();
      return false;
    }
  }
}
