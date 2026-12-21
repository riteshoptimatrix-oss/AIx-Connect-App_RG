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

  bool _obscureKey = true;
  bool _isEnabled = false;
  bool _allowAllUsers = true;
  bool _initializedFromServer = false;
  List<String> _selectedEmails = [];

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
        _syncFormFromConfig(provider.leadFinderConfig);
      }
    });
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  void _syncFormFromConfig(AdminLeadFinderConfigData? cfg) {
    if (cfg == null) return;
    setState(() {
      _isEnabled = cfg.hasApiKey ? cfg.isEnabled : true;
      _allowAllUsers = cfg.allowAllUsers;
      _selectedEmails = cfg.allowedUserEmails
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.contains('@'))
          .toSet()
          .toList()
        ..sort();
      _initializedFromServer = true;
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

  Future<void> _saveAndValidate() async {
    final provider = context.read<AdminProvider>();
    final rawKey = _apiKeyCtrl.text.trim();
    final cfg = provider.leadFinderConfig;

    if (rawKey.isEmpty && (cfg == null || !cfg.hasApiKey)) {
      _showSnack('Please enter a LeadFinderAgent API key.', isError: true);
      return;
    }

    final ok = await provider.saveLeadFinderConfig(
      apiKey: rawKey.isNotEmpty ? rawKey : null,
      isEnabled: _isEnabled,
      allowAllUsers: _allowAllUsers,
      allowedUserEmails:
          _allowAllUsers ? const [] : List<String>.from(_selectedEmails),
      validateConnection: true,
    );
    if (!mounted) return;
    if (ok) {
      _apiKeyCtrl.clear();
      _syncFormFromConfig(provider.leadFinderConfig);
      await provider.loadUsersForPicker();
      if (!mounted) return;
      final status = provider.leadFinderConfig?.connectionStatus ?? '';
      final isErr =
          status == 'invalid_api_key' || status == 'connection_failed';
      _showSnack(
        provider.leadFinderActionMessage ?? 'Settings saved.',
        isError: isErr,
      );
    } else {
      _showSnack(
        provider.errorMessage ?? 'Could not save settings.',
        isError: true,
      );
    }
  }

  Future<void> _validateOnly() async {
    final provider = context.read<AdminProvider>();
    final rawKey = _apiKeyCtrl.text.trim();
    final connected = await provider.validateLeadFinderKey(
      apiKey: rawKey.isNotEmpty ? rawKey : null,
    );
    if (!mounted) return;
    _syncFormFromConfig(provider.leadFinderConfig);
    if (connected) {
      _showSnack('API key verified: Connected.');
    } else {
      _showSnack(
        provider.leadFinderConfig?.lastError.isNotEmpty == true
            ? provider.leadFinderConfig!.lastError
            : (provider.errorMessage ?? 'Connection validation failed.'),
        isError: true,
      );
    }
  }

  Future<void> _syncNow() async {
    final provider = context.read<AdminProvider>();
    final ok = await provider.syncLeadFinderNow();
    if (!mounted) return;
    if (ok) {
      _showSnack(
        provider.leadFinderActionMessage ?? 'Synchronization completed.',
      );
    } else {
      _showSnack(
        provider.errorMessage ?? 'Synchronization failed.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final cfg = provider.leadFinderConfig;

    if (!_initializedFromServer && cfg != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_initializedFromServer) {
          _syncFormFromConfig(cfg);
        }
      });
    }

    if (provider.isLoading && cfg == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final connStatus = cfg?.connectionStatus ?? 'not_configured';
    final statusColor = _statusColor(connStatus);
    final busy = provider.isLeadFinderActionBusy;

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          provider.loadLeadFinderConfig(),
          provider.loadUsersForPicker(),
        ]);
        if (mounted) _syncFormFromConfig(provider.leadFinderConfig);
      },
      child: ListView(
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
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "LeadFinderAgent's Leads Access",
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              cfg?.hasApiKey == true
                                  ? 'Saved Key: ${cfg!.apiKeyMasked}'
                                  : 'API key stored encrypted on backend',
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
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _statusIcon(connStatus),
                              size: 15,
                              color: statusColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              cfg?.statusLabel ?? 'Not Configured',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (cfg != null && cfg.lastError.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        cfg.lastError,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _InfoChip(
                        icon: Icons.schedule_rounded,
                        label: 'Last Sync: ${_formatDateTime(cfg?.lastSyncedAt)}',
                      ),
                      _InfoChip(
                        icon: Icons.dataset_outlined,
                        label: 'Cached Leads: ${cfg?.cachedLeadsCount ?? 0}',
                      ),
                      if (cfg?.lastSyncSummary != null)
                        _InfoChip(
                          icon: Icons.sync_alt_rounded,
                          label:
                              'Last Run: ${cfg!.lastSyncSummary!.totalFetched} fetched',
                        ),
                    ],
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
                    'API Credentials & Access Control',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Enter the LeadFinderAgent Bearer API key once. It is encrypted on the backend and never exposed to client devices.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _apiKeyCtrl,
                    obscureText: _obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: cfg?.hasApiKey == true
                          ? 'Update LeadFinderAgent API Key (leave blank to keep current)'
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
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Enable LeadFinderAgent Integration',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Allow authorized users to sync leads into Maps & Contacts',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _isEnabled,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _isEnabled = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Allow All Active Users',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Turn off to select specific authorized users from the dropdown',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _allowAllUsers,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _allowAllUsers = v),
                  ),
                  if (!_allowAllUsers) ...[
                    const SizedBox(height: 8),
                    Builder(
                      builder: (context) {
                        final pickerUsers = provider.pickerUsers
                            .where((u) => u.role != 'admin')
                            .toList();
                        final usersByEmail = <String, AdminUserListItem>{
                          for (final u in pickerUsers)
                            u.email.trim().toLowerCase(): u,
                        };
                        final availableUsers = pickerUsers
                            .where(
                              (u) =>
                                  u.isActive &&
                                  !_selectedEmails
                                      .contains(u.email.trim().toLowerCase()),
                            )
                            .toList();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    key: ValueKey(_selectedEmails.join(',')),
                                    initialValue: null,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: 'Select User to Grant Access',
                                      hintText: provider.isLoadingPickerUsers &&
                                              pickerUsers.isEmpty
                                          ? 'Loading users...'
                                          : availableUsers.isEmpty
                                              ? 'All active users already added'
                                              : 'Choose user from list',
                                      prefixIcon: const Icon(
                                        Icons.person_add_alt_1_outlined,
                                      ),
                                    ),
                                    items: availableUsers
                                        .map(
                                          (u) => DropdownMenuItem<String>(
                                            value: u.email.trim().toLowerCase(),
                                            child: Text(
                                              '${u.fullName} (${u.email})',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (busy || availableUsers.isEmpty)
                                        ? null
                                        : (email) {
                                            if (email == null ||
                                                email.isEmpty) {
                                              return;
                                            }
                                            setState(() {
                                              if (!_selectedEmails
                                                  .contains(email)) {
                                                _selectedEmails = [
                                                  ..._selectedEmails,
                                                  email,
                                                ]..sort();
                                              }
                                            });
                                          },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Reload user list',
                                  onPressed: provider.isLoadingPickerUsers
                                      ? null
                                      : () => provider.loadUsersForPicker(),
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
                            const SizedBox(height: 10),
                            if (_selectedEmails.isEmpty)
                              const Text(
                                'No users selected yet. Choose one or more users from the dropdown above.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: _selectedEmails.map((email) {
                                  final user = usersByEmail[email];
                                  final label = user != null &&
                                          user.fullName.trim().isNotEmpty
                                      ? '${user.fullName} ($email)'
                                      : email;
                                  return InputChip(
                                    avatar: const Icon(
                                      Icons.verified_user_outlined,
                                      size: 16,
                                      color: AppColors.success,
                                    ),
                                    label: Text(
                                      label,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                    onDeleted: busy
                                        ? null
                                        : () {
                                            setState(() {
                                              _selectedEmails = _selectedEmails
                                                  .where((e) => e != email)
                                                  .toList();
                                            });
                                          },
                                  );
                                }).toList(),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: busy ? null : _saveAndValidate,
                        icon: busy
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
                        onPressed: busy ? null : _validateOnly,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('Test Connection'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            (busy || !(cfg?.isEnabled ?? false)) ? null : _syncNow,
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: const Text('Sync Leads Now'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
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
                          ? log.errorMessage
                          : '${log.triggerType} • ${log.triggeredByEmail} • ${_formatDateTime(log.createdAt)}',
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
