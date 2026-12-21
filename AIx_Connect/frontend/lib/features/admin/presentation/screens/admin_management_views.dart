import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/admin_models.dart';
import '../providers/admin_provider.dart';

class AdminUsersView extends StatefulWidget {
  const AdminUsersView({super.key});

  @override
  State<AdminUsersView> createState() => _AdminUsersViewState();
}

class _AdminUsersViewState extends State<AdminUsersView> {
  final _searchCtrl = TextEditingController();
  String _userType = 'all';
  bool? _isActiveFilter;
  bool _leadfinderOnly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _load() {
    if (!mounted) return;
    context.read<AdminProvider>().loadUsers(
          query: _searchCtrl.text,
          userType: _userType,
          isActive: _isActiveFilter,
        );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final visibleUsers = _leadfinderOnly
        ? provider.users.where((u) => u.hasLeadfinderAccess).toList()
        : provider.users;
    return RefreshIndicator(
      onRefresh: () async => _load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _searchCtrl,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'Search users by name, email, company...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: _load,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final e in const [
                  ('all', 'All Types'),
                  ('business_owner', 'Business Owners'),
                  ('explorer', 'Explorers'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.$2),
                      selected: _userType == e.$1,
                      onSelected: (_) {
                        setState(() => _userType = e.$1);
                        _load();
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: const Text('Blocked Only'),
                    selected: _isActiveFilter == false,
                    onSelected: (v) {
                      setState(() => _isActiveFilter = v ? false : null);
                      _load();
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: const Text('LeadFinder Access'),
                    selected: _leadfinderOnly,
                    onSelected: (v) => setState(() => _leadfinderOnly = v),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _leadfinderOnly
                ? '${visibleUsers.length} user${visibleUsers.length == 1 ? '' : 's'} with LeadFinder API access'
                : '${provider.usersTotal} user${provider.usersTotal == 1 ? '' : 's'}',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (provider.isLoading && provider.users.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visibleUsers.isEmpty)
            const _AdminEmptyCard(message: 'No users match this filter.')
          else
            ...visibleUsers.map(
              (u) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: (u.role == 'admin'
                                      ? AppColors.indigoPrimary
                                      : u.isActive
                                          ? AppColors.ceruleanAccent
                                          : AppColors.error)
                                  .withValues(alpha: 0.14),
                              child: Text(
                                u.fullName.isNotEmpty
                                    ? u.fullName[0].toUpperCase()
                                    : 'U',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.indigoPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u.fullName,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    u.email,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _StatusBadge(
                              label: u.role == 'admin'
                                  ? 'ADMIN'
                                  : u.isActive
                                      ? 'Active'
                                      : 'Blocked',
                              color: u.role == 'admin'
                                  ? AppColors.indigoPrimary
                                  : u.isActive
                                      ? AppColors.success
                                      : AppColors.error,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (u.userType != null)
                              _TinyChip(
                                label: u.userType == 'business_owner'
                                    ? 'Business Owner'
                                    : 'Explorer',
                              ),
                            if (u.businessName.isNotEmpty)
                              _TinyChip(label: u.businessName),
                            _TinyChip(label: '${u.contactsCount} contacts'),
                            _TinyChip(label: '${u.connectionsCount} connections'),
                            _TinyChip(label: '${u.mediaCount} media'),
                            if (u.leadfinderLeadsCount > 0)
                              _TinyChip(
                                label: '${u.leadfinderLeadsCount} LeadFinder leads',
                              ),
                            if (u.role != 'admin')
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: (u.hasLeadfinderAccess
                                          ? AppColors.success
                                          : AppColors.textSecondary)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      u.hasLeadfinderAccess
                                          ? Icons.travel_explore_rounded
                                          : Icons.link_off_rounded,
                                      size: 13,
                                      color: u.hasLeadfinderAccess
                                          ? AppColors.success
                                          : AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      u.hasLeadfinderAccess
                                          ? 'LeadFinder API Access'
                                          : 'No LeadFinder Access',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: u.hasLeadfinderAccess
                                            ? AppColors.success
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (u.role != 'admin') ...[
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final targetAccess = !u.hasLeadfinderAccess;
                                  final ok = await provider
                                      .toggleUserLeadfinderAccess(
                                    u.id,
                                    hasAccess: targetAccess,
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? (targetAccess
                                                ? 'LeadFinder API access granted to ${u.fullName}.'
                                                : 'LeadFinder API access revoked for ${u.fullName}.')
                                            : (provider.errorMessage ??
                                                'Could not update LeadFinder access.'),
                                      ),
                                      backgroundColor:
                                          ok ? AppColors.success : AppColors.error,
                                    ),
                                  );
                                },
                                icon: Icon(
                                  u.hasLeadfinderAccess
                                      ? Icons.key_off_rounded
                                      : Icons.vpn_key_outlined,
                                  size: 16,
                                  color: u.hasLeadfinderAccess
                                      ? AppColors.warning
                                      : AppColors.indigoPrimary,
                                ),
                                label: Text(
                                  u.hasLeadfinderAccess
                                      ? 'Revoke LeadFinder'
                                      : 'Grant LeadFinder',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final ok = await provider.toggleUserStatus(
                                    u.id,
                                    isActive: !u.isActive,
                                  );
                                  if (ok && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          !u.isActive
                                              ? '${u.fullName} activated.'
                                              : '${u.fullName} blocked.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                                icon: Icon(
                                  u.isActive
                                      ? Icons.block_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 16,
                                  color: u.isActive
                                      ? AppColors.error
                                      : AppColors.success,
                                ),
                                label: Text(u.isActive ? 'Block' : 'Unblock'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AdminLogsView extends StatefulWidget {
  const AdminLogsView({super.key});

  @override
  State<AdminLogsView> createState() => _AdminLogsViewState();
}

class _AdminLogsViewState extends State<AdminLogsView> {
  final _searchCtrl = TextEditingController();
  String _selectedModule = 'all';
  String _selectedStatus = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _load() {
    if (!mounted) return;
    context.read<AdminProvider>().loadLogs(
          query: _searchCtrl.text,
          module: _selectedModule,
          status: _selectedStatus,
        );
  }

  Future<void> _exportCsv() async {
    final provider = context.read<AdminProvider>();
    final bytes = await provider.exportLogsCsv(
      query: _searchCtrl.text,
      module: _selectedModule,
      status: _selectedStatus,
    );
    if (!mounted) return;
    if (bytes != null) {
      final preview = utf8.decode(bytes, allowMalformed: true);
      final lines = preview.trim().split('\n').length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported $lines CSV row(s) of user logs.'),
          backgroundColor: AppColors.success,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage ?? 'Export failed.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final logs = provider.logsResult.items;
    return RefreshIndicator(
      onRefresh: () async => _load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Search user, email, action, detail...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: _load,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _exportCsv,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('CSV'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final mod in ['all', 'auth', 'admin'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(mod == 'all' ? 'All Modules' : mod.toUpperCase()),
                      selected: _selectedModule == mod,
                      onSelected: (_) {
                        setState(() => _selectedModule = mod);
                        _load();
                      },
                    ),
                  ),
                for (final st in ['all', 'success', 'failed'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(st == 'all' ? 'Any Status' : st.toUpperCase()),
                      selected: _selectedStatus == st,
                      onSelected: (_) {
                        setState(() => _selectedStatus = st);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${provider.logsResult.totalCount} log event${provider.logsResult.totalCount == 1 ? '' : 's'}',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (provider.isLoading && logs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (logs.isEmpty)
            const _AdminEmptyCard(message: 'No activity logs recorded yet.')
          else
            ...logs.map((log) => _LogTile(log: log)),
        ],
      ),
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile({required this.log});

  final AdminActivityLogItem log;

  @override
  Widget build(BuildContext context) {
    final isFailed = log.status != 'success';
    final color = isFailed ? AppColors.error : AppColors.success;
    final dt = log.createdAt.toLocal();
    final ts =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.borderLight),
        ),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(
              isFailed ? Icons.warning_amber_rounded : Icons.history_rounded,
              color: color,
              size: 19,
            ),
          ),
          title: Text(
            log.action,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (log.detail.isNotEmpty)
                Text(
                  log.detail,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              const SizedBox(height: 2),
              Text(
                '${log.userEmail.isNotEmpty ? log.userEmail : 'System'} • ${log.module.toUpperCase()} • $ts',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          trailing: _StatusBadge(label: log.status.toUpperCase(), color: color),
        ),
      ),
    );
  }
}

class AdminContactsView extends StatefulWidget {
  const AdminContactsView({super.key});

  @override
  State<AdminContactsView> createState() => _AdminContactsViewState();
}

class _AdminContactsViewState extends State<AdminContactsView> {
  final _searchCtrl = TextEditingController();
  bool? _scannedOnly;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _load() {
    if (!mounted) return;
    context.read<AdminProvider>().loadContacts(
          query: _searchCtrl.text,
          isScannedCard: _scannedOnly,
        );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final res = provider.contactsResult;
    return RefreshIndicator(
      onRefresh: () async => _load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _TinyChip(label: 'Scanned: ${res.scannedCount}'),
              _TinyChip(label: 'Manual: ${res.manualCount}'),
              _TinyChip(label: 'Geocoded: ${res.geocodedCount}'),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'Search contacts, company, area, plot...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: _load,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _scannedOnly == null,
                onSelected: (_) {
                  setState(() => _scannedOnly = null);
                  _load();
                },
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Scanned'),
                selected: _scannedOnly == true,
                onSelected: (_) {
                  setState(() => _scannedOnly = true);
                  _load();
                },
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Manual'),
                selected: _scannedOnly == false,
                onSelected: (_) {
                  setState(() => _scannedOnly = false);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (provider.isLoading && res.items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (res.items.isEmpty)
            const _AdminEmptyCard(message: 'No contacts found.')
          else
            ...res.items.map(
              (c) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: (c.hasCoordinates
                              ? AppColors.success
                              : AppColors.warning)
                          .withValues(alpha: 0.14),
                      child: Icon(
                        c.hasCoordinates
                            ? Icons.location_on_outlined
                            : Icons.location_off_outlined,
                        color: c.hasCoordinates
                            ? AppColors.success
                            : AppColors.warning,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      c.fullName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      [
                        if (c.company.isNotEmpty) c.company,
                        c.isScannedCard ? 'Scanned' : 'Manual',
                        if (c.ownerEmail.isNotEmpty) 'by ${c.ownerEmail}',
                      ].join(' • '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete contact',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                      ),
                      onPressed: () async {
                        await provider.deleteContact(c.id);
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AdminEmptyCard extends StatelessWidget {
  const _AdminEmptyCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textSecondary),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _TinyChip extends StatelessWidget {
  const _TinyChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11.5,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
