import '../../../../core/network/api_client.dart';
import '../models/leadfinder_models.dart';

class LeadFinderRepository {
  LeadFinderRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<UserLeadFinderStatus> fetchStatus() async {
    final json = await apiClient.get(
      '/integrations/leadfinder/status',
      requiresAuth: true,
    );
    return UserLeadFinderStatus.fromJson(json);
  }

  Future<UserLeadFinderSyncResult> syncLeads() async {
    final json = await apiClient.post(
      '/integrations/leadfinder/sync',
      requiresAuth: true,
    );
    return UserLeadFinderSyncResult.fromJson(json);
  }
}
