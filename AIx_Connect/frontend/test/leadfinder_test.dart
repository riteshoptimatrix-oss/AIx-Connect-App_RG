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

  AdminLeadFinderConfigData _cfg = const AdminLeadFinderConfigData(
    isEnabled: false,
    hasApiKey: false,
    connectionStatus: 'not_configured',
  );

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
    final updated = _users[idx].copyWith(hasLeadfinderAccess: hasAccess);
    _users[idx] = updated;
    return updated;
  }

  @override
  Future<AdminLeadFinderConfigData> fetchLeadFinderConfig() async => _cfg;

  @override
  Future<AdminLeadFinderConfigData> updateLeadFinderConfig({
    String? apiKey,
    required bool isEnabled,
    bool allowAllUsers = true,
    List<String> allowedUserEmails = const [],
    bool validateConnection = true,
  }) async {
    final valid = apiKey == null || apiKey.contains('valid');
    _cfg = AdminLeadFinderConfigData(
      isEnabled: isEnabled,
      hasApiKey: true,
      apiKeyMasked: 'aix_••••test',
      allowAllUsers: allowAllUsers,
      allowedUserEmails: allowedUserEmails,
      connectionStatus: !isEnabled
          ? 'disabled'
          : (valid ? 'connected' : 'invalid_api_key'),
      lastError: valid ? '' : 'Invalid API key.',
      lastSyncedAt: DateTime.utc(2026, 12, 21, 10, 0),
      cachedLeadsCount: 2,
    );
    for (var i = 0; i < _users.length; i++) {
      final em = _users[i].email.toLowerCase();
      _users[i] = _users[i].copyWith(
        hasLeadfinderAccess: isEnabled && (allowAllUsers || allowedUserEmails.contains(em)),
      );
    }
    return _cfg;
  }

  @override
  Future<AdminLeadFinderConfigData> validateLeadFinderKey({
    String? apiKey,
  }) async {
    return updateLeadFinderConfig(
      apiKey: apiKey,
      isEnabled: _cfg.isEnabled,
      allowAllUsers: _cfg.allowAllUsers,
      allowedUserEmails: _cfg.allowedUserEmails,
    );
  }

  @override
  Future<({String message, AdminLeadFinderConfigData config})>
      triggerLeadFinderSync() async {
    _cfg = AdminLeadFinderConfigData(
      isEnabled: _cfg.isEnabled,
      hasApiKey: true,
      apiKeyMasked: _cfg.apiKeyMasked,
      connectionStatus: 'connected',
      lastSyncedAt: DateTime.utc(2026, 12, 21, 10, 30),
      cachedLeadsCount: 100,
    );
    return (message: 'Synchronized 100 leads from LeadFinderAgent.', config: _cfg);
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
    "Admin LeadFinderAgent's Leads Access configures key, status badges, and triggers sync",
    (WidgetTester tester) async {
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
      await tester.tap(find.text('Save & Validate'));
      await tester.pumpAndSettle();

      expect(find.text('Connected'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.byType(AdminLeadFinderAccessView)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sync Leads Now'));
      await tester.tap(find.text('Sync Leads Now'));
      await tester.pumpAndSettle();
      expect(find.text('Cached Leads: 100'), findsOneWidget);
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
    'Admin selects authorized users via dropdown and manages access on Users page',
    (WidgetTester tester) async {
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

      await tester.enterText(find.byType(TextField).first, 'aix_valid_key_1234');
      // Toggle off "Allow All Active Users" to reveal the user dropdown
      final allowAllSwitch = find.text('Allow All Active Users');
      await tester.ensureVisible(allowAllSwitch);
      await tester.tap(allowAllSwitch);
      await tester.pumpAndSettle();

      expect(find.text('Select User to Grant Access'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ritesh Gajjar (ritesh@example.com)').last);
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsOneWidget);

      await tester.ensureVisible(find.text('Save & Validate'));
      await tester.tap(find.text('Save & Validate'));
      await tester.pumpAndSettle();
      expect(adminRepo._cfg.allowedUserEmails, ['ritesh@example.com']);

      // Now open AdminUsersView and verify LeadFinder access badges & toggle
      await tester.pumpWidget(
        ChangeNotifierProvider<AdminProvider>.value(
          value: adminProvider,
          child: const MaterialApp(
            home: Scaffold(body: AdminUsersView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LeadFinder API Access'), findsOneWidget);
      expect(find.text('No LeadFinder Access'), findsOneWidget);
      expect(find.text('2 LeadFinder leads'), findsOneWidget);

      await tester.ensureVisible(find.text('Grant LeadFinder').first);
      await tester.tap(find.text('Grant LeadFinder').first);
      await tester.pumpAndSettle();
      expect(find.text('LeadFinder API Access'), findsNWidgets(2));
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
