import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../auth/presentation/widgets/brand_button.dart';
import '../../../auth/presentation/widgets/brand_text_field.dart';
import '../../../contacts/presentation/providers/contacts_provider.dart';
import '../../../contacts/presentation/screens/add_contact_page.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../qr/presentation/screens/qr_scanner_page.dart';
import '../../../qr/presentation/widgets/lead_qr_sheet.dart';
import '../../data/models/scan_card_models.dart';
import '../../services/card_frame_analyzer.dart';
import '../../services/card_image_processor.dart';
import '../../services/native_card_scanner_service.dart';
import '../../services/on_device_card_ocr_service.dart';
import '../providers/scan_card_provider.dart';
import '../widgets/auto_camera_scanner_widget.dart';
import '../widgets/card_crop_editor_page.dart';

class ScanCardPage extends StatefulWidget {
  const ScanCardPage({
    super.key,
    this.isActive = true,
    this.enableAutoCamera = true,
    this.scanLaunchToken = 0,
    this.onOpenMapTab,
  });

  final bool isActive;
  final bool enableAutoCamera;
  final int scanLaunchToken;
  final VoidCallback? onOpenMapTab;

  @override
  State<ScanCardPage> createState() => _ScanCardPageState();
}

class _ScanCardPageState extends State<ScanCardPage> {
  static const int _maxImageBytes = 10 * 1024 * 1024;

  final ImagePicker _picker = ImagePicker();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final GlobalKey _extractedSectionKey = GlobalKey();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _companyController = TextEditingController();
  final TextEditingController _designationController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _websiteController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _areaController = TextEditingController();
  final TextEditingController _plotNoController = TextEditingController();
  final TextEditingController _otherInfoController = TextEditingController();
  final List<TextEditingController> _phoneControllers = [];

  bool _isCameraRouteOpen = false;
  bool _isProcessingImage = false;

  @override
  void initState() {
    super.initState();
    OnDeviceCardOcrService.instance.warmUp();
    final existing = context.read<ScanCardProvider>().extractedResult;
    if (existing != null) {
      _populateFormFromOcr(existing);
    }
    if (widget.isActive && widget.enableAutoCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeAutoOpenCamera();
      });
    }
  }

  @override
  void didUpdateWidget(covariant ScanCardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activated = widget.isActive && !oldWidget.isActive;
    final relaunched = widget.isActive &&
        widget.scanLaunchToken != oldWidget.scanLaunchToken;
    if ((activated || relaunched) && widget.enableAutoCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeAutoOpenCamera();
      });
    }
  }

  void _maybeAutoOpenCamera() {
    if (!mounted ||
        !widget.isActive ||
        !widget.enableAutoCamera ||
        _isCameraRouteOpen ||
        _isProcessingImage) {
      return;
    }
    final provider = context.read<ScanCardProvider>();
    if (provider.hasFrontImage ||
        provider.extractedResult != null ||
        provider.isScanning) {
      return;
    }
    _openCameraScanner(isFront: true);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _companyController.dispose();
    _designationController.dispose();
    _emailController.dispose();
    _websiteController.dispose();
    _addressController.dispose();
    _areaController.dispose();
    _plotNoController.dispose();
    _otherInfoController.dispose();
    for (final controller in _phoneControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _populateFormFromOcr(ScanCardExtractResult result) {
    _nameController.text = result.fullName;
    _companyController.text = result.company;
    _designationController.text = result.designation;
    _emailController.text = result.email;
    _websiteController.text = result.website;
    _addressController.text = result.address;
    _areaController.text = result.area;
    _plotNoController.text = result.plotNo;
    _otherInfoController.text = result.otherInfo;

    for (final controller in _phoneControllers) {
      controller.dispose();
    }
    _phoneControllers.clear();

    if (result.phoneNumbers.isEmpty) {
      _phoneControllers.add(TextEditingController());
    } else {
      for (final phone in result.phoneNumbers) {
        _phoneControllers.add(TextEditingController(text: phone));
      }
    }
  }

  Future<void> _openCameraScanner({bool isFront = true}) async {
    if (_isCameraRouteOpen || !mounted) return;
    _isCameraRouteOpen = true;
    const sideLabel = 'Business Card';

    try {
      if (NativeCardScannerService.instance.isSupported) {
        try {
          final nativeBytes = await NativeCardScannerService.instance.scanCard(
            allowGallery: true,
          );
          if (!mounted) return;
          if (nativeBytes == null) {
            return;
          }
          final provider = context.read<ScanCardProvider>();
          provider.setFrontImage(
            nativeBytes,
            'business_card.jpg',
            wasCropped: true,
          );
          await _runOcrScan();
          return;
        } catch (_) {
          // Fall back to in-app camera scanner if native document scanner fails
        }
      }

      if (!mounted) return;
      final captured = await Navigator.of(context).push<_CapturedCardData>(
        MaterialPageRoute<_CapturedCardData>(
          fullscreenDialog: true,
          builder: (_) => _CameraCapturePage(
            sideLabel: sideLabel,
            picker: _picker,
            maxImageBytes: _maxImageBytes,
          ),
        ),
      );

      if (captured == null || !mounted) return;

      final provider = context.read<ScanCardProvider>();
      if (isFront) {
        provider.setFrontImage(
          captured.bytes,
          captured.filename,
          wasCropped: captured.wasCropped,
          rawBytes: captured.fullImageBytes,
          detectedCorners: captured.detectedCorners,
        );
      } else {
        provider.setBackImage(
          captured.bytes,
          captured.filename,
          wasCropped: captured.wasCropped,
          rawBytes: captured.fullImageBytes,
          detectedCorners: captured.detectedCorners,
        );
      }
      await _runOcrScan();
    } finally {
      _isCameraRouteOpen = false;
    }
  }

  Future<void> _pickFromGallery({required bool isFront}) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;

      setState(() => _isProcessingImage = true);
      final result = await _processGalleryFile(
        file: file,
        maxImageBytes: _maxImageBytes,
      );
      if (!mounted) return;
      setState(() => _isProcessingImage = false);

      if (result.errorMessage != null) {
        _showSnackBar(result.errorMessage!, isError: true);
        return;
      }

      var data = result.data!;
      if (!data.wasCropped) {
        final rawForCrop = data.fullImageBytes ?? data.bytes;
        final adjusted = await Navigator.of(context).push<Uint8List>(
          MaterialPageRoute<Uint8List>(
            fullscreenDialog: true,
            builder: (_) => CardCropEditorPage(
              rawBytes: rawForCrop,
              sideLabel: isFront ? 'Front Side' : 'Back Side',
              initialCorners: data.detectedCorners,
            ),
          ),
        );
        if (adjusted == null || !mounted) return;
        data = _CapturedCardData(
          bytes: adjusted,
          filename: data.filename,
          wasCropped: true,
          fullImageBytes: rawForCrop,
        );
      }

      final provider = context.read<ScanCardProvider>();
      if (isFront) {
        provider.setFrontImage(
          data.bytes,
          data.filename,
          wasCropped: data.wasCropped,
          rawBytes: data.fullImageBytes,
          detectedCorners: data.detectedCorners,
        );
        await _runOcrScan();
      } else {
        provider.setBackImage(
          data.bytes,
          data.filename,
          wasCropped: data.wasCropped,
          rawBytes: data.fullImageBytes,
          detectedCorners: data.detectedCorners,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isProcessingImage = false);
      _showSnackBar(
        'Could not load the selected image. Please try another file.',
        isError: true,
      );
    }
  }

  Future<void> _runOcrScan() async {
    FocusScope.of(context).unfocus();
    final provider = context.read<ScanCardProvider>();
    final ok = await provider.scanCard(autoCrop: true);
    if (!mounted) return;

    if (ok && provider.extractedResult != null) {
      setState(() {
        _populateFormFromOcr(provider.extractedResult!);
      });
      _showSnackBar('Card text extracted. Please review and confirm.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _extractedSectionKey.currentContext;
        if (ctx != null && mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Future<void> _saveContact() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final phones = _phoneControllers
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final provider = context.read<ScanCardProvider>();
    String? overrideContactId;

    if (provider.savedContact == null) {
      final dup = await provider.checkDuplicate(
        email: _emailController.text,
        phoneNumbers: phones,
      );
      if (!mounted) return;

      if (dup.isDuplicate && dup.existing != null) {
        final existing = dup.existing!;
        final matchLabel = dup.matchReason == 'email'
            ? 'email address'
            : 'phone number';
        final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Contact Already Exists'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'A contact with the same $matchLabel is already in your Contacts:',
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        existing.fullName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (existing.company.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          existing.company,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                      if (existing.phoneNumbers.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          existing.phoneNumbers.first,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Would you like to update the existing contact or create a new entry?',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('cancel'),
                child: const Text('Cancel'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop('create_new'),
                child: const Text('Create New'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop('update_existing'),
                child: const Text('Update Existing'),
              ),
            ],
          ),
        );
        if (!mounted || choice == null || choice == 'cancel') {
          return;
        }
        if (choice == 'update_existing') {
          overrideContactId = existing.id;
        }
      }
    }

    final ok = await provider.saveOrUpdateContact(
      fullName: _nameController.text,
      company: _companyController.text,
      designation: _designationController.text,
      phoneNumbers: phones,
      email: _emailController.text,
      website: _websiteController.text,
      address: _addressController.text,
      otherInfo: _otherInfoController.text,
      area: _areaController.text,
      plotNo: _plotNoController.text,
      overrideContactId: overrideContactId,
    );

    if (!mounted) return;

    if (ok && provider.saveSuccessMessage != null) {
      context.read<DashboardProvider>().loadDashboard(force: true);
      context.read<ContactsProvider>().loadContacts(force: true);
      try {
        context.read<MapProvider>().loadMapContacts(force: true);
      } catch (_) {}
      _showSnackBar(provider.saveSuccessMessage!);
    }
  }

  void _resetScanner() {
    context.read<ScanCardProvider>().resetAll();
    _nameController.clear();
    _companyController.clear();
    _designationController.clear();
    _emailController.clear();
    _websiteController.clear();
    _addressController.clear();
    _areaController.clear();
    _plotNoController.clear();
    _otherInfoController.clear();
    for (final c in _phoneControllers) {
      c.dispose();
    }
    _phoneControllers.clear();
  }

  Future<void> _openAddContact() async {
    final created = await Navigator.of(context).push<SavedScannedContact>(
      MaterialPageRoute<SavedScannedContact>(
        builder: (_) => const AddContactPage(),
      ),
    );
    if (created == null || !mounted) return;

    context.read<DashboardProvider>().loadDashboard(force: true);
    context.read<ContactsProvider>().loadContacts(force: true);
    try {
      await context.read<MapProvider>().loadMapContacts(force: true);
    } catch (_) {}
    if (!mounted) return;
    _showSnackBar('${created.fullName} added to Contacts & Map.');
  }

  Future<void> _scanLeadQr() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => const QrScannerPage(),
      ),
    );
    if (raw == null || !mounted) return;

    final token = MapProvider.extractShareTokenFromQr(raw);
    if (token == null || token.isEmpty) {
      _showSnackBar('Unrecognized AIx Connect QR code.', isError: true);
      return;
    }

    final mapProvider = context.read<MapProvider>();
    final ok = await mapProvider.openSharedLeadByToken(token);
    if (!mounted) return;
    if (!ok) {
      _showSnackBar(
        mapProvider.errorMessage ?? 'Lead not found for this QR code.',
        isError: true,
      );
      return;
    }

    final opened = mapProvider.selectedContact;
    if (opened != null && !opened.hasCoordinates) {
      _showSnackBar('${opened.fullName} loaded (no GPS coordinates yet).');
    } else if (opened != null) {
      _showSnackBar('${opened.fullName} opened on Map.');
    }
    widget.onOpenMapTab?.call();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Future<void> _handleSessionExpired() async {
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScanCardProvider>();

    if (provider.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSessionExpired();
      });
    }

    return LayoutBuilder(
      builder: (context, viewport) {
        final horizontalPadding = viewport.maxWidth >= 600 ? 24.0 : 14.0;
        final isWide = viewport.maxWidth >= 760;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            10,
            horizontalPadding,
            20,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ScanHeaderBanner(
                  hasResult: provider.extractedResult != null,
                  onReset: provider.hasFrontImage ||
                          provider.extractedResult != null
                      ? _resetScanner
                      : null,
                ),
                const SizedBox(height: 12),
                _ScanStepIndicator(
                  currentStep: provider.savedContact != null
                      ? 3
                      : provider.extractedResult != null
                          ? 2
                          : provider.hasFrontImage
                              ? 1
                              : 0,
                ),
                const SizedBox(height: 12),
                _ScanQuickActionsRow(
                  onScanQrTap: _scanLeadQr,
                  onAddContactTap: _openAddContact,
                ),
                const SizedBox(height: 16),
                if (_isProcessingImage) ...[
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Detecting & cropping card...',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (provider.ocrError != null) ...[
                  _StatusBanner(message: provider.ocrError!, isError: true),
                  const SizedBox(height: 14),
                ],
                if (provider.isScanning) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Extracting card details...',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (provider.isBlurryCard) ...[
                  _BlurryCardWarningCard(
                    isDisabled: _isProcessingImage,
                    onRetake: () => _openCameraScanner(isFront: true),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isProcessingImage
                          ? null
                          : () => _pickFromGallery(isFront: true),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surfaceWhite,
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.borderLight),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.photo_library_outlined, size: 20),
                      label: const Text(
                        'Choose from Gallery',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ] else if (provider.extractedResult != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: (provider.isSaving || _isProcessingImage)
                          ? null
                          : () => _openCameraScanner(isFront: true),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surfaceWhite,
                        foregroundColor: AppColors.indigoPrimary,
                        side: const BorderSide(color: AppColors.borderStrong),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 20),
                      label: const Text(
                        'Retake',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  BrandButton(
                    label: 'Scan Business Card',
                    isLoading: false,
                    onPressed: _isProcessingImage
                        ? null
                        : () => provider.hasFrontImage
                            ? _runOcrScan()
                            : _openCameraScanner(isFront: true),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isProcessingImage
                          ? null
                          : () => _pickFromGallery(isFront: true),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surfaceWhite,
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.borderLight),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.photo_library_outlined, size: 20),
                      label: const Text(
                        'Choose from Gallery',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
                if (provider.extractedResult != null) ...[
                  if (provider.savedContact != null &&
                      provider.savedContact!.effectiveShareUrl.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Material(
                      color: AppColors.surfaceWhite,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: AppColors.indigoPrimary.withValues(alpha: 0.25),
                        ),
                      ),
                      child: ListTile(
                        leading: const Icon(
                          Icons.qr_code_2_rounded,
                          color: AppColors.indigoPrimary,
                          size: 28,
                        ),
                        title: Text(
                          '${provider.savedContact!.fullName} Card QR Ready',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Share this QR so anyone can open it on the Map.',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: FilledButton.icon(
                          onPressed: () {
                            final saved = provider.savedContact!;
                            showLeadQrSheet(
                              context,
                              fullName: saved.fullName,
                              company: saved.company,
                              plotAndArea: [saved.plotNo, saved.area]
                                  .where((s) => s.isNotEmpty)
                                  .join(' • '),
                              shareUrl: saved.effectiveShareUrl,
                            );
                          },
                          icon: const Icon(Icons.qr_code_rounded, size: 16),
                          label: const Text('View QR'),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  KeyedSubtree(
                    key: _extractedSectionKey,
                    child: _ExtractedContactFormCard(
                    formKey: _formKey,
                    isWide: isWide,
                    provider: provider,
                    nameController: _nameController,
                    companyController: _companyController,
                    designationController: _designationController,
                    emailController: _emailController,
                    websiteController: _websiteController,
                    addressController: _addressController,
                    areaController: _areaController,
                    plotNoController: _plotNoController,
                    otherInfoController: _otherInfoController,
                    phoneControllers: _phoneControllers,
                    onAddPhone: () {
                      setState(() {
                        _phoneControllers.add(TextEditingController());
                      });
                    },
                    onRemovePhone: (index) {
                      setState(() {
                        final removed = _phoneControllers.removeAt(index);
                        removed.dispose();
                      });
                    },
                    onSave: _saveContact,
                  ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScanQuickActionsRow extends StatelessWidget {
  const _ScanQuickActionsRow({
    required this.onScanQrTap,
    required this.onAddContactTap,
  });

  final VoidCallback onScanQrTap;
  final VoidCallback onAddContactTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ScanQuickActionPill(
            icon: Icons.qr_code_scanner_rounded,
            label: 'Scan Lead QR',
            color: AppColors.ceruleanAccent,
            onTap: onScanQrTap,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ScanQuickActionPill(
            icon: Icons.person_add_alt_1_rounded,
            label: 'Add Manually',
            color: AppColors.indigoPrimary,
            onTap: onAddContactTap,
          ),
        ),
      ],
    );
  }
}

class _ScanQuickActionPill extends StatelessWidget {
  const _ScanQuickActionPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: AppColors.borderLight.withValues(alpha: 0.75),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          splashColor: color.withValues(alpha: 0.10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: 0.12),
                  ),
                  child: Icon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.1,
                    ),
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

class _ScanStepIndicator extends StatelessWidget {
  const _ScanStepIndicator({required this.currentStep});

  final int currentStep;

  @override
  Widget build(BuildContext context) {
    const steps = ['1. Capture Card', '2. AI OCR Extract', '3. Review & Save'];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: AppColors.borderLight.withValues(alpha: 0.75),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: List.generate(steps.length, (index) {
            final isDone = index < currentStep;
            final isActive = index == currentStep;
            final color = isDone
                ? AppColors.success
                : isActive
                    ? AppColors.indigoPrimary
                    : AppColors.textMuted;

            return Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isDone
                        ? Icons.check_circle_rounded
                        : isActive
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: color,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      steps[index],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            isActive || isDone ? FontWeight.w700 : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _CapturedCardData {
  const _CapturedCardData({
    required this.bytes,
    required this.filename,
    this.wasCropped = false,
    this.fullImageBytes,
    this.detectedCorners,
  });

  final Uint8List bytes;
  final String filename;
  final bool wasCropped;
  final Uint8List? fullImageBytes;
  final CardCorners? detectedCorners;
}

class _GalleryProcessResult {
  const _GalleryProcessResult({this.data, this.errorMessage});

  final _CapturedCardData? data;
  final String? errorMessage;
}

/// Shared image validation + 4-corner detection + perspective correction pipeline
/// used identically by both Gallery selection and Camera capture.
Future<_GalleryProcessResult> _processGalleryFile({
  required XFile file,
  required int maxImageBytes,
}) async {
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) {
    return const _GalleryProcessResult(
      errorMessage: 'Selected image file is empty.',
    );
  }
  if (bytes.length > maxImageBytes) {
    return const _GalleryProcessResult(
      errorMessage: 'Image exceeds the 10 MB size limit.',
    );
  }

  final processed = await processCardImageAsync(bytes);
  if (!processed.isValid) {
    return _GalleryProcessResult(
      errorMessage: processed.errorMessage ?? 'Unable to process selected card image.',
    );
  }

  final baseName = file.name.isNotEmpty ? file.name : 'card_image.jpg';
  final dotIdx = baseName.lastIndexOf('.');
  final jpgName = dotIdx > 0
      ? '${baseName.substring(0, dotIdx)}.jpg'
      : '$baseName.jpg';

  return _GalleryProcessResult(
    data: _CapturedCardData(
      bytes: processed.bytes,
      filename: jpgName,
      wasCropped: processed.wasCropped,
      fullImageBytes: processed.fullImageBytes,
      detectedCorners: processed.detectedCorners,
    ),
  );
}

class _CameraCapturePage extends StatefulWidget {
  const _CameraCapturePage({
    required this.sideLabel,
    required this.picker,
    required this.maxImageBytes,
  });

  final String sideLabel;
  final ImagePicker picker;
  final int maxImageBytes;

  @override
  State<_CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<_CameraCapturePage> {
  bool _unavailable = false;
  bool _isProcessingGallery = false;

  Future<void> _finishWithProcessedCard(_CapturedCardData data) async {
    if (!mounted) return;
    if (data.wasCropped) {
      Navigator.of(context).pop(data);
      return;
    }

    // If auto-detection wasn't confident (e.g. white card on white background),
    // let the user quickly confirm or adjust the 4 corners before returning.
    final rawForCrop = data.fullImageBytes ?? data.bytes;
    final adjusted = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        fullscreenDialog: true,
        builder: (_) => CardCropEditorPage(
          rawBytes: rawForCrop,
          sideLabel: widget.sideLabel,
          initialCorners: data.detectedCorners,
        ),
      ),
    );
    if (adjusted == null || !mounted) return;

    Navigator.of(context).pop(
      _CapturedCardData(
        bytes: adjusted,
        filename: data.filename,
        wasCropped: true,
        fullImageBytes: rawForCrop,
      ),
    );
  }

  Future<void> _pickAndProcessFromGallery() async {
    if (_isProcessingGallery) return;
    try {
      final XFile? file = await widget.picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;

      setState(() => _isProcessingGallery = true);
      final result = await _processGalleryFile(
        file: file,
        maxImageBytes: widget.maxImageBytes,
      );
      if (!mounted) return;
      setState(() => _isProcessingGallery = false);

      if (result.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage!),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      await _finishWithProcessedCard(result.data!);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isProcessingGallery = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not load the selected image. Please try another file.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF121626),
        foregroundColor: Colors.white,
        title: Text('Scan ${widget.sideLabel}'),
        actions: [
          TextButton.icon(
            onPressed: _isProcessingGallery ? null : _pickAndProcessFromGallery,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.photo_library_outlined, size: 19),
            label: const Text('Gallery'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_unavailable)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_off_outlined,
                        color: Colors.white70,
                        size: 48,
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Camera is not available on this device.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        onPressed: _isProcessingGallery
                            ? null
                            : _pickAndProcessFromGallery,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                        ),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Upload from Gallery'),
                      ),
                    ],
                  ),
                ),
              )
            else
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: AutoCameraScannerWidget(
                    isActive: true,
                    isProcessingOcr: _isProcessingGallery,
                    sideLabel: widget.sideLabel,
                    onCardCaptured: (
                      bytes,
                      filename,
                      wasCropped,
                      fullImageBytes,
                      detectedCorners,
                    ) async {
                      await _finishWithProcessedCard(
                        _CapturedCardData(
                          bytes: bytes,
                          filename: filename,
                          wasCropped: wasCropped,
                          fullImageBytes: fullImageBytes,
                          detectedCorners: detectedCorners,
                        ),
                      );
                    },
                    onManualGalleryTap: _pickAndProcessFromGallery,
                    onCameraUnavailable: () {
                      if (mounted) {
                        setState(() => _unavailable = true);
                      }
                    },
                  ),
                ),
              ),
            if (_isProcessingGallery)
              Container(
                color: Colors.black.withValues(alpha: 0.65),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                      SizedBox(height: 14),
                      Text(
                        'Detecting & cropping card...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ScanHeaderBanner extends StatelessWidget {
  const _ScanHeaderBanner({
    required this.hasResult,
    required this.onReset,
  });

  final bool hasResult;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Container(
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
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.document_scanner_outlined,
                        color: Colors.white,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Smart Business Card Scanner',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            hasResult
                                ? 'Review, edit, and save extracted contact details below.'
                                : 'Tap Camera to scan automatically, or Gallery to upload an image.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onReset != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: onReset,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        child: const Text('Reset'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExtractedContactFormCard extends StatelessWidget {
  const _ExtractedContactFormCard({
    required this.formKey,
    required this.isWide,
    required this.provider,
    required this.nameController,
    required this.companyController,
    required this.designationController,
    required this.emailController,
    required this.websiteController,
    required this.addressController,
    required this.areaController,
    required this.plotNoController,
    required this.otherInfoController,
    required this.phoneControllers,
    required this.onAddPhone,
    required this.onRemovePhone,
    required this.onSave,
  });

  final GlobalKey<FormState> formKey;
  final bool isWide;
  final ScanCardProvider provider;
  final TextEditingController nameController;
  final TextEditingController companyController;
  final TextEditingController designationController;
  final TextEditingController emailController;
  final TextEditingController websiteController;
  final TextEditingController addressController;
  final TextEditingController areaController;
  final TextEditingController plotNoController;
  final TextEditingController otherInfoController;
  final List<TextEditingController> phoneControllers;
  final VoidCallback onAddPhone;
  final void Function(int index) onRemovePhone;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Container(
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
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: formKey,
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
                        border: Border.all(
                          color: AppColors.indigoPrimary.withValues(alpha: 0.18),
                          width: 0.8,
                        ),
                      ),
                      child: const Icon(
                        Icons.edit_note_rounded,
                        color: AppColors.indigoPrimary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Expanded(
                      child: Text(
                        'Extracted Contact Details (Editable)',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.25,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              const Text(
                'Verify or correct any recognized fields before saving to your contacts.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              if (provider.saveError != null) ...[
                _StatusBanner(message: provider.saveError!, isError: true),
                const SizedBox(height: 14),
              ],
              if (provider.saveSuccessMessage != null) ...[
                _StatusBanner(
                  message: provider.saveSuccessMessage!,
                  isError: false,
                ),
                const SizedBox(height: 14),
              ],
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: BrandTextField(
                        controller: nameController,
                        label: 'Full Name *',
                        hintText: 'Enter full name',
                        prefixIcon: Icons.person_outline_rounded,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Full name is required.';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: BrandTextField(
                        controller: companyController,
                        label: 'Company Name',
                        hintText: 'Enter company name',
                        prefixIcon: Icons.business_outlined,
                      ),
                    ),
                  ],
                )
              else ...[
                BrandTextField(
                  controller: nameController,
                  label: 'Full Name *',
                  hintText: 'Enter full name',
                  prefixIcon: Icons.person_outline_rounded,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Full name is required.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                BrandTextField(
                  controller: companyController,
                  label: 'Company Name',
                  hintText: 'Enter company name',
                  prefixIcon: Icons.business_outlined,
                ),
              ],
              const SizedBox(height: 14),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: BrandTextField(
                        controller: designationController,
                        label: 'Job Title / Designation',
                        hintText: 'e.g. Founder, Director',
                        prefixIcon: Icons.work_outline_rounded,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: BrandTextField(
                        controller: emailController,
                        label: 'Email Address',
                        hintText: 'contact@company.com',
                        prefixIcon: Icons.mail_outline_rounded,
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return null;
                          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(text)) {
                            return 'Enter a valid email address.';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                )
              else ...[
                BrandTextField(
                  controller: designationController,
                  label: 'Job Title / Designation',
                  hintText: 'e.g. Founder, Director',
                  prefixIcon: Icons.work_outline_rounded,
                ),
                const SizedBox(height: 14),
                BrandTextField(
                  controller: emailController,
                  label: 'Email Address',
                  hintText: 'contact@company.com',
                  prefixIcon: Icons.mail_outline_rounded,
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return null;
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                        .hasMatch(text)) {
                      return 'Enter a valid email address.';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Phone Numbers',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onAddPhone,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Phone'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ...List.generate(phoneControllers.length, (index) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextFormField(
                    controller: phoneControllers[index],
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      hintText: '+91 9876543210',
                      prefixIcon: const Icon(
                        Icons.phone_outlined,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      suffixIcon: phoneControllers.length > 1
                          ? IconButton(
                              tooltip: 'Remove phone',
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.error,
                              ),
                              onPressed: () => onRemovePhone(index),
                            )
                          : null,
                    ),
                  ),
                );
              }),
              const SizedBox(height: 6),
              BrandTextField(
                controller: websiteController,
                label: 'Website',
                hintText: 'https://company.com',
                prefixIcon: Icons.language_rounded,
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 14),
              const Text(
                'Complete Address',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: addressController,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'Street, City, State, PIN/ZIP',
                  prefixIcon: Icon(
                    Icons.location_on_outlined,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: BrandTextField(
                        controller: areaController,
                        label: 'Area / Locality',
                        hintText: 'e.g. Anand Nagar, Ahmedabad',
                        prefixIcon: Icons.location_city_rounded,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: BrandTextField(
                        controller: plotNoController,
                        label: 'Plot / Unit No.',
                        hintText: 'e.g. Plot 42, 409',
                        prefixIcon: Icons.pin_drop_outlined,
                      ),
                    ),
                  ],
                )
              else ...[
                BrandTextField(
                  controller: areaController,
                  label: 'Area / Locality',
                  hintText: 'e.g. Anand Nagar, Ahmedabad',
                  prefixIcon: Icons.location_city_rounded,
                ),
                const SizedBox(height: 14),
                BrandTextField(
                  controller: plotNoController,
                  label: 'Plot / Unit No.',
                  hintText: 'e.g. Plot 42, 409',
                  prefixIcon: Icons.pin_drop_outlined,
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'Other Information / Notes',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: otherInfoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Additional card details or notes',
                  prefixIcon: Icon(
                    Icons.notes_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              BrandButton(
                label: provider.savedContact == null
                    ? 'Save Contact'
                    : 'Update Saved Contact',
                isLoading: provider.isSaving,
                onPressed: provider.isSaving ? null : onSave,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _BlurryCardWarningCard extends StatelessWidget {
  const _BlurryCardWarningCard({
    required this.onRetake,
    this.isDisabled = false,
  });

  final VoidCallback onRetake;
  final bool isDisabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.warning.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: AppColors.softShadow(tint: AppColors.warning),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.blur_on_rounded,
                  color: AppColors.warning,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your card image is blurry!',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      "The scanned card isn't clear enough to read. Please retake the photo to ensure all details are visible.",
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BrandButton(
            label: 'Retake Card',
            onPressed: isDisabled ? null : onRetake,
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppColors.error : AppColors.success;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
