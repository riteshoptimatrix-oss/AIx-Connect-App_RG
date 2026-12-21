import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import '../../../../core/network/api_client.dart';
import '../../../scan_card/data/models/scan_card_models.dart';

class ContactsImportResult {
  const ContactsImportResult({
    required this.importedCount,
    required this.skippedCount,
    required this.errorCount,
    this.errors = const [],
    this.items = const [],
  });

  final int importedCount;
  final int skippedCount;
  final int errorCount;
  final List<String> errors;
  final List<SavedScannedContact> items;

  factory ContactsImportResult.fromJson(Map<String, dynamic> json) {
    final rawErrors = json['errors'];
    final errs = rawErrors is List
        ? rawErrors.map((e) => e.toString()).toList()
        : <String>[];
    final rawItems = json['items'];
    final parsedItems = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(SavedScannedContact.fromJson)
            .toList()
        : <SavedScannedContact>[];
    return ContactsImportResult(
      importedCount: (json['imported_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      errorCount: (json['error_count'] as num?)?.toInt() ?? 0,
      errors: errs,
      items: parsedItems,
    );
  }
}

class ContactsRepository {
  ContactsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<SavedScannedContact>> fetchContacts({
    String? query,
    String? leadSource,
  }) async {
    final params = <String, String>{};
    final cleaned = query?.trim() ?? '';
    if (cleaned.isNotEmpty) {
      params['q'] = cleaned;
    }
    final src = leadSource?.trim() ?? '';
    if (src.isNotEmpty && src != 'all') {
      params['lead_source'] = src;
    }
    final path = params.isEmpty
        ? '/contacts'
        : '/contacts?${Uri(queryParameters: params).query}';

    final json = await apiClient.get(path, requiresAuth: true);
    final rawItems = json['items'];
    if (rawItems is List) {
      return rawItems
          .whereType<Map<String, dynamic>>()
          .map(SavedScannedContact.fromJson)
          .toList();
    }
    return const [];
  }

  Future<SavedScannedContact> createContact({
    required String fullName,
    String company = '',
    String designation = '',
    List<String> phoneNumbers = const [],
    String email = '',
    String website = '',
    String address = '',
    String otherInfo = '',
    String area = '',
    String plotNo = '',
    double? latitude,
    double? longitude,
    String mapUrl = '',
    String? clientRequestId,
  }) async {
    final body = <String, dynamic>{
      'full_name': fullName.trim(),
      'company': company.trim(),
      'designation': designation.trim(),
      'phone_numbers': phoneNumbers,
      'email': email.trim(),
      'website': website.trim(),
      'address': address.trim(),
      'other_info': otherInfo.trim(),
      'area': area.trim(),
      'plot_no': plotNo.trim(),
      'map_url': mapUrl.trim(),
      'latitude': ?latitude,
      'longitude': ?longitude,
      'client_request_id': ?clientRequestId,
    };

    final json = await apiClient.post(
      '/contacts',
      requiresAuth: true,
      body: body,
    );
    return SavedScannedContact.fromJson(json);
  }

  Future<void> deleteContact(String contactId) async {
    final encodedId = Uri.encodeComponent(contactId);
    await apiClient.delete('/contacts/$encodedId', requiresAuth: true);
  }

  Future<ContactsImportResult> importContactsFile({
    required Uint8List bytes,
    required String filename,
    bool skipDuplicates = true,
  }) async {
    final lower = filename.toLowerCase();
    final mediaType = lower.endsWith('.xlsx') || lower.endsWith('.xlsm')
        ? MediaType(
            'application',
            'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          )
        : MediaType('text', 'csv');

    final json = await apiClient.postMultipart(
      '/contacts/import?skip_duplicates=${skipDuplicates ? 'true' : 'false'}',
      files: {
        'file': MultipartFileData(
          filename: filename,
          bytes: bytes,
          contentType: mediaType,
        ),
      },
      requiresAuth: true,
    );
    return ContactsImportResult.fromJson(json);
  }

  Future<Uint8List> exportContactsFile({required String format}) async {
    final fmt = format.toLowerCase() == 'xlsx' ? 'xlsx' : 'csv';
    return apiClient.getBytes('/contacts/export?format=$fmt', requiresAuth: true);
  }
}
