import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/connections/data/models/connection_models.dart';

/// Permission-gated device notification manager supporting real-time messages,
/// connections, events, meetings, admin broadcasts, and LeadFinderAgent syncs.
class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance = LocalNotificationService._();

  static const String _prefEnabledKey = 'aix_device_notifications_enabled';
  static const String _prefAskedKey = 'aix_device_notifications_asked';

  static const String _channelMessages = 'aix_messages';
  static const String _channelConnections = 'aix_connections';
  static const String _channelEvents = 'aix_events_meetings';
  static const String _channelLeads = 'aix_leads';
  static const String _channelGeneral = 'aix_general';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final Set<String> _shownIds = <String>{};

  bool _initialized = false;
  bool _permissionGranted = false;
  bool _userEnabled = true;

  /// Optional callback invoked when the user taps a device notification.
  /// Receives the notification type payload (e.g. `new_message`, `new_event`).
  void Function(String payload)? onNotificationTap;

  bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  bool get isPermissionGranted => _permissionGranted;
  bool get isUserEnabled => _userEnabled;
  bool get isActive => _initialized && _userEnabled && _permissionGranted;

  Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    try {
      final storedEnabled = await _storage.read(key: _prefEnabledKey);
      if (storedEnabled != null) {
        _userEnabled = storedEnabled != 'false';
      }

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload ?? '';
          if (payload.isNotEmpty) {
            onNotificationTap?.call(payload);
          }
        },
      );

      await _createAndroidChannels();
      _permissionGranted = await _checkCurrentPermission();
      _initialized = true;
    } catch (_) {
      // Gracefully disable in test/unsupported environments.
    }
  }

  Future<void> _createAndroidChannels() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    const channels = [
      AndroidNotificationChannel(
        _channelMessages,
        'Messages',
        description: 'Direct chat messages from your connections',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _channelConnections,
        'Connections & Requests',
        description: 'Connection requests, acceptances, and updates',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _channelEvents,
        'Events & Meetings',
        description: 'Event alerts, meeting invites, and schedule updates',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _channelLeads,
        'LeadFinder Leads',
        description: 'LeadFinderAgent access and sync notifications',
        importance: Importance.defaultImportance,
      ),
      AndroidNotificationChannel(
        _channelGeneral,
        'General Alerts',
        description: 'Platform announcements and broadcasts',
        importance: Importance.defaultImportance,
      ),
    ];

    for (final channel in channels) {
      await android.createNotificationChannel(channel);
    }
  }

  Future<bool> _checkCurrentPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final enabled = await android.areNotificationsEnabled();
        return enabled ?? false;
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        final status = await ios.checkPermissions();
        return status?.isEnabled ?? false;
      }
      final mac = _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>();
      if (mac != null) {
        final status = await mac.checkPermissions();
        return status?.isEnabled ?? false;
      }
    } catch (_) {}
    return false;
  }

  /// Requests OS notification permission once on first shell launch.
  Future<bool> requestPermissionIfNeeded() async {
    if (!isSupportedPlatform) return false;
    if (!_initialized) {
      await initialize();
    }
    try {
      _permissionGranted = await _checkCurrentPermission();
      if (_permissionGranted) return true;

      final alreadyAsked = await _storage.read(key: _prefAskedKey);
      if (alreadyAsked == 'true') return false;

      await _storage.write(key: _prefAskedKey, value: 'true');
      return await requestPermission();
    } catch (_) {
      return false;
    }
  }

  /// Explicitly requests OS notification permission (e.g. from Profile toggle).
  Future<bool> requestPermission() async {
    if (!isSupportedPlatform) return false;
    if (!_initialized) {
      await initialize();
    }
    try {
      bool granted = false;
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        granted = (await android.requestNotificationsPermission()) ?? false;
      } else {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        if (ios != null) {
          granted = (await ios.requestPermissions(
                alert: true,
                badge: true,
                sound: true,
              )) ??
              false;
        } else {
          final mac = _plugin.resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>();
          if (mac != null) {
            granted = (await mac.requestPermissions(
                  alert: true,
                  badge: true,
                  sound: true,
                )) ??
                false;
          }
        }
      }
      _permissionGranted = granted;
      return granted;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setUserEnabled(bool enabled) async {
    _userEnabled = enabled;
    try {
      await _storage.write(
        key: _prefEnabledKey,
        value: enabled ? 'true' : 'false',
      );
    } catch (_) {}

    if (enabled && !_permissionGranted) {
      return await requestPermission();
    }
    return enabled && _permissionGranted;
  }

  /// Refresh live OS permission state (e.g. when returning to Profile page).
  Future<bool> refreshPermissionStatus() async {
    if (!_initialized) {
      await initialize();
    }
    _permissionGranted = await _checkCurrentPermission();
    return _permissionGranted;
  }

  ({String id, String name, Importance importance, Priority priority})
      _channelForType(String type) {
    switch (type) {
      case 'new_message':
        return (
          id: _channelMessages,
          name: 'Messages',
          importance: Importance.high,
          priority: Priority.high,
        );
      case 'connection_request':
      case 'connection_accepted':
      case 'connection_rejected':
        return (
          id: _channelConnections,
          name: 'Connections & Requests',
          importance: Importance.high,
          priority: Priority.high,
        );
      case 'new_event':
      case 'meeting_invite':
      case 'meeting_rsvp':
      case 'meeting_updated':
      case 'meeting_cancelled':
        return (
          id: _channelEvents,
          name: 'Events & Meetings',
          importance: Importance.high,
          priority: Priority.high,
        );
      case 'leadfinder_update':
      case 'easyadserver_update':
        return (
          id: _channelLeads,
          name: 'LeadFinder Leads',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        );
      default:
        return (
          id: _channelGeneral,
          name: 'General Alerts',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        );
    }
  }

  Future<void> showAppNotification(AppNotificationModel notif) async {
    if (!isSupportedPlatform) return;
    if (!_initialized) {
      await initialize();
    }
    if (!_userEnabled) return;
    if (!_permissionGranted) {
      _permissionGranted = await _checkCurrentPermission();
      if (!_permissionGranted) return;
    }

    final dedupeKey = notif.id.isNotEmpty
        ? notif.id
        : '${notif.type}:${notif.title}:${notif.messagePreview}';
    if (_shownIds.contains(dedupeKey)) return;
    _shownIds.add(dedupeKey);
    if (_shownIds.length > 200) {
      _shownIds.remove(_shownIds.first);
    }

    final channel = _channelForType(notif.type);
    final title = notif.title.trim().isNotEmpty
        ? notif.title.trim()
        : (notif.senderName.trim().isNotEmpty
            ? notif.senderName.trim()
            : 'AIx Connect');
    final body = notif.messagePreview.trim().isNotEmpty
        ? notif.messagePreview.trim()
        : notif.senderName.trim();

    try {
      await _plugin.show(
        id: dedupeKey.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            importance: channel.importance,
            priority: channel.priority,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
          macOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: notif.type,
      );
    } catch (_) {}
  }

  Future<void> showLeadSyncNotification({
    required int totalFetched,
    required int importedCount,
    required int updatedCount,
  }) async {
    if (!isActive || totalFetched <= 0) return;
    try {
      await _plugin.show(
        id: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        title: 'LeadFinder Leads Synced',
        body:
            '$totalFetched leads ready ($importedCount new, $updatedCount updated) on Map & Contacts.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelLeads,
            'LeadFinder Leads',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
          macOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        ),
        payload: 'leadfinder_update',
      );
    } catch (_) {}
  }
}
