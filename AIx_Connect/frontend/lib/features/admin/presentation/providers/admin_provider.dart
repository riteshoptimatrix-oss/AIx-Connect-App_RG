import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/admin_models.dart';
import '../../data/repositories/admin_repository.dart';

class AdminProvider extends ChangeNotifier {
  AdminProvider({required this.repository});

  final AdminRepository repository;

  bool isLoading = false;
  String? errorMessage;

  AdminDashboardData? dashboard;
  List<AdminUserListItem> users = const [];
  int usersTotal = 0;
  List<AdminUserListItem> pickerUsers = const [];
  bool isLoadingPickerUsers = false;

  AdminActivityLogsResult logsResult = const AdminActivityLogsResult();
  AdminContactsResult contactsResult = const AdminContactsResult();
  List<AdminCategoryItem> categories = const [];
  AdminConnectionsMonitorData? connectionsMonitor;
  AdminMediaResult mediaResult = const AdminMediaResult();
  AdminMessagesStatsData? messagesStats;
  AdminSystemHealthData? systemHealth;
  AdminLeadFinderConfigData? leadFinderConfig;
  bool isLeadFinderActionBusy = false;
  String? leadFinderActionMessage;

  Future<void> _run(Future<void> Function() task) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      await task();
    } on ApiException catch (e) {
      errorMessage = e.message;
    } catch (_) {
      errorMessage = 'Something went wrong. Please try again.';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadDashboard() => _run(() async {
        dashboard = await repository.fetchDashboard();
      });

  Future<void> loadUsers({
    String query = '',
    String userType = 'all',
    bool? isActive,
  }) =>
      _run(() async {
        final res = await repository.fetchUsers(
          query: query,
          userType: userType,
          isActive: isActive,
          limit: 200,
        );
        users = res.items;
        usersTotal = res.totalCount;
      });

  Future<void> loadUsersForPicker() async {
    if (isLoadingPickerUsers) return;
    isLoadingPickerUsers = true;
    notifyListeners();
    try {
      final res = await repository.fetchUsers(limit: 200);
      pickerUsers = res.items;
    } catch (_) {
      // Non-fatal; keep existing list
    } finally {
      isLoadingPickerUsers = false;
      notifyListeners();
    }
  }

  Future<bool> toggleUserStatus(String userId, {required bool isActive}) async {
    errorMessage = null;
    try {
      final updated =
          await repository.updateUserStatus(userId, isActive: isActive);
      users = users
          .map((u) => u.id == userId
              ? u.copyWith(
                  isActive: updated.isActive,
                  hasLeadfinderAccess: updated.isActive ? u.hasLeadfinderAccess : false,
                )
              : u)
          .toList();
      pickerUsers = pickerUsers
          .map((u) => u.id == userId
              ? u.copyWith(
                  isActive: updated.isActive,
                  hasLeadfinderAccess: updated.isActive ? u.hasLeadfinderAccess : false,
                )
              : u)
          .toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> toggleUserLeadfinderAccess(
    String userId, {
    required bool hasAccess,
  }) async {
    errorMessage = null;
    try {
      final updated = await repository.updateUserLeadfinderAccess(
        userId,
        hasAccess: hasAccess,
      );
      users = users.map((u) => u.id == userId ? updated : u).toList();
      pickerUsers =
          pickerUsers.map((u) => u.id == userId ? updated : u).toList();
      // Keep cached LeadFinder config synchronized if loaded
      try {
        leadFinderConfig = await repository.fetchLeadFinderConfig();
      } catch (_) {}
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> loadLogs({
    String query = '',
    String action = 'all',
    String module = 'all',
    String status = 'all',
  }) =>
      _run(() async {
        logsResult = await repository.fetchLogs(
          query: query,
          action: action,
          module: module,
          status: status,
        );
      });

  Future<Uint8List?> exportLogsCsv({
    String query = '',
    String action = 'all',
    String module = 'all',
    String status = 'all',
  }) async {
    try {
      return await repository.exportLogsCsv(
        query: query,
        action: action,
        module: module,
        status: status,
      );
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return null;
    }
  }

  Future<void> loadContacts({String query = '', bool? isScannedCard}) =>
      _run(() async {
        contactsResult = await repository.fetchContacts(
          query: query,
          isScannedCard: isScannedCard,
        );
      });

  Future<bool> deleteContact(String contactId) async {
    try {
      await repository.deleteContact(contactId);
      contactsResult = AdminContactsResult(
        items: contactsResult.items.where((c) => c.id != contactId).toList(),
        totalCount: (contactsResult.totalCount - 1).clamp(0, 1 << 30),
        scannedCount: contactsResult.scannedCount,
        manualCount: contactsResult.manualCount,
        geocodedCount: contactsResult.geocodedCount,
      );
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> loadCategories() => _run(() async {
        categories = await repository.fetchCategories();
      });

  Future<bool> createCategory({
    required String name,
    required List<String> keywords,
  }) async {
    try {
      await repository.createCategory(name: name, keywords: keywords);
      categories = await repository.fetchCategories();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> toggleCategory(String slug, {required bool isEnabled}) async {
    try {
      await repository.updateCategory(slug, isEnabled: isEnabled);
      categories = await repository.fetchCategories();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteCategory(String slug) async {
    try {
      await repository.deleteCategory(slug);
      categories = categories.where((c) => c.slug != slug).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> loadConnectionsMonitor() => _run(() async {
        connectionsMonitor = await repository.fetchConnectionsMonitor();
      });

  Future<void> loadMedia({String query = '', String mediaType = 'all'}) =>
      _run(() async {
        mediaResult = await repository.fetchMedia(
          query: query,
          mediaType: mediaType,
        );
      });

  Future<bool> deleteMedia(String mediaId) async {
    try {
      await repository.deleteMedia(mediaId);
      mediaResult = AdminMediaResult(
        items: mediaResult.items.where((m) => m.id != mediaId).toList(),
        totalCount: (mediaResult.totalCount - 1).clamp(0, 1 << 30),
        totalBytes: mediaResult.totalBytes,
        countsByType: mediaResult.countsByType,
      );
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<int?> sendBroadcast({
    required String audience,
    required String title,
    required String body,
    String? targetUserId,
  }) async {
    errorMessage = null;
    try {
      final count = await repository.sendBroadcast(
        audience: audience,
        title: title,
        body: body,
        targetUserId: targetUserId,
      );
      return count;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return null;
    }
  }

  Future<void> loadMessagesStats() => _run(() async {
        messagesStats = await repository.fetchMessagesStats();
      });

  Future<void> loadSystemHealth() => _run(() async {
        systemHealth = await repository.fetchSystemHealth();
      });

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    errorMessage = null;
    try {
      await repository.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> loadLeadFinderConfig() => _run(() async {
        leadFinderConfig = await repository.fetchLeadFinderConfig();
      });

  Future<bool> saveLeadFinderConfig({
    String? apiKey,
    required bool isEnabled,
    bool allowAllUsers = true,
    List<String> allowedUserEmails = const [],
    bool validateConnection = true,
  }) async {
    if (isLeadFinderActionBusy) return false;
    isLeadFinderActionBusy = true;
    errorMessage = null;
    leadFinderActionMessage = null;
    notifyListeners();
    try {
      leadFinderConfig = await repository.updateLeadFinderConfig(
        apiKey: apiKey,
        isEnabled: isEnabled,
        allowAllUsers: allowAllUsers,
        allowedUserEmails: allowedUserEmails,
        validateConnection: validateConnection,
      );
      leadFinderActionMessage =
          'Configuration saved (${leadFinderConfig!.statusLabel}).';
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      return false;
    } catch (_) {
      errorMessage = 'Failed to save LeadFinderAgent configuration.';
      return false;
    } finally {
      isLeadFinderActionBusy = false;
      notifyListeners();
    }
  }

  Future<bool> validateLeadFinderKey({String? apiKey}) async {
    if (isLeadFinderActionBusy) return false;
    isLeadFinderActionBusy = true;
    errorMessage = null;
    leadFinderActionMessage = null;
    notifyListeners();
    try {
      leadFinderConfig = await repository.validateLeadFinderKey(apiKey: apiKey);
      leadFinderActionMessage =
          'Connection check: ${leadFinderConfig!.statusLabel}';
      return leadFinderConfig!.connectionStatus == 'connected';
    } on ApiException catch (e) {
      errorMessage = e.message;
      return false;
    } catch (_) {
      errorMessage = 'Failed to validate API key.';
      return false;
    } finally {
      isLeadFinderActionBusy = false;
      notifyListeners();
    }
  }

  Future<bool> syncLeadFinderNow() async {
    if (isLeadFinderActionBusy) return false;
    isLeadFinderActionBusy = true;
    errorMessage = null;
    leadFinderActionMessage = null;
    notifyListeners();
    try {
      final res = await repository.triggerLeadFinderSync();
      leadFinderConfig = res.config;
      leadFinderActionMessage = res.message;
      return true;
    } on ApiException catch (e) {
      errorMessage = e.message;
      try {
        leadFinderConfig = await repository.fetchLeadFinderConfig();
      } catch (_) {}
      return false;
    } catch (_) {
      errorMessage = 'Failed to synchronize LeadFinderAgent leads.';
      return false;
    } finally {
      isLeadFinderActionBusy = false;
      notifyListeners();
    }
  }
}
