import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/network/api_client.dart';
import 'core/storage/secure_storage_service.dart';
import 'core/theme/app_theme.dart';
import 'features/admin/data/repositories/admin_repository.dart';
import 'features/admin/presentation/providers/admin_provider.dart';
import 'features/auth/data/repositories/auth_repository.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/auth/presentation/screens/splash_screen.dart';
import 'features/connections/data/repositories/connections_repository.dart';
import 'features/connections/presentation/providers/connections_provider.dart';
import 'features/contacts/data/repositories/contacts_repository.dart';
import 'features/contacts/presentation/providers/contacts_provider.dart';
import 'features/dashboard/data/repositories/dashboard_repository.dart';
import 'features/dashboard/presentation/providers/dashboard_provider.dart';
import 'features/events/data/repositories/events_repository.dart';
import 'features/events/presentation/providers/events_provider.dart';
import 'features/easyadserver/data/repositories/easyadserver_repository.dart';
import 'features/easyadserver/presentation/providers/easyadserver_provider.dart';
import 'features/leadfinder/data/repositories/leadfinder_repository.dart';
import 'features/leadfinder/presentation/providers/leadfinder_provider.dart';
import 'features/map/data/repositories/map_repository.dart';
import 'features/meetings/data/repositories/meetings_repository.dart';
import 'features/meetings/presentation/providers/meetings_provider.dart';
import 'features/map/presentation/providers/map_provider.dart';
import 'features/media/data/repositories/company_media_repository.dart';
import 'features/media/presentation/providers/company_media_provider.dart';
import 'features/scan_card/data/repositories/scan_card_repository.dart';
import 'features/scan_card/presentation/providers/scan_card_provider.dart';

class AixConnectApp extends StatelessWidget {
  const AixConnectApp({
    super.key,
    this.authProvider,
    this.dashboardProvider,
    this.scanCardProvider,
    this.contactsProvider,
    this.connectionsProvider,
    this.mapProvider,
    this.companyMediaProvider,
    this.adminProvider,
    this.eventsProvider,
    this.meetingsProvider,
    this.leadFinderProvider,
    this.easyAdServerProvider,
  });

  final AuthProvider? authProvider;
  final DashboardProvider? dashboardProvider;
  final ScanCardProvider? scanCardProvider;
  final ContactsProvider? contactsProvider;
  final ConnectionsProvider? connectionsProvider;
  final MapProvider? mapProvider;
  final CompanyMediaProvider? companyMediaProvider;
  final AdminProvider? adminProvider;
  final EventsProvider? eventsProvider;
  final MeetingsProvider? meetingsProvider;
  final LeadFinderProvider? leadFinderProvider;
  final EasyAdServerProvider? easyAdServerProvider;

  @override
  Widget build(BuildContext context) {
    final storage = SecureStorageService();
    final apiClient = ApiClient(secureStorage: storage);

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(
          create: (_) =>
              authProvider ??
              AuthProvider(
                authRepository: AuthRepository(
                  apiClient: apiClient,
                  secureStorage: storage,
                ),
              ),
        ),
        ChangeNotifierProvider<DashboardProvider>(
          create: (_) =>
              dashboardProvider ??
              DashboardProvider(
                repository: DashboardRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<ScanCardProvider>(
          create: (_) =>
              scanCardProvider ??
              ScanCardProvider(
                repository: ScanCardRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<ContactsProvider>(
          create: (_) =>
              contactsProvider ??
              ContactsProvider(
                repository: ContactsRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<ConnectionsProvider>(
          create: (_) =>
              connectionsProvider ??
              ConnectionsProvider(
                repository: ConnectionsRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<MapProvider>(
          create: (_) =>
              mapProvider ??
              MapProvider(
                repository: MapRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<CompanyMediaProvider>(
          create: (_) =>
              companyMediaProvider ??
              CompanyMediaProvider(
                repository: CompanyMediaRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<AdminProvider>(
          create: (_) =>
              adminProvider ??
              AdminProvider(
                repository: AdminRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<EventsProvider>(
          create: (_) =>
              eventsProvider ??
              EventsProvider(
                repository: EventsRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<MeetingsProvider>(
          create: (_) =>
              meetingsProvider ??
              MeetingsProvider(
                repository: MeetingsRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<LeadFinderProvider>(
          create: (_) =>
              leadFinderProvider ??
              LeadFinderProvider(
                repository: LeadFinderRepository(apiClient: apiClient),
              ),
        ),
        ChangeNotifierProvider<EasyAdServerProvider>(
          create: (_) =>
              easyAdServerProvider ??
              EasyAdServerProvider(
                repository: EasyAdServerRepository(apiClient: apiClient),
              ),
        ),
      ],
      child: MaterialApp(
        title: 'AIx Connect',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const SplashScreen(),
      ),
    );
  }
}
