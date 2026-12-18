import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

Future<String?> showUserTypeSelectionDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) {
      String? pendingChoice;
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final auth = ctx.watch<AuthProvider>();
          final isSaving = auth.isSavingProfile;
          final errorText = auth.profileErrorMessage;

          Future<void> choose(String type) async {
            if (isSaving) return;
            setDialogState(() => pendingChoice = type);
            final ok = await ctx.read<AuthProvider>().selectUserType(type);
            if (!ctx.mounted) return;
            if (ok) {
              Navigator.of(dialogCtx).pop(type);
            } else {
              setDialogState(() => pendingChoice = null);
            }
          }

          return Dialog(
            backgroundColor: AppColors.surfaceWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.account_circle_outlined,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Are you an Explorer or a Business Owner?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Choose how you want to use AIx Connect. We will remember your preference.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _RoleChoiceCard(
                      icon: Icons.explore_outlined,
                      accentColor: AppColors.ceruleanAccent,
                      title: 'Explorer',
                      description:
                          'Keep the standard experience: scan visiting cards, view area maps, manage contacts, and connect with people.',
                      isBusy: isSaving && pendingChoice == 'explorer',
                      disabled: isSaving,
                      onTap: () => choose('explorer'),
                    ),
                    const SizedBox(height: 12),
                    _RoleChoiceCard(
                      icon: Icons.storefront_rounded,
                      accentColor: AppColors.indigoPrimary,
                      title: 'Business Owner',
                      description:
                          'Set up your Business Profile, choose industry categories, and unlock Ask My Network smart business search on Maps.',
                      isBusy: isSaving && pendingChoice == 'business_owner',
                      disabled: isSaving,
                      onTap: () => choose('business_owner'),
                    ),
                    if (errorText != null && errorText.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          errorText,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.error,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _RoleChoiceCard extends StatelessWidget {
  const _RoleChoiceCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.description,
    required this.isBusy,
    required this.disabled,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String description;
  final bool isBusy;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSubtle,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: disabled ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: isBusy
                    ? Padding(
                        padding: const EdgeInsets.all(11),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: accentColor,
                        ),
                      )
                    : Icon(icon, color: accentColor, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: accentColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BusinessProfileFormCard extends StatefulWidget {
  const BusinessProfileFormCard({
    super.key,
    required this.user,
    required this.categories,
    required this.isSaving,
    this.errorMessage,
    required this.onSave,
    this.onCancel,
  });

  final UserModel user;
  final List<BusinessCategoryModel> categories;
  final bool isSaving;
  final String? errorMessage;
  final Future<void> Function(BusinessProfileModel profile) onSave;
  final VoidCallback? onCancel;

  @override
  State<BusinessProfileFormCard> createState() =>
      _BusinessProfileFormCardState();
}

class _BusinessProfileFormCardState extends State<BusinessProfileFormCard> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _fullNameController;
  late final TextEditingController _businessNameController;
  late final TextEditingController _mobileController;
  late final TextEditingController _addressController;
  late final TextEditingController _websiteController;
  late final TextEditingController _emailController;
  late final TextEditingController _mapsLinkController;
  final List<TextEditingController> _additionalMobileControllers = [];
  late List<String> _selectedCategories;
  String? _categoryError;

  @override
  void initState() {
    super.initState();
    final existing = widget.user.businessProfile;
    _fullNameController = TextEditingController(
      text: (existing?.fullName.isNotEmpty ?? false)
          ? existing!.fullName
          : widget.user.fullName,
    );
    _businessNameController = TextEditingController(
      text: (existing?.businessName.isNotEmpty ?? false)
          ? existing!.businessName
          : widget.user.company,
    );
    _mobileController = TextEditingController(
      text: existing?.mobileNumber ?? '',
    );
    _addressController = TextEditingController(
      text: existing?.businessAddress ?? '',
    );
    _websiteController = TextEditingController(
      text: existing?.website ?? '',
    );
    _emailController = TextEditingController(
      text: (existing?.emailAddress.isNotEmpty ?? false)
          ? existing!.emailAddress
          : widget.user.email,
    );
    _mapsLinkController = TextEditingController(
      text: existing?.googleMapsLink ?? '',
    );
    for (final numStr in existing?.additionalMobileNumbers ?? const <String>[]) {
      _additionalMobileControllers.add(TextEditingController(text: numStr));
    }
    _selectedCategories =
        List<String>.from(existing?.businessCategories ?? const <String>[]);
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _businessNameController.dispose();
    _mobileController.dispose();
    _addressController.dispose();
    _websiteController.dispose();
    _emailController.dispose();
    _mapsLinkController.dispose();
    for (final c in _additionalMobileControllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _digitsOnly(String raw) => raw.replaceAll(RegExp(r'[^0-9]'), '');

  String? _validatePhone(String? value, {bool required = true}) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return required ? 'Mobile number is required.' : null;
    }
    final digits = _digitsOnly(trimmed);
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter a valid mobile number (7–15 digits).';
    }
    return null;
  }

  String? _validateMapsLink(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return 'Google Maps link is required.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return 'Enter a valid https:// Google Maps link.';
    }
    final lower = trimmed.toLowerCase();
    final isGoogleMapUrl = lower.contains('google.') ||
        lower.contains('goo.gl') ||
        lower.contains('g.co') ||
        lower.contains('maps.');
    if (!isGoogleMapUrl) {
      return 'Enter a valid Google Maps URL (maps.google.com or maps.app.goo.gl).';
    }
    return null;
  }

  Future<void> _openCategoryPicker() async {
    final chosen = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return _SearchableCategoryPickerSheet(
          categories: widget.categories,
          initialSelected: _selectedCategories,
        );
      },
    );
    if (chosen != null && mounted) {
      setState(() {
        _selectedCategories = chosen;
        _categoryError = _selectedCategories.isEmpty
            ? 'Select at least one business category.'
            : null;
      });
    }
  }

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();
    final formValid = _formKey.currentState?.validate() ?? false;
    final hasCategory = _selectedCategories.isNotEmpty;
    setState(() {
      _categoryError =
          hasCategory ? null : 'Select at least one business category.';
    });
    if (!formValid || !hasCategory) return;

    final extraNumbers = _additionalMobileControllers
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final payload = BusinessProfileModel(
      fullName: _fullNameController.text.trim(),
      businessName: _businessNameController.text.trim(),
      mobileNumber: _mobileController.text.trim(),
      additionalMobileNumbers: extraNumbers,
      businessAddress: _addressController.text.trim(),
      website: _websiteController.text.trim(),
      emailAddress: _emailController.text.trim(),
      googleMapsLink: _mapsLinkController.text.trim(),
      businessCategories: _selectedCategories,
    );
    await widget.onSave(payload);
  }

  @override
  Widget build(BuildContext context) {
    final isUpdate = widget.user.businessProfileCompleted;

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: AppColors.indigoPrimary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.indigoPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.business_center_rounded,
                      color: AppColors.indigoPrimary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isUpdate
                              ? 'Update Business Profile'
                              : 'Business Profile Setup',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          isUpdate
                              ? 'Keep your business details current for your network.'
                              : 'Complete your business details to unlock Ask My Network on Maps.',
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
              if (widget.errorMessage != null &&
                  widget.errorMessage!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Text(
                    widget.errorMessage!,
                    style: const TextStyle(
                      color: AppColors.error,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _fullNameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name *',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (v) => (v ?? '').trim().length < 2
                    ? 'Full Name is required.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _businessNameController,
                decoration: const InputDecoration(
                  labelText: 'Business Name *',
                  prefixIcon: Icon(Icons.storefront_outlined),
                ),
                validator: (v) => (v ?? '').trim().length < 2
                    ? 'Business Name is required.'
                    : null,
              ),
              const SizedBox(height: 12),
              // Searchable Multi-Select Business Category Picker
              const Text(
                'Business Category *',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _openCategoryPicker,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _categoryError != null
                          ? AppColors.error
                          : AppColors.borderLight,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.category_outlined,
                            size: 20,
                            color: AppColors.indigoPrimary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _selectedCategories.isEmpty
                                  ? 'Search and select business categories...'
                                  : '${_selectedCategories.length} selected — tap to change',
                              style: TextStyle(
                                fontSize: 14,
                                color: _selectedCategories.isEmpty
                                    ? AppColors.textMuted
                                    : AppColors.textPrimary,
                                fontWeight: _selectedCategories.isEmpty
                                    ? FontWeight.w400
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            color: AppColors.indigoPrimary,
                          ),
                        ],
                      ),
                      if (_selectedCategories.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _selectedCategories
                              .map(
                                (cat) => InputChip(
                                  label: Text(
                                    cat,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onDeleted: () {
                                    setState(() {
                                      _selectedCategories.remove(cat);
                                    });
                                  },
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_categoryError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _categoryError!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.error,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _mobileController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Mobile Number *',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: (v) => _validatePhone(v, required: true),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Additional Mobile Numbers (Optional)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _additionalMobileControllers
                            .add(TextEditingController());
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Number'),
                  ),
                ],
              ),
              for (int i = 0; i < _additionalMobileControllers.length; i++) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _additionalMobileControllers[i],
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: 'Additional Mobile #${i + 1}',
                          prefixIcon: const Icon(Icons.call_outlined),
                        ),
                        validator: (v) => _validatePhone(v, required: false),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Remove number',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                      ),
                      onPressed: () {
                        setState(() {
                          final ctrl = _additionalMobileControllers.removeAt(i);
                          ctrl.dispose();
                        });
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Business Address *',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
                validator: (v) => (v ?? '').trim().length < 4
                    ? 'Business Address is required.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _mapsLinkController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Google Maps Link *',
                  hintText: 'https://maps.google.com/?q=...',
                  prefixIcon: Icon(Icons.map_outlined),
                ),
                validator: _validateMapsLink,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _websiteController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Website (Optional)',
                  hintText: 'https://yourcompany.com',
                  prefixIcon: Icon(Icons.language_rounded),
                ),
                validator: (v) {
                  final trimmed = (v ?? '').trim();
                  if (trimmed.isEmpty) return null;
                  final candidate =
                      trimmed.contains('://') ? trimmed : 'https://$trimmed';
                  final uri = Uri.tryParse(candidate);
                  if (uri == null || !uri.host.contains('.')) {
                    return 'Enter a valid website domain or URL.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email Address (Optional)',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                validator: (v) {
                  final trimmed = (v ?? '').trim();
                  if (trimmed.isEmpty) return null;
                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                      .hasMatch(trimmed)) {
                    return 'Enter a valid email address.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  if (widget.onCancel != null)
                    OutlinedButton(
                      onPressed: widget.isSaving ? null : widget.onCancel,
                      child: const Text('Cancel'),
                    ),
                  FilledButton.icon(
                    onPressed: widget.isSaving ? null : _handleSubmit,
                    icon: widget.isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline_rounded, size: 18),
                    label: Text(
                      widget.isSaving
                          ? 'Saving...'
                          : isUpdate
                              ? 'Update Business Profile'
                              : 'Save Business Profile',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchableCategoryPickerSheet extends StatefulWidget {
  const _SearchableCategoryPickerSheet({
    required this.categories,
    required this.initialSelected,
  });

  final List<BusinessCategoryModel> categories;
  final List<String> initialSelected;

  @override
  State<_SearchableCategoryPickerSheet> createState() =>
      _SearchableCategoryPickerSheetState();
}

class _SearchableCategoryPickerSheetState
    extends State<_SearchableCategoryPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<String>.from(widget.initialSelected);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.categories.where((cat) {
      if (query.isEmpty) return true;
      return cat.name.toLowerCase().contains(query) ||
          cat.keywords.any((k) => k.toLowerCase().contains(query));
    }).toList();

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 14,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Select Business Categories',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_selected.toList()),
                    child: Text('Done (${_selected.length})'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search categories (e.g. Interior, IT, Retail)...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No category matched "${_searchCtrl.text.trim()}".',
                          style: const TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, idx) {
                          final cat = filtered[idx];
                          final isChecked = _selected.contains(cat.name);
                          return CheckboxListTile(
                            value: isChecked,
                            title: Text(
                              cat.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            activeColor: AppColors.indigoPrimary,
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selected.add(cat.name);
                                } else {
                                  _selected.remove(cat.name);
                                }
                              });
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SavedBusinessProfileCard extends StatelessWidget {
  const SavedBusinessProfileCard({
    super.key,
    required this.profile,
    required this.onEdit,
  });

  final BusinessProfileModel profile;
  final VoidCallback onEdit;

  Future<void> _openExternalUrl(BuildContext context, String rawUrl) async {
    final normalized =
        rawUrl.contains('://') ? rawUrl.trim() : 'https://${rawUrl.trim()}';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open link.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.verified_outlined,
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Business Profile',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${profile.businessName} • Ask My Network Unlocked',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: profile.businessCategories
                  .map(
                    (cat) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.indigoPrimary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        cat,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.indigoPrimary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const Divider(height: 24, color: AppColors.borderLight),
            _DetailLine(
              icon: Icons.person_outline_rounded,
              label: 'Owner Name',
              value: profile.fullName,
            ),
            _DetailLine(
              icon: Icons.storefront_outlined,
              label: 'Business Name',
              value: profile.businessName,
            ),
            _DetailLine(
              icon: Icons.phone_outlined,
              label: 'Primary Mobile',
              value: profile.mobileNumber,
            ),
            if (profile.additionalMobileNumbers.isNotEmpty)
              _DetailLine(
                icon: Icons.call_outlined,
                label: 'Additional Mobile Numbers',
                value: profile.additionalMobileNumbers.join(', '),
              ),
            _DetailLine(
              icon: Icons.location_on_outlined,
              label: 'Business Address',
              value: profile.businessAddress,
            ),
            if (profile.emailAddress.isNotEmpty)
              _DetailLine(
                icon: Icons.mail_outline_rounded,
                label: 'Business Email',
                value: profile.emailAddress,
              ),
            if (profile.website.isNotEmpty)
              _DetailLine(
                icon: Icons.language_rounded,
                label: 'Website',
                value: profile.website,
                onTap: () => _openExternalUrl(context, profile.website),
              ),
            _DetailLine(
              icon: Icons.map_outlined,
              label: 'Google Maps Link',
              value: profile.googleMapsLink,
              onTap: () => _openExternalUrl(context, profile.googleMapsLink),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                GestureDetector(
                  onTap: onTap,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: onTap != null
                          ? AppColors.ceruleanAccent
                          : AppColors.textPrimary,
                      decoration: onTap != null
                          ? TextDecoration.underline
                          : TextDecoration.none,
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
}
