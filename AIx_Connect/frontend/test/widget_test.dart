import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/app.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/secure_storage_service.dart';
import 'package:frontend/features/auth/data/models/user_model.dart';
import 'package:frontend/features/auth/data/repositories/auth_repository.dart';
import 'package:frontend/features/auth/presentation/providers/auth_provider.dart';
import 'package:frontend/features/contacts/data/repositories/contacts_repository.dart';
import 'package:frontend/features/contacts/presentation/providers/contacts_provider.dart';
import 'package:frontend/features/contacts/presentation/screens/add_contact_page.dart';
import 'package:frontend/features/contacts/presentation/screens/import_export_contacts_page.dart';
import 'package:frontend/features/dashboard/data/models/dashboard_models.dart';
import 'package:frontend/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:frontend/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:frontend/features/map/data/models/map_models.dart';
import 'package:frontend/features/map/data/repositories/map_repository.dart';
import 'package:frontend/features/map/presentation/providers/map_provider.dart';
import 'package:frontend/features/map/presentation/screens/map_page.dart';
import 'package:frontend/features/navigation/presentation/screens/main_shell_screen.dart';
import 'package:frontend/features/scan_card/data/models/scan_card_models.dart';
import 'package:frontend/features/scan_card/data/repositories/scan_card_repository.dart';
import 'package:frontend/features/scan_card/presentation/providers/scan_card_provider.dart';
import 'package:frontend/features/scan_card/services/card_frame_analyzer.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _InMemorySecureStorage extends SecureStorageService {
  String? _token;
  String? _userJson;

  @override
  Future<void> saveAccessToken(String token) async => _token = token;

  @override
  Future<String?> getAccessToken() async => _token;

  @override
  Future<void> saveUserJson(String userJson) async => _userJson = userJson;

  @override
  Future<String?> getUserJson() async => _userJson;

  @override
  Future<void> clearSession() async {
    _token = null;
    _userJson = null;
  }
}

class _TestAuthRepository extends AuthRepository {
  _TestAuthRepository(SecureStorageService storage, {this.restoredUser})
      : super(
          apiClient: ApiClient(secureStorage: storage),
          secureStorage: storage,
        );

  final UserModel? restoredUser;

  @override
  Future<UserModel?> restoreSession() async => restoredUser;
}

class _UnavailableDashboardRepository extends DashboardRepository {
  _UnavailableDashboardRepository(SecureStorageService storage)
      : super(apiClient: ApiClient(secureStorage: storage));

  @override
  Future<EndpointResult<DashboardSummary>> fetchSummary() async =>
      EndpointResult.unavailable();

  @override
  Future<EndpointResult<List<LeadItem>>> fetchLeads() async =>
      EndpointResult.unavailable();

  @override
  Future<EndpointResult<List<MeetingItem>>> fetchMeetings() async =>
      EndpointResult.unavailable();

  @override
  Future<EndpointResult<List<EventAlertItem>>> fetchEventsAndAlerts() async =>
      EndpointResult.unavailable();

  @override
  Future<EndpointResult<List<RecentContactItem>>> fetchRecentContacts() async =>
      EndpointResult.unavailable();

  @override
  Future<EndpointResult<List<AreaLeadSnapshot>>> fetchAreaSnapshot() async =>
      EndpointResult.unavailable();
}

class _TestContactsRepository extends ContactsRepository {
  _TestContactsRepository(SecureStorageService storage, {this.mapRepo})
      : super(apiClient: ApiClient(secureStorage: storage));

  final List<SavedScannedContact> items = [];
  final _TestMapRepository? mapRepo;

  @override
  Future<List<SavedScannedContact>> fetchContacts({String? query}) async {
    return List<SavedScannedContact>.from(items);
  }

  @override
  Future<SavedScannedContact> createContact({
    required String fullName,
    String company = '',
    String designation = '',
    List<String> phoneNumbers = const [],
    String email = '',
    String website = '',
    String address = '',
    String otherInfo = '',
    String area = '',
    String plotNo = '',
    double? latitude,
    double? longitude,
    String mapUrl = '',
    String? clientRequestId,
  }) async {
    final created = SavedScannedContact(
      id: 'manual-${items.length + 1}',
      userId: 'user-123',
      fullName: fullName,
      company: company,
      designation: designation,
      phoneNumbers: phoneNumbers,
      email: email,
      website: website,
      address: address,
      otherInfo: otherInfo,
      area: area.isNotEmpty ? area : 'GIDC Odhav, Ahmedabad',
      plotNo: plotNo.isNotEmpty ? plotNo : 'Plot 18',
      latitude: latitude ?? 23.0301,
      longitude: longitude ?? 72.5177,
      mapUrl: mapUrl,
      isScannedCard: false,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    items.insert(0, created);
    mapRepo?.items.insert(
      0,
      MapContact(
        id: created.id,
        userId: created.userId,
        fullName: created.fullName,
        company: created.company,
        designation: created.designation,
        phoneNumbers: created.phoneNumbers,
        address: created.address,
        area: created.area,
        plotNo: created.plotNo,
        latitude: created.latitude,
        longitude: created.longitude,
        mapUrl: created.mapUrl,
        isScannedCard: false,
      ),
    );
    return created;
  }
}

class _TestScanCardRepository extends ScanCardRepository {
  _TestScanCardRepository(SecureStorageService storage, this.contactsRepo)
      : super(apiClient: ApiClient(secureStorage: storage));

  final _TestContactsRepository contactsRepo;

  @override
  Future<ScanCardExtractResult> scanCard({
    required Uint8List frontBytes,
    required String frontFilename,
    Uint8List? backBytes,
    String? backFilename,
    bool autoCrop = false,
  }) async {
    return const ScanCardExtractResult(
      fullName: 'Rohan Sharma',
      company: 'Optimatrix Solutions',
      designation: 'Senior Architect',
      phoneNumbers: ['+91 9876543210'],
      email: 'rohan@optimatrix.in',
      website: 'www.optimatrix.in',
      address: 'Sector 18, Gurugram',
      rawFrontText: 'Rohan Sharma\nSenior Architect\nOptimatrix Solutions',
    );
  }

  @override
  Future<SavedScannedContact> saveContact({
    required String fullName,
    required String company,
    required String designation,
    required List<String> phoneNumbers,
    required String email,
    required String website,
    required String address,
    required String otherInfo,
    String area = '',
    String plotNo = '',
    required String rawFrontText,
    required String rawBackText,
    String? clientRequestId,
  }) async {
    final saved = SavedScannedContact(
      id: 'contact-001',
      userId: 'user-123',
      fullName: fullName,
      company: company,
      designation: designation,
      phoneNumbers: phoneNumbers,
      email: email,
      website: website,
      address: address,
      otherInfo: otherInfo,
      area: area,
      plotNo: plotNo,
      createdAt: DateTime.utc(2026, 12, 17),
      updatedAt: DateTime.utc(2026, 12, 17),
    );
    contactsRepo.items.insert(0, saved);
    return saved;
  }
}

class _TestMapRepository extends MapRepository {
  _TestMapRepository(SecureStorageService storage)
      : super(apiClient: ApiClient(secureStorage: storage));

  final List<MapContact> items = [
    const MapContact(
      id: 'c-near',
      userId: 'user-123',
      fullName: 'Near Client',
      company: 'Vatva Works',
      designation: 'Director',
      phoneNumbers: ['+919999900001'],
      address: 'Plot 42, Vatva, Ahmedabad',
      area: 'Vatva, Ahmedabad',
      plotNo: 'Plot 42',
      latitude: 23.025,
      longitude: 72.575,
      mapUrl: 'https://www.google.com/maps/place/Vatva/@23.025,72.575,17z',
    ),
    const MapContact(
      id: 'c-far',
      userId: 'user-123',
      fullName: 'Far Client',
      company: 'Surat Exports',
      phoneNumbers: ['+919999900002'],
      address: 'Plot 9, Ring Road, Surat',
      area: 'Ring Road, Surat',
      plotNo: 'Plot 9',
      latitude: 21.1702,
      longitude: 72.8311,
      mapUrl: 'https://www.google.com/maps/place/Surat/@21.1702,72.8311,17z',
    ),
    const MapContact(
      id: 'c-unresolved',
      userId: 'user-123',
      fullName: 'No GPS Contact',
      company: 'Anand Traders',
      address: '409, Anand Nagar Road, Ahmedabad',
      area: 'Anand Nagar Road, Ahmedabad',
      plotNo: '409',
    ),
  ];

  @override
  Future<MapContactsResult> fetchMapContacts({
    String? area,
    String? plotNo,
    String? query,
    double? userLat,
    double? userLng,
    double? radiusKm,
  }) async {
    return MapContactsResult(
      items: items,
      availableAreas: const ['Vatva, Ahmedabad', 'Ring Road, Surat', 'Anand Nagar Road, Ahmedabad'],
      availablePlots: const ['Plot 42', 'Plot 9', '409'],
      totalCount: items.length,
      geocodedCount: items.where((c) => c.hasCoordinates).length,
    );
  }
}

class _SilentTestTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(
      Uint8List.fromList(<int>[
        137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
        0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
        120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
        78, 68, 174, 66, 96, 130,
      ]),
    );
  }
}

void main() {
  testWidgets('Splash navigates unauthenticated user to Login and Register', (
    WidgetTester tester,
  ) async {
    final storage = _InMemorySecureStorage();
    final provider = AuthProvider(
      authRepository: _TestAuthRepository(storage),
    );

    await tester.pumpWidget(AixConnectApp(authProvider: provider));
    expect(find.text('AIx Connect'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.text('Please enter your email address.'), findsOneWidget);
    expect(find.text('Please enter your password.'), findsOneWidget);

    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Full Name'), findsOneWidget);
  });

  testWidgets('MainShellScreen renders 5 tabs, Home Dashboard, and placeholders',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final testUser = UserModel(
      id: 'user-123',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh.work.1510@gmail.com',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 17),
      updatedAt: DateTime.utc(2026, 12, 17),
    );

    final authProvider = AuthProvider(
      authRepository: _TestAuthRepository(storage, restoredUser: testUser),
    );
    await authProvider.initializeSession();

    final dashboardProvider = DashboardProvider(
      repository: _UnavailableDashboardRepository(storage),
    );
    final contactsRepo = _TestContactsRepository(storage);
    final contactsProvider = ContactsProvider(repository: contactsRepo);
    final scanCardProvider = ScanCardProvider(
      repository: _TestScanCardRepository(storage, contactsRepo),
    );
    final mapProvider = MapProvider(
      repository: _TestMapRepository(storage),
      locationFetcher: () async => const UserLocationOutcome(
        status: UserLocationStatus.granted,
        position: LatLng(23.0225, 72.5714),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>.value(
            value: dashboardProvider,
          ),
          ChangeNotifierProvider<ScanCardProvider>.value(
            value: scanCardProvider,
          ),
          ChangeNotifierProvider<ContactsProvider>.value(
            value: contactsProvider,
          ),
          ChangeNotifierProvider<MapProvider>.value(
            value: mapProvider,
          ),
        ],
        child: const MaterialApp(home: MainShellScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back, Ritesh Gajjar'), findsOneWidget);
    expect(find.text('Ask My Network'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('LeadFinderAgent Feed'), findsOneWidget);
    expect(find.text('Upcoming Meetings & Reminders'), findsOneWidget);
    expect(find.text('Events & Sales Alerts'), findsOneWidget);
    expect(find.text('Recent Contacts & Scans'), findsOneWidget);
    expect(find.text('Area / Plot Snapshot'), findsOneWidget);

    // Map tab loads Plot & Area Map (7 km radius + List/Map toggle)
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();
    expect(find.text('Plot & Area Map'), findsOneWidget);
    expect(find.text('Within 7 km (1)'), findsOneWidget);
    expect(find.text('All Areas'), findsOneWidget);

    // Switch to List view: verifies Plot/Area grouping and unresolved contact visibility
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.text('Area-Wise'), findsOneWidget);
    expect(find.text('Plot-Wise'), findsOneWidget);
    expect(find.text('No GPS Contact'), findsOneWidget);
    expect(find.text('No GPS coordinates'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Near Client'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Near Client'), findsOneWidget);

    // Scan Card shows Smart OCR Scanner UI
    await tester.tap(find.text('Scan Card'));
    await tester.pumpAndSettle();
    expect(find.text('Smart Business Card Scanner'), findsOneWidget);
    expect(find.text('Front Side of Business Card'), findsOneWidget);
    expect(find.text('Back Side of Business Card'), findsOneWidget);

    // Valid 1x1 PNG bytes
    final validPng = Uint8List.fromList(<int>[
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
      0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
      120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
      78, 68, 174, 66, 96, 130,
    ]);
    scanCardProvider.setFrontImage(validPng, 'front.png');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Scan Front Card'));
    await tester.tap(find.text('Scan Front Card'));
    await tester.pumpAndSettle();
    expect(find.text('Extracted Contact Details (Editable)'), findsOneWidget);
    expect(find.text('Rohan Sharma'), findsOneWidget);

    await tester.ensureVisible(find.text('Save Contact'));
    await tester.tap(find.text('Save Contact'));
    await tester.pumpAndSettle();
    expect(find.textContaining('contact-001'), findsWidgets);

    // Contacts page displays the saved scanned card details
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    expect(find.text('My Contacts'), findsOneWidget);
    expect(find.text('Rohan Sharma'), findsWidgets);
    expect(find.text('+91 9876543210'), findsWidgets);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Account Information'), findsOneWidget);
    expect(find.text('Security & Preferences'), findsOneWidget);
    expect(find.text('Copy Connect Link'), findsOneWidget);
  });

  testWidgets('Home Dashboard & MainShellScreen are responsive across viewports',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final testUser = UserModel(
      id: 'user-123',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh.work.1510@gmail.com',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 17),
      updatedAt: DateTime.utc(2026, 12, 17),
    );

    final authProvider = AuthProvider(
      authRepository: _TestAuthRepository(storage, restoredUser: testUser),
    );
    await authProvider.initializeSession();

    final viewports = <Size>[
      const Size(320, 640), // Small mobile
      const Size(390, 844), // Standard mobile
      const Size(768, 1024), // Tablet
      const Size(1440, 900), // Wide desktop
    ];

    for (final size in viewports) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final dashboardProvider = DashboardProvider(
        repository: _UnavailableDashboardRepository(storage),
      );
      final contactsRepo = _TestContactsRepository(storage);
      final contactsProvider = ContactsProvider(repository: contactsRepo);
      final scanCardProvider = ScanCardProvider(
        repository: _TestScanCardRepository(storage, contactsRepo),
      );
      final mapProvider = MapProvider(
        repository: _TestMapRepository(storage),
        locationFetcher: () async => const UserLocationOutcome(
          status: UserLocationStatus.denied,
          message: 'Location denied in test.',
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<ScanCardProvider>.value(
              value: scanCardProvider,
            ),
            ChangeNotifierProvider<ContactsProvider>.value(
              value: contactsProvider,
            ),
            ChangeNotifierProvider<MapProvider>.value(
              value: mapProvider,
            ),
          ],
          child: const MaterialApp(home: MainShellScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome back, Ritesh Gajjar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  test('Card frame analyzer detects sharp business card and tracks stability',
      () {
    // 160x120 synthetic luma frame: dark background (30) with bright crisp card (225)
    // occupying x=24..136 (w=112), y=20..95 (h=75), aspect ratio = 1.49
    const w = 160;
    const h = 120;
    final luma = Uint8List.fromList(List<int>.filled(w * h, 30));
    for (int y = 20; y <= 95; y++) {
      for (int x = 24; x <= 136; x++) {
        // Add crisp text-like high-contrast stripes inside the card for sharpness
        luma[y * w + x] = (y % 6 == 0 && x > 36 && x < 120) ? 40 : 225;
      }
    }

    final result = analyzeLumaFrame(
      FrameAnalysisInput(lumaBytes: luma, width: w, height: h),
    );
    expect(result.isWellLit, isTrue);
    expect(result.isSharp, isTrue);
    expect(result.cardDetected, isTrue);
    expect(result.corners, isNotNull);

    final tracker = CardStabilityTracker(stabilityThreshold: 3);
    expect(tracker.update(result), CardDetectionStatus.detected);
    expect(tracker.update(result), CardDetectionStatus.stabilizing);
    expect(tracker.update(result), CardDetectionStatus.readyToCapture);
  });

  testWidgets('MapPage renders 7 km radius pins, filter chips, and contact card',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final mapProvider = MapProvider(
      repository: _TestMapRepository(storage),
      locationFetcher: () async => const UserLocationOutcome(
        status: UserLocationStatus.granted,
        position: LatLng(23.0225, 72.5714),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => AuthProvider(
              authRepository: _TestAuthRepository(storage),
            ),
          ),
          ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MapPage(tileProvider: _SilentTestTileProvider()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // All geocoded existing contacts appear by default; tapping 'Within 7 km (1)' isolates pins inside 7 km
    expect(mapProvider.mapPinContacts.map((c) => c.id), ['c-near', 'c-far']);
    expect(find.text('2 pins mapped (3 total • 1 in 7 km)'), findsOneWidget);

    await tester.tap(find.text('Within 7 km (1)'));
    await tester.pumpAndSettle();
    expect(mapProvider.mapPinContacts.map((c) => c.id), ['c-near']);
    expect(find.text('1 pins within 7 km'), findsOneWidget);

    // Verify exact geodesic 7 km circle points match Haversine distance (7.00 km)
    final circle = MapProvider.buildGeodesicCircle(const LatLng(23.0225, 72.5714));
    expect(circle.length, 72);
    final edgeDist = MapProvider.haversineKm(const LatLng(23.0225, 72.5714), circle.first);
    expect(edgeDist, closeTo(7.0, 0.01));

    // Selecting the pin opens the contact card with Name, Company, Plot/Area, map_url, Call, Directions, Google Maps
    mapProvider.selectContact(mapProvider.mapPinContacts.first);
    await tester.pumpAndSettle();
    expect(find.text('Near Client'), findsOneWidget);
    expect(find.text('Vatva Works • Director'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Open in Google Maps'), findsOneWidget);
    expect(
      find.text('https://www.google.com/maps/place/Vatva/@23.025,72.575,17z'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Manual contact creation syncs to ContactsProvider and MapProvider',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final mapRepo = _TestMapRepository(storage);
    final contactsRepo = _TestContactsRepository(storage, mapRepo: mapRepo);
    final contactsProvider = ContactsProvider(repository: contactsRepo);
    final mapProvider = MapProvider(
      repository: mapRepo,
      locationFetcher: () async => const UserLocationOutcome(
        status: UserLocationStatus.granted,
        position: LatLng(23.0225, 72.5714),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => AuthProvider(
              authRepository: _TestAuthRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>.value(
            value: contactsProvider,
          ),
          ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
        ],
        child: MaterialApp(
          home: AddContactPage(tileProvider: _SilentTestTileProvider()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter full name'),
      'Suresh Patel',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter company name'),
      'Patel Engineering',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Plot No., Street, Area, City, PIN'),
      'Plot No. 18, GIDC Odhav, Ahmedabad',
    );

    await tester.ensureVisible(find.text('Save Contact'));
    await tester.tap(find.text('Save Contact'));
    await tester.pumpAndSettle();

    expect(contactsProvider.contacts.length, 1);
    expect(contactsProvider.contacts.first.fullName, 'Suresh Patel');
    expect(contactsProvider.contacts.first.isScannedCard, isFalse);
    expect(
      mapProvider.mapPinContacts.any((c) => c.fullName == 'Suresh Patel'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  test('MapProvider extracts share token from HTTPS and custom QR URLs', () {
    expect(
      MapProvider.extractShareTokenFromQr(
        'https://aix-connect-app-rg.onrender.com/lead/abc123XYZ_99',
      ),
      'abc123XYZ_99',
    );
    expect(
      MapProvider.extractShareTokenFromQr('aixconnect://lead/tok_987654'),
      'tok_987654',
    );
    expect(MapProvider.extractShareTokenFromQr('not a token!'), isNull);
  });

  testWidgets('ImportExportContactsPage displays upload option and supported formats',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final contactsProvider = ContactsProvider(
      repository: _TestContactsRepository(storage),
    );
    final dashboardProvider = DashboardProvider(
      repository: _UnavailableDashboardRepository(storage),
    );
    final mapProvider = MapProvider(
      repository: _TestMapRepository(storage),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ContactsProvider>.value(value: contactsProvider),
          ChangeNotifierProvider<DashboardProvider>.value(value: dashboardProvider),
          ChangeNotifierProvider<MapProvider>.value(value: mapProvider),
        ],
        child: const MaterialApp(
          home: Scaffold(body: Text('Root')),
        ),
      ),
    );

    // Navigate directly to Import/Export page
    final ctx = tester.element(find.text('Root'));
    Navigator.of(ctx).push(
      MaterialPageRoute<void>(
        builder: (_) => const ImportExportContactsPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Import & Export Contacts'), findsOneWidget);
    expect(find.text('Tap to Choose .CSV or .XLSX File'), findsOneWidget);
    expect(find.text('Supported Upload Formats'), findsOneWidget);
    expect(find.text('.CSV (Comma-Separated)'), findsOneWidget);
    expect(find.text('.XLSX (Microsoft Excel)'), findsOneWidget);
    expect(find.text('Export Excel (.xlsx)'), findsOneWidget);
    expect(find.text('Export CSV (.csv)'), findsOneWidget);
  });
}
