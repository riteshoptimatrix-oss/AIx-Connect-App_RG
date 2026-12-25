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

  Future<void> _showUserFormDialog({AdminUserListItem? existing}) async {
    final provider = context.read<AdminProvider>();
    final isEdit = existing != null;

    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final usernameCtrl = TextEditingController(text: existing?.username ?? '');
    final passwordCtrl = TextEditingController();
    final headlineCtrl = TextEditingController(text: existing?.headline ?? '');
    final companyCtrl = TextEditingController(text: existing?.company ?? '');
    final businessCtrl =
        TextEditingController(text: existing?.businessName ?? '');

    String role = existing?.role == 'admin' ? 'admin' : 'user';
    String userType = existing?.userType == 'business_owner'
        ? 'business_owner'
        : 'explorer';
    bool isActive = existing?.isActive ?? true;
    bool obscurePw = true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Edit User' : 'Create New User'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name *',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email Address *',
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: usernameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passwordCtrl,
                  obscureText: obscurePw,
                  decoration: InputDecoration(
                    labelText: isEdit
                        ? 'New Password (optional)'
                        : 'Password (min 8 chars) *',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscurePw
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setDialogState(() => obscurePw = !obscurePw),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: headlineCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Headline / Role Title',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: companyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Company',
                    prefixIcon: Icon(Icons.business_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: businessCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Business Name',
                    prefixIcon: Icon(Icons.storefront_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: userType,
                  decoration: const InputDecoration(
                    labelText: 'User Type',
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'explorer',
                      child: Text('Explorer'),
                    ),
                    DropdownMenuItem(
                      value: 'business_owner',
                      child: Text('Business Owner'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => userType = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(
                    labelText: 'Account Role',
                    prefixIcon: Icon(Icons.admin_panel_settings_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'user', child: Text('User')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => role = v);
                  },
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Account Active'),
                  value: isActive,
                  onChanged: (v) => setDialogState(() => isActive = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(isEdit ? 'Save Changes' : 'Create User'),
            ),
          ],
        ),
      ),
    );

    final fullName = nameCtrl.text.trim();
    final email = emailCtrl.text.trim();
    final username = usernameCtrl.text.trim();
    final password = passwordCtrl.text;
    final headline = headlineCtrl.text.trim();
    final company = companyCtrl.text.trim();
    final businessName = businessCtrl.text.trim();

    nameCtrl.dispose();
    emailCtrl.dispose();
    usernameCtrl.dispose();
    passwordCtrl.dispose();
    headlineCtrl.dispose();
    companyCtrl.dispose();
    businessCtrl.dispose();

    if (saved != true || !mounted) return;

    if (fullName.length < 2 || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid full name and email.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (!isEdit && password.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 8 characters.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (isEdit) {
      final updated = await provider.updateUser(
        existing.id,
        fullName: fullName,
        email: email,
        username: username,
        headline: headline,
        company: company,
        businessName: businessName,
        role: role,
        userType: userType,
        isActive: isActive,
        password: password.trim().isNotEmpty ? password.trim() : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated != null
                ? 'Updated ${updated.fullName}.'
                : (provider.errorMessage ?? 'Could not update user.'),
          ),
          backgroundColor:
              updated != null ? AppColors.success : AppColors.error,
        ),
      );
    } else {
      final created = await provider.createUser(
        fullName: fullName,
        email: email,
        password: password.trim(),
        username: username,
        headline: headline,
        company: company,
        businessName: businessName,
        role: role,
        userType: userType,
        isActive: isActive,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            created != null
                ? 'Created ${created.fullName}.'
                : (provider.errorMessage ?? 'Could not create user.'),
          ),
          backgroundColor:
              created != null ? AppColors.success : AppColors.error,
        ),
      );
    }
  }

  Future<void> _confirmDeleteUser(AdminUserListItem u) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete User?'),
        content: Text(
          'Permanently delete ${u.fullName} (${u.email})? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final provider = context.read<AdminProvider>();
    final ok = await provider.deleteUser(u.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Deleted ${u.fullName}.'
              : (provider.errorMessage ?? 'Could not delete user.'),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final visibleUsers = provider.users;
    return RefreshIndicator(
      onRefresh: () async => _load(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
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
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${provider.usersTotal} user${provider.usersTotal == 1 ? '' : 's'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _showUserFormDialog(),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                label: const Text('Add User'),
              ),
            ],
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
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(
                      color: AppColors.borderLight.withValues(alpha: 0.75),
                      width: 0.8,
                    ),
                  ),
                  elevation: 1.5,
                  shadowColor: AppColors.indigoPrimary.withValues(alpha: 0.14),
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
                          ],
                        ),
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _showUserFormDialog(existing: u),
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: AppColors.indigoPrimary,
                                ),
                                label: const Text('Edit'),
                              ),
                              if (u.role != 'admin') ...[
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
                              OutlinedButton.icon(
                                onPressed: () => _confirmDeleteUser(u),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: AppColors.error,
                                ),
                                label: const Text(
                                  'Delete',
                                  style: TextStyle(color: AppColors.error),
                                ),
                              ),
                              ],
                            ],
                          ),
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
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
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
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: AppColors.borderLight.withValues(alpha: 0.75),
            width: 0.8,
          ),
        ),
        elevation: 1,
        shadowColor: AppColors.indigoPrimary.withValues(alpha: 0.12),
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
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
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
