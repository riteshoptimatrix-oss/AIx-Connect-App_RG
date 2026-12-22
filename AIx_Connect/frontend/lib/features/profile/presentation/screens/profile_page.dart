import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/forgot_password_screen.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../../../media/presentation/widgets/company_media_widgets.dart';
import '../widgets/business_profile_widgets.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _isRefreshing = false;
  bool _isUploadingAvatar = false;
  bool _isEditingBusinessProfile = false;
  bool _isTypeDialogOpen = false;
  bool _categoriesLoaded = false;

  Future<void> _pickAndUploadAvatar(ImageSource source) async {
    final picker = ImagePicker();
    final XFile? picked;
    try {
      picked = await picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not access camera or gallery.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _isUploadingAvatar = true);
    final bytes = await picked.readAsBytes();
    final name = picked.name.isNotEmpty ? picked.name : 'avatar.jpg';
    final lower = name.toLowerCase();
    String contentType = 'image/jpeg';
    if (lower.endsWith('.png')) {
      contentType = 'image/png';
    } else if (lower.endsWith('.webp')) {
      contentType = 'image/webp';
    } else if (lower.endsWith('.gif')) {
      contentType = 'image/gif';
    }

    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final ok = await auth.uploadAvatar(
      bytes: bytes,
      filename: name,
      contentType: contentType,
    );
    if (!mounted) return;
    setState(() => _isUploadingAvatar = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Profile image updated!'
              : (auth.profileErrorMessage ?? 'Failed to upload profile image.'),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
      ),
    );
  }

  Future<void> _removeAvatar() async {
    setState(() => _isUploadingAvatar = true);
    final auth = context.read<AuthProvider>();
    final ok = await auth.removeAvatar();
    if (!mounted) return;
    setState(() => _isUploadingAvatar = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Profile image removed.'
              : (auth.profileErrorMessage ?? 'Failed to remove profile image.'),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
      ),
    );
  }

  void _showAvatarOptions() {
    final hasAvatar =
        (context.read<AuthProvider>().user?.avatarUrl.trim().isNotEmpty ??
            false);
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.borderLight,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Text(
                'Profile Photo',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.indigoPrimary,
                ),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndUploadAvatar(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_camera_outlined,
                  color: AppColors.ceruleanAccent,
                ),
                title: const Text('Take a Photo'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndUploadAvatar(ImageSource.camera);
                },
              ),
              if (hasAvatar)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.error,
                  ),
                  title: const Text(
                    'Remove Photo',
                    style: TextStyle(color: AppColors.error),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _removeAvatar();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _maybeLoadAndPrompt();
  }

  @override
  void didUpdateWidget(covariant ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _maybeLoadAndPrompt();
    }
  }

  void _maybeLoadAndPrompt() {
    if (!widget.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !widget.isActive) return;
      final auth = context.read<AuthProvider>();
      final user = auth.user;
      if (user == null) return;

      if (!_categoriesLoaded && (user.isBusinessOwner || user.needsUserTypeSelection)) {
        _categoriesLoaded = true;
        auth.loadBusinessCategories();
      }

      if (user.needsUserTypeSelection && !_isTypeDialogOpen) {
        _isTypeDialogOpen = true;
        final chosen = await showUserTypeSelectionDialog(context);
        _isTypeDialogOpen = false;
        if (!mounted) return;
        if (chosen == 'business_owner') {
          setState(() => _isEditingBusinessProfile = true);
        }
      }
    });
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}, ${local.year}';
  }

  Future<void> _refreshProfile() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    await context.read<AuthProvider>().initializeSession();
    if (!mounted) return;
    setState(() => _isRefreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Profile refreshed from server.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied to clipboard.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _confirmAndLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text(
          'Are you sure you want to sign out of your AIx Connect session?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.magentaRose,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      context.read<ConnectionsProvider>().disconnectRealtime();
    } catch (_) {}
    resetUserSessionProviders(context);
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  void _showLegalSheet(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              body,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;

    return LayoutBuilder(
      builder: (context, viewport) {
        final horizontalPadding = viewport.maxWidth >= 600 ? 24.0 : 16.0;

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 18,
          ),
          child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProfileHeaderCard(
                    user: user,
                    isUploadingAvatar: _isUploadingAvatar,
                    onEditAvatar:
                        user == null || _isUploadingAvatar ? null : _showAvatarOptions,
                    onCopyConnectLink: user == null
                        ? null
                        : () => _copyText(
                              'Connect Link',
                              'https://aixconnect.app/connect/${user.id}',
                            ),
                    onRefresh: _isRefreshing ? null : _refreshProfile,
                    isRefreshing: _isRefreshing,
                  ),
                  if (user != null && user.isBusinessOwner) ...[
                    const SizedBox(height: 16),
                    if (!user.businessProfileCompleted || _isEditingBusinessProfile)
                      BusinessProfileFormCard(
                        user: user,
                        categories: auth.businessCategories,
                        isSaving: auth.isSavingProfile,
                        errorMessage: auth.profileErrorMessage,
                        onCancel: user.businessProfileCompleted
                            ? () => setState(() => _isEditingBusinessProfile = false)
                            : null,
                        onSave: (payload) async {
                          final messenger = ScaffoldMessenger.of(context);
                          final ok = await context
                              .read<AuthProvider>()
                              .saveBusinessProfile(payload);
                          if (!mounted) return;
                          if (ok) {
                            setState(() => _isEditingBusinessProfile = false);
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Business Profile saved! Ask My Network is unlocked on Maps.',
                                ),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        },
                      )
                    else
                      SavedBusinessProfileCard(
                        profile: user.businessProfile!,
                        onEdit: () {
                          auth.loadBusinessCategories();
                          setState(() => _isEditingBusinessProfile = true);
                        },
                      ),
                  ],
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 760;
                      final accountCard = _AccountDetailsCard(
                        user: user,
                        formatDate: _formatDate,
                        onCopyId: user == null
                            ? null
                            : () => _copyText('Account ID', user.id),
                      );
                      final securityCard = _SecurityAndPreferencesCard(
                        isLoading: auth.isLoading,
                        onResetPassword: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ForgotPasswordScreen(),
                            ),
                          );
                        },
                        onShowTerms: () => _showLegalSheet(
                          'Terms of Service',
                          'By using AIx Connect, you agree to use your business networking workspace responsibly and protect shared contact data.',
                        ),
                        onShowPrivacy: () => _showLegalSheet(
                          'Privacy Policy',
                          'Your credentials are encrypted with Argon2id and your session JWT is stored using platform-backed secure storage.',
                        ),
                        onLogout: _confirmAndLogout,
                      );

                      if (!isWide) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            accountCard,
                            const SizedBox(height: 16),
                            securityCard,
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: accountCard),
                          const SizedBox(width: 16),
                          Expanded(child: securityCard),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  const CompanyMediaManagerCard(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
      },
    );
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.user,
    required this.isUploadingAvatar,
    required this.onEditAvatar,
    required this.onCopyConnectLink,
    required this.onRefresh,
    required this.isRefreshing,
  });

  final UserModel? user;
  final bool isUploadingAvatar;
  final VoidCallback? onEditAvatar;
  final VoidCallback? onCopyConnectLink;
  final VoidCallback? onRefresh;
  final bool isRefreshing;

  @override
  Widget build(BuildContext context) {
    final name =
        (user?.fullName.trim().isNotEmpty ?? false) ? user!.fullName : 'User';
    final email = user?.email ?? 'Not signed in';
    final isActive = user?.isActive ?? false;
    final resolvedAvatarUrl = AppConfig.resolveUrl(user?.avatarUrl ?? '');

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow(
          tint: AppColors.indigoPrimary,
          blur: 24,
          y: 10,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BrandSpectrumBar(height: 4),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
          Row(
            children: [
              GestureDetector(
                onTap: onEditAvatar,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 66,
                      height: 66,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.22),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.55),
                          width: 2,
                        ),
                      ),
                      child: ClipOval(
                        child: resolvedAvatarUrl.isNotEmpty
                            ? Image.network(
                                resolvedAvatarUrl,
                                fit: BoxFit.cover,
                                width: 66,
                                height: 66,
                                errorBuilder: (_, _, _) => Center(
                                  child: Text(
                                    name[0].toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: Text(
                                  name[0].toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    if (isUploadingAvatar)
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.45),
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.indigoPrimary,
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(
                          Icons.camera_alt_rounded,
                          size: 13,
                          color: AppColors.indigoPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isActive
                                ? Icons.verified_rounded
                                : Icons.pause_circle_outline_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isActive ? 'Active Account' : 'Inactive Account',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: onCopyConnectLink,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.indigoPrimary,
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('Copy Connect Link'),
              ),
              OutlinedButton.icon(
                onPressed: onRefresh,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: isRefreshing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(isRefreshing ? 'Refreshing...' : 'Refresh Profile'),
              ),
            ],
          ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountDetailsCard extends StatelessWidget {
  const _AccountDetailsCard({
    required this.user,
    required this.formatDate,
    required this.onCopyId,
  });

  final UserModel? user;
  final String Function(DateTime) formatDate;
  final VoidCallback? onCopyId;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Account Information',
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          _InfoRow(
            icon: Icons.person_outline_rounded,
            label: 'Full Name',
            value: user?.fullName ?? '—',
          ),
          if ((user?.username ?? '').isNotEmpty) ...[
            const Divider(height: 22, color: AppColors.borderLight),
            _InfoRow(
              icon: Icons.alternate_email_rounded,
              label: 'Username',
              value: '@${user!.username}',
            ),
          ],
          const Divider(height: 22, color: AppColors.borderLight),
          _InfoRow(
            icon: Icons.mail_outline_rounded,
            label: 'Email Address',
            value: user?.email ?? '—',
          ),
          const Divider(height: 22, color: AppColors.borderLight),
          _InfoRow(
            icon: Icons.badge_outlined,
            label: 'Account ID',
            value: user?.id ?? '—',
            trailing: onCopyId == null
                ? null
                : IconButton(
                    tooltip: 'Copy Account ID',
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: AppColors.indigoPrimary,
                    ),
                    onPressed: onCopyId,
                  ),
          ),
          const Divider(height: 22, color: AppColors.borderLight),
          _InfoRow(
            icon: Icons.calendar_today_outlined,
            label: 'Member Since',
            value: user != null ? formatDate(user!.createdAt) : '—',
          ),
          const Divider(height: 22, color: AppColors.borderLight),
          _InfoRow(
            icon: Icons.update_rounded,
            label: 'Last Updated',
            value: user != null ? formatDate(user!.updatedAt) : '—',
          ),
        ],
      ),
      ),
    );
  }
}

class _SecurityAndPreferencesCard extends StatefulWidget {
  const _SecurityAndPreferencesCard({
    required this.isLoading,
    required this.onResetPassword,
    required this.onShowTerms,
    required this.onShowPrivacy,
    required this.onLogout,
  });

  final bool isLoading;
  final VoidCallback onResetPassword;
  final VoidCallback onShowTerms;
  final VoidCallback onShowPrivacy;
  final VoidCallback onLogout;

  @override
  State<_SecurityAndPreferencesCard> createState() =>
      _SecurityAndPreferencesCardState();
}

class _SecurityAndPreferencesCardState
    extends State<_SecurityAndPreferencesCard> {
  bool _notificationsEnabled = LocalNotificationService.instance.isUserEnabled;
  bool _permissionGranted =
      LocalNotificationService.instance.isPermissionGranted;
  bool _updatingNotif = false;

  @override
  void initState() {
    super.initState();
    _syncNotificationState();
  }

  Future<void> _syncNotificationState() async {
    final granted =
        await LocalNotificationService.instance.refreshPermissionStatus();
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _notificationsEnabled = LocalNotificationService.instance.isUserEnabled;
    });
  }

  Future<void> _toggleNotifications(bool value) async {
    if (_updatingNotif) return;
    setState(() => _updatingNotif = true);
    final active = await LocalNotificationService.instance.setUserEnabled(value);
    if (!mounted) return;
    setState(() {
      _updatingNotif = false;
      _notificationsEnabled = LocalNotificationService.instance.isUserEnabled;
      _permissionGranted =
          LocalNotificationService.instance.isPermissionGranted;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          value
              ? (active
                  ? 'Notifications enabled.'
                  : 'Please allow notification permission in device settings.')
              : 'Device notifications muted.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = widget.isLoading;
    final onResetPassword = widget.onResetPassword;
    final onShowTerms = widget.onShowTerms;
    final onShowPrivacy = widget.onShowPrivacy;
    final onLogout = widget.onLogout;

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Security & Preferences',
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              (_notificationsEnabled && _permissionGranted)
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              color: (_notificationsEnabled && _permissionGranted)
                  ? AppColors.indigoPrimary
                  : AppColors.textMuted,
            ),
            title: const Text(
              'Device Notifications',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            subtitle: Text(
              !_notificationsEnabled
                  ? 'Muted in app • Tap to enable alerts'
                  : (_permissionGranted
                      ? 'Allowed • Messages, requests, events & leads'
                      : 'Permission required • Tap to allow alerts'),
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            value: _notificationsEnabled && _permissionGranted,
            onChanged: _updatingNotif ? null : _toggleNotifications,
          ),
          const Divider(height: 12, color: AppColors.borderLight),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.shield_outlined,
              color: AppColors.success,
            ),
            title: const Text(
              'Session Protection',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            subtitle: const Text(
              'JWT Bearer auth stored in encrypted platform storage',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ),
          const Divider(height: 12, color: AppColors.borderLight),
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: onResetPassword,
            leading: const Icon(
              Icons.lock_reset_rounded,
              color: AppColors.indigoPrimary,
            ),
            title: const Text(
              'Password Recovery',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            subtitle: const Text(
              'Open password reset flow',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
          ),
          const Divider(height: 12, color: AppColors.borderLight),
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: onShowPrivacy,
            leading: const Icon(
              Icons.privacy_tip_outlined,
              color: AppColors.ceruleanAccent,
            ),
            title: const Text(
              'Privacy Policy',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
          ),
          const Divider(height: 12, color: AppColors.borderLight),
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: onShowTerms,
            leading: const Icon(
              Icons.description_outlined,
              color: AppColors.amberGold,
            ),
            title: const Text(
              'Terms of Service',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
          ),
          const Divider(height: 12, color: AppColors.borderLight),
          _InfoRow(
            icon: Icons.dns_outlined,
            label: 'Connected API',
            value: AppConfig.apiBaseUrl,
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: isLoading ? null : onLogout,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.magentaRose,
                side: const BorderSide(color: AppColors.magentaRose),
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.logout_rounded, size: 19),
              label: const Text(
                'Sign Out',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}
