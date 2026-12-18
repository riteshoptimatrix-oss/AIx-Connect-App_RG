import 'dart:typed_data';

import '../../../../core/network/api_client.dart';
import '../models/company_media_models.dart';

class CompanyMediaRepository {
  CompanyMediaRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<String?> getAccessToken() => apiClient.secureStorage.getAccessToken();

  Future<CompanyMediaListResult> fetchMyMedia({
    String? mediaType,
    String? contactId,
    bool includeContactAttachments = false,
  }) async {
    final params = <String, String>{};
    if (mediaType != null && mediaType.isNotEmpty && mediaType != 'all') {
      params['media_type'] = mediaType;
    }
    if (contactId != null && contactId.isNotEmpty) {
      params['contact_id'] = contactId;
    }
    if (includeContactAttachments) {
      params['include_contact_attachments'] = 'true';
    }
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/media/my$qs', requiresAuth: true);
    return CompanyMediaListResult.fromJson(json);
  }

  Future<CompanyMediaItemModel> uploadMedia({
    required Uint8List bytes,
    required String filename,
    String title = '',
    String description = '',
    String mediaType = '',
    String visibility = 'network',
    String? contactId,
  }) async {
    final fields = <String, String>{
      'title': title.trim(),
      'description': description.trim(),
      'media_type': mediaType.trim(),
      'visibility': visibility.trim().isNotEmpty ? visibility.trim() : 'network',
    };
    if (contactId != null && contactId.trim().isNotEmpty) {
      fields['contact_id'] = contactId.trim();
    }
    final json = await apiClient.postMultipart(
      '/media/upload',
      files: {
        'file': MultipartFileData(filename: filename, bytes: bytes),
      },
      fields: fields,
      requiresAuth: true,
    );
    return CompanyMediaItemModel.fromJson(json);
  }

  Future<CompanyMediaItemModel> updateMedia(
    String mediaId, {
    String? title,
    String? description,
    String? mediaType,
    String? visibility,
  }) async {
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title.trim();
    if (description != null) body['description'] = description.trim();
    if (mediaType != null) body['media_type'] = mediaType;
    if (visibility != null) body['visibility'] = visibility;

    final encoded = Uri.encodeComponent(mediaId);
    final json = await apiClient.patch(
      '/media/$encoded',
      body: body,
      requiresAuth: true,
    );
    return CompanyMediaItemModel.fromJson(json);
  }

  Future<void> deleteMedia(String mediaId) async {
    final encoded = Uri.encodeComponent(mediaId);
    await apiClient.delete('/media/$encoded', requiresAuth: true);
  }

  Future<PersonCompanyMediaExplorerResult> explorePersonMedia({
    String? ownerUserId,
    String? contactId,
    String? mediaType,
  }) async {
    final params = <String, String>{};
    if (ownerUserId != null && ownerUserId.trim().isNotEmpty) {
      params['owner_user_id'] = ownerUserId.trim();
    }
    if (contactId != null && contactId.trim().isNotEmpty) {
      params['contact_id'] = contactId.trim();
    }
    if (mediaType != null && mediaType.isNotEmpty && mediaType != 'all') {
      params['media_type'] = mediaType;
    }
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final json = await apiClient.get('/media/explorer$qs', requiresAuth: true);
    return PersonCompanyMediaExplorerResult.fromJson(json);
  }
}
