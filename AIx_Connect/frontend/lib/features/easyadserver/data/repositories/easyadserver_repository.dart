import '../../../../core/network/api_client.dart';
import '../../../leadfinder/data/models/leadfinder_models.dart';

class EasyAdServerRepository {
  EasyAdServerRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<UserLeadFinderStatus> fetchStatus() async {
    final json = await apiClient.get(
      '/integrations/easyadserver/status',
      requiresAuth: true,
    );
    return UserLeadFinderStatus.fromJson(json);
  }

  Future<UserLeadFinderSyncResult> syncLeads() async {
    final json = await apiClient.post(
      '/integrations/easyadserver/sync',
      requiresAuth: true,
    );
    return UserLeadFinderSyncResult.fromJson(json);
  }
}
