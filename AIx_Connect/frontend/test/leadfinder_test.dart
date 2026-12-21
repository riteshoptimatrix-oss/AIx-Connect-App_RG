import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/secure_storage_service.dart';
import 'package:frontend/features/admin/data/models/admin_models.dart';
import 'package:frontend/features/admin/data/repositories/admin_repository.dart';
import 'package:frontend/features/admin/presentation/providers/admin_provider.dart';
import 'package:frontend/features/admin/presentation/screens/admin_leadfinder_view.dart';
import 'package:frontend/features/admin/presentation/screens/admin_management_views.dart';
import 'package:frontend/features/auth/data/models/user_model.dart';
import 'package:frontend/features/auth/data/repositories/auth_repository.dart';
import 'package:frontend/features/auth/presentation/providers/auth_provider.dart';
import 'package:frontend/features/contacts/data/repositories/contacts_repository.dart';
import 'package:frontend/features/contacts/presentation/providers/contacts_provider.dart';
import 'package:frontend/features/contacts/presentation/screens/contacts_page.dart';
import 'package:frontend/features/dashboard/data/models/dashboard_models.dart';
import 'package:frontend/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:frontend/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:frontend/features/dashboard/presentation/screens/home_dashboard_page.dart';
import 'package:frontend/features/leadfinder/data/models/leadfinder_models.dart';
import 'package:frontend/features/leadfinder/data/repositories/leadfinder_repository.dart';
import 'package:frontend/features/leadfinder/presentation/providers/leadfinder_provider.dart';
import 'package:frontend/features/map/data/models/map_models.dart';
import 'package:frontend/features/map/data/repositories/map_repository.dart';
import 'package:frontend/features/map/presentation/providers/map_provider.dart';
import 'package:frontend/features/map/presentation/screens/map_page.dart';
import 'package:frontend/features/scan_card/data/models/scan_card_models.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _MemStorage extends SecureStorageService {
  String? _token;
  String? _user;
  @override
  Future<void> saveAccessToken(String token) async => _token = token;
  @override
  Future<String?> getAccessToken() async => _token;
  @override
  Future<void> saveUserJson(String userJson) async => _user = userJson;
  @override
  Future<String?> getUserJson() async => _user;
  @override
  Future<void> clearSession() async {
    _token = null;
    _user = null;
  }
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(SecureStorageService s, this.user)
      : super(apiClient: ApiClient(secureStorage: s), secureStorage: s);
  final UserModel user;
  @override
  Future<UserModel?> restoreSession() async => user;
}

class _FakeAdminRepository extends AdminRepository {
  _FakeAdminRepository(SecureStorageService s)
      : super(apiClient: ApiClient(secureStorage: s));

  final Map<String, AdminUserLeadFinderKeyItem> _userConfigs = {};

  final List<AdminUserListItem> _users = [
    AdminUserListItem(
      id: 'u1',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh@example.com',
      userType: 'business_owner',
      isActive: true,
      hasLeadfinderAccess: false,
      leadfinderLeadsCount: 2,
      createdAt: DateTime.utc(2026, 12, 20),
    ),
    AdminUserListItem(
      id: 'u2',
      fullName: 'Kiran Patel',
      email: 'kiran@example.com',
      userType: 'explorer',
      isActive: true,
      hasLeadfinderAccess: false,
      leadfinderLeadsCount: 0,
      createdAt: DateTime.utc(2026, 12, 20),
    ),
  ];

  String _maskKey(String raw) {
    final cleaned = raw.trim();
    if (cleaned.length <= 4) return 'aix_••••$cleaned';
    return 'aix_••••${cleaned.substring(cleaned.length - 4)}';
  }

  AdminLeadFinderConfigData _buildOverview() {
    final items = _userConfigs.values.toList()
      ..sort((a, b) => a.userFullName.compareTo(b.userFullName));
    final enabled = items.where((i) => i.isEnabled).length;
    final connected =
        items.where((i) => i.isEnabled && i.connectionStatus == 'connected').length;
    final totalLeads = items.fold<int>(0, (sum, i) => sum + i.syncedLeadsCount);
    return AdminLeadFinderConfigData(
      isEnabled: enabled > 0,
      hasApiKey: items.isNotEmpty,
      connectionStatus: connected > 0
          ? 'connected'
          : (items.isNotEmpty && enabled == 0
              ? 'disabled'
              : (items.isNotEmpty ? 'connection_failed' : 'not_configured')),
      lastSyncedAt: items.isNotEmpty ? DateTime.utc(2026, 12, 21, 10, 0) : null,
      totalConfiguredUsers: items.length,
      enabledUsersCount: enabled,
      connectedUsersCount: connected,
      totalSyncedLeadsCount: totalLeads,
      userConfigs: items,
    );
  }

  @override
  Future<({List<AdminUserListItem> items, int totalCount})> fetchUsers({
    String query = '',
    String userType = '',
    bool? isActive,
    int? limit,
  }) async {
    return (items: List<AdminUserListItem>.from(_users), totalCount: _users.length);
  }

  @override
  Future<AdminUserListItem> updateUserLeadfinderAccess(
    String userId, {
    required bool hasAccess,
  }) async {
    final idx = _users.indexWhere((u) => u.id == userId);
    final curCfg = _userConfigs[userId]!;
    _userConfigs[userId] = AdminUserLeadFinderKeyItem(
      userId: curCfg.userId,
      userFullName: curCfg.userFullName,
      userEmail: curCfg.userEmail,
      userIsActive: curCfg.userIsActive,
      hasApiKey: curCfg.hasApiKey,
      apiKeyMasked: curCfg.apiKeyMasked,
      isEnabled: hasAccess,
      connectionStatus: hasAccess ? 'connected' : 'disabled',
      lastSyncedAt: curCfg.lastSyncedAt,
      syncedLeadsCount: curCfg.syncedLeadsCount,
    );
    final updated = _users[idx].copyWith(
      hasLeadfinderAccess: hasAccess,
      leadfinderConnectionStatus: hasAccess ? 'connected' : 'disabled',
    );
    _users[idx] = updated;
    return updated;
  }

  @override
  Future<AdminLeadFinderConfigData> fetchLeadFinderConfig() async =>
      _buildOverview();

  @override
  Future<AdminLeadFinderConfigData> updateUserLeadFinderKey(
    String userId, {
    String? apiKey,
    required bool isEnabled,
    bool validateConnection = true,
  }) async {
    final uIdx = _users.indexWhere((u) => u.id == userId);
    final u = _users[uIdx];
    final prev = _userConfigs[userId];
    final masked = (apiKey != null && apiKey.trim().isNotEmpty)
        ? _maskKey(apiKey)
        : (prev?.apiKeyMasked ?? 'aix_••••test');
    final valid = apiKey == null || apiKey.contains('valid');
    final status = !isEnabled
        ? 'disabled'
        : (valid ? 'connected' : 'invalid_api_key');

    _userConfigs[userId] = AdminUserLeadFinderKeyItem(
      userId: userId,
      userFullName: u.fullName,
      userEmail: u.email,
      userIsActive: u.isActive,
      hasApiKey: true,
      apiKeyMasked: masked,
      isEnabled: isEnabled,
      connectionStatus: status,
      lastError: valid ? '' : 'Invalid API key.',
      lastSyncedAt: DateTime.utc(2026, 12, 21, 10, 0),
      syncedLeadsCount: prev?.syncedLeadsCount ?? u.leadfinderLeadsCount,
    );
    _users[uIdx] = u.copyWith(
      hasLeadfinderAccess: isEnabled && status == 'connected',
      leadfinderApiKeyMasked: masked,
      leadfinderConnectionStatus: status,
    );
    return _buildOverview();
  }

  @override
  Future<AdminLeadFinderConfigData> validateUserLeadFinderKey(
    String userId, {
    String? apiKey,
  }) async {
    final prev = _userConfigs[userId];
    return updateUserLeadFinderKey(
      userId,
      apiKey: apiKey,
      isEnabled: prev?.isEnabled ?? true,
      validateConnection: true,
    );
  }

  @override
  Future<({String message, AdminLeadFinderConfigData config})>
      triggerUserLeadFinderSync(String userId) async {
    final prev = _userConfigs[userId]!;
    _userConfigs[userId] = AdminUserLeadFinderKeyItem(
      userId: prev.userId,
      userFullName: prev.userFullName,
      userEmail: prev.userEmail,
      userIsActive: prev.userIsActive,
      hasApiKey: prev.hasApiKey,
      apiKeyMasked: prev.apiKeyMasked,
      isEnabled: prev.isEnabled,
      connectionStatus: 'connected',
      lastSyncedAt: DateTime.utc(2026, 12, 21, 10, 30),
      syncedLeadsCount: 100,
    );
    final uIdx = _users.indexWhere((u) => u.id == userId);
    _users[uIdx] = _users[uIdx].copyWith(leadfinderLeadsCount: 100);
    return (
      message: 'Synchronized 100 leads for ${prev.userEmail}.',
      config: _buildOverview(),
    );
  }

  @override
  Future<AdminLeadFinderConfigData> deleteUserLeadFinderKey(
    String userId,
  ) async {
    _userConfigs.remove(userId);
    final uIdx = _users.indexWhere((u) => u.id == userId);
    if (uIdx >= 0) {
      _users[uIdx] = _users[uIdx].copyWith(
        hasLeadfinderAccess: false,
        leadfinderApiKeyMasked: '',
        leadfinderConnectionStatus: 'not_configured',
      );
    }
    return _buildOverview();
  }
}

class _FakeLeadFinderRepository extends LeadFinderRepository {
  _FakeLeadFinderRepository(SecureStorageService s, this.store)
      : super(apiClient: ApiClient(secureStorage: s));

  final List<SavedScannedContact> store;
  int syncCalls = 0;

  @override
  Future<UserLeadFinderStatus> fetchStatus() async {
    return UserLeadFinderStatus(
      isEnabled: true,
      isConfigured: true,
      isAuthorized: true,
      connectionStatus: 'connected',
      userLeadsCount: store.length,
    );
  }

  @override
  Future<UserLeadFinderSyncResult> syncLeads() async {
    syncCalls += 1;
    final now = DateTime.utc(2026, 12, 21, 11, 0);
    if (store.every((c) => c.externalLeadId != 'lf-1')) {
      store.add(
        SavedScannedContact(
          id: 'c-lf-1',
          userId: 'u1',
          fullName: 'Ajay Modi Travels PVT LTD',
          company: 'Ajay Modi Travels PVT LTD',
          designation: 'Travel Agency',
          phoneNumbers: ['+919825096999'],
          email: 'info@ajaymodi.com',
          website: 'https://ajaymodi.com/',
          address: '150 FT Ring Road Branch',
          area: 'Bhuj',
          latitude: 23.248071,
          longitude: 69.669026,
          isScannedCard: false,
          leadSource: 'leadfinder_agent',
          externalLeadId: 'lf-1',
          leadCategory: 'Travel Agency',
          syncedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    return UserLeadFinderSyncResult(
      success: true,
      message: 'Synced 1 lead.',
      totalFetched: 1,
      importedCount: syncCalls == 1 ? 1 : 0,
      skippedCount: syncCalls == 1 ? 0 : 1,
      totalUserLeads: store.length,
      syncedAt: now,
      items: store,
    );
  }
}

class _FakeContactsRepository extends ContactsRepository {
  _FakeContactsRepository(SecureStorageService s, this.store)
      : super(apiClient: ApiClient(secureStorage: s));
  final List<SavedScannedContact> store;

  @override
  Future<List<SavedScannedContact>> fetchContacts({
    String? query,
    String? leadSource,
  }) async {
    return store.where((c) {
      if (leadSource != null &&
          leadSource.isNotEmpty &&
          leadSource != 'all' &&
          c.effectiveLeadSource != leadSource) {
        return false;
      }
      if (query != null && query.trim().isNotEmpty) {
        final q = query.trim().toLowerCase();
        return c.fullName.toLowerCase().contains(q) ||
            c.company.toLowerCase().contains(q) ||
            c.email.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }
}

class _FakeMapRepository extends MapRepository {
  _FakeMapRepository(SecureStorageService s, this.store)
      : super(apiClient: ApiClient(secureStorage: s));
  final List<SavedScannedContact> store;

  @override
  Future<MapContactsResult> fetchMapContacts({
    String? area,
    String? plotNo,
    String? query,
    double? userLat,
    double? userLng,
    double? radiusKm,
  }) async {
    final mapped = store
        .map(
          (c) => MapContact(
            id: c.id,
            userId: c.userId,
            fullName: c.fullName,
            company: c.company,
            designation: c.designation,
            phoneNumbers: c.phoneNumbers,
            email: c.email,
            website: c.website,
            address: c.address,
            area: c.area,
            latitude: c.latitude,
            longitude: c.longitude,
            isScannedCard: c.isScannedCard,
            leadSource: c.leadSource,
            externalLeadId: c.externalLeadId,
            leadCategory: c.leadCategory,
          ),
        )
        .toList();
    return MapContactsResult(
      items: mapped,
      availableAreas: mapped.map((c) => c.area).where((a) => a.isNotEmpty).toSet().toList(),
      availablePlots: const [],
      totalCount: mapped.length,
      geocodedCount: mapped.where((c) => c.hasCoordinates).length,
    );
  }
}

class _FakeDashboardRepository extends DashboardRepository {
  _FakeDashboardRepository(SecureStorageService s)
      : super(apiClient: ApiClient(secureStorage: s));

  @override
  Future<EndpointResult<DashboardSummary>> fetchSummary() async =>
      EndpointResult.success(
        const DashboardSummary(totalContacts: 1, newLeads: 1, todaysMeetings: 0),
      );
  @override
  Future<EndpointResult<List<LeadItem>>> fetchLeads() async =>
      EndpointResult.success(const []);
  @override
  Future<EndpointResult<List<MeetingItem>>> fetchMeetings() async =>
      EndpointResult.success(const []);
  @override
  Future<EndpointResult<List<EventAlertItem>>> fetchEventsAndAlerts() async =>
      EndpointResult.success(const []);
  @override
  Future<EndpointResult<List<RecentContactItem>>> fetchRecentContacts() async =>
      EndpointResult.success(const []);
  @override
  Future<EndpointResult<List<AreaLeadSnapshot>>> fetchAreaSnapshot() async =>
      EndpointResult.success(const []);
}

class _SilentTileProvider extends TileProvider {
  _SilentTileProvider();
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_SilentTileProvider._transparentPng);
  }

  static final Uint8List _transparentPng = Uint8List.fromList(<int>[
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
    0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
    120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
    78, 68, 174, 66, 96, 130,
  ]);
}

void main() {
  testWidgets(
    "Admin LeadFinderAgent's Leads Access assigns per-user API keys, displays mappings, and syncs",
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(540, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final storage = _MemStorage();
      final adminProvider = AdminProvider(
        repository: _FakeAdminRepository(storage),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AdminProvider>.value(
          value: adminProvider,
          child: const MaterialApp(
            home: Scaffold(body: AdminLeadFinderAccessView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("LeadFinderAgent's Leads Access"), findsOneWidget);
      expect(find.text('Not Configured'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'aix_valid_key_1234');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save & Validate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Validate'));
      await tester.pumpAndSettle();

      expect(find.text('Connected'), findsWidgets);
      expect(find.text('aix_••••1234'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.byType(AdminLeadFinderAccessView)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sync Leads').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync Leads').first);
      await tester.pumpAndSettle();
      expect(find.text('100 leads'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.text('Synced Leads: 100'), findsOneWidget);
    },
  );

  testWidgets(
    "User LeadFinderAgent's Leads button syncs leads to Map and Contacts with source badge",
    (WidgetTester tester) async {
      final storage = _MemStorage();
      final store = <SavedScannedContact>[];
      final testUser = UserModel(
        id: 'u1',
        fullName: 'Ritesh Gajjar',
        email: 'ritesh@example.com',
        isActive: true,
        createdAt: DateTime.utc(2026, 12, 20),
        updatedAt: DateTime.utc(2026, 12, 20),
      );

      final authProvider = AuthProvider(
        authRepository: _FakeAuthRepository(storage, testUser),
      );
      await authProvider.initializeSession();

      final lfRepo = _FakeLeadFinderRepository(storage, store);
      final lfProvider = LeadFinderProvider(repository: lfRepo);
      final contactsProvider = ContactsProvider(
        repository: _FakeContactsRepository(storage, store),
      );
      final mapProvider = MapProvider(
        repository: _FakeMapRepository(storage, store),
        locationFetcher: () async => const UserLocationOutcome(
          status: UserLocationStatus.granted,
          position: LatLng(23.248, 69.67),
        ),
      );
      final dashboardProvider = DashboardProvider(
        repository: _FakeDashboardRepository(storage),
      );

      int navigatedTab = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<LeadFinderProvider>.value(
              value: lfProvider,
            ),
            ChangeNotifierProvider<ContactsProvider>.value(
              value: contactsProvider,
            ),
            ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HomeDashboardPage(
                onNavigateToTab: (idx) => navigatedTab = idx,
                onOpenMapWithFilter: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("LeadFinderAgent's Leads"), findsWidgets);
      final lfButton = find.text("LeadFinderAgent's Leads").first;
      await tester.ensureVisible(lfButton);
      await tester.tap(lfButton);
      await tester.pumpAndSettle();

      expect(lfRepo.syncCalls, 1);
      expect(navigatedTab, 1);
      expect(contactsProvider.contacts.length, 1);
      expect(mapProvider.mapPinContacts.length, 1);
      expect(mapProvider.mapPinContacts.first.isLeadFinder, isTrue);

      // Verify ContactsPage shows LeadFinderAgent source badge & synced lead
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<LeadFinderProvider>.value(
              value: lfProvider,
            ),
            ChangeNotifierProvider<ContactsProvider>.value(
              value: contactsProvider,
            ),
            ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ContactsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ajay Modi Travels PVT LTD'), findsOneWidget);
      expect(find.text('LeadFinderAgent'), findsWidgets);

      // Verify MapPage renders synced pin and displays full lead details on tap
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<LeadFinderProvider>.value(
              value: lfProvider,
            ),
            ChangeNotifierProvider<ContactsProvider>.value(
              value: contactsProvider,
            ),
            ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MapPage(tileProvider: _SilentTileProvider()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      mapProvider.selectContact(mapProvider.mapPinContacts.first);
      await tester.pumpAndSettle();
      expect(find.text('Ajay Modi Travels PVT LTD'), findsOneWidget);
      expect(find.text('+919825096999'), findsOneWidget);
      expect(find.text('info@ajaymodi.com'), findsOneWidget);
      expect(find.text('https://ajaymodi.com/'), findsOneWidget);
      expect(find.text('LeadFinderAgent'), findsWidgets);
    },
  );

  testWidgets(
    'MapPage clusters large LeadFinderAgent datasets and opens cluster sheet on tap',
    (WidgetTester tester) async {
      final storage = _MemStorage();
      final now = DateTime.utc(2026, 12, 21, 11, 0);
      final manyLeads = List<SavedScannedContact>.generate(
        20,
        (i) => SavedScannedContact(
          id: 'lf-$i',
          userId: 'u1',
          fullName: 'Bhuj Travels $i',
          company: 'Bhuj Travels $i',
          designation: 'Travel Agency',
          phoneNumbers: ['+9198000000$i'],
          area: 'Bhuj',
          latitude: 23.248 + (i * 0.00005),
          longitude: 69.670 + (i * 0.00005),
          isScannedCard: false,
          leadSource: 'leadfinder_agent',
          externalLeadId: 'ext-$i',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final testUser = UserModel(
        id: 'u1',
        fullName: 'Ritesh Gajjar',
        email: 'ritesh@example.com',
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final authProvider = AuthProvider(
        authRepository: _FakeAuthRepository(storage, testUser),
      );
      await authProvider.initializeSession();

      final mapProvider = MapProvider(
        repository: _FakeMapRepository(storage, manyLeads),
        locationFetcher: () async => const UserLocationOutcome(
          status: UserLocationStatus.granted,
          position: LatLng(23.248, 69.670),
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MapPage(tileProvider: _SilentTileProvider()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Cluster badge showing "20" should appear at initial zoom 11.8
      expect(find.text('20'), findsOneWidget);

      await tester.tap(find.text('20'));
      await tester.pumpAndSettle();

      expect(find.text('Bhuj Travels 0'), findsWidgets);
    },
  );

  testWidgets(
    'Admin assigns distinct per-user API keys via dropdown and manages access on Users page',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(540, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final storage = _MemStorage();
      final adminRepo = _FakeAdminRepository(storage);
      final adminProvider = AdminProvider(repository: adminRepo);

      await tester.pumpWidget(
        ChangeNotifierProvider<AdminProvider>.value(
          value: adminProvider,
          child: const MaterialApp(
            home: Scaffold(body: AdminLeadFinderAccessView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Configure u1 (initially selected in dropdown)
      await tester.enterText(find.byType(TextField).first, 'aix_valid_u1_1234');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save & Validate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Validate'));
      await tester.pumpAndSettle();

      // Now switch dropdown to u2 (Kiran Patel)
      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Kiran Patel (kiran@example.com)').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'aix_valid_u2_5678');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save & Validate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Validate'));
      await tester.pumpAndSettle();

      // Both users' distinct masked keys appear on the Admin LeadFinder page
      await tester.ensureVisible(find.text('aix_••••1234'));
      await tester.pumpAndSettle();
      expect(find.text('aix_••••1234'), findsOneWidget);
      await tester.ensureVisible(find.text('aix_••••5678'));
      await tester.pumpAndSettle();
      expect(find.text('aix_••••5678'), findsOneWidget);

      // Now open AdminUsersView and verify per-user masked keys & Disable/Enable controls
      await tester.pumpWidget(
        ChangeNotifierProvider<AdminProvider>.value(
          value: adminProvider,
          child: const MaterialApp(
            home: Scaffold(body: AdminUsersView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('aix_••••1234'), findsOneWidget);
      expect(find.text('aix_••••5678'), findsOneWidget);
      expect(find.text('LeadFinder API Access'), findsNWidgets(2));
      expect(find.text('2 LeadFinder leads'), findsOneWidget);

      await tester.ensureVisible(find.text('Disable LeadFinder').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disable LeadFinder').first);
      await tester.pumpAndSettle();
      expect(find.text('LeadFinder Disabled'), findsOneWidget);
      expect(find.text('Enable LeadFinder'), findsOneWidget);
    },
  );

  testWidgets(
    'MapPage Fetch LeadFinder Leads button stores leads in Contacts & Map and shows enrichment progress',
    (WidgetTester tester) async {
      final storage = _MemStorage();
      final store = <SavedScannedContact>[];
      final testUser = UserModel(
        id: 'u1',
        fullName: 'Ritesh Gajjar',
        email: 'ritesh@example.com',
        isActive: true,
        createdAt: DateTime.utc(2026, 12, 20),
        updatedAt: DateTime.utc(2026, 12, 20),
      );

      final authProvider = AuthProvider(
        authRepository: _FakeAuthRepository(storage, testUser),
      );
      await authProvider.initializeSession();

      final lfRepo = _FakeLeadFinderRepository(storage, store);
      final lfProvider = LeadFinderProvider(repository: lfRepo);
      final contactsProvider = ContactsProvider(
        repository: _FakeContactsRepository(storage, store),
      );
      final mapProvider = MapProvider(
        repository: _FakeMapRepository(storage, store),
        locationFetcher: () async => const UserLocationOutcome(
          status: UserLocationStatus.granted,
          position: LatLng(23.248, 69.67),
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<LeadFinderProvider>.value(value: lfProvider),
            ChangeNotifierProvider<ContactsProvider>.value(
              value: contactsProvider,
            ),
            ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MapPage(tileProvider: _SilentTileProvider()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fetch LeadFinder Leads'), findsOneWidget);
      await tester.tap(find.text('Fetch LeadFinder Leads'));
      await tester.pumpAndSettle();

      expect(lfRepo.syncCalls, 1);
      expect(contactsProvider.contacts.length, 1);
      expect(mapProvider.mapPinContacts.length, 1);
      expect(find.text('1 leads'), findsOneWidget);
    },
  );
}
