import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/app.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/secure_storage_service.dart';
import 'package:frontend/features/auth/data/models/user_model.dart';
import 'package:frontend/features/auth/data/repositories/auth_repository.dart';
import 'package:frontend/features/auth/presentation/providers/auth_provider.dart';
import 'package:frontend/features/connections/data/models/connection_models.dart';
import 'package:frontend/features/connections/data/repositories/connections_repository.dart';
import 'package:frontend/features/connections/presentation/providers/connections_provider.dart';
import 'package:frontend/features/connections/presentation/screens/private_chat_page.dart';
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
      : _current = restoredUser,
        super(
          apiClient: ApiClient(secureStorage: storage),
          secureStorage: storage,
        );

  final UserModel? restoredUser;
  UserModel? _current;
  int updateUserTypeCalls = 0;

  @override
  Future<UserModel?> restoreSession() async => _current ?? restoredUser;

  @override
  Future<List<BusinessCategoryModel>> fetchBusinessCategories() async =>
      BusinessCategoryModel.defaultCategories;

  @override
  Future<UserModel> updateUserType(String userType) async {
    updateUserTypeCalls += 1;
    final base = _current!;
    _current = UserModel(
      id: base.id,
      fullName: base.fullName,
      email: base.email,
      username: base.username,
      headline: base.headline,
      company: base.company,
      avatarUrl: base.avatarUrl,
      userType: userType,
      businessProfileCompleted: base.businessProfileCompleted,
      businessProfile: base.businessProfile,
      isActive: base.isActive,
      createdAt: base.createdAt,
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    return _current!;
  }

  @override
  Future<UserModel> saveBusinessProfile(BusinessProfileModel profile) async {
    final base = _current!;
    _current = UserModel(
      id: base.id,
      fullName: profile.fullName,
      email: base.email,
      username: base.username,
      headline: profile.businessCategories.join(' • '),
      company: profile.businessName,
      avatarUrl: base.avatarUrl,
      userType: 'business_owner',
      businessProfileCompleted: true,
      businessProfile: profile,
      isActive: base.isActive,
      createdAt: base.createdAt,
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    return _current!;
  }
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

  final List<AskNetworkDirectoryItem> networkItems = const [
    AskNetworkDirectoryItem(
      id: 'net-int-1',
      sourceType: 'connection',
      userId: 'user-m1',
      connectionId: 'conn-m1',
      contactName: 'Meera Kapoor',
      businessName: 'Kapoor Interior Studio',
      businessCategories: ['Interior Design', 'Architecture'],
      profession: 'Interior Designer',
      mobileNumber: '+91 9820011223',
      additionalMobileNumbers: ['+91 9820099887'],
      businessAddress: 'Lower Parel, Mumbai',
      location: 'Lower Parel, Mumbai',
      website: 'https://kapoorinteriors.in',
      email: 'meera@kapoorinteriors.in',
      googleMapsLink: 'https://maps.google.com/?q=19.002,72.830',
      username: 'meerak',
      groupLabel: 'Connected Network',
    ),
  ];

  @override
  Future<AskNetworkDirectoryResponse> askMyNetwork({
    required String query,
    String filterBy = 'all',
  }) async {
    final qLower = query.toLowerCase();
    final matched = networkItems.where((item) {
      final hay = [
        item.contactName,
        item.businessName,
        item.businessCategories.join(' '),
        item.profession,
        item.businessAddress,
      ].join(' ').toLowerCase();
      return qLower.contains('interior') || hay.contains(qLower);
    }).toList();
    return AskNetworkDirectoryResponse(
      query: query,
      interpretedLocation: qLower.contains('mumbai') ? 'mumbai' : null,
      totalCount: matched.length,
      items: matched,
    );
  }
}

class _TestConnectionsRepository extends ConnectionsRepository {
  _TestConnectionsRepository(SecureStorageService storage)
      : super(apiClient: ApiClient(secureStorage: storage));

  final List<PublicUserProfile> users = [
    const PublicUserProfile(
      id: 'user-b',
      fullName: 'Bob Mehta',
      username: 'bobm',
      email: 'bob@example.com',
      headline: 'Founder',
      company: 'Mehta Industries',
      relationshipStatus: 'NONE',
    ),
  ];
  final List<ConnectionItemModel> accepted = [];
  final List<ConnectionRequestModel> received = [];
  final List<ConnectionRequestModel> sent = [];
  final List<ChatMessageModel> messages = [];
  int openConversationCalls = 0;
  Duration openDelay = Duration.zero;

  @override
  Future<DiscoverUsersResult> discoverUsers({
    String query = '',
    int limit = 20,
    int offset = 0,
  }) async {
    final q = query.trim().toLowerCase();
    final filtered = users.where((u) {
      if (q.isEmpty) return true;
      return u.fullName.toLowerCase().contains(q) ||
          u.username.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q);
    }).toList();
    return DiscoverUsersResult(
      items: filtered,
      totalCount: filtered.length,
      hasMore: false,
    );
  }

  @override
  Future<ConnectionsSummaryModel> fetchSummary() async {
    return ConnectionsSummaryModel(
      connectionsCount: accepted.length,
      receivedPendingCount: received.length,
      sentPendingCount: sent.length,
    );
  }

  @override
  Future<List<ConnectionItemModel>> fetchMyConnections({
    String query = '',
    int limit = 50,
    int offset = 0,
  }) async => List<ConnectionItemModel>.from(accepted);

  @override
  Future<List<ConnectionRequestModel>> fetchReceivedRequests({
    int limit = 50,
    int offset = 0,
  }) async => List<ConnectionRequestModel>.from(received);

  @override
  Future<List<ConnectionRequestModel>> fetchSentRequests({
    int limit = 50,
    int offset = 0,
  }) async => List<ConnectionRequestModel>.from(sent);

  @override
  Future<ConnectionRequestActionResult> sendRequest(String receiverId) async {
    final targetIdx = users.indexWhere((u) => u.id == receiverId);
    final target = users[targetIdx];
    users[targetIdx] = target.copyWith(
      relationshipStatus: 'PENDING_SENT',
      requestId: 'req-001',
    );
    sent.add(
      ConnectionRequestModel(
        id: 'req-001',
        senderId: 'user-123',
        receiverId: receiverId,
        status: 'PENDING',
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
        user: users[targetIdx],
      ),
    );
    return ConnectionRequestActionResult(
      message: 'Connection request sent.',
      status: 'PENDING',
      requestId: 'req-001',
      user: users[targetIdx],
    );
  }

  @override
  Future<ConnectionRequestActionResult> acceptRequest(String requestId) async {
    final idx = received.indexWhere((r) => r.id == requestId);
    final req = received.removeAt(idx);
    final connectedUser = req.user.copyWith(
      relationshipStatus: 'CONNECTED',
      connectionId: 'conn-001',
    );
    accepted.add(
      ConnectionItemModel(
        id: 'conn-001',
        connectedAt: DateTime.utc(2026, 12, 18),
        user: connectedUser,
      ),
    );
    return ConnectionRequestActionResult(
      message: 'Connection request accepted.',
      status: 'ACCEPTED',
      requestId: requestId,
      connectionId: 'conn-001',
      user: connectedUser,
    );
  }

  @override
  Future<ChatConversationModel> openConversationWith(String otherUserId) async {
    openConversationCalls += 1;
    if (openDelay > Duration.zero) {
      await Future<void>.delayed(openDelay);
    }
    final other = accepted.firstWhere((c) => c.user.id == otherUserId).user;
    return ChatConversationModel(
      id: 'conv-001',
      participants: ['user-123', otherUserId],
      otherUser: other,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
  }

  @override
  Future<ChatMessagesResult> fetchMessages(
    String conversationId, {
    int limit = 100,
  }) async {
    return ChatMessagesResult(
      conversation: ChatConversationModel(
        id: conversationId,
        participants: const ['user-123', 'user-b'],
        otherUser: accepted.first.user,
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      ),
      items: List<ChatMessageModel>.from(messages),
    );
  }

  @override
  Future<ChatMessageModel> sendMessage({
    required String conversationId,
    required String content,
  }) async {
    final msg = ChatMessageModel(
      id: 'msg-${messages.length + 1}',
      conversationId: conversationId,
      senderId: 'user-123',
      receiverId: 'user-b',
      content: content,
      createdAt: DateTime.utc(2026, 12, 18),
    );
    messages.add(msg);
    return msg;
  }

  final List<AppNotificationModel> notifications = [];

  @override
  Future<NotificationsListResult> fetchNotifications({
    bool unreadOnly = false,
    int limit = 50,
    int offset = 0,
  }) async {
    final items = unreadOnly
        ? notifications.where((n) => !n.isRead).toList()
        : List<AppNotificationModel>.from(notifications);
    return NotificationsListResult(
      items: items,
      unreadCount: notifications.where((n) => !n.isRead).length,
      totalCount: notifications.length,
    );
  }

  @override
  Future<NotificationMarkReadResult> markNotificationRead(
    String notificationId,
  ) async {
    final idx = notifications.indexWhere((n) => n.id == notificationId);
    final updated = notifications[idx].copyWith(
      isRead: true,
      readAt: DateTime.utc(2026, 12, 18),
    );
    notifications[idx] = updated;
    return NotificationMarkReadResult(
      notification: updated,
      unreadCount: notifications.where((n) => !n.isRead).length,
    );
  }

  @override
  Future<int> markAllNotificationsRead() async {
    int count = 0;
    for (int i = 0; i < notifications.length; i++) {
      if (!notifications[i].isRead) {
        count++;
        notifications[i] = notifications[i].copyWith(
          isRead: true,
          readAt: DateTime.utc(2026, 12, 18),
        );
      }
    }
    return count;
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
    final connectionsProvider = ConnectionsProvider(
      repository: _TestConnectionsRepository(storage),
      enableRealtime: false,
    );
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
          ChangeNotifierProvider<ConnectionsProvider>.value(
            value: connectionsProvider,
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
      final connectionsProvider = ConnectionsProvider(
        repository: _TestConnectionsRepository(storage),
        enableRealtime: false,
      );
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
            ChangeNotifierProvider<ConnectionsProvider>.value(
              value: connectionsProvider,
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

  testWidgets('Connections page supports discovery, connect, accept, and private chat',
      (WidgetTester tester) async {
    final storage = _InMemorySecureStorage();
    final testUser = UserModel(
      id: 'user-123',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh@example.com',
      username: 'riteshg',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    final authProvider = AuthProvider(
      authRepository: _TestAuthRepository(storage, restoredUser: testUser),
    );
    await authProvider.initializeSession();

    final connRepo = _TestConnectionsRepository(storage);
    final connProvider = ConnectionsProvider(
      repository: connRepo,
      enableRealtime: false,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(
              repository: _UnavailableDashboardRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>(
            create: (_) => ContactsProvider(repository: _TestContactsRepository(storage)),
          ),
          ChangeNotifierProvider<ScanCardProvider>(
            create: (_) => ScanCardProvider(
              repository: _TestScanCardRepository(
                storage,
                _TestContactsRepository(storage),
              ),
            ),
          ),
          ChangeNotifierProvider<ConnectionsProvider>.value(value: connProvider),
          ChangeNotifierProvider<MapProvider>(
            create: (_) => MapProvider(
              repository: _TestMapRepository(storage),
              locationFetcher: () async => const UserLocationOutcome(
                status: UserLocationStatus.denied,
                message: 'Denied',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MainShellScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connections'));
    await tester.pumpAndSettle();

    expect(find.text('Connections'), findsWidgets);
    expect(
      find.text("You haven't connected with anyone yet. Start discovering people!"),
      findsOneWidget,
    );

    // Search discovers Bob Mehta and sends a request -> Pending
    await tester.enterText(
      find.widgetWithText(TextField, 'Search people by name or username...'),
      'bobm',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Bob Mehta'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Connection request sent.'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    // Dismiss snackbar before continuing
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Simulate incoming request received and accepted, then Message -> PrivateChatPage
    connRepo.received.add(
      ConnectionRequestModel(
        id: 'req-in-1',
        senderId: 'user-b',
        receiverId: 'user-123',
        status: 'PENDING',
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
        user: const PublicUserProfile(
          id: 'user-b',
          fullName: 'Bob Mehta',
          username: 'bobm',
          relationshipStatus: 'PENDING_RECEIVED',
          requestId: 'req-in-1',
        ),
      ),
    );
    await connProvider.refreshAll(force: true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Received Requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('My Connections'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Message').first);
    await tester.tap(find.text('Message').first);
    await tester.pumpAndSettle();

    expect(find.text('Say hello to Bob Mehta!'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Write a message...'),
      'Hello Bob!',
    );
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Hello Bob!'), findsOneWidget);
  });

  testWidgets('Message button opens immediately on single tap and blocks rapid multi-tap duplicates',
      (tester) async {
    final storage = _InMemorySecureStorage();
    final testUser = UserModel(
      id: 'user-123',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh@example.com',
      username: 'riteshg',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    final authProvider = AuthProvider(
      authRepository: _TestAuthRepository(storage, restoredUser: testUser),
    );
    await authProvider.initializeSession();

    final connRepo = _TestConnectionsRepository(storage);
    connRepo.openDelay = const Duration(milliseconds: 350);
    const bob = PublicUserProfile(
      id: 'user-b',
      fullName: 'Bob Mehta',
      username: 'bobm',
      relationshipStatus: 'CONNECTED',
      connectionId: 'conn-001',
    );
    connRepo.users[0] = bob;
    connRepo.accepted.add(
      ConnectionItemModel(
        id: 'conn-001',
        connectedAt: DateTime.utc(2026, 12, 18),
        user: bob,
      ),
    );
    final connProvider = ConnectionsProvider(
      repository: connRepo,
      enableRealtime: false,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(
              repository: _UnavailableDashboardRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>(
            create: (_) =>
                ContactsProvider(repository: _TestContactsRepository(storage)),
          ),
          ChangeNotifierProvider<ScanCardProvider>(
            create: (_) => ScanCardProvider(
              repository: _TestScanCardRepository(
                storage,
                _TestContactsRepository(storage),
              ),
            ),
          ),
          ChangeNotifierProvider<ConnectionsProvider>.value(value: connProvider),
          ChangeNotifierProvider<MapProvider>(
            create: (_) => MapProvider(
              repository: _TestMapRepository(storage),
              locationFetcher: () async => const UserLocationOutcome(
                status: UserLocationStatus.denied,
                message: 'Denied',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MainShellScreen(initialIndex: 4)),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Message repeatedly in quick succession before API finishes
    await tester.ensureVisible(find.text('Message').first);
    await tester.tap(find.text('Message').first);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Message').first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Message').first, warnIfMissed: false);
    await tester.pumpAndSettle();

    // Should navigate immediately and only open ONCE (1 PrivateChatPage, 1 API call)
    expect(connRepo.openConversationCalls, 1);
    expect(find.byType(PrivateChatPage), findsOneWidget);
    expect(find.text('Say hello to Bob Mehta!'), findsOneWidget);

    // Popping back once returns directly to Connections (not another stacked chat)
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PrivateChatPage), findsNothing);
    expect(find.text('My Connections (1)'), findsOneWidget);
  });

  testWidgets('Profile shows user type popup once for Explorer and keeps Maps unchanged',
      (tester) async {
    final storage = _InMemorySecureStorage();
    final unsetUser = UserModel(
      id: 'user-exp',
      fullName: 'Explorer Sam',
      email: 'sam@example.com',
      username: 'samexp',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    final authRepo = _TestAuthRepository(storage, restoredUser: unsetUser);
    final authProvider = AuthProvider(authRepository: authRepo);
    await authProvider.initializeSession();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(
              repository: _UnavailableDashboardRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>(
            create: (_) =>
                ContactsProvider(repository: _TestContactsRepository(storage)),
          ),
          ChangeNotifierProvider<ScanCardProvider>(
            create: (_) => ScanCardProvider(
              repository: _TestScanCardRepository(
                storage,
                _TestContactsRepository(storage),
              ),
            ),
          ),
          ChangeNotifierProvider<ConnectionsProvider>(
            create: (_) => ConnectionsProvider(
              repository: _TestConnectionsRepository(storage),
              enableRealtime: false,
            ),
          ),
          ChangeNotifierProvider<MapProvider>(
            create: (_) => MapProvider(
              repository: _TestMapRepository(storage),
              locationFetcher: () async => const UserLocationOutcome(
                status: UserLocationStatus.denied,
                message: 'Denied',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MainShellScreen(initialIndex: 5)),
      ),
    );
    await tester.pumpAndSettle();

    // First-visit popup asks Explorer vs Business Owner
    expect(
      find.text('Are you an Explorer or a Business Owner?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Explorer'));
    await tester.pumpAndSettle();

    expect(authProvider.user?.isExplorer, isTrue);
    expect(find.text('Are you an Explorer or a Business Owner?'), findsNothing);
    expect(find.text('Business Profile Setup'), findsNothing);

    // Navigating away and back to Profile must NOT re-show the popup
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();

    // Explorer Maps page stays unchanged (no Ask My Network search input)
    expect(
      find.widgetWithText(
        TextField,
        'Search by business, profession, requirement, location, or group...',
      ),
      findsNothing,
    );

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Are you an Explorer or a Business Owner?'), findsNothing);
  });

  testWidgets('Business Owner completes Business Profile setup and uses Ask My Network on Maps',
      (tester) async {
    final storage = _InMemorySecureStorage();
    final unsetUser = UserModel(
      id: 'user-biz',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh@biz.com',
      username: 'riteshbiz',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    final authRepo = _TestAuthRepository(storage, restoredUser: unsetUser);
    final authProvider = AuthProvider(authRepository: authRepo);
    await authProvider.initializeSession();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(
              repository: _UnavailableDashboardRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>(
            create: (_) =>
                ContactsProvider(repository: _TestContactsRepository(storage)),
          ),
          ChangeNotifierProvider<ScanCardProvider>(
            create: (_) => ScanCardProvider(
              repository: _TestScanCardRepository(
                storage,
                _TestContactsRepository(storage),
              ),
            ),
          ),
          ChangeNotifierProvider<ConnectionsProvider>(
            create: (_) => ConnectionsProvider(
              repository: _TestConnectionsRepository(storage),
              enableRealtime: false,
            ),
          ),
          ChangeNotifierProvider<MapProvider>(
            create: (_) => MapProvider(
              repository: _TestMapRepository(storage),
              locationFetcher: () async => const UserLocationOutcome(
                status: UserLocationStatus.denied,
                message: 'Denied',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MainShellScreen(initialIndex: 5)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Business Owner'));
    await tester.pumpAndSettle();

    expect(find.text('Business Profile Setup'), findsOneWidget);

    // Fill required business fields + additional mobile + searchable category
    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Business Name *'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Business Name *'),
      'OptiTech Solutions',
    );
    await tester.ensureVisible(
      find.text('Search and select business categories...'),
    );
    await tester.tap(find.text('Search and select business categories...'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Search categories (e.g. Interior, IT, Retail)...',
      ),
      'Interior',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Interior Design'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Done (1)'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Mobile Number *'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile Number *'),
      '+91 9898011223',
    );
    await tester.ensureVisible(find.text('Add Number'));
    await tester.tap(find.text('Add Number'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Additional Mobile #1'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Additional Mobile #1'),
      '+91 9898099887',
    );
    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Business Address *'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Business Address *'),
      'SG Highway, Ahmedabad',
    );
    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Google Maps Link *'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Google Maps Link *'),
      'https://maps.google.com/?q=23.0225,72.5714',
    );
    await tester.ensureVisible(
      find.widgetWithText(TextFormField, 'Website (Optional)'),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Website (Optional)'),
      'https://optitech.in',
    );

    await tester.ensureVisible(find.text('Save Business Profile'));
    await tester.tap(find.text('Save Business Profile'));
    await tester.pumpAndSettle();

    expect(authProvider.user?.canUseAskMyNetwork, isTrue);
    expect(find.text('OptiTech Solutions • Ask My Network Unlocked'), findsOneWidget);

    // Switch to Map tab -> Ask My Network is now visible!
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();

    final askInput = find.widgetWithText(
      TextField,
      'Search by business, profession, requirement, location, or group...',
    );
    expect(askInput, findsOneWidget);

    await tester.enterText(askInput, 'I need an interior designer in Mumbai.');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();

    expect(find.text('Meera Kapoor'), findsOneWidget);
    expect(find.text('Kapoor Interior Studio'), findsOneWidget);
    expect(find.text('View Profile'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Visit Website'), findsOneWidget);
    expect(find.text('View Location on Google Maps'), findsOneWidget);
  });

  testWidgets('Connections notifications bell badge, realtime updates, read/unread, and tap navigation',
      (tester) async {
    final storage = _InMemorySecureStorage();
    final testUser = UserModel(
      id: 'user-123',
      fullName: 'Ritesh Gajjar',
      email: 'ritesh@example.com',
      username: 'riteshg',
      isActive: true,
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    );
    final authProvider = AuthProvider(
      authRepository: _TestAuthRepository(storage, restoredUser: testUser),
    );
    await authProvider.initializeSession();

    final connRepo = _TestConnectionsRepository(storage);
    const bob = PublicUserProfile(
      id: 'user-b',
      fullName: 'Bob Mehta',
      username: 'bobm',
      relationshipStatus: 'CONNECTED',
      connectionId: 'conn-001',
    );
    connRepo.users[0] = bob;
    connRepo.accepted.add(
      ConnectionItemModel(
        id: 'conn-001',
        connectedAt: DateTime.utc(2026, 12, 18),
        user: bob,
      ),
    );
    connRepo.notifications.addAll([
      AppNotificationModel(
        id: 'notif-msg-1',
        recipientId: 'user-123',
        senderId: 'user-b',
        senderName: 'Bob Mehta',
        senderUsername: 'bobm',
        type: 'new_message',
        title: 'New message from Bob Mehta',
        messagePreview: 'Hey, did you review our quotation?',
        conversationId: 'conv-001',
        isRead: false,
        createdAt: DateTime.now().toUtc(),
      ),
      AppNotificationModel(
        id: 'notif-req-1',
        recipientId: 'user-123',
        senderId: 'user-c',
        senderName: 'Priya Desai',
        senderUsername: 'priyad',
        type: 'connection_request',
        title: 'Connection request from Priya Desai',
        messagePreview: 'Priya Desai (@priyad) wants to connect with you.',
        requestId: 'req-c1',
        isRead: false,
        createdAt: DateTime.now().toUtc().subtract(const Duration(minutes: 3)),
      ),
    ]);
    final connProvider = ConnectionsProvider(
      repository: connRepo,
      enableRealtime: false,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(
              repository: _UnavailableDashboardRepository(storage),
            ),
          ),
          ChangeNotifierProvider<ContactsProvider>(
            create: (_) =>
                ContactsProvider(repository: _TestContactsRepository(storage)),
          ),
          ChangeNotifierProvider<ScanCardProvider>(
            create: (_) => ScanCardProvider(
              repository: _TestScanCardRepository(
                storage,
                _TestContactsRepository(storage),
              ),
            ),
          ),
          ChangeNotifierProvider<ConnectionsProvider>.value(value: connProvider),
          ChangeNotifierProvider<MapProvider>(
            create: (_) => MapProvider(
              repository: _TestMapRepository(storage),
              locationFetcher: () async => const UserLocationOutcome(
                status: UserLocationStatus.denied,
                message: 'Denied',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MainShellScreen(initialIndex: 4)),
      ),
    );
    await tester.pumpAndSettle();

    expect(connProvider.unreadNotificationCount, 2);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    expect(find.text('2 unread notifications'), findsOneWidget);
    expect(find.text('New message from Bob Mehta'), findsOneWidget);
    expect(find.text('Hey, did you review our quotation?'), findsOneWidget);
    expect(find.text('Connection request from Priya Desai'), findsOneWidget);

    // Real-time incoming notification while panel is open increments count instantly
    connRepo.notifications.insert(
      0,
      AppNotificationModel(
        id: 'notif-acc-live',
        recipientId: 'user-123',
        senderId: 'user-d',
        senderName: 'Karan Shah',
        senderUsername: 'karans',
        type: 'connection_accepted',
        title: 'Karan Shah accepted your connection request',
        messagePreview: 'You are now connected and can start a private chat.',
        connectionId: 'conn-d1',
        isRead: false,
        createdAt: DateTime.now().toUtc(),
      ),
    );
    connProvider.processRealtimeMessage(
      jsonEncode({
        'type': 'notification_created',
        'payload': {
          'unread_count': 3,
          'notification': {
            'id': 'notif-acc-live',
            'recipient_id': 'user-123',
            'sender_id': 'user-d',
            'sender_name': 'Karan Shah',
            'sender_username': 'karans',
            'type': 'connection_accepted',
            'title': 'Karan Shah accepted your connection request',
            'message_preview':
                'You are now connected and can start a private chat.',
            'connection_id': 'conn-d1',
            'is_read': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        },
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('3 unread notifications'), findsOneWidget);
    expect(find.text('Karan Shah accepted your connection request'), findsOneWidget);

    // Tapping a message notification marks it read and navigates to PrivateChatPage
    await tester.tap(find.text('New message from Bob Mehta'));
    await tester.pumpAndSettle();

    expect(find.byType(PrivateChatPage), findsOneWidget);
    expect(find.text('Say hello to Bob Mehta!'), findsOneWidget);
    expect(connProvider.unreadNotificationCount, 2);

    // Navigate back and mark all remaining notifications read
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(connProvider.unreadNotificationCount, 0);
    expect(find.text('All caught up'), findsOneWidget);
  });
}
