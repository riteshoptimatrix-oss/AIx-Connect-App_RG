import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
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
  AdminSection _section = AdminSection.dashboard;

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
          onNavigate: (s) => setState(() => _section = s),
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
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _section.title,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(Icons.logout_rounded, color: AppColors.error),
            onPressed: _logout,
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: AppColors.surfaceWhite,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  gradient: AppColors.primaryGradient,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Image.asset(AppAssets.logoMark),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'AIx Admin',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      user?.email ?? 'Admin Console',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: AdminSection.values.map((s) {
                    final selected = _section == s;
                    return ListTile(
                      selected: selected,
                      selectedTileColor:
                          AppColors.indigoPrimary.withValues(alpha: 0.08),
                      leading: Icon(
                        s.icon,
                        color: selected
                            ? AppColors.indigoPrimary
                            : AppColors.textSecondary,
                      ),
                      title: Text(
                        s.title,
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? AppColors.indigoPrimary
                              : AppColors.textPrimary,
                        ),
                      ),
                      onTap: () {
                        setState(() => _section = s);
                        Navigator.of(context).pop();
                      },
                    );
                  }).toList(),
                ),
              ),
              const Divider(height: 1, color: AppColors.borderLight),
              ListTile(
                leading: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.error,
                ),
                title: const Text(
                  'Sign Out',
                  style: TextStyle(
                    color: AppColors.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _logout,
              ),
            ],
          ),
        ),
      ),
      body: _buildBody(),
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
    return RefreshIndicator(
      onRefresh: () => provider.loadDashboard(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _KpiCard(
                label: 'Total Users',
                value: '${d?.totalUsers ?? 0}',
                sub: '${d?.businessOwnersCount ?? 0} Biz • ${d?.explorersCount ?? 0} Exp',
                color: AppColors.indigoPrimary,
                onTap: () => widget.onNavigate(AdminSection.users),
              ),
              _KpiCard(
                label: 'Activity Logs',
                value: '${d?.totalLogs ?? 0}',
                sub: '${d?.newUsers7d ?? 0} signups (7d)',
                color: AppColors.ceruleanAccent,
                onTap: () => widget.onNavigate(AdminSection.logs),
              ),
              _KpiCard(
                label: 'Contacts & Scans',
                value: '${d?.totalContacts ?? 0}',
                sub: '${d?.scannedCardsCount ?? 0} scanned • ${d?.geocodedContactsCount ?? 0} GPS',
                color: AppColors.ceruleanAccent,
                onTap: () => widget.onNavigate(AdminSection.contacts),
              ),
              _KpiCard(
                label: 'Connections',
                value: '${d?.totalConnections ?? 0}',
                sub: '${d?.pendingRequestsCount ?? 0} pending',
                color: AppColors.success,
                onTap: () => widget.onNavigate(AdminSection.connections),
              ),
              _KpiCard(
                label: 'Messages',
                value: '${d?.totalMessages ?? 0}',
                sub: '${d?.totalConversations ?? 0} chats',
                color: AppColors.indigoPrimary,
                onTap: () => widget.onNavigate(AdminSection.messages),
              ),
              _KpiCard(
                label: 'Media Storage',
                value: d?.formattedMediaSize ?? '0 B',
                sub: '${d?.totalMediaFiles ?? 0} files in GridFS',
                color: AppColors.warning,
                onTap: () => widget.onNavigate(AdminSection.media),
              ),
              _KpiCard(
                label: 'LeadFinderAgent',
                value: 'Access',
                sub: 'API Key & Sync',
                color: AppColors.magentaRose,
                onTap: () => widget.onNavigate(AdminSection.leadFinderAccess),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Recent Signups',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (d == null || d.recentUsers.isEmpty)
            const Text(
              'No users registered yet.',
              style: TextStyle(color: AppColors.textSecondary),
            )
          else
            ...d.recentUsers.map(
              (u) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  tileColor: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  title: Text(
                    u.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('${u.email} • ${u.role.toUpperCase()}'),
                ),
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
    required this.color,
    required this.onTap,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      child: Material(
        color: AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.borderLight),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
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
      padding: const EdgeInsets.all(16),
      children: [
        Material(
          color: AppColors.surfaceWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.borderLight),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Database: ${h?.databaseStatus ?? 'checking...'}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Environment: ${h?.environment ?? '-'} • v${h?.appVersion ?? '-'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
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
                            label: Text(e.key),
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Material(
          color: AppColors.surfaceWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.borderLight),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Change Admin Password',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _currPwCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current Password',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _newPwCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New Password (min 8 chars)',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _saving ? null : _updatePassword,
                  child: Text(_saving ? 'Saving...' : 'Update Password'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
