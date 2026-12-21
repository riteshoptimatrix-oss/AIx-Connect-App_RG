import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../../../connections/presentation/screens/connections_page.dart';
import '../../../contacts/presentation/screens/contacts_page.dart';
import '../../../dashboard/presentation/screens/home_dashboard_page.dart';
import '../../../event_hub/presentation/screens/event_hub_page.dart';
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

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('Profile'),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(3),
              child: BrandSpectrumBar(height: 3),
            ),
          ),
          body: const BrandBackground(
            child: SafeArea(
              top: false,
              child: ProfilePage(isActive: true),
            ),
          ),
        ),
      ),
    );
  }

  String _userInitials(String? fullName) {
    final trimmed = (fullName ?? '').trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.characters.first.toUpperCase();
    }
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }

  static const _tabTitles = <String>[
    'Dashboard',
    'Network Map',
    'Scan Card',
    'Contacts',
    'Connections',
    'EventHub',
  ];

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final connectionsProvider = context.watch<ConnectionsProvider>();
    final receivedPending = connectionsProvider.receivedPendingCount;
    final connectionsAlertCount =
        receivedPending + connectionsProvider.unreadMessageNotificationCount;

    final user = auth.user;
    final avatarUrl = AppConfig.resolveUrl(user?.avatarUrl ?? '');
    final initials = _userInitials(user?.fullName);
    final displayName = user?.fullName.trim().isNotEmpty == true
        ? user!.fullName.trim()
        : 'Profile';
    final displayEmail = user?.email.trim() ?? '';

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
      ContactsPage(
        onScanCardTap: () => _navigateToTab(2),
        onOpenMapTab: () => _navigateToTab(1),
      ),
      ConnectionsPage(isActive: _currentIndex == 4),
      const EventHubPage(),
    ];

    final avatarCircle = _UserAvatarBadge(
      avatarUrl: avatarUrl,
      initials: initials,
      size: 36,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTabletOrDesktop = constraints.maxWidth >= 840;
        final isExtendedRail = constraints.maxWidth >= 1140;

        if (isTabletOrDesktop) {
          return Scaffold(
            body: Row(
              children: [
                Container(
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceWhite,
                    border: Border(
                      right: BorderSide(color: AppColors.borderLight),
                    ),
                  ),
                  child: SafeArea(
                    right: false,
                    child: NavigationRail(
                      extended: isExtendedRail,
                      minWidth: 78,
                      minExtendedWidth: 232,
                      selectedIndex: _currentIndex,
                      onDestinationSelected: _navigateToTab,
                      leading: Padding(
                        padding: EdgeInsets.fromLTRB(
                          isExtendedRail ? 16 : 0,
                          14,
                          isExtendedRail ? 16 : 0,
                          20,
                        ),
                        child: _BrandLockup(compact: !isExtendedRail),
                      ),
                      destinations: [
                        const NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: Text('Home'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.map_outlined),
                          selectedIcon: Icon(Icons.map_rounded),
                          label: Text('Map'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.document_scanner_outlined),
                          selectedIcon: Icon(Icons.document_scanner_rounded),
                          label: Text('Scan Card'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.contacts_outlined),
                          selectedIcon: Icon(Icons.contacts_rounded),
                          label: Text('Contacts'),
                        ),
                        NavigationRailDestination(
                          icon: Badge.count(
                            count: connectionsAlertCount,
                            isLabelVisible: connectionsAlertCount > 0,
                            child: const Icon(Icons.people_outline_rounded),
                          ),
                          selectedIcon: Badge.count(
                            count: connectionsAlertCount,
                            isLabelVisible: connectionsAlertCount > 0,
                            child: const Icon(Icons.people_rounded),
                          ),
                          label: const Text('Connections'),
                        ),
                        const NavigationRailDestination(
                          icon: Icon(Icons.event_note_outlined),
                          selectedIcon: Icon(Icons.event_note_rounded),
                          label: Text('EventHub'),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const BrandSpectrumBar(height: 3),
                      Container(
                        height: 64,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: const BoxDecoration(
                          color: AppColors.surfaceWhite,
                          border: Border(
                            bottom: BorderSide(color: AppColors.borderLight),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              _tabTitles[_currentIndex],
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const Spacer(),
                            Tooltip(
                              message: 'Open Profile',
                              child: InkWell(
                                onTap: _openProfile,
                                borderRadius: BorderRadius.circular(28),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    6,
                                    5,
                                    14,
                                    5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(28),
                                    border: Border.all(
                                      color: AppColors.borderLight,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      avatarCircle,
                                      const SizedBox(width: 10),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 180,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              displayName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            if (displayEmail.isNotEmpty)
                                              Text(
                                                displayEmail,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: AppColors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: BrandBackground(
                          child: SafeArea(
                            top: false,
                            left: false,
                            child: IndexedStack(
                              index: _currentIndex,
                              children: pages,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Mobile layout
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: const _BrandLockup(compact: false),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(3),
              child: BrandSpectrumBar(height: 3),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Tooltip(
                  message: displayName,
                  child: InkWell(
                    onTap: _openProfile,
                    customBorder: const CircleBorder(),
                    child: avatarCircle,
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
            child: NavigationBar(
              selectedIndex: _currentIndex,
              onDestinationSelected: _navigateToTab,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                const NavigationDestination(
                  icon: Icon(
                    Icons.home_outlined,
                    color: AppColors.textSecondary,
                  ),
                  selectedIcon: Icon(
                    Icons.home_rounded,
                    color: AppColors.indigoPrimary,
                  ),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(
                    Icons.map_outlined,
                    color: AppColors.textSecondary,
                  ),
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
                    Icons.event_note_outlined,
                    color: AppColors.textSecondary,
                  ),
                  selectedIcon: Icon(
                    Icons.event_note_rounded,
                    color: AppColors.indigoPrimary,
                  ),
                  label: 'EventHub',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final logo = Container(
      width: 34,
      height: 34,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Image.asset(
        AppAssets.logoMark,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Icon(
          Icons.hub_rounded,
          size: 22,
          color: AppColors.indigoPrimary,
        ),
      ),
    );

    if (compact) return logo;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        const SizedBox(width: 10),
        const Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AIx Connect',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16.5,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.3,
                  height: 1.1,
                ),
              ),
              Text(
                'by OptiMatrix',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                  color: AppColors.matrixCrimson,
                  letterSpacing: 0.2,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _UserAvatarBadge extends StatelessWidget {
  const _UserAvatarBadge({
    required this.avatarUrl,
    required this.initials,
    this.size = 36,
  });

  final String avatarUrl;
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: initials.isNotEmpty
          ? Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w700,
              ),
            )
          : Icon(
              Icons.person_rounded,
              size: size * 0.56,
              color: Colors.white,
            ),
    );

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppColors.brandSpectrumGradient,
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.18),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Container(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: AppColors.primaryGradient,
        ),
        child: ClipOval(
          child: avatarUrl.isNotEmpty
              ? Image.network(
                  avatarUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => fallback,
                )
              : fallback,
        ),
      ),
    );
  }
}
