import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../data/repositories/contacts_repository.dart';
import '../providers/contacts_provider.dart';

class ImportExportContactsPage extends StatefulWidget {
  const ImportExportContactsPage({super.key});

  @override
  State<ImportExportContactsPage> createState() =>
      _ImportExportContactsPageState();
}

class _ImportExportContactsPageState extends State<ImportExportContactsPage> {
  Uint8List? _selectedBytes;
  String? _selectedFilename;
  bool _skipDuplicates = true;
  ContactsImportResult? _lastImportResult;

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Future<void> _pickFile() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'xlsx', 'xlsm'],
      );
      if (files.isEmpty || !mounted) return;

      final picked = files.first;
      final Uint8List bytes = await picked.xFile.readAsBytes();
      if (bytes.isEmpty) {
        _showSnackBar('Selected file is empty or unreadable.', isError: true);
        return;
      }
      if (bytes.length > 10 * 1024 * 1024) {
        _showSnackBar('File exceeds the 10 MB upload limit.', isError: true);
        return;
      }

      setState(() {
        _selectedBytes = bytes;
        _selectedFilename = picked.name;
        _lastImportResult = null;
      });
    } catch (_) {
      _showSnackBar('Could not open file picker.', isError: true);
    }
  }

  Future<void> _uploadAndImport() async {
    final bytes = _selectedBytes;
    final filename = _selectedFilename;
    if (bytes == null || filename == null) return;

    final provider = context.read<ContactsProvider>();
    final result = await provider.importContactsFile(
      bytes: bytes,
      filename: filename,
      skipDuplicates: _skipDuplicates,
    );
    if (!mounted) return;

    if (result == null) {
      _showSnackBar(
        provider.errorMessage ?? 'Import failed. Please check file format.',
        isError: true,
      );
      return;
    }

    setState(() {
      _lastImportResult = result;
    });

    if (result.importedCount > 0) {
      try {
        context.read<DashboardProvider>().loadDashboard(force: true);
      } catch (_) {}
      try {
        context.read<MapProvider>().loadMapContacts(force: true);
      } catch (_) {}
    }

    _showSnackBar(
      'Imported ${result.importedCount} contact(s)'
      '${result.skippedCount > 0 ? ', skipped ${result.skippedCount} duplicate(s)' : ''}.',
    );
  }

  Future<void> _exportContacts(String format) async {
    final provider = context.read<ContactsProvider>();
    final bytes = await provider.exportContactsFile(format: format);
    if (!mounted) return;

    if (bytes == null) {
      _showSnackBar(
        provider.errorMessage ?? 'Could not export contacts.',
        isError: true,
      );
      return;
    }

    try {
      final dir = await getTemporaryDirectory();
      final filename = 'aix_connect_contacts.$format';
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'AIx Connect Contacts ($format)',
          text: 'Exported contacts from AIx Connect',
        ),
      );
    } catch (_) {
      _showSnackBar('Exported bytes ready, but share sheet failed.', isError: true);
    }
  }

  Future<void> _shareSampleCsvTemplate() async {
    const sampleCsv =
        'Full Name,Company,Designation,Phone Numbers,Email,Website,Address,Area,Plot No,Notes\n'
        'Rohan Sharma,Optimatrix Solutions,Director,+919876543210,rohan@optimatrix.in,https://optimatrix.in,"Plot 42, Vatva GIDC, Ahmedabad-382445",Vatva GIDC,Plot 42,VIP Lead\n';
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/aix_connect_sample_contacts.csv');
      await file.writeAsBytes(utf8.encode(sampleCsv), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'AIx Connect Sample Contacts Template',
          text: 'Fill this CSV/Excel template and upload in AIx Connect.',
        ),
      );
    } catch (_) {
      _showSnackBar('Could not prepare sample template.', isError: true);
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
          'Import & Export Contacts',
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Upload & Import Card
                Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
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
                                Icons.upload_file_rounded,
                                color: AppColors.indigoPrimary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Import Contacts (Excel / CSV)',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Upload contacts directly into your account.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: provider.isImporting ? null : _pickFile,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 20,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceWhite,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _selectedFilename != null
                                    ? AppColors.indigoPrimary
                                    : AppColors.borderLight,
                                width: _selectedFilename != null ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  _selectedFilename != null
                                      ? Icons.insert_drive_file_rounded
                                      : Icons.cloud_upload_outlined,
                                  size: 34,
                                  color: AppColors.indigoPrimary,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _selectedFilename ?? 'Tap to Choose .CSV or .XLSX File',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _selectedBytes != null
                                      ? '${(_selectedBytes!.length / 1024).toStringAsFixed(1)} KB ready to import'
                                      : 'Max 10 MB • .csv or .xlsx',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _skipDuplicates,
                          onChanged: provider.isImporting
                              ? null
                              : (val) => setState(() => _skipDuplicates = val),
                          title: const Text(
                            'Skip duplicate contacts',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            'Matches existing Name + Email or Phone',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: (_selectedBytes != null && !provider.isImporting)
                              ? _uploadAndImport
                              : null,
                          icon: provider.isImporting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.upload_rounded, size: 18),
                          label: Text(
                            provider.isImporting
                                ? 'Importing Contacts...'
                                : 'Upload & Import Contacts',
                          ),
                        ),
                        if (_lastImportResult != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.success.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Import Summary: ${_lastImportResult!.importedCount} imported, '
                                  '${_lastImportResult!.skippedCount} skipped, '
                                  '${_lastImportResult!.errorCount} errors',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                if (_lastImportResult!.errors.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  ..._lastImportResult!.errors.take(5).map(
                                    (err) => Text(
                                      '• $err',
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
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // 2. Supported Formats Guide (directly below upload option)
                Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: AppColors.ceruleanAccent,
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Supported Upload Formats',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _FormatBadge(label: '.CSV (Comma-Separated)'),
                            _FormatBadge(label: '.XLSX (Microsoft Excel)'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Accepted Column Headers (first row):',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '• Full Name (Required — or Company)\n'
                          '• Company / Organization\n'
                          '• Designation / Job Title\n'
                          '• Phone Numbers (comma or semicolon separated)\n'
                          '• Email\n'
                          '• Website\n'
                          '• Address (auto-extracts Plot & Area for Map)\n'
                          '• Area, Plot No, Notes',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _shareSampleCsvTemplate,
                          icon: const Icon(Icons.description_outlined, size: 17),
                          label: const Text('Download / Share Sample CSV'),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // 3. Export Contacts Card
                Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.download_rounded,
                                color: AppColors.success,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Export My Contacts',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Download your ${provider.contacts.length} saved contact(s) with Map & QR links.',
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
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: provider.isExporting
                                    ? null
                                    : () => _exportContacts('xlsx'),
                                icon: const Icon(Icons.table_chart_outlined, size: 17),
                                label: const Text('Export Excel (.xlsx)'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: provider.isExporting
                                    ? null
                                    : () => _exportContacts('csv'),
                                icon: const Icon(Icons.grid_on_outlined, size: 17),
                                label: const Text('Export CSV (.csv)'),
                              ),
                            ),
                          ],
                        ),
                      ],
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

class _FormatBadge extends StatelessWidget {
  const _FormatBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.indigoPrimary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.indigoPrimary,
        ),
      ),
    );
  }
}
