import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../auth/presentation/widgets/brand_button.dart';
import '../../../auth/presentation/widgets/brand_text_field.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../providers/contacts_provider.dart';

class AddContactPage extends StatefulWidget {
  const AddContactPage({super.key, this.tileProvider});

  final TileProvider? tileProvider;

  @override
  State<AddContactPage> createState() => _AddContactPageState();
}

class _AddContactPageState extends State<AddContactPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _companyController = TextEditingController();
  final TextEditingController _designationController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _websiteController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _areaController = TextEditingController();
  final TextEditingController _plotNoController = TextEditingController();
  final TextEditingController _mapUrlController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final List<TextEditingController> _phoneControllers = [
    TextEditingController(),
  ];

  LatLng? _pickedPin;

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
    _mapUrlController.dispose();
    _notesController.dispose();
    for (final c in _phoneControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPinOnMap() async {
    LatLng initialCenter = _pickedPin ?? MapProvider.fallbackMapCenter;
    try {
      final mapPos = context.read<MapProvider>().userPosition;
      if (_pickedPin == null && mapPos != null) {
        initialCenter = mapPos;
      }
    } catch (_) {}

    final selected = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute<LatLng>(
        builder: (_) => _MapPinPickerPage(
          initialCenter: initialCenter,
          initialPin: _pickedPin,
          tileProvider: widget.tileProvider,
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _pickedPin = selected);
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

    final provider = context.read<ContactsProvider>();
    final created = await provider.addManualContact(
      fullName: _nameController.text,
      company: _companyController.text,
      designation: _designationController.text,
      phoneNumbers: phones,
      email: _emailController.text,
      website: _websiteController.text,
      address: _addressController.text,
      otherInfo: _notesController.text,
      area: _areaController.text,
      plotNo: _plotNoController.text,
      latitude: _pickedPin?.latitude,
      longitude: _pickedPin?.longitude,
      mapUrl: _mapUrlController.text,
    );

    if (!mounted) return;

    if (provider.sessionExpired) {
      await context.read<AuthProvider>().logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        (_) => false,
      );
      return;
    }

    if (created != null) {
      try {
        context.read<DashboardProvider>().loadDashboard(force: true);
      } catch (_) {}
      try {
        await context.read<MapProvider>().loadMapContacts(force: true);
      } catch (_) {}

      if (!mounted) return;
      Navigator.of(context).pop<SavedScannedContact>(created);
    } else if (provider.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage!),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ContactsProvider>();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Add Contact Manually',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: BrandBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Material(
              color: AppColors.surfaceWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: AppColors.borderLight),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Enter contact and location details. If you enter an address, the app will also auto-extract Area, Plot No., and place a pin on the Map.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      BrandTextField(
                        controller: _nameController,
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
                        controller: _companyController,
                        label: 'Company Name',
                        hintText: 'Enter company name',
                        prefixIcon: Icons.business_outlined,
                      ),
                      const SizedBox(height: 14),
                      BrandTextField(
                        controller: _designationController,
                        label: 'Job Title / Designation',
                        hintText: 'e.g. Founder, Director',
                        prefixIcon: Icons.work_outline_rounded,
                      ),
                      const SizedBox(height: 14),
                      BrandTextField(
                        controller: _emailController,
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
                            onPressed: () {
                              setState(() {
                                _phoneControllers.add(TextEditingController());
                              });
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add Phone'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ...List.generate(_phoneControllers.length, (index) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextFormField(
                            controller: _phoneControllers[index],
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              hintText: '+91 9876543210',
                              prefixIcon: const Icon(
                                Icons.phone_outlined,
                                size: 20,
                                color: AppColors.textSecondary,
                              ),
                              suffixIcon: _phoneControllers.length > 1
                                  ? IconButton(
                                      tooltip: 'Remove phone',
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: AppColors.error,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          final removed =
                                              _phoneControllers.removeAt(index);
                                          removed.dispose();
                                        });
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 6),
                      BrandTextField(
                        controller: _websiteController,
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
                        controller: _addressController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          hintText: 'Plot No., Street, Area, City, PIN',
                          prefixIcon: Icon(
                            Icons.location_on_outlined,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      BrandTextField(
                        controller: _areaController,
                        label: 'Area / Locality (Optional)',
                        hintText: 'Auto-detected from address if left blank',
                        prefixIcon: Icons.location_city_rounded,
                      ),
                      const SizedBox(height: 14),
                      BrandTextField(
                        controller: _plotNoController,
                        label: 'Plot / Unit No. (Optional)',
                        hintText: 'e.g. Plot 42, 409',
                        prefixIcon: Icons.pin_drop_outlined,
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.borderLight),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.place_outlined,
                              color: AppColors.indigoPrimary,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Map Pin Coordinates',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    _pickedPin != null
                                        ? '${_pickedPin!.latitude.toStringAsFixed(5)}, ${_pickedPin!.longitude.toStringAsFixed(5)}'
                                        : 'Auto-geocoded from address, or pick manually',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_pickedPin != null)
                              IconButton(
                                tooltip: 'Clear pin',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () =>
                                    setState(() => _pickedPin = null),
                              ),
                            TextButton(
                              onPressed: _pickPinOnMap,
                              child: Text(
                                _pickedPin == null ? 'Pick on Map' : 'Change',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      BrandTextField(
                        controller: _mapUrlController,
                        label: 'Google Maps Link (Optional)',
                        hintText: 'https://www.google.com/maps/...',
                        prefixIcon: Icons.map_outlined,
                        keyboardType: TextInputType.url,
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return null;
                          if (!text.toLowerCase().startsWith('http://') &&
                              !text.toLowerCase().startsWith('https://')) {
                            return 'Map link must start with http:// or https://';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Notes',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _notesController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: 'Business requirements, notes, etc.',
                          prefixIcon: Icon(
                            Icons.notes_rounded,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      BrandButton(
                        label: 'Save Contact',
                        isLoading: provider.isSaving,
                        onPressed: provider.isSaving ? null : _saveContact,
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

class _MapPinPickerPage extends StatefulWidget {
  const _MapPinPickerPage({
    required this.initialCenter,
    this.initialPin,
    this.tileProvider,
  });

  final LatLng initialCenter;
  final LatLng? initialPin;
  final TileProvider? tileProvider;

  @override
  State<_MapPinPickerPage> createState() => _MapPinPickerPageState();
}

class _MapPinPickerPageState extends State<_MapPinPickerPage> {
  late LatLng _selectedPin;

  @override
  void initState() {
    super.initState();
    _selectedPin = widget.initialPin ?? widget.initialCenter;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Tap Map to Pick Location',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_selectedPin),
            child: const Text(
              'Confirm',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: _selectedPin,
              initialZoom: 13.5,
              onTap: (_, latLng) => setState(() => _selectedPin = latLng),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.aixconnect.app',
                tileProvider: widget.tileProvider ?? NetworkTileProvider(),
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _selectedPin,
                    width: 44,
                    height: 44,
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.magentaRose,
                      size: 40,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              top: false,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(16),
                color: AppColors.surfaceWhite,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Selected: ${_selectedPin.latitude.toStringAsFixed(5)}, ${_selectedPin.longitude.toStringAsFixed(5)}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(context).pop(_selectedPin),
                        child: const Text('Use Pin'),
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
