import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../../../connections/presentation/screens/connections_page.dart';
import '../../../contacts/presentation/screens/contacts_page.dart';
import '../../../dashboard/presentation/screens/home_dashboard_page.dart';
import '../../../easyadserver/presentation/widgets/easyadserver_sync_helper.dart';
import '../../../event_hub/presentation/screens/event_hub_page.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../map/presentation/screens/map_page.dart';
import '../../../profile/presentation/screens/profile_page.dart';
import '../../../scan_card/presentation/screens/scan_card_page.dart';
import '../widgets/aix_bottom_nav_bar.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  late int _currentIndex;
  final List<int> _tabHistory = [];
  DateTime? _lastBackPressedAt;
  int _scanLaunchToken = 0;
  String? _mapAreaFilter;
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _initDeepLinks();
    _initNotifications();
  }

  void _initNotifications() {
    LocalNotificationService.instance.onNotificationTap = (payload) {
      if (!mounted) return;
      switch (payload) {
        case 'new_message':
        case 'connection_request':
        case 'connection_accepted':
        case 'connection_rejected':
          _navigateToTab(4);
        case 'new_event':
        case 'meeting_invite':
        case 'meeting_rsvp':
        case 'meeting_updated':
        case 'meeting_cancelled':
          _navigateToTab(5);
        case 'leadfinder_update':
        case 'easyadserver_update':
          _navigateToTab(1);
        default:
          break;
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        LocalNotificationService.instance.requestPermissionIfNeeded();
        readLeadFinderProviderSafely(context)?.loadStatus(force: true);
        readEasyAdServerProviderSafely(context)?.loadStatus(force: true);
      }
    });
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
    LocalNotificationService.instance.onNotificationTap = null;
    super.dispose();
  }

  void _navigateToTab(int index) {
    if (index < 0 || index > 5) return;
    setState(() {
      if (index != _currentIndex) {
        if (_tabHistory.isEmpty || _tabHistory.last != _currentIndex) {
          _tabHistory.add(_currentIndex);
          if (_tabHistory.length > 20) {
            _tabHistory.removeAt(0);
          }
        }
      }
      if (index == 2) {
        _scanLaunchToken++;
      }
      _currentIndex = index;
    });
  }

  void _handleSystemBack() {
    if (_tabHistory.isNotEmpty) {
      final prev = _tabHistory.removeLast();
      setState(() {
        _currentIndex = prev;
      });
      return;
    }
    if (_currentIndex != 0) {
      setState(() {
        _currentIndex = 0;
      });
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
      _lastBackPressedAt = now;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Press back again to exit'),
            duration: Duration(seconds: 2),
          ),
        );
      return;
    }

    SystemNavigator.pop();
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
      ScanCardPage(
        isActive: _currentIndex == 2,
        scanLaunchToken: _scanLaunchToken,
        onOpenMapTab: () => _navigateToTab(1),
      ),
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: LayoutBuilder(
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
          extendBody: true,
          extendBodyBehindAppBar: true,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(62),
            child: _FloatingHeaderBar(
              brand: const _BrandLockup(compact: false),
              isEventHubActive: _currentIndex == 5,
              onEventHubTap: () => _navigateToTab(5),
              profileTooltip: displayName,
              onProfileTap: _openProfile,
              avatar: _UserAvatarBadge(
                avatarUrl: avatarUrl,
                initials: initials,
                size: 38,
              ),
            ),
          ),
          body: BrandBackground(
            child: SafeArea(
              top: true,
              child: IndexedStack(
                index: _currentIndex,
                children: pages,
              ),
            ),
          ),
          bottomNavigationBar: AixBottomNavBar(
            currentIndex: _currentIndex,
            centerIndex: 2,
            onDestinationSelected: _navigateToTab,
            destinations: [
              const AixNavDestination(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: 'Home',
              ),
              const AixNavDestination(
                icon: Icons.map_outlined,
                selectedIcon: Icons.map_rounded,
                label: 'Map',
              ),
              const AixNavDestination(
                icon: Icons.document_scanner_outlined,
                selectedIcon: Icons.document_scanner_rounded,
                label: 'Scan Card',
              ),
              const AixNavDestination(
                icon: Icons.contacts_outlined,
                selectedIcon: Icons.contacts_rounded,
                label: 'Contacts',
              ),
              AixNavDestination(
                icon: Icons.people_outline_rounded,
                selectedIcon: Icons.people_rounded,
                label: 'Connections',
                badgeCount: connectionsAlertCount,
              ),
            ],
          ),
        );
      },
      ),
    );
  }
}

class _FloatingHeaderBar extends StatelessWidget {
  const _FloatingHeaderBar({
    required this.brand,
    required this.isEventHubActive,
    required this.onEventHubTap,
    required this.profileTooltip,
    required this.onProfileTap,
    required this.avatar,
  });

  final Widget brand;
  final bool isEventHubActive;
  final VoidCallback onEventHubTap;
  final String profileTooltip;
  final VoidCallback onProfileTap;
  final Widget avatar;

  static const double _barHeight = 62;

  @override
  Widget build(BuildContext context) {
    final topSafeArea = MediaQuery.viewPaddingOf(context).top;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.only(top: topSafeArea),
        child: SizedBox(
          height: _barHeight,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Expanded(child: brand),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'EventHub',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: onEventHubTap,
                          customBorder: const CircleBorder(),
                          splashColor:
                              AppColors.indigoPrimary.withValues(alpha: 0.10),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isEventHubActive
                                  ? AppColors.indigoPrimary
                                      .withValues(alpha: 0.12)
                                  : AppColors.surfaceSubtle,
                              border: Border.all(
                                color: isEventHubActive
                                    ? AppColors.indigoPrimary
                                        .withValues(alpha: 0.35)
                                    : AppColors.borderLight,
                              ),
                            ),
                            child: Icon(
                              isEventHubActive
                                  ? Icons.event_note_rounded
                                  : Icons.event_note_outlined,
                              size: 20,
                              color: isEventHubActive
                                  ? AppColors.indigoPrimary
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: profileTooltip,
                      child: InkWell(
                        onTap: onProfileTap,
                        customBorder: const CircleBorder(),
                        child: avatar,
                      ),
                    ),
                  ],
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: BrandSpectrumBar(height: 2.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final logo = Container(
      width: 38,
      height: 38,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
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
