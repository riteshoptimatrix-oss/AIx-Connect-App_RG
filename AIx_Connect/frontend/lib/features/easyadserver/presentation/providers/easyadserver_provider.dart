import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../../leadfinder/data/models/leadfinder_models.dart';
import '../../data/repositories/easyadserver_repository.dart';

class EasyAdServerProvider extends ChangeNotifier {
  EasyAdServerProvider({required this.repository});

  final EasyAdServerRepository repository;

  UserLeadFinderStatus? _status;
  bool _isLoadingStatus = false;
  bool _isSyncing = false;
  bool _sessionExpired = false;
  String? _errorMessage;
  UserLeadFinderSyncResult? _lastSyncResult;

  UserLeadFinderStatus? get status => _status;
  bool get hasAccess => _status?.hasAccess ?? false;
  bool get isLoadingStatus => _isLoadingStatus;
  bool get isSyncing => _isSyncing;
  bool get sessionExpired => _sessionExpired;
  String? get errorMessage => _errorMessage;
  UserLeadFinderSyncResult? get lastSyncResult => _lastSyncResult;

  Future<void> loadStatus({bool force = false}) async {
    if (_isLoadingStatus) return;
    if (_status != null && !force) return;

    _isLoadingStatus = true;
    notifyListeners();
    try {
      _status = await repository.fetchStatus();
      _errorMessage = null;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
    } catch (_) {
      // Non-fatal on initial load
    } finally {
      _isLoadingStatus = false;
      notifyListeners();
    }
  }

  Future<UserLeadFinderSyncResult?> syncLeads() async {
    if (_isSyncing) return null;
    _isSyncing = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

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
      );
      return result;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Unable to sync EasyAdServer leads right now.';
      return null;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  void reset() {
    _status = null;
    _isLoadingStatus = false;
    _isSyncing = false;
    _sessionExpired = false;
    _errorMessage = null;
    _lastSyncResult = null;
    notifyListeners();
  }
}
