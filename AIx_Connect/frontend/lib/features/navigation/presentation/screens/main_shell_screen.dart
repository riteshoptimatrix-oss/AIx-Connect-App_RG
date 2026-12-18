import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../../../connections/presentation/screens/connections_page.dart';
import '../../../contacts/presentation/screens/contacts_page.dart';
import '../../../dashboard/presentation/screens/home_dashboard_page.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../map/presentation/screens/map_page.dart';
import '../../../profile/presentation/screens/profile_page.dart';
import '../../../scan_card/presentation/screens/scan_card_page.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  late int _currentIndex;
  String? _mapAreaFilter;
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _initDeepLinks();
  }

  Future<void> _initDeepLinks() async {
    try {
      final appLinks = AppLinks();
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null && mounted) {
        _handleIncomingUri(initialUri);
      }
      _linkSub = appLinks.uriLinkStream.listen((uri) {
        if (mounted) {
          _handleIncomingUri(uri);
        }
      });
    } catch (_) {
      // Ignore on platforms without deep link plugin support (e.g. widget tests)
    }
  }

  Future<void> _handleIncomingUri(Uri uri) async {
    final token = MapProvider.extractShareTokenFromQr(uri.toString());
    if (token == null || token.isEmpty || !mounted) return;
    setState(() {
      _currentIndex = 1;
    });
    await context.read<MapProvider>().openSharedLeadByToken(token);
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  void _navigateToTab(int index) {
    if (index < 0 || index > 5) return;
    setState(() {
      _currentIndex = index;
    });
  }

  void _openMapWithFilter(String? areaFilter) {
    setState(() {
      _mapAreaFilter = areaFilter;
      _currentIndex = 1;
    });
  }

  Future<void> _handleLogout() async {
    context.read<ConnectionsProvider>().disconnectRealtime();
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final connectionsProvider = context.watch<ConnectionsProvider>();
    final receivedPending = connectionsProvider.receivedPendingCount;
    final connectionsAlertCount =
        receivedPending + connectionsProvider.unreadMessageNotificationCount;

    final pages = <Widget>[
      HomeDashboardPage(
        onNavigateToTab: _navigateToTab,
        onOpenMapWithFilter: _openMapWithFilter,
      ),
      MapPage(
        initialAreaFilter: _mapAreaFilter,
        isActive: _currentIndex == 1,
      ),
      ScanCardPage(isActive: _currentIndex == 2),
      ContactsPage(onScanCardTap: () => _navigateToTab(2)),
      ConnectionsPage(isActive: _currentIndex == 4),
      ProfilePage(isActive: _currentIndex == 5),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 20,
        title: Row(
          children: [
            Image.asset(
              AppAssets.logoMark,
              height: 28,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.hub_rounded,
                size: 26,
                color: AppColors.indigoPrimary,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'AIx Connect',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18.5,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: auth.isLoading ? null : _handleLogout,
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign Out'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.magentaRose,
              ),
            ),
          ),
        ],
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: IndexedStack(
            index: _currentIndex,
            children: pages,
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surfaceWhite,
          border: Border(
            top: BorderSide(color: AppColors.borderLight),
          ),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? AppColors.indigoPrimary
                    : AppColors.textSecondary,
                overflow: TextOverflow.ellipsis,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: _navigateToTab,
            backgroundColor: AppColors.surfaceWhite,
            surfaceTintColor: Colors.transparent,
            indicatorColor: AppColors.indigoPrimary.withValues(alpha: 0.14),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined, color: AppColors.textSecondary),
                selectedIcon: Icon(
                  Icons.home_rounded,
                  color: AppColors.indigoPrimary,
                ),
                label: 'Home',
              ),
              const NavigationDestination(
                icon: Icon(Icons.map_outlined, color: AppColors.textSecondary),
                selectedIcon: Icon(
                  Icons.map_rounded,
                  color: AppColors.indigoPrimary,
                ),
                label: 'Map',
              ),
              const NavigationDestination(
                icon: Icon(
                  Icons.document_scanner_outlined,
                  color: AppColors.textSecondary,
                ),
                selectedIcon: Icon(
                  Icons.document_scanner_rounded,
                  color: AppColors.indigoPrimary,
                ),
                label: 'Scan Card',
              ),
              const NavigationDestination(
                icon: Icon(
                  Icons.contacts_outlined,
                  color: AppColors.textSecondary,
                ),
                selectedIcon: Icon(
                  Icons.contacts_rounded,
                  color: AppColors.indigoPrimary,
                ),
                label: 'Contacts',
              ),
              NavigationDestination(
                icon: Badge.count(
                  count: connectionsAlertCount,
                  isLabelVisible: connectionsAlertCount > 0,
                  child: const Icon(
                    Icons.people_outline_rounded,
                    color: AppColors.textSecondary,
                  ),
                ),
                selectedIcon: Badge.count(
                  count: connectionsAlertCount,
                  isLabelVisible: connectionsAlertCount > 0,
                  child: const Icon(
                    Icons.people_rounded,
                    color: AppColors.indigoPrimary,
                  ),
                ),
                label: 'Connections',
              ),
              const NavigationDestination(
                icon: Icon(
                  Icons.person_outline_rounded,
                  color: AppColors.textSecondary,
                ),
                selectedIcon: Icon(
                  Icons.person_rounded,
                  color: AppColors.indigoPrimary,
                ),
                label: 'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
