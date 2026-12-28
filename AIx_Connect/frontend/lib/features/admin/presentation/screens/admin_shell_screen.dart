import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../providers/admin_provider.dart';
import 'admin_easyadserver_view.dart';
import 'admin_leadfinder_view.dart';
import 'admin_management_views.dart';
import 'admin_platform_views.dart';

enum AdminSection {
  dashboard('Dashboard', Icons.dashboard_outlined),
  users('Users', Icons.people_outline_rounded),
  logs("User's Logs", Icons.history_rounded),
  contacts('Contacts & Cards', Icons.contacts_outlined),
  leadFinderAccess("LeadFinderAgent's Leads Access", Icons.travel_explore_rounded),
  easyAdServerAccess('EasyAdServer Leads Access', Icons.campaign_rounded),
  categories('Business Categories', Icons.category_outlined),
  connections('Connections Monitor', Icons.hub_outlined),
  media('Media Manager', Icons.folder_shared_outlined),
  broadcast('Broadcast Alerts', Icons.campaign_outlined),
  messages('Messages Stats', Icons.chat_bubble_outline_rounded),
  system('System & Settings', Icons.settings_outlined);

  const AdminSection(this.title, this.icon);
  final String title;
  final IconData icon;
}

class AdminShellScreen extends StatefulWidget {
  const AdminShellScreen({super.key});

  @override
  State<AdminShellScreen> createState() => _AdminShellScreenState();
}

class _AdminShellScreenState extends State<AdminShellScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  AdminSection _section = AdminSection.dashboard;
  final List<AdminSection> _sectionHistory = [];
  DateTime? _lastBackPressedAt;

  void _navigateToSection(AdminSection next) {
    if (next == _section) return;
    setState(() {
      if (_sectionHistory.isEmpty || _sectionHistory.last != _section) {
        _sectionHistory.add(_section);
        if (_sectionHistory.length > 20) {
          _sectionHistory.removeAt(0);
        }
      }
      _section = next;
    });
  }

  void _handleSystemBack() {
    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
      return;
    }
    if (_sectionHistory.isNotEmpty) {
      final prev = _sectionHistory.removeLast();
      setState(() => _section = prev);
      return;
    }
    if (_section != AdminSection.dashboard) {
      setState(() => _section = AdminSection.dashboard);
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

  Future<void> _logout() async {
    resetUserSessionProviders(context);
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Widget _buildBody() {
    switch (_section) {
      case AdminSection.dashboard:
        return _AdminDashboardView(
          onNavigate: _navigateToSection,
        );
      case AdminSection.users:
        return const AdminUsersView();
      case AdminSection.logs:
        return const AdminLogsView();
      case AdminSection.contacts:
        return const AdminContactsView();
      case AdminSection.leadFinderAccess:
        return const AdminLeadFinderAccessView();
      case AdminSection.easyAdServerAccess:
        return const AdminEasyAdServerAccessView();
      case AdminSection.categories:
        return const AdminCategoriesView();
      case AdminSection.connections:
        return const AdminConnectionsView();
      case AdminSection.media:
        return const AdminMediaView();
      case AdminSection.broadcast:
        return const AdminBroadcastView();
      case AdminSection.messages:
        return const AdminMessagesStatsView();
      case AdminSection.system:
        return const _AdminSystemHealthView();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: Scaffold(
      key: _scaffoldKey,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(62),
        child: _AdminFloatingHeader(
          title: _section.title,
          onMenuTap: () => _scaffoldKey.currentState?.openDrawer(),
          onLogoutTap: _logout,
        ),
      ),
      drawer: Drawer(
        backgroundColor: AppColors.surfaceWhite,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(26)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: AppColors.heroGradient,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const BrandSpectrumBar(height: 3),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Image.asset(AppAssets.logoMark),
                              ),
                              const SizedBox(width: 12),
                              const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'AIx Admin',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  Text(
                                    'Control Console',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              user?.email ?? 'Admin Console',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  children: AdminSection.values.map((s) {
                    final selected = _section == s;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        selected: selected,
                        selectedTileColor:
                            AppColors.indigoPrimary.withValues(alpha: 0.10),
                        leading: Icon(
                          s.icon,
                          size: 20,
                          color: selected
                              ? AppColors.indigoPrimary
                              : AppColors.textSecondary,
                        ),
                        title: Text(
                          s.title,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected
                                ? AppColors.indigoPrimary
                                : AppColors.textPrimary,
                          ),
                        ),
                        onTap: () {
                          _navigateToSection(s);
                          Navigator.of(context).pop();
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const Divider(height: 1, color: AppColors.borderLight),
              Padding(
                padding: const EdgeInsets.all(10),
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tileColor: AppColors.error.withValues(alpha: 0.06),
                  leading: const Icon(
                    Icons.logout_rounded,
                    size: 20,
                    color: AppColors.error,
                  ),
                  title: const Text(
                    'Sign Out',
                    style: TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: _logout,
                ),
              ),
            ],
          ),
        ),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: true,
          child: Theme(
            data: Theme.of(context).copyWith(
              inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: AppColors.surfaceWhite,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(
                    color: AppColors.borderLight.withValues(alpha: 0.85),
                    width: 0.8,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(
                    color: AppColors.borderLight.withValues(alpha: 0.85),
                    width: 0.8,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(
                    color: AppColors.indigoPrimary,
                    width: 1.4,
                  ),
                ),
              ),
              chipTheme: Theme.of(context).chipTheme.copyWith(
                    shape: const StadiumBorder(),
                    showCheckmark: false,
                    backgroundColor: AppColors.surfaceWhite,
                    selectedColor:
                        AppColors.indigoPrimary.withValues(alpha: 0.12),
                    side: BorderSide(
                      color: AppColors.borderLight.withValues(alpha: 0.85),
                      width: 0.8,
                    ),
                    labelStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.indigoPrimary,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.indigoPrimary,
                  shape: const StadiumBorder(),
                  side: BorderSide(
                    color: AppColors.indigoPrimary.withValues(alpha: 0.28),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            child: _buildBody(),
          ),
        ),
      ),
    ),
    );
  }
}

class _AdminFloatingHeader extends StatelessWidget {
  const _AdminFloatingHeader({
    required this.title,
    required this.onMenuTap,
    required this.onLogoutTap,
  });

  final String title;
  final VoidCallback onMenuTap;
  final VoidCallback onLogoutTap;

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
                    Material(
                      color: AppColors.surfaceSubtle,
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: onMenuTap,
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 38,
                          height: 38,
                          child: Icon(
                            Icons.menu_rounded,
                            size: 21,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.25,
                              height: 1.15,
                            ),
                          ),
                          const Text(
                            'AIx Admin Console',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.indigoPrimary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Sign Out',
                      child: Material(
                        color: AppColors.error.withValues(alpha: 0.09),
                        shape: const CircleBorder(),
                        child: InkWell(
                          onTap: onLogoutTap,
                          customBorder: const CircleBorder(),
                          child: const SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(
                              Icons.logout_rounded,
                              size: 19,
                              color: AppColors.error,
                            ),
                          ),
                        ),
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

class _AdminDashboardView extends StatefulWidget {
  const _AdminDashboardView({required this.onNavigate});
  final ValueChanged<AdminSection> onNavigate;

  @override
  State<_AdminDashboardView> createState() => _AdminDashboardViewState();
}

class _AdminDashboardViewState extends State<_AdminDashboardView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvider>().loadDashboard();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final d = provider.dashboard;
    if (provider.isLoading && d == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final kpis = [
      _KpiCard(
        label: 'Total Users',
        value: '${d?.totalUsers ?? 0}',
        sub: '${d?.businessOwnersCount ?? 0} Biz • ${d?.explorersCount ?? 0} Exp',
        icon: Icons.people_outline_rounded,
        color: AppColors.indigoPrimary,
        onTap: () => widget.onNavigate(AdminSection.users),
      ),
      _KpiCard(
        label: 'Activity Logs',
        value: '${d?.totalLogs ?? 0}',
        sub: '${d?.newUsers7d ?? 0} signups (7d)',
        icon: Icons.history_rounded,
        color: AppColors.ceruleanAccent,
        onTap: () => widget.onNavigate(AdminSection.logs),
      ),
      _KpiCard(
        label: 'Contacts & Scans',
        value: '${d?.totalContacts ?? 0}',
        sub: '${d?.scannedCardsCount ?? 0} scanned • ${d?.geocodedContactsCount ?? 0} GPS',
        icon: Icons.contacts_outlined,
        color: AppColors.ceruleanAccent,
        onTap: () => widget.onNavigate(AdminSection.contacts),
      ),
      _KpiCard(
        label: 'Connections',
        value: '${d?.totalConnections ?? 0}',
        sub: '${d?.pendingRequestsCount ?? 0} pending',
        icon: Icons.hub_outlined,
        color: AppColors.success,
        onTap: () => widget.onNavigate(AdminSection.connections),
      ),
      _KpiCard(
        label: 'Messages',
        value: '${d?.totalMessages ?? 0}',
        sub: '${d?.totalConversations ?? 0} chats',
        icon: Icons.chat_bubble_outline_rounded,
        color: AppColors.indigoPrimary,
        onTap: () => widget.onNavigate(AdminSection.messages),
      ),
      _KpiCard(
        label: 'Media Storage',
        value: d?.formattedMediaSize ?? '0 B',
        sub: '${d?.totalMediaFiles ?? 0} files in GridFS',
        icon: Icons.folder_shared_outlined,
        color: AppColors.warning,
        onTap: () => widget.onNavigate(AdminSection.media),
      ),
      _KpiCard(
        label: 'LeadFinderAgent',
        value: 'Access',
        sub: 'API Key & Sync',
        icon: Icons.travel_explore_rounded,
        color: AppColors.magentaRose,
        onTap: () => widget.onNavigate(AdminSection.leadFinderAccess),
      ),
      _KpiCard(
        label: 'EasyAdServer',
        value: 'Access',
        sub: 'API Token & Sync',
        icon: Icons.campaign_rounded,
        color: AppColors.ceruleanAccent,
        onTap: () => widget.onNavigate(AdminSection.easyAdServerAccess),
      ),
    ];

    return RefreshIndicator(
      onRefresh: () => provider.loadDashboard(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth >= 600 ? 24.0 : 14.0;
          final crossAxisCount = constraints.maxWidth >= 1020
              ? 4
              : constraints.maxWidth >= 680
                  ? 3
                  : 2;

          return ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              10,
              horizontalPadding,
              24,
            ),
            children: [
              // Hero overview banner matching user Dashboard
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.indigoPrimary.withValues(alpha: 0.20),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: -36,
                      right: -28,
                      child: IgnorePointer(
                        child: Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const BrandSpectrumBar(height: 3),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.white.withValues(alpha: 0.20),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.45),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.admin_panel_settings_rounded,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Platform Overview',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 19.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.3,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'Real-time metrics across AIx Connect',
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Material(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    shape: const CircleBorder(),
                                    child: InkWell(
                                      onTap: provider.isLoading
                                          ? null
                                          : () => provider.loadDashboard(),
                                      customBorder: const CircleBorder(),
                                      child: const SizedBox(
                                        width: 38,
                                        height: 38,
                                        child: Icon(
                                          Icons.refresh_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Expanded(
                                    child: _HeroStatPill(
                                      label: 'Users',
                                      value: '${d?.totalUsers ?? 0}',
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _HeroStatPill(
                                      label: 'New (7d)',
                                      value: '${d?.newUsers7d ?? 0}',
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _HeroStatPill(
                                      label: 'Pending',
                                      value: '${d?.pendingRequestsCount ?? 0}',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Responsive KPI grid
              for (int i = 0; i < kpis.length; i += crossAxisCount) ...[
                if (i > 0) const SizedBox(height: 10),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int j = 0; j < crossAxisCount; j++) ...[
                        if (j > 0) const SizedBox(width: 10),
                        Expanded(
                          child: i + j < kpis.length
                              ? kpis[i + j]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              // Recent Signups card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surfaceWhite,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.borderLight.withValues(alpha: 0.75),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.indigoPrimary.withValues(alpha: 0.07),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.025),
                      blurRadius: 5,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.indigoPrimary
                                  .withValues(alpha: 0.11),
                              border: Border.all(
                                color: AppColors.indigoPrimary
                                    .withValues(alpha: 0.18),
                                width: 0.8,
                              ),
                            ),
                            child: const Icon(
                              Icons.person_add_alt_1_rounded,
                              size: 18,
                              color: AppColors.indigoPrimary,
                            ),
                          ),
                          const SizedBox(width: 11),
                          const Expanded(
                            child: Text(
                              'Recent Signups',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.25,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                widget.onNavigate(AdminSection.users),
                            child: const Text('View All'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (d == null || d.recentUsers.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            vertical: 18,
                            horizontal: 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle
                                .withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Text(
                            'No users registered yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        )
                      else
                        ...d.recentUsers.map(
                          (u) => ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            leading: CircleAvatar(
                              backgroundColor: AppColors.indigoPrimary
                                  .withValues(alpha: 0.12),
                              child: Text(
                                u.fullName.isNotEmpty
                                    ? u.fullName[0].toUpperCase()
                                    : 'U',
                                style: const TextStyle(
                                  color: AppColors.indigoPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            title: Text(
                              u.fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              u.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.ceruleanAccent
                                    .withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                u.role.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ceruleanAccent,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HeroStatPill extends StatelessWidget {
  const _HeroStatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.24),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String value;
  final String sub;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.borderLight.withValues(alpha: 0.75),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          splashColor: color.withValues(alpha: 0.09),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.12),
                        border: Border.all(
                          color: color.withValues(alpha: 0.18),
                          width: 0.8,
                        ),
                      ),
                      child: Icon(icon, size: 18, color: color),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: AppColors.textMuted.withValues(alpha: 0.7),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: color,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminSystemHealthView extends StatefulWidget {
  const _AdminSystemHealthView();

  @override
  State<_AdminSystemHealthView> createState() => _AdminSystemHealthViewState();
}

class _AdminSystemHealthViewState extends State<_AdminSystemHealthView> {
  final _currPwCtrl = TextEditingController();
  final _newPwCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvider>().loadSystemHealth();
    });
  }

  @override
  void dispose() {
    _currPwCtrl.dispose();
    _newPwCtrl.dispose();
    super.dispose();
  }

  Future<void> _updatePassword() async {
    setState(() => _saving = true);
    final ok = await context.read<AdminProvider>().changePassword(
          currentPassword: _currPwCtrl.text,
          newPassword: _newPwCtrl.text,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      _currPwCtrl.clear();
      _newPwCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin password updated.'),
          backgroundColor: AppColors.success,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<AdminProvider>().errorMessage ?? 'Update failed.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = context.watch<AdminProvider>().systemHealth;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surfaceWhite,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppColors.borderLight.withValues(alpha: 0.75),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.indigoPrimary.withValues(alpha: 0.07),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.success.withValues(alpha: 0.12),
                    ),
                    child: const Icon(
                      Icons.monitor_heart_outlined,
                      size: 20,
                      color: AppColors.success,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Database: ${h?.databaseStatus ?? 'checking...'}',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'Environment: ${h?.environment ?? '-'} • v${h?.appVersion ?? '-'}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (h != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: h.services.entries
                      .map(
                        (e) => Chip(
                          avatar: Icon(
                            e.value
                                ? Icons.check_circle_rounded
                                : Icons.cancel_outlined,
                            size: 16,
                            color:
                                e.value ? AppColors.success : AppColors.error,
                          ),
                          label: Text(
                            e.key == 'gemini_configured'
                                ? 'ai_configured'
                                : e.key,
                          ),
                        ),
                      )
                      .toList(),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surfaceWhite,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppColors.borderLight.withValues(alpha: 0.75),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.indigoPrimary.withValues(alpha: 0.07),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.indigoPrimary.withValues(alpha: 0.11),
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: AppColors.indigoPrimary,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Text(
                    'Change Admin Password',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _currPwCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current Password',
                  prefixIcon: Icon(Icons.key_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _newPwCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'New Password (min 8 chars)',
                  prefixIcon: Icon(Icons.lock_reset_rounded),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _updatePassword,
                child: Text(_saving ? 'Saving...' : 'Update Password'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
