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

  Future<void> deleteContact(String contactId) async {
    final encodedId = Uri.encodeComponent(contactId);
    await apiClient.delete('/contacts/$encodedId', requiresAuth: true);
  }
}
