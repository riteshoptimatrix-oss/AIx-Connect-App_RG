import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/admin_models.dart';
import '../providers/admin_provider.dart';

class AdminLeadFinderAccessView extends StatefulWidget {
  const AdminLeadFinderAccessView({super.key});

  @override
  State<AdminLeadFinderAccessView> createState() =>
      _AdminLeadFinderAccessViewState();
}

class _AdminLeadFinderAccessViewState extends State<AdminLeadFinderAccessView> {
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  bool _obscureKey = true;
  bool _isEnabled = true;
  String? _selectedUserId;
  String _searchQuery = '';
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<AdminProvider>();
      await Future.wait([
        provider.loadLeadFinderConfig(),
        provider.loadUsersForPicker(),
      ]);
      if (mounted) {
        _ensureInitialUserSelected(provider);
      }
    });
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialUserSelected(AdminProvider provider) {
    final eligible = _eligibleUsers(provider);
    if (eligible.isEmpty) return;
    if (_selectedUserId != null &&
        eligible.any((u) => u.id == _selectedUserId)) {
      return;
    }
    _onSelectUser(eligible.first.id, provider.leadFinderConfig);
  }

  List<AdminUserListItem> _eligibleUsers(AdminProvider provider) {
    return provider.pickerUsers
        .where((u) => u.role != 'admin' && u.isActive)
        .toList();
  }

  void _onSelectUser(String? userId, AdminLeadFinderConfigData? cfg) {
    setState(() {
      _selectedUserId = userId;
      _apiKeyCtrl.clear();
      if (userId != null) {
        final existing = cfg?.findUserConfig(userId);
        _isEnabled = existing?.hasApiKey == true ? existing!.isEnabled : true;
      } else {
        _isEnabled = true;
      }
    });
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'connected':
        return AppColors.success;
      case 'invalid_api_key':
        return AppColors.error;
      case 'connection_failed':
        return AppColors.warning;
      case 'disabled':
      default:
        return AppColors.textSecondary;
    }
  }

  IconData _statusIcon(String status) {
    switch (status) {
      case 'connected':
        return Icons.check_circle_rounded;
      case 'invalid_api_key':
        return Icons.key_off_rounded;
      case 'connection_failed':
        return Icons.cloud_off_rounded;
      case 'disabled':
        return Icons.pause_circle_outline_rounded;
      default:
        return Icons.info_outline_rounded;
    }
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final local = dt.toLocal();
    final y = local.year.toString();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d  $hh:$mm';
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Future<void> _saveSelectedUserKey() async {
    final provider = context.read<AdminProvider>();
    final userId = _selectedUserId;
    if (userId == null || userId.isEmpty) {
      _showSnack('Please select a user first.', isError: true);
      return;
    }
    final rawKey = _apiKeyCtrl.text.trim();
    final existing = provider.leadFinderConfig?.findUserConfig(userId);
    if (rawKey.isEmpty && (existing == null || !existing.hasApiKey)) {
      _showSnack('Please enter a LeadFinderAgent API key for this user.', isError: true);
      return;
    }

    final ok = await provider.saveUserLeadFinderKey(
      userId: userId,
      apiKey: rawKey.isNotEmpty ? rawKey : null,
      isEnabled: _isEnabled,
      validateConnection: true,
    );
    if (!mounted) return;
    if (ok) {
      _apiKeyCtrl.clear();
      await provider.loadUsersForPicker();
      if (!mounted) return;
      final updated = provider.leadFinderConfig?.findUserConfig(userId);
      final st = updated?.connectionStatus ?? '';
      final isErr = st == 'invalid_api_key' || st == 'connection_failed';
      _showSnack(
        provider.leadFinderActionMessage ?? 'User API key settings saved.',
        isError: isErr,
      );
    } else {
      _showSnack(
        provider.errorMessage ?? 'Could not save user API key settings.',
        isError: true,
      );
    }
  }

  Future<void> _validateSelectedUserKey() async {
    final provider = context.read<AdminProvider>();
    final userId = _selectedUserId;
    if (userId == null || userId.isEmpty) {
      _showSnack('Please select a user first.', isError: true);
      return;
    }
    final rawKey = _apiKeyCtrl.text.trim();
    final connected = await provider.validateUserLeadFinderKey(
      userId,
      apiKey: rawKey.isNotEmpty ? rawKey : null,
    );
    if (!mounted) return;
    final updated = provider.leadFinderConfig?.findUserConfig(userId);
    if (connected) {
      _showSnack('API key verified for ${updated?.userEmail ?? 'user'}: Connected.');
    } else {
      _showSnack(
        updated?.lastError.isNotEmpty == true
            ? updated!.lastError
            : (provider.errorMessage ?? 'Connection validation failed.'),
        isError: true,
      );
    }
  }

  Future<void> _showEditUserKeyDialog(AdminUserLeadFinderKeyItem item) async {
    final provider = context.read<AdminProvider>();
    final keyCtrl = TextEditingController();
    bool obscure = true;
    bool enabled = item.isEnabled;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Update API Key • ${item.userFullName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.userEmail,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              if (item.apiKeyMasked.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Current Key: ${item.apiKeyMasked}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: AppColors.indigoPrimary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: keyCtrl,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'New API Key (leave blank to keep current)',
                  hintText: 'aix_live_...',
                  prefixIcon: const Icon(Icons.vpn_key_outlined),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () => setDialogState(() => obscure = !obscure),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Integration'),
                value: enabled,
                onChanged: (v) => setDialogState(() => enabled = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save & Validate'),
            ),
          ],
        ),
      ),
    );

    final newKey = keyCtrl.text.trim();
    keyCtrl.dispose();
    if (saved != true || !mounted) return;

    final ok = await provider.saveUserLeadFinderKey(
      userId: item.userId,
      apiKey: newKey.isNotEmpty ? newKey : null,
      isEnabled: enabled,
      validateConnection: true,
    );
    if (!mounted) return;
    if (ok) {
      await provider.loadUsersForPicker();
      if (!mounted) return;
      _showSnack(provider.leadFinderActionMessage ?? 'Updated user API key.');
    } else {
      _showSnack(
        provider.errorMessage ?? 'Could not update API key.',
        isError: true,
      );
    }
  }

  Future<void> _confirmRemoveUserKey(AdminUserLeadFinderKeyItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove User API Key?'),
        content: Text(
          'Revoke LeadFinderAgent API access (${item.apiKeyMasked}) for ${item.userFullName} (${item.userEmail})? Existing contacts stay intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final provider = context.read<AdminProvider>();
    final ok = await provider.removeUserLeadFinderKey(item.userId);
    if (!mounted) return;
    if (ok) {
      await provider.loadUsersForPicker();
      if (!mounted) return;
      if (_selectedUserId == item.userId) {
        _onSelectUser(item.userId, provider.leadFinderConfig);
      }
      _showSnack('Removed API key for ${item.userFullName}.');
    } else {
      _showSnack(
        provider.errorMessage ?? 'Failed to remove API key.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final cfg = provider.leadFinderConfig;

    if (provider.isLoading && cfg == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final eligibleUsers = _eligibleUsers(provider);
    final selectedUserCfg =
        _selectedUserId != null ? cfg?.findUserConfig(_selectedUserId!) : null;
    final busy = provider.isLeadFinderActionBusy;

    final allUserConfigs = cfg?.userConfigs ?? const <AdminUserLeadFinderKeyItem>[];
    final filteredConfigs = allUserConfigs.where((item) {
      if (_statusFilter == 'connected' && item.connectionStatus != 'connected') {
        return false;
      }
      if (_statusFilter == 'issues' && item.connectionStatus == 'connected') {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        return item.userFullName.toLowerCase().contains(q) ||
            item.userEmail.toLowerCase().contains(q) ||
            item.apiKeyMasked.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final overviewStatus = cfg?.connectionStatus ?? 'not_configured';
    final overviewColor = _statusColor(overviewStatus);

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          provider.loadLeadFinderConfig(),
          provider.loadUsersForPicker(),
        ]);
        if (mounted) _ensureInitialUserSelected(provider);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Overview Card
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
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.indigoPrimary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.travel_explore_rounded,
                          color: AppColors.indigoPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "LeadFinderAgent's Leads Access",
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Per-user encrypted API key access & sync status',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: overviewColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _statusIcon(overviewStatus),
                              size: 15,
                              color: overviewColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              cfg?.statusLabel ?? 'Not Configured',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: overviewColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _InfoChip(
                        icon: Icons.people_outline_rounded,
                        label:
                            'Configured Users: ${cfg?.totalConfiguredUsers ?? 0}',
                      ),
                      _InfoChip(
                        icon: Icons.verified_outlined,
                        label: 'Connected: ${cfg?.connectedUsersCount ?? 0}',
                      ),
                      _InfoChip(
                        icon: Icons.toggle_on_outlined,
                        label: 'Enabled: ${cfg?.enabledUsersCount ?? 0}',
                      ),
                      _InfoChip(
                        icon: Icons.dataset_outlined,
                        label:
                            'Synced Leads: ${cfg?.totalSyncedLeadsCount ?? 0}',
                      ),
                      _InfoChip(
                        icon: Icons.schedule_rounded,
                        label: 'Last Sync: ${_formatDateTime(cfg?.lastSyncedAt)}',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. Assign / Update User API Key Card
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
                    'Assign or Update User API Key',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Select a user from the dropdown and assign their unique LeadFinderAgent API key. Each user will sync only the leads associated with their own key.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(
                            '${eligibleUsers.length}:${_selectedUserId ?? ''}:${cfg?.totalConfiguredUsers ?? 0}',
                          ),
                          initialValue: eligibleUsers.any(
                            (u) => u.id == _selectedUserId,
                          )
                              ? _selectedUserId
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Select User *',
                            hintText: provider.isLoadingPickerUsers &&
                                    eligibleUsers.isEmpty
                                ? 'Loading users...'
                                : eligibleUsers.isEmpty
                                    ? 'No active users found'
                                    : 'Choose user to configure',
                            prefixIcon:
                                const Icon(Icons.person_outline_rounded),
                          ),
                          items: eligibleUsers.map((u) {
                            final uCfg = cfg?.findUserConfig(u.id);
                            final mask = uCfg?.apiKeyMasked ??
                                u.leadfinderApiKeyMasked;
                            final suffix =
                                mask.isNotEmpty ? mask : 'No API key';
                            return DropdownMenuItem<String>(
                              value: u.id,
                              child: Text(
                                '${u.fullName} (${u.email}) • $suffix',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (busy || eligibleUsers.isEmpty)
                              ? null
                              : (val) => _onSelectUser(val, cfg),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Refresh user list',
                        onPressed: provider.isLoadingPickerUsers
                            ? null
                            : () async {
                                await provider.loadUsersForPicker();
                                if (mounted) {
                                  _ensureInitialUserSelected(provider);
                                }
                              },
                        icon: provider.isLoadingPickerUsers
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  if (_selectedUserId != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: (selectedUserCfg?.hasApiKey == true
                                ? _statusColor(selectedUserCfg!.connectionStatus)
                                : AppColors.indigoPrimary)
                            .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selectedUserCfg?.hasApiKey == true
                                ? Icons.vpn_key_rounded
                                : Icons.vpn_key_off_outlined,
                            size: 16,
                            color: selectedUserCfg?.hasApiKey == true
                                ? _statusColor(
                                    selectedUserCfg!.connectionStatus,
                                  )
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              selectedUserCfg?.hasApiKey == true
                                  ? 'Assigned Key: ${selectedUserCfg!.apiKeyMasked} • ${selectedUserCfg.statusLabel}'
                                  : 'No API key assigned for this user yet.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _apiKeyCtrl,
                    obscureText: _obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: selectedUserCfg?.hasApiKey == true
                          ? 'Update API Key (leave blank to keep current)'
                          : 'LeadFinderAgent API Key *',
                      hintText: 'aix_live_...',
                      prefixIcon: const Icon(Icons.vpn_key_outlined),
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? 'Show key' : 'Hide key',
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Enable Integration for Selected User',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'User can fetch & view LeadFinderAgent leads on Maps and Contacts',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _isEnabled,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _isEnabled = v),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: (busy || _selectedUserId == null)
                            ? null
                            : _saveSelectedUserKey,
                        icon: (busy &&
                                provider.busyLeadFinderUserId ==
                                    _selectedUserId)
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Save & Validate'),
                      ),
                      OutlinedButton.icon(
                        onPressed: (busy ||
                                _selectedUserId == null ||
                                (_apiKeyCtrl.text.trim().isEmpty &&
                                    selectedUserCfg?.hasApiKey != true))
                            ? null
                            : _validateSelectedUserKey,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('Test Connection'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          // 3. User-Wise API Keys Mapping Directory
          Row(
            children: [
              Expanded(
                child: Text(
                  'User-Wise API Keys (${allUserConfigs.length})',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (allUserConfigs.isNotEmpty) ...[
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search configured users by name, email, or key...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    ('all', 'All'),
                    ('connected', 'Connected'),
                    ('issues', 'Disabled / Issues'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _statusFilter == entry.$1,
                        onSelected: (_) =>
                            setState(() => _statusFilter = entry.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (filteredConfigs.isEmpty)
            Material(
              color: AppColors.surfaceWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.borderLight),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  allUserConfigs.isEmpty
                      ? 'No user-specific LeadFinderAgent API keys have been assigned yet. Select a user above to add one.'
                      : 'No configured users match this search or filter.',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            ...filteredConfigs.map((item) {
              final itemColor = _statusColor(item.connectionStatus);
              final itemBusy =
                  busy && provider.busyLeadFinderUserId == item.userId;

              return Padding(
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
                              backgroundColor:
                                  itemColor.withValues(alpha: 0.14),
                              child: Text(
                                item.userFullName.isNotEmpty
                                    ? item.userFullName[0].toUpperCase()
                                    : (item.userEmail.isNotEmpty
                                        ? item.userEmail[0].toUpperCase()
                                        : 'U'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: itemColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.userFullName.isNotEmpty
                                        ? item.userFullName
                                        : item.userEmail,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    item.userEmail,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: itemColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _statusIcon(item.connectionStatus),
                                    size: 13.5,
                                    color: itemColor,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    item.statusLabel,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: itemColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Explicit User -> Masked API Key Mapping Row
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.vpn_key_rounded,
                                size: 15,
                                color: AppColors.indigoPrimary,
                              ),
                              const SizedBox(width: 7),
                              const Text(
                                'API Key: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  item.apiKeyMasked.isNotEmpty
                                      ? item.apiKeyMasked
                                      : 'Not Configured',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                '${item.syncedLeadsCount} leads',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.indigoPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Last Sync: ${_formatDateTime(item.lastSyncedAt)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (item.lastError.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              item.lastError,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.error,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Switch.adaptive(
                              value: item.isEnabled,
                              onChanged: busy
                                  ? null
                                  : (val) async {
                                      final ok =
                                          await provider.saveUserLeadFinderKey(
                                        userId: item.userId,
                                        isEnabled: val,
                                        validateConnection: val,
                                      );
                                      if (!mounted) return;
                                      _showSnack(
                                        ok
                                            ? '${val ? 'Enabled' : 'Disabled'} LeadFinder access for ${item.userFullName}.'
                                            : (provider.errorMessage ??
                                                'Failed to update status.'),
                                        isError: !ok,
                                      );
                                    },
                            ),
                            Text(
                              item.isEnabled ? 'Enabled' : 'Disabled',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: item.isEnabled
                                    ? AppColors.success
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const Spacer(),
                            if (itemBusy)
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final ok = await provider
                                          .validateUserLeadFinderKey(
                                        item.userId,
                                      );
                                      if (!mounted) return;
                                      _showSnack(
                                        ok
                                            ? '${item.userFullName}: Connected.'
                                            : (provider.leadFinderConfig
                                                    ?.findUserConfig(
                                                        item.userId)
                                                    ?.lastError ??
                                                provider.errorMessage ??
                                                'Validation failed.'),
                                        isError: !ok,
                                      );
                                    },
                              icon: const Icon(
                                Icons.verified_user_outlined,
                                size: 15,
                              ),
                              label: const Text('Validate'),
                            ),
                            OutlinedButton.icon(
                              onPressed: (busy || !item.isEnabled)
                                  ? null
                                  : () async {
                                      final ok = await provider
                                          .syncUserLeadFinderNow(item.userId);
                                      if (!mounted) return;
                                      _showSnack(
                                        ok
                                            ? (provider
                                                    .leadFinderActionMessage ??
                                                'Synchronized leads.')
                                            : (provider.errorMessage ??
                                                'Synchronization failed.'),
                                        isError: !ok,
                                      );
                                    },
                              icon: const Icon(Icons.sync_rounded, size: 15),
                              label: const Text('Sync Leads'),
                            ),
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => _showEditUserKeyDialog(item),
                              icon: const Icon(Icons.edit_outlined, size: 15),
                              label: const Text('Edit Key'),
                            ),
                            IconButton(
                              tooltip: 'Remove API Key',
                              onPressed: busy
                                  ? null
                                  : () => _confirmRemoveUserKey(item),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: AppColors.error,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),

          // 4. Recent Logs Section
          const Text(
            'Recent Synchronization Logs',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (cfg == null || cfg.recentLogs.isEmpty)
            Material(
              color: AppColors.surfaceWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.borderLight),
              ),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No synchronization runs recorded yet.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            ...cfg.recentLogs.map(
              (log) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: ListTile(
                    leading: Icon(
                      log.status == 'success'
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      color: log.status == 'success'
                          ? AppColors.success
                          : AppColors.error,
                    ),
                    title: Text(
                      log.status == 'success'
                          ? '${log.totalFetched} leads (${log.importedCount} new, ${log.updatedCount} updated)'
                          : 'Sync Failed',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      log.errorMessage.isNotEmpty
                          ? '${log.targetUserEmail.isNotEmpty ? '${log.targetUserEmail} • ' : ''}${log.errorMessage}'
                          : '${log.targetUserEmail.isNotEmpty ? log.targetUserEmail : log.triggeredByEmail} • ${log.triggerType} • ${_formatDateTime(log.createdAt)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    trailing: Text(
                      '${log.durationMs}ms',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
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

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.indigoPrimary),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
