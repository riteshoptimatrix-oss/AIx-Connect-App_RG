import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/company_media_models.dart';
import '../providers/company_media_provider.dart';

CompanyMediaProvider? maybeWatchCompanyMediaProvider(BuildContext context) {
  try {
    return Provider.of<CompanyMediaProvider>(context, listen: true);
  } catch (_) {
    return null;
  }
}

CompanyMediaProvider? maybeReadCompanyMediaProvider(BuildContext context) {
  try {
    return Provider.of<CompanyMediaProvider>(context, listen: false);
  } catch (_) {
    return null;
  }
}

Future<({String filename, Uint8List bytes})?> pickCompanyMediaFile() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const [
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'csv',
      'jpg',
      'jpeg',
      'png',
      'webp',
      'mp4',
      'mov',
      'webm',
      'mkv',
    ],
  );
  if (files.isEmpty) return null;
  final f = files.first;
  final bytes = await f.xFile.readAsBytes();
  if (bytes.isEmpty) return null;
  return (filename: f.name, bytes: bytes);
}

Future<void> _openMediaItemViewer(
  BuildContext context,
  CompanyMediaItemModel item,
  String? accessToken,
) async {
  final url = item.buildAuthenticatedUrl(accessToken);
  if (item.isImage) {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Unable to preview image.',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 12,
              right: 16,
              child: Text(
                item.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return;
  }

  final uri = Uri.tryParse(url);
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not open file externally.'),
        backgroundColor: AppColors.error,
      ),
    );
  }
}

(IconData, Color, String) mediaTypeVisual(String mediaType) {
  switch (mediaType) {
    case 'document':
      return (Icons.description_outlined, AppColors.indigoPrimary, 'Document');
    case 'image':
      return (Icons.image_outlined, AppColors.ceruleanAccent, 'Image');
    case 'video':
      return (Icons.videocam_outlined, AppColors.magentaRose, 'Video');
    default:
      return (
        Icons.attach_file_rounded,
        AppColors.textSecondary,
        'File',
      );
  }
}

Future<CompanyMediaItemModel?> showUploadCompanyMediaSheet(
  BuildContext context, {
  required CompanyMediaProvider mediaProvider,
  String? contactId,
  String? headingOverride,
  Future<({String filename, Uint8List bytes})?> Function()? filePickerOverride,
}) async {
  return showModalBottomSheet<CompanyMediaItemModel>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      return _UploadMediaSheetBody(
        mediaProvider: mediaProvider,
        contactId: contactId,
        headingOverride: headingOverride,
        filePickerOverride: filePickerOverride,
      );
    },
  );
}

class _UploadMediaSheetBody extends StatefulWidget {
  const _UploadMediaSheetBody({
    required this.mediaProvider,
    this.contactId,
    this.headingOverride,
    this.filePickerOverride,
  });

  final CompanyMediaProvider mediaProvider;
  final String? contactId;
  final String? headingOverride;
  final Future<({String filename, Uint8List bytes})?> Function()?
      filePickerOverride;

  @override
  State<_UploadMediaSheetBody> createState() => _UploadMediaSheetBodyState();
}

class _UploadMediaSheetBodyState extends State<_UploadMediaSheetBody> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  Uint8List? _bytes;
  String? _filename;
  String _visibility = 'network';
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final picked =
          await (widget.filePickerOverride ?? pickCompanyMediaFile)();
      if (picked == null || !mounted) return;
      setState(() {
        _bytes = picked.bytes;
        _filename = picked.filename;
        if (_titleCtrl.text.trim().isEmpty) {
          _titleCtrl.text = picked.filename;
        }
        _errorText = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorText = 'Could not read selected file.');
    }
  }

  Future<void> _submit() async {
    if (_bytes == null || _filename == null) {
      setState(() => _errorText = 'Please choose a document, image, or video first.');
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    final uploaded = await widget.mediaProvider.uploadMedia(
      bytes: _bytes!,
      filename: _filename!,
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      visibility: _visibility,
      contactId: widget.contactId,
    );
    if (!mounted) return;
    if (uploaded != null) {
      Navigator.of(context).pop(uploaded);
    } else {
      setState(() {
        _submitting = false;
        _errorText = widget.mediaProvider.errorMessage ?? 'Upload failed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 14,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              Text(
                widget.headingOverride ?? 'Upload Company Document or Media',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Upload brochures, catalogues, PDFs, product photos, or promo videos (max 15 MB).',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pick,
                icon: const Icon(Icons.upload_file_rounded, size: 19),
                label: Text(
                  _filename != null
                      ? 'Selected: $_filename'
                      : 'Choose File (PDF, Doc, Image, Video)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. Company Brochure 2026',
                  prefixIcon: Icon(Icons.title_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description / Notes (Optional)',
                  hintText: 'Key products, specifications, or requirement notes',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.public_rounded, size: 15),
                    label: const Text('Shared with Network'),
                    selected: _visibility == 'network',
                    onSelected: (_) => setState(() => _visibility = 'network'),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.lock_outline_rounded, size: 15),
                    label: const Text('Private Only'),
                    selected: _visibility == 'private',
                    onSelected: (_) => setState(() => _visibility = 'private'),
                  ),
                ],
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: const TextStyle(color: AppColors.error, fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_submitting ? 'Uploading...' : 'Upload & Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompanyMediaManagerCard extends StatefulWidget {
  const CompanyMediaManagerCard({super.key, this.filePickerOverride});

  final Future<({String filename, Uint8List bytes})?> Function()?
      filePickerOverride;

  @override
  State<CompanyMediaManagerCard> createState() =>
      _CompanyMediaManagerCardState();
}

class _CompanyMediaManagerCardState extends State<CompanyMediaManagerCard> {
  bool _initiatedLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = maybeReadCompanyMediaProvider(context);
    if (provider != null && !_initiatedLoad && !provider.hasLoaded) {
      _initiatedLoad = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) provider.loadMyMedia();
      });
    }
  }

  Future<void> _openUpload(CompanyMediaProvider provider) async {
    final uploaded = await showUploadCompanyMediaSheet(
      context,
      mediaProvider: provider,
      filePickerOverride: widget.filePickerOverride,
    );
    if (uploaded != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${uploaded.title} uploaded successfully.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _editItem(
    CompanyMediaProvider provider,
    CompanyMediaItemModel item,
  ) async {
    final result = await showDialog<
        ({String title, String description, String visibility})>(
      context: context,
      builder: (_) => _EditMediaDialog(item: item),
    );
    if (result != null && mounted) {
      final ok = await provider.updateMedia(
        item.id,
        title: result.title,
        description: result.description,
        visibility: result.visibility,
      );
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Media details updated.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    }
  }

  Future<void> _deleteItem(
    CompanyMediaProvider provider,
    CompanyMediaItemModel item,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Media'),
        content: Text('Delete "${item.title}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      final ok = await provider.deleteMedia(item.id);
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Deleted successfully.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = maybeWatchCompanyMediaProvider(context);
    if (provider == null) return const SizedBox.shrink();

    final items = provider.filteredMyMedia;
    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.ceruleanAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.folder_shared_outlined,
                    color: AppColors.ceruleanAccent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Company Documents & Media',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${provider.myMedia.length} file${provider.myMedia.length == 1 ? '' : 's'} uploaded',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _openUpload(provider),
                  icon: const Icon(Icons.upload_rounded, size: 17),
                  label: const Text('Upload'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    ('all', 'All'),
                    ('document', 'Documents'),
                    ('image', 'Images'),
                    ('video', 'Videos'),
                    ('other', 'Other'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: provider.selectedTypeFilter == entry.$1,
                        onSelected: (_) => provider.setTypeFilter(entry.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (provider.isLoadingMyMedia && items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'No company brochures, images, or videos uploaded yet. Tap Upload to share files with your network.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else
              Column(
                children: items.map((item) {
                  final (icon, color, label) = mediaTypeVisual(item.mediaType);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        onTap: () => _openMediaItemViewer(
                          context,
                          item,
                          provider.cachedToken,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: color.withValues(alpha: 0.14),
                          child: Icon(icon, color: color, size: 20),
                        ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '$label • ${item.formattedSize} • ${item.isSharedWithNetwork ? 'Shared' : 'Private'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit',
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: AppColors.indigoPrimary,
                              ),
                              onPressed: () => _editItem(provider, item),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: AppColors.error,
                              ),
                              onPressed: () => _deleteItem(provider, item),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showCompanyProfileMediaSheet(
  BuildContext context, {
  String? ownerUserId,
  String? contactId,
  required CompanyProfileSummaryModel initialProfile,
  bool allowUploadToContact = false,
  VoidCallback? onMessageTap,
  VoidCallback? onUploadedRefresh,
}) {
  final mediaProvider = maybeReadCompanyMediaProvider(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceWhite,
    constraints: const BoxConstraints(maxWidth: 600),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _CompanyProfileMediaSheetBody(
      mediaProvider: mediaProvider,
      ownerUserId: ownerUserId,
      contactId: contactId,
      initialProfile: initialProfile,
      allowUploadToContact: allowUploadToContact,
      onMessageTap: onMessageTap,
      onUploadedRefresh: onUploadedRefresh,
    ),
  );
}

class _CompanyProfileMediaSheetBody extends StatefulWidget {
  const _CompanyProfileMediaSheetBody({
    required this.mediaProvider,
    this.ownerUserId,
    this.contactId,
    required this.initialProfile,
    required this.allowUploadToContact,
    this.onMessageTap,
    this.onUploadedRefresh,
  });

  final CompanyMediaProvider? mediaProvider;
  final String? ownerUserId;
  final String? contactId;
  final CompanyProfileSummaryModel initialProfile;
  final bool allowUploadToContact;
  final VoidCallback? onMessageTap;
  final VoidCallback? onUploadedRefresh;

  @override
  State<_CompanyProfileMediaSheetBody> createState() =>
      _CompanyProfileMediaSheetBodyState();
}

class _CompanyProfileMediaSheetBodyState
    extends State<_CompanyProfileMediaSheetBody> {
  late CompanyProfileSummaryModel _profile;
  List<CompanyMediaItemModel> _items = const [];
  Map<String, int> _counts = const {};
  String _selectedType = 'all';
  String? _token;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    _load();
  }

  Future<void> _load() async {
    final provider = widget.mediaProvider;
    if (provider == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    _token = await provider.ensureToken();
    final res = await provider.explorePersonMedia(
      ownerUserId: widget.ownerUserId,
      contactId: widget.contactId,
    );
    if (!mounted) return;
    if (res != null) {
      setState(() {
        if (res.profile != null) _profile = res.profile!;
        _items = res.items;
        _counts = res.countsByType;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = provider.errorMessage;
        _isLoading = false;
      });
    }
  }

  Future<void> _openUrl(String rawUrl) async {
    final normalized =
        rawUrl.contains('://') ? rawUrl.trim() : 'https://${rawUrl.trim()}';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _call(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return;
    await launchUrl(Uri(scheme: 'tel', path: cleaned));
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _selectedType == 'all'
        ? _items
        : _items.where((it) => it.mediaType == _selectedType).toList();

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.84,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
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
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor:
                              AppColors.indigoPrimary.withValues(alpha: 0.14),
                          child: Text(
                            _profile.contactName.isNotEmpty
                                ? _profile.contactName[0].toUpperCase()
                                : 'C',
                            style: const TextStyle(
                              fontSize: 20,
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
                                _profile.contactName,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (_profile.businessName.isNotEmpty)
                                Text(
                                  _profile.businessName,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.indigoPrimary,
                                  ),
                                ),
                              if (_profile.username.isNotEmpty)
                                Text(
                                  '@${_profile.username}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (widget.allowUploadToContact &&
                            widget.mediaProvider != null)
                          IconButton(
                            tooltip: 'Attach document or media',
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                              color: AppColors.indigoPrimary,
                            ),
                            onPressed: () async {
                              final created = await showUploadCompanyMediaSheet(
                                context,
                                mediaProvider: widget.mediaProvider!,
                                contactId: widget.contactId,
                                headingOverride:
                                    'Attach File to ${_profile.contactName}',
                              );
                              if (created != null && mounted) {
                                await _load();
                                widget.onUploadedRefresh?.call();
                              }
                            },
                          ),
                      ],
                    ),
                    if (_profile.businessCategories.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _profile.businessCategories
                            .map(
                              (cat) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.indigoPrimary
                                      .withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  cat,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.indigoPrimary,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (_profile.businessAddress.isNotEmpty)
                      Text(
                        _profile.businessAddress,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_profile.mobileNumber.isNotEmpty)
                          FilledButton.icon(
                            onPressed: () => _call(_profile.mobileNumber),
                            icon: const Icon(Icons.call_outlined, size: 16),
                            label: const Text('Call'),
                          ),
                        if (_profile.website.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: () => _openUrl(_profile.website),
                            icon: const Icon(Icons.language_rounded, size: 16),
                            label: const Text('Website'),
                          ),
                        if (_profile.googleMapsLink.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: () => _openUrl(_profile.googleMapsLink),
                            icon: const Icon(Icons.map_outlined, size: 16),
                            label: const Text('Google Maps'),
                          ),
                        if (widget.onMessageTap != null)
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              widget.onMessageTap!();
                            },
                            icon: const Icon(Icons.chat_outlined, size: 16),
                            label: const Text('Message'),
                          ),
                      ],
                    ),
                    const Divider(height: 26, color: AppColors.borderLight),
                    Text(
                      'Shared Documents & Media (${_items.length})',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in [
                            ('all', 'All (${_items.length})'),
                            ('document', 'Docs (${_counts['document'] ?? 0})'),
                            ('image', 'Images (${_counts['image'] ?? 0})'),
                            ('video', 'Videos (${_counts['video'] ?? 0})'),
                            ('other', 'Other (${_counts['other'] ?? 0})'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(entry.$2),
                                selected: _selectedType == entry.$1,
                                onSelected: (_) =>
                                    setState(() => _selectedType = entry.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.error,
                          fontSize: 13,
                        ),
                      )
                    else if (visibleItems.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'No shared documents, images, or videos available in this category yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    else
                      Column(
                        children: visibleItems.map((item) {
                          final (icon, color, label) =
                              mediaTypeVisual(item.mediaType);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(14),
                              child: ListTile(
                                onTap: () => _openMediaItemViewer(
                                  context,
                                  item,
                                  _token,
                                ),
                                leading: item.isImage && _token != null
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.network(
                                          item.buildAuthenticatedUrl(_token),
                                          width: 44,
                                          height: 44,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => CircleAvatar(
                                            backgroundColor:
                                                color.withValues(alpha: 0.14),
                                            child: Icon(icon, color: color),
                                          ),
                                        ),
                                      )
                                    : CircleAvatar(
                                        backgroundColor:
                                            color.withValues(alpha: 0.14),
                                        child: Icon(icon, color: color),
                                      ),
                                title: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  item.description.isNotEmpty
                                      ? '$label • ${item.formattedSize} — ${item.description}'
                                      : '$label • ${item.filename} (${item.formattedSize})',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                trailing: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                  color: AppColors.indigoPrimary,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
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

class _EditMediaDialog extends StatefulWidget {
  const _EditMediaDialog({required this.item});

  final CompanyMediaItemModel item;

  @override
  State<_EditMediaDialog> createState() => _EditMediaDialogState();
}

class _EditMediaDialogState extends State<_EditMediaDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late String _visibility;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.item.title);
    _descCtrl = TextEditingController(text: widget.item.description);
    _visibility = widget.item.visibility;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Manage Document / Media'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Shared with Network'),
                  selected: _visibility == 'network',
                  onSelected: (_) => setState(() => _visibility = 'network'),
                ),
                ChoiceChip(
                  label: const Text('Private'),
                  selected: _visibility == 'private',
                  onSelected: (_) => setState(() => _visibility = 'private'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            title: _titleCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            visibility: _visibility,
          )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
