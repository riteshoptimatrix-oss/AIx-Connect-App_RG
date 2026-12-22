import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../contacts/presentation/providers/contacts_provider.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../providers/easyadserver_provider.dart';

EasyAdServerProvider? watchEasyAdServerProviderSafely(BuildContext context) {
  try {
    return context.watch<EasyAdServerProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

EasyAdServerProvider? readEasyAdServerProviderSafely(BuildContext context) {
  try {
    return context.read<EasyAdServerProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

Future<bool> triggerEasyAdServerLeadsSync(
  BuildContext context, {
  VoidCallback? onOpenMap,
  VoidCallback? onOpenContacts,
}) async {
  final easProvider = readEasyAdServerProviderSafely(context);
  if (easProvider == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('EasyAdServer integration is unavailable.'),
        backgroundColor: AppColors.error,
      ),
    );
    return false;
  }

  if (easProvider.isSyncing) return false;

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

  final result = await easProvider.syncLeads();
  if (!context.mounted) return false;

  if (easProvider.sessionExpired) {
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
          easProvider.errorMessage ?? 'Could not synchronize EasyAdServer leads.',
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

  final summaryText = result.totalFetched == 0
      ? 'No leads found in EasyAdServer account.'
      : 'Synced ${result.totalFetched} EasyAdServer lead${result.totalFetched == 1 ? '' : 's'} '
          '(${result.importedCount} new, ${result.updatedCount} updated).';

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
