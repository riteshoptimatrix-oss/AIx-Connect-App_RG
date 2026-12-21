import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../providers/dashboard_provider.dart';
import 'dashboard_section_card.dart';

class QuickActionsSection extends StatelessWidget {
  const QuickActionsSection({
    super.key,
    required this.onScanCardTap,
    this.onOpenMapTab,
    this.onOpenContactsTab,
  });

  final VoidCallback onScanCardTap;
  final VoidCallback? onOpenMapTab;
  final VoidCallback? onOpenContactsTab;

  Future<void> _handleImportContacts(BuildContext context) async {
    final result = await context.read<DashboardProvider>().importContacts();
    if (!context.mounted) return;

    if (!result.isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Contact import backend endpoint is not available yet.',
          ),
        ),
      );
      return;
    }

    if (result.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage!),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Contacts imported successfully.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _handleShareConnectLink(BuildContext context) async {
    final user = context.read<AuthProvider>().user;
    if (user == null || user.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in required to share your Connect Link.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final connectLink = 'https://aixconnect.app/connect/${user.id}';
    await Clipboard.setData(ClipboardData(text: connectLink));
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Connect Link copied: $connectLink'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lfProvider = watchLeadFinderProviderSafely(context);
    final isSyncingLeads = lfProvider?.isSyncing ?? false;

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DashboardSectionHeader(
            title: 'Quick Actions',
            icon: Icons.bolt_rounded,
            accentColor: AppColors.amberGold,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final buttons = [
                _ActionTile(
                  icon: Icons.document_scanner_outlined,
                  label: 'Scan Visiting Card',
                  color: AppColors.magentaRose,
                  onTap: onScanCardTap,
                ),
                _ActionTile(
                  icon: Icons.travel_explore_rounded,
                  label: "LeadFinderAgent's Leads",
                  color: AppColors.indigoPrimary,
                  isLoading: isSyncingLeads,
                  onTap: isSyncingLeads
                      ? () {}
                      : () => triggerLeadFinderLeadsSync(
                            context,
                            onOpenMap: onOpenMapTab,
                            onOpenContacts: onOpenContactsTab,
                          ),
                ),
                _ActionTile(
                  icon: Icons.file_upload_outlined,
                  label: 'Import Contacts',
                  color: AppColors.indigoPrimary,
                  onTap: () => _handleImportContacts(context),
                ),
                _ActionTile(
                  icon: Icons.share_outlined,
                  label: 'Share Connect Link',
                  color: AppColors.ceruleanAccent,
                  onTap: () => _handleShareConnectLink(context),
                ),
              ];

              if (maxW < 280) {
                return Column(
                  children: buttons
                      .map(
                        (b) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: b,
                        ),
                      )
                      .toList(),
                );
              }

              if (maxW < 620) {
                return Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: buttons[0]),
                          const SizedBox(width: 10),
                          Expanded(child: buttons[1]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: buttons[2]),
                          const SizedBox(width: 10),
                          Expanded(child: buttons[3]),
                        ],
                      ),
                    ),
                  ],
                );
              }

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: buttons[0]),
                    const SizedBox(width: 10),
                    Expanded(child: buttons[1]),
                    const SizedBox(width: 10),
                    Expanded(child: buttons[2]),
                    const SizedBox(width: 10),
                    Expanded(child: buttons[3]),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSubtle,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: isLoading
                    ? Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: color,
                          ),
                        ),
                      )
                    : Icon(icon, color: color, size: 21),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
