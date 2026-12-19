import 'dart:typed_data';

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../auth/presentation/widgets/brand_button.dart';
import '../providers/events_provider.dart';

class CreateEventPage extends StatefulWidget {
  const CreateEventPage({super.key});

  @override
  State<CreateEventPage> createState() => _CreateEventPageState();
}

class _CreateEventPageState extends State<CreateEventPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();

  Uint8List? _coverBytes;
  String? _coverFilename;
  String _coverContentType = 'image/jpeg';

  double? _latitude;
  double? _longitude;
  bool _locating = false;

  DateTime? _startAt;
  String _visibility = 'connections';

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _pickCoverImage(ImageSource source) async {
    final picker = ImagePicker();
    try {
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      final name = picked.name.isNotEmpty ? picked.name : 'event_cover.jpg';
      final lower = name.toLowerCase();
      var ct = 'image/jpeg';
      if (lower.endsWith('.png')) ct = 'image/png';
      if (lower.endsWith('.webp')) ct = 'image/webp';
      if (lower.endsWith('.gif')) ct = 'image/gif';

      setState(() {
        _coverBytes = bytes;
        _coverFilename = name;
        _coverContentType = ct;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not pick cover image.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _pickStartDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _startAt ?? now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _startAt ?? now.add(const Duration(hours: 2)),
      ),
    );
    if (!mounted) return;
    setState(() {
      _startAt = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? 18,
        time?.minute ?? 0,
      );
    });
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Location permission denied.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() {
        _latitude = pos.latitude;
        _longitude = pos.longitude;
        if (_locationController.text.trim().isEmpty) {
          _locationController.text =
              '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
        }
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not fetch current GPS location.'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final provider = context.read<EventsProvider>();
    final created = await provider.createEvent(
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      locationText: _locationController.text.trim(),
      latitude: _latitude,
      longitude: _longitude,
      startAt: _startAt,
      visibility: _visibility,
      publish: true,
      coverBytes: _coverBytes,
      coverFilename: _coverFilename,
      coverContentType: _coverContentType,
    );
    if (!mounted) return;
    if (created != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Event published! Your connections have been notified.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop(created);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage ?? 'Could not publish event.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCreating = context.watch<EventsProvider>().isCreating;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Event'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: BrandSpectrumBar(height: 3),
        ),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Cover image picker
                      GestureDetector(
                        onTap: () => _pickCoverImage(ImageSource.gallery),
                        child: Container(
                          height: 190,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceWhite,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: AppColors.indigoPrimary
                                  .withValues(alpha: 0.25),
                            ),
                            boxShadow: AppColors.softShadow(blur: 16, y: 6),
                          ),
                          child: _coverBytes != null
                              ? Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      _coverBytes!,
                                      fit: BoxFit.cover,
                                    ),
                                    Positioned(
                                      right: 10,
                                      bottom: 10,
                                      child: FilledButton.tonalIcon(
                                        onPressed: () =>
                                            _pickCoverImage(ImageSource.gallery),
                                        icon: const Icon(
                                          Icons.edit_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Change Cover'),
                                      ),
                                    ),
                                  ],
                                )
                              : Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 54,
                                      height: 54,
                                      decoration: BoxDecoration(
                                        color: AppColors.indigoPrimary
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Icon(
                                        Icons.add_photo_alternate_rounded,
                                        color: AppColors.indigoPrimary,
                                        size: 28,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Upload Event Cover Image',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'This image appears on the map & in notifications',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: AppColors.borderLight),
                          boxShadow: AppColors.softShadow(blur: 16, y: 6),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _titleController,
                              decoration: const InputDecoration(
                                labelText: 'Event Title *',
                                hintText: 'e.g. Weekend Music Festival',
                                prefixIcon: Icon(Icons.event_rounded),
                              ),
                              validator: (v) {
                                if ((v ?? '').trim().length < 2) {
                                  return 'Please enter an event title.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _descriptionController,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'Description',
                                hintText: 'Share highlights, agenda, or entry info...',
                                prefixIcon: Icon(Icons.notes_rounded),
                                alignLabelWithHint: true,
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _locationController,
                              decoration: const InputDecoration(
                                labelText: 'Location / Address',
                                hintText: 'Venue name, area, city, or Google Maps link',
                                prefixIcon: Icon(Icons.location_on_outlined),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed:
                                      _locating ? null : _useCurrentLocation,
                                  icon: _locating
                                      ? const SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.my_location_rounded,
                                          size: 17,
                                        ),
                                  label: const Text('Use Current GPS'),
                                ),
                                if (_latitude != null && _longitude != null) ...[
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Pinned (${_latitude!.toStringAsFixed(3)}, ${_longitude!.toStringAsFixed(3)})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: _pickStartDateTime,
                              icon: const Icon(Icons.schedule_rounded, size: 18),
                              label: Text(
                                _startAt == null
                                    ? 'Select Date & Time (Optional)'
                                    : '${_startAt!.day}/${_startAt!.month}/${_startAt!.year} at ${_startAt!.hour.toString().padLeft(2, '0')}:${_startAt!.minute.toString().padLeft(2, '0')}',
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Visibility',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text('Connections Only'),
                                  selected: _visibility == 'connections',
                                  onSelected: (_) => setState(
                                    () => _visibility = 'connections',
                                  ),
                                ),
                                ChoiceChip(
                                  label: const Text('Public'),
                                  selected: _visibility == 'public',
                                  onSelected: (_) => setState(
                                    () => _visibility = 'public',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            BrandButton(
                              label: 'Publish Event & Notify Connections',
                              isLoading: isCreating,
                              onPressed: _submit,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
