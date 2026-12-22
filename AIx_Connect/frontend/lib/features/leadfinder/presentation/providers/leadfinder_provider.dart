import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/leadfinder_models.dart';
import '../../data/repositories/leadfinder_repository.dart';

class LeadFinderProvider extends ChangeNotifier {
  LeadFinderProvider({required this.repository});

  final LeadFinderRepository repository;

  UserLeadFinderStatus? _status;
  bool _isLoadingStatus = false;
  bool _isSyncing = false;
  bool _sessionExpired = false;
  bool _disposed = false;
  String? _errorMessage;
  UserLeadFinderSyncResult? _lastSyncResult;
  Timer? _enrichmentPollTimer;
  VoidCallback? _onProgressRefresh;
  bool _isPollingTick = false;

  UserLeadFinderStatus? get status => _status;
  bool get hasAccess => _status?.hasAccess ?? false;
  bool get isLoadingStatus => _isLoadingStatus;
  bool get isSyncing => _isSyncing;
  bool get isEnriching => _status?.enrichmentInProgress ?? false;
  bool get sessionExpired => _sessionExpired;
  String? get errorMessage => _errorMessage;
  UserLeadFinderSyncResult? get lastSyncResult => _lastSyncResult;

  Future<void> loadStatus({
    bool force = false,
    VoidCallback? onProgressRefresh,
  }) async {
    if (onProgressRefresh != null) {
      _onProgressRefresh = onProgressRefresh;
    }
    if (_isLoadingStatus) return;
    if (_status != null && !force) return;

    _isLoadingStatus = true;
    _safeNotify();
    try {
      _status = await repository.fetchStatus();
      _errorMessage = null;
      if (_status?.enrichmentInProgress == true) {
        _startEnrichmentPolling();
      } else {
        _stopEnrichmentPolling();
      }
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
    } catch (_) {
      // Non-fatal on initial load
    } finally {
      _isLoadingStatus = false;
      _safeNotify();
    }
  }

  Future<UserLeadFinderSyncResult?> syncLeads({
    VoidCallback? onProgressRefresh,
  }) async {
    if (_isSyncing) return null;
    if (onProgressRefresh != null) {
      _onProgressRefresh = onProgressRefresh;
    }
    _isSyncing = true;
    _errorMessage = null;
    _sessionExpired = false;
    _safeNotify();

    try {
      final result = await repository.syncLeads();
      _lastSyncResult = result;
      _status = UserLeadFinderStatus(
        isEnabled: true,
        isConfigured: true,
        isAuthorized: true,
        connectionStatus: 'connected',
        lastSyncedAt: result.syncedAt ?? DateTime.now(),
        userLeadsCount: result.totalUserLeads,
        enrichmentInProgress: result.enrichmentQueuedCount > 0,
        enrichmentTotal: result.enrichmentQueuedCount,
      );
      if (result.enrichmentQueuedCount > 0) {
        _startEnrichmentPolling();
      } else {
        _stopEnrichmentPolling();
      }
      return result;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Unable to sync LeadFinderAgent leads right now.';
      return null;
    } finally {
      _isSyncing = false;
      _safeNotify();
    }
  }

  void registerProgressRefresh(VoidCallback callback) {
    _onProgressRefresh = callback;
  }

  void _startEnrichmentPolling() {
    if (_disposed) return;
    _enrichmentPollTimer?.cancel();
    _enrichmentPollTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _pollEnrichmentTick(),
    );
  }

  void _stopEnrichmentPolling() {
    _enrichmentPollTimer?.cancel();
    _enrichmentPollTimer = null;
  }

  Future<void> _pollEnrichmentTick() async {
    if (_disposed || _isPollingTick) return;
    _isPollingTick = true;
    try {
      final prevCompleted = _status?.enrichmentCompleted ?? 0;
      final prevUpdated = _status?.enrichmentUpdated ?? 0;
      final latest = await repository.fetchStatus();
      if (_disposed) return;
      _status = latest;
      final progressed = latest.enrichmentCompleted > prevCompleted ||
          latest.enrichmentUpdated > prevUpdated;
      if (progressed || !latest.enrichmentInProgress) {
        _onProgressRefresh?.call();
      }
      if (!latest.enrichmentInProgress) {
        _stopEnrichmentPolling();
      }
      _safeNotify();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
        _stopEnrichmentPolling();
        _safeNotify();
      }
    } catch (_) {
      // Transient polling error ignored; next tick retries.
    } finally {
      _isPollingTick = false;
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void reset() {
    _stopEnrichmentPolling();
    _onProgressRefresh = null;
    _status = null;
    _isLoadingStatus = false;
    _isSyncing = false;
    _isPollingTick = false;
    _sessionExpired = false;
    _errorMessage = null;
    _lastSyncResult = null;
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopEnrichmentPolling();
    _onProgressRefresh = null;
    super.dispose();
  }
}
