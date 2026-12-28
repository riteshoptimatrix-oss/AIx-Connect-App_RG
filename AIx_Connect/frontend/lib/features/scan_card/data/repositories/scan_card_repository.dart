import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import '../../../../core/network/api_client.dart';
import '../models/scan_card_models.dart';

class ScanCardRepository {
  ScanCardRepository({required this.apiClient});

  final ApiClient apiClient;

  MediaType _mediaTypeForFilename(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    if (lower.endsWith('.bmp')) return MediaType('image', 'bmp');
    if (lower.endsWith('.tif') || lower.endsWith('.tiff')) {
      return MediaType('image', 'tiff');
    }
    return MediaType('image', 'jpeg');
  }

  Future<ScanCardExtractResult> scanCard({
    required Uint8List frontBytes,
    required String frontFilename,
    Uint8List? backBytes,
    String? backFilename,
    bool autoCrop = false,
    bool frontAlreadyCropped = false,
    bool backAlreadyCropped = false,
  }) async {
    final files = <String, MultipartFileData>{
      'front_image': MultipartFileData(
        filename: frontFilename,
        bytes: frontBytes,
        contentType: _mediaTypeForFilename(frontFilename),
      ),
    };

    if (backBytes != null && backFilename != null && backFilename.isNotEmpty) {
      files['back_image'] = MultipartFileData(
        filename: backFilename,
        bytes: backBytes,
        contentType: _mediaTypeForFilename(backFilename),
      );
    }

    final json = await apiClient.postMultipart(
      '/scan-card',
      files: files,
      fields: {
        'auto_crop': autoCrop ? 'true' : 'false',
        'front_already_cropped': frontAlreadyCropped ? 'true' : 'false',
        'back_already_cropped': backAlreadyCropped ? 'true' : 'false',
      },
      requiresAuth: true,
    );
    return ScanCardExtractResult.fromJson(json);
  }

  Future<ScanCardExtractResult> parseCardText({
    required List<String> frontLines,
    List<String> backLines = const [],
  }) async {
    final json = await apiClient.post(
      '/scan-card/parse-text',
      requiresAuth: true,
      body: {
        'front_lines': frontLines,
        'back_lines': backLines,
      },
    );
    return ScanCardExtractResult.fromJson(json);
  }

  Future<SavedScannedContact> saveContact({
    required String fullName,
    required String company,
    required String designation,
    required List<String> phoneNumbers,
    required String email,
    required String website,
    required String address,
    required String otherInfo,
    String area = '',
    String plotNo = '',
    required String rawFrontText,
    required String rawBackText,
    String? clientRequestId,
  }) async {
    final json = await apiClient.post(
      '/scan-card/save',
      requiresAuth: true,
      body: {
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
        'raw_front_text': rawFrontText,
        'raw_back_text': rawBackText,
        'client_request_id': ?clientRequestId,
      },
    );
    return SavedScannedContact.fromJson(json);
  }

  Future<SavedScannedContact> updateContact({
    required String contactId,
    required String fullName,
    required String company,
    required String designation,
    required List<String> phoneNumbers,
    required String email,
    required String website,
    required String address,
    required String otherInfo,
    String area = '',
    String plotNo = '',
  }) async {
    final encodedId = Uri.encodeComponent(contactId);
    final json = await apiClient.put(
      '/scan-card/$encodedId',
      requiresAuth: true,
      body: {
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
      },
    );
    return SavedScannedContact.fromJson(json);
  }

  Future<({bool isDuplicate, String matchReason, SavedScannedContact? existing})>
      checkDuplicateContact({
    required String email,
    required List<String> phoneNumbers,
  }) async {
    final json = await apiClient.post(
      '/scan-card/check-duplicate',
      requiresAuth: true,
      body: {
        'email': email.trim(),
        'phone_numbers': phoneNumbers,
      },
    );
    final isDup = json['is_duplicate'] as bool? ?? false;
    final reason = (json['match_reason'] ?? '').toString();
    final existingJson = json['existing_contact'];
    final existing = existingJson is Map<String, dynamic>
        ? SavedScannedContact.fromJson(existingJson)
        : null;
    return (isDuplicate: isDup, matchReason: reason, existing: existing);
  }

  Future<SavedScannedContact> uploadCardImage({
    required String contactId,
    required Uint8List bytes,
    required String filename,
  }) async {
    final encodedId = Uri.encodeComponent(contactId);
    final json = await apiClient.postMultipart(
      '/scan-card/$encodedId/card-image',
      files: {
        'card_image': MultipartFileData(
          filename: filename,
          bytes: bytes,
          contentType: _mediaTypeForFilename(filename),
        ),
      },
      requiresAuth: true,
    );
    return SavedScannedContact.fromJson(json);
  }
}
