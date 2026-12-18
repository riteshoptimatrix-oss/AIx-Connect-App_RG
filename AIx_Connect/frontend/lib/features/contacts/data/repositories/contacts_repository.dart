import '../../../../core/network/api_client.dart';
import '../../../scan_card/data/models/scan_card_models.dart';

class ContactsRepository {
  ContactsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<SavedScannedContact>> fetchContacts({String? query}) async {
    final cleaned = query?.trim() ?? '';
    final path = cleaned.isEmpty
        ? '/contacts'
        : '/contacts?q=${Uri.encodeQueryComponent(cleaned)}';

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
}
