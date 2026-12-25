import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../contacts/presentation/providers/contacts_provider.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../easyadserver/presentation/providers/easyadserver_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../providers/leadfinder_provider.dart';

LeadFinderProvider? watchLeadFinderProviderSafely(BuildContext context) {
  try {
    return context.watch<LeadFinderProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

LeadFinderProvider? readLeadFinderProviderSafely(BuildContext context) {
  try {
    return context.read<LeadFinderProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Clears cached user-scoped provider data on logout/user switch so a new
/// login always fetches fresh data for that account.
void resetUserSessionProviders(BuildContext context) {
  try {
    context.read<DashboardProvider>().reset();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    context.read<ContactsProvider>().reset();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    context.read<MapProvider>().reset();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    context.read<LeadFinderProvider>().reset();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    context.read<EasyAdServerProvider>().reset();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
}

/// Triggers LeadFinderAgent synchronization, refreshes Dashboard, Contacts,
/// and Map providers, displays feedback, and optionally switches to the Map tab.
Future<bool> triggerLeadFinderLeadsSync(
  BuildContext context, {
  VoidCallback? onOpenMap,
  VoidCallback? onOpenContacts,
}) async {
  final lfProvider = readLeadFinderProviderSafely(context);
  if (lfProvider == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('LeadFinderAgent integration is unavailable.'),
        backgroundColor: AppColors.error,
      ),
    );
    return false;
  }

  if (lfProvider.isSyncing) return false;

  ContactsProvider? contactsProvider;
  MapProvider? mapProvider;
  DashboardProvider? dashboardProvider;
  try {
    contactsProvider = context.read<ContactsProvider>();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    mapProvider = context.read<MapProvider>();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }
  try {
    dashboardProvider = context.read<DashboardProvider>();
  } on ProviderNotFoundException {
    // Optional in isolated widget tests
  }

  void refreshContactsAndMap() {
    contactsProvider?.loadContacts(force: true);
    mapProvider?.loadMapContacts(force: true);
    dashboardProvider?.loadDashboard(force: true);
  }

  final result = await lfProvider.syncLeads(
    onProgressRefresh: refreshContactsAndMap,
  );
  if (!context.mounted) return false;

  if (lfProvider.sessionExpired) {
    await context.read<AuthProvider>().logout();
    if (!context.mounted) return false;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
    return false;
  }

  if (result == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          lfProvider.errorMessage ?? 'Could not synchronize LeadFinderAgent leads.',
        ),
        backgroundColor: AppColors.error,
      ),
    );
    return false;
  }

  final futures = <Future<void>>[];
  if (contactsProvider != null) {
    futures.add(contactsProvider.loadContacts(force: true));
  }
  if (mapProvider != null) {
    futures.add(mapProvider.loadMapContacts(force: true));
  }
  if (dashboardProvider != null) {
    futures.add(dashboardProvider.loadDashboard(force: true));
  }
  await Future.wait(futures);

  if (!context.mounted) return true;

  onOpenMap?.call();

  final baseSummary = result.totalFetched == 0
      ? 'No leads found in LeadFinderAgent account.'
      : 'Synced ${result.totalFetched} LeadFinderAgent lead${result.totalFetched == 1 ? '' : 's'} '
          '(${result.importedCount} new, ${result.updatedCount} updated).';
  final summaryText = result.enrichmentQueuedCount > 0
      ? '$baseSummary Resolving map links via AI & Google Maps...'
      : baseSummary;

  if (result.importedCount > 0 || result.updatedCount > 0) {
    LocalNotificationService.instance.showLeadSyncNotification(
      totalFetched: result.totalFetched,
      importedCount: result.importedCount,
      updatedCount: result.updatedCount,
    );
  }

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(summaryText),
      backgroundColor: AppColors.success,
      action: onOpenContacts != null
          ? SnackBarAction(
              label: 'Contacts',
              textColor: Colors.white,
              onPressed: onOpenContacts,
            )
          : null,
    ),
  );
  return true;
}
