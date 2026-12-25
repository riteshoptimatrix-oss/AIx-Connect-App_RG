import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../data/models/admin_models.dart';
import '../providers/admin_provider.dart';

/// User directory for EasyAdServer API access.
/// Tapping any user opens a dedicated configuration page with Feature Access
/// toggle and API Token management.
class AdminEasyAdServerAccessView extends StatefulWidget {
  const AdminEasyAdServerAccessView({super.key});

  @override
  State<AdminEasyAdServerAccessView> createState() =>
      _AdminEasyAdServerAccessViewState();
}

class _AdminEasyAdServerAccessViewState
    extends State<AdminEasyAdServerAccessView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final provider = context.read<AdminProvider>();
    await Future.wait([
      provider.loadEasyAdServerConfig(),
      provider.loadUsersForPicker(),
    ]);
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
        return AppColors.warning;
      default:
        return AppColors.textMuted;
    }
  }

  String _statusLabel(AdminUserLeadFinderKeyItem? cfg) {
    if (cfg == null || !cfg.hasApiKey) return 'Not Configured';
    return cfg.statusLabel;
  }

  void _openUserPage(AdminUserListItem user) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _EasyAdServerUserConfigPage(user: user),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final cfg = provider.easyAdServerConfig;

    if ((provider.isLoading || provider.isLoadingPickerUsers) &&
        provider.pickerUsers.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final users = provider.pickerUsers
        .where((u) => u.role != 'admin')
        .where((u) {
          final uCfg = cfg?.findUserConfig(u.id);
          final status = uCfg?.hasApiKey == true
              ? uCfg!.connectionStatus
              : 'not_configured';
          if (_statusFilter == 'connected' && status != 'connected') {
            return false;
          }
          if (_statusFilter == 'not_configured' && status != 'not_configured') {
            return false;
          }
          if (_statusFilter == 'issues' &&
              (status == 'connected' || status == 'not_configured')) {
            return false;
          }
          if (_searchQuery.trim().isNotEmpty) {
            final q = _searchQuery.trim().toLowerCase();
            return u.fullName.toLowerCase().contains(q) ||
                u.email.toLowerCase().contains(q) ||
                (uCfg?.apiKeyMasked.toLowerCase().contains(q) ?? false);
          }
          return true;
        })
        .toList();

    return RefreshIndicator(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = constraints.maxWidth >= 600 ? 24.0 : 14.0;
          return ListView(
            padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 24),
            children: [
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Search users by name, email, or token...',
                  prefixIcon: const Icon(Icons.search_rounded),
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
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in const [
                      ('all', 'All Users'),
                      ('connected', 'Connected'),
                      ('not_configured', 'Not Configured'),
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
              Text(
                '${users.length} user${users.length == 1 ? '' : 's'} • Tap a user to manage access & API token',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              if (users.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: AppColors.borderLight.withValues(alpha: 0.75),
                      width: 0.8,
                    ),
                  ),
                  child: const Text(
                    'No users match this search or filter.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                ...users.map((user) {
                  final uCfg = cfg?.findUserConfig(user.id);
                  final status = uCfg?.hasApiKey == true
                      ? uCfg!.connectionStatus
                      : 'not_configured';
                  final color = _statusColor(status);

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: AppColors.borderLight.withValues(alpha: 0.75),
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                AppColors.indigoPrimary.withValues(alpha: 0.06),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () => _openUserPage(user),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor:
                                      color.withValues(alpha: 0.13),
                                  child: Text(
                                    user.fullName.isNotEmpty
                                        ? user.fullName[0].toUpperCase()
                                        : 'U',
                                    style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        user.fullName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        user.email,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          _EasPillBadge(
                                            label: _statusLabel(uCfg),
                                            color: color,
                                          ),
                                          if (uCfg != null &&
                                              uCfg.apiKeyMasked.isNotEmpty)
                                            _EasPillBadge(
                                              label: uCfg.apiKeyMasked,
                                              color: AppColors.ceruleanAccent,
                                              monospace: true,
                                            ),
                                          if (uCfg != null &&
                                              uCfg.syncedLeadsCount > 0)
                                            _EasPillBadge(
                                              label:
                                                  '${uCfg.syncedLeadsCount} leads',
                                              color: AppColors.indigoPrimary,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: AppColors.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}

class _EasyAdServerUserConfigPage extends StatefulWidget {
  const _EasyAdServerUserConfigPage({required this.user});

  final AdminUserListItem user;

  @override
  State<_EasyAdServerUserConfigPage> createState() =>
      _EasyAdServerUserConfigPageState();
}

class _EasyAdServerUserConfigPageState
    extends State<_EasyAdServerUserConfigPage> {
  final TextEditingController _apiKeyCtrl = TextEditingController();
  bool _obscureKey = true;
  bool _isEnabled = false;

  @override
  void initState() {
    super.initState();
    final cfg = context
        .read<AdminProvider>()
        .easyAdServerConfig
        ?.findUserConfig(widget.user.id);
    _isEnabled = cfg?.isEnabled ?? false;
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    super.dispose();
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

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _save({bool validate = true}) async {
    final provider = context.read<AdminProvider>();
    final existing =
        provider.easyAdServerConfig?.findUserConfig(widget.user.id);
    final rawKey = _apiKeyCtrl.text.trim();
    if (rawKey.isEmpty && (existing == null || !existing.hasApiKey)) {
      _showSnack('Please enter an EasyAdServer API token first.', isError: true);
      return;
    }

    final ok = await provider.saveUserEasyAdServerKey(
      userId: widget.user.id,
      apiKey: rawKey.isNotEmpty ? rawKey : null,
      isEnabled: _isEnabled,
      validateConnection: validate,
    );
    if (!mounted) return;
    if (ok) {
      _apiKeyCtrl.clear();
      final updated =
          provider.easyAdServerConfig?.findUserConfig(widget.user.id);
      setState(() => _isEnabled = updated?.isEnabled ?? _isEnabled);
      final st = updated?.connectionStatus ?? '';
      _showSnack(
        provider.easyAdServerActionMessage ?? 'EasyAdServer settings saved.',
        isError: st == 'invalid_api_key' || st == 'connection_failed',
      );
    } else {
      _showSnack(
        provider.errorMessage ?? 'Could not save settings.',
        isError: true,
      );
    }
  }

  Future<void> _validateKey() async {
    final provider = context.read<AdminProvider>();
    final rawKey = _apiKeyCtrl.text.trim();
    final connected = await provider.validateUserEasyAdServerKey(
      widget.user.id,
      apiKey: rawKey.isNotEmpty ? rawKey : null,
    );
    if (!mounted) return;
    final updated = provider.easyAdServerConfig?.findUserConfig(widget.user.id);
    _showSnack(
      connected
          ? 'API token verified: Connected.'
          : (updated?.lastError.isNotEmpty == true
              ? updated!.lastError
              : (provider.errorMessage ?? 'Validation failed.')),
      isError: !connected,
    );
  }

  Future<void> _syncNow() async {
    final provider = context.read<AdminProvider>();
    final ok = await provider.syncUserEasyAdServerNow(widget.user.id);
    if (!mounted) return;
    _showSnack(
      ok
          ? (provider.easyAdServerActionMessage ??
              'EasyAdServer leads synced successfully.')
          : (provider.errorMessage ?? 'Could not sync leads.'),
      isError: !ok,
    );
  }

  Future<void> _removeKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove API Token?'),
        content: Text(
          'Revoke EasyAdServer API access for ${widget.user.fullName}? Existing synced contacts will stay intact.',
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
    final ok = await provider.removeUserEasyAdServerKey(widget.user.id);
    if (!mounted) return;
    if (ok) {
      setState(() => _isEnabled = false);
      _showSnack('API token removed.');
    } else {
      _showSnack(
        provider.errorMessage ?? 'Could not remove API token.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final uCfg =
        provider.easyAdServerConfig?.findUserConfig(widget.user.id);
    final busy = provider.isEasyAdServerActionBusy &&
        provider.busyEasyAdServerUserId == widget.user.id;
    final hasKey = uCfg?.hasApiKey ?? false;
    final statusColor = !hasKey
        ? AppColors.textMuted
        : uCfg!.connectionStatus == 'connected'
            ? AppColors.success
            : uCfg.connectionStatus == 'invalid_api_key'
                ? AppColors.error
                : AppColors.warning;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.user.fullName,
          overflow: TextOverflow.ellipsis,
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: BrandSpectrumBar(height: 3),
        ),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
            children: [
              // User Summary Card
              _EasSectionCard(
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor:
                          AppColors.ceruleanAccent.withValues(alpha: 0.14),
                      child: Text(
                        widget.user.fullName.isNotEmpty
                            ? widget.user.fullName[0].toUpperCase()
                            : 'U',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ceruleanAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.user.fullName,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.user.email,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _EasPillBadge(
                                label: hasKey
                                    ? uCfg!.statusLabel
                                    : 'Not Configured',
                                color: statusColor,
                              ),
                              _EasPillBadge(
                                label:
                                    '${uCfg?.syncedLeadsCount ?? 0} synced leads',
                                color: AppColors.indigoPrimary,
                              ),
                              _EasPillBadge(
                                label:
                                    'Last sync: ${_formatDateTime(uCfg?.lastSyncedAt)}',
                                color: AppColors.textSecondary,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Feature Access Card with Toggle
              _EasSectionCard(
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (_isEnabled
                                ? AppColors.success
                                : AppColors.textMuted)
                            .withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        Icons.campaign_rounded,
                        color: _isEnabled
                            ? AppColors.success
                            : AppColors.textMuted,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Feature Access',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Allow this user to sync EasyAdServer leads to Maps & Contacts',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _isEnabled,
                      onChanged: busy
                          ? null
                          : (v) async {
                              setState(() => _isEnabled = v);
                              if (hasKey) {
                                await _save(validate: false);
                              }
                            },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // API Token Card
              _EasSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'EasyAdServer API Token (X-API-Key)',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasKey
                          ? 'Current Token: ${uCfg!.apiKeyMasked}'
                          : 'No API token assigned yet. Paste a token below to connect.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontFamily: hasKey ? 'monospace' : null,
                        fontWeight: hasKey ? FontWeight.w700 : FontWeight.w400,
                        color: hasKey
                            ? AppColors.ceruleanAccent
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _apiKeyCtrl,
                      obscureText: _obscureKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: hasKey
                            ? 'New API Token (leave blank to keep current)'
                            : 'Enter EasyAdServer API Token *',
                        prefixIcon: const Icon(Icons.vpn_key_outlined),
                        suffixIcon: IconButton(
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
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: busy ? null : () => _save(validate: true),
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
                        if (hasKey || _apiKeyCtrl.text.trim().isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: busy ? null : _validateKey,
                            icon: const Icon(
                              Icons.verified_user_outlined,
                              size: 18,
                            ),
                            label: const Text('Test Connection'),
                          ),
                        if (hasKey)
                          OutlinedButton.icon(
                            onPressed: busy ? null : _syncNow,
                            icon: const Icon(Icons.sync_rounded, size: 18),
                            label: const Text('Sync Now'),
                          ),
                        if (hasKey)
                          OutlinedButton.icon(
                            onPressed: busy ? null : _removeKey,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: AppColors.error,
                            ),
                            label: const Text(
                              'Remove Token',
                              style: TextStyle(color: AppColors.error),
                            ),
                          ),
                      ],
                    ),
                    if (uCfg != null && uCfg.lastError.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          uCfg.lastError,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EasSectionCard extends StatelessWidget {
  const _EasSectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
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
      child: Material(color: Colors.transparent, child: child),
    );
  }
}

class _EasPillBadge extends StatelessWidget {
  const _EasPillBadge({
    required this.label,
    required this.color,
    this.monospace = false,
  });

  final String label;
  final Color color;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontFamily: monospace ? 'monospace' : null,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
