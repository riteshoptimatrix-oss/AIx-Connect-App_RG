import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../../data/models/dashboard_models.dart';
import '../providers/dashboard_provider.dart';
import 'dashboard_section_card.dart';

class LeadFinderSection extends StatelessWidget {
  const LeadFinderSection({
    super.key,
    this.onOpenMap,
    this.onOpenContacts,
  });

  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();
    final lfProvider = watchLeadFinderProviderSafely(context);
    final hasLfAccess = lfProvider?.hasAccess ?? false;
    final isSyncing = lfProvider?.isSyncing ?? false;

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DashboardSectionHeader(
            title: 'LeadFinderAgent Feed',
            icon: Icons.auto_awesome_rounded,
            accentColor: AppColors.magentaRose,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasLfAccess)
                FilledButton.icon(
                  onPressed: isSyncing
                      ? null
                      : () => triggerLeadFinderLeadsSync(
                            context,
                            onOpenMap: onOpenMap,
                            onOpenContacts: onOpenContacts,
                          ),
                  icon: isSyncing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.travel_explore_rounded, size: 17),
                  label: Text(
                    isSyncing ? 'Syncing Leads...' : "LeadFinderAgent's Leads",
                  ),
                ),
              if (provider.leads.isNotEmpty && onOpenMap != null)
                TextButton.icon(
                  onPressed: onOpenMap,
                  icon: const Icon(Icons.map_outlined, size: 16),
                  label: const Text('Map'),
                ),
              if (provider.leads.isNotEmpty && onOpenContacts != null)
                TextButton.icon(
                  onPressed: onOpenContacts,
                  icon: const Icon(Icons.contacts_outlined, size: 16),
                  label: const Text('Contacts'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (provider.isLoading)
            const DashboardLoadingBlock()
          else if (!hasLfAccess && provider.leads.isEmpty)
            const DashboardEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'LeadFinderAgent not enabled',
              subtitle:
                  'Ask Admin to assign your LeadFinderAgent API key to unlock syncing.',
            )
          else if (!provider.leadsAvailable)
            const DashboardEmptyState(
              icon: Icons.hub_outlined,
              title: 'LeadFinderAgent ready to sync',
              subtitle:
                  "Tap LeadFinderAgent's Leads above once Admin activates your integration.",
            )
          else if (provider.leads.isEmpty)
            const DashboardEmptyState(
              icon: Icons.person_search_outlined,
              title: 'No synced leads yet',
              subtitle:
                  "Tap LeadFinderAgent's Leads to import leads directly into Maps & Contacts.",
            )
          else
            Column(
              children: provider.leads.map((lead) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: onOpenMap,
                  leading: CircleAvatar(
                    backgroundColor:
                        AppColors.magentaRose.withValues(alpha: 0.12),
                    child: Text(
                      lead.name.isNotEmpty ? lead.name[0].toUpperCase() : 'L',
                      style: const TextStyle(
                        color: AppColors.magentaRose,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    lead.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    [lead.businessOrRole, lead.area]
                        .where((s) => s.isNotEmpty)
                        .join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: const Chip(
                    label: Text('LeadFinderAgent'),
                    visualDensity: VisualDensity.compact,
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}

class UpcomingMeetingsSection extends StatelessWidget {
  const UpcomingMeetingsSection({super.key});

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day  $hour:$minute';
  }

  void _showMeetingDetails(BuildContext context, MeetingItem meeting) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              meeting.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Scheduled: ${_formatDateTime(meeting.scheduledAt)}',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (meeting.contactName != null &&
                meeting.contactName!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Contact: ${meeting.contactName}',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
            if (meeting.contactDetail != null &&
                meeting.contactDetail!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                meeting.contactDetail!,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DashboardSectionHeader(
            title: 'Upcoming Meetings & Reminders',
            icon: Icons.calendar_today_rounded,
            accentColor: AppColors.indigoPrimary,
          ),
          const SizedBox(height: 12),
          if (provider.isLoading)
            const DashboardLoadingBlock()
          else if (!provider.meetingsAvailable)
            const DashboardEmptyState(
              icon: Icons.event_busy_outlined,
              title: 'Meeting Tracker not connected',
              subtitle:
                  'No meeting tracker endpoint is available on the backend yet.',
            )
          else if (provider.meetings.isEmpty)
            const DashboardEmptyState(
              icon: Icons.event_available_outlined,
              title: 'No upcoming meetings or reminders',
              subtitle:
                  'Scheduled meetings and follow-ups will appear here.',
            )
          else
            Column(
              children: provider.meetings.map((meeting) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    meeting.isReminder
                        ? Icons.notifications_active_outlined
                        : Icons.videocam_outlined,
                    color: AppColors.indigoPrimary,
                  ),
                  title: Text(
                    meeting.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    [
                      _formatDateTime(meeting.scheduledAt),
                      if (meeting.contactName != null &&
                          meeting.contactName!.isNotEmpty)
                        meeting.contactName!,
                    ].join(' • '),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: () => _showMeetingDetails(context, meeting),
                    child: const Text('View'),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}

class EventsAndAlertsSection extends StatelessWidget {
  const EventsAndAlertsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DashboardSectionHeader(
            title: 'Events & Sales Alerts',
            icon: Icons.campaign_outlined,
            accentColor: AppColors.amberGold,
          ),
          const SizedBox(height: 12),
          if (provider.isLoading)
            const DashboardLoadingBlock()
          else if (!provider.eventsAvailable)
            const DashboardEmptyState(
              icon: Icons.event_note_outlined,
              title: 'Event Management not connected',
              subtitle:
                  'No events or sales alerts endpoint is available on the backend yet.',
            )
          else if (provider.events.isEmpty)
            const DashboardEmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'No events or announcements',
              subtitle:
                  'Active events, shop sales announcements, and business updates will appear here.',
            )
          else
            Column(
              children: provider.events.map((event) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.local_offer_outlined,
                    color: AppColors.amberGold,
                  ),
                  title: Text(
                    event.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (event.dateLabel != null &&
                          event.dateLabel!.isNotEmpty)
                        event.dateLabel!,
                      event.description,
                    ].join(' • '),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}

class RecentContactsSection extends StatelessWidget {
  const RecentContactsSection({
    super.key,
    required this.onOpenContacts,
  });

  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardSectionHeader(
            title: 'Recent Contacts & Scans',
            icon: Icons.recent_actors_outlined,
            accentColor: AppColors.ceruleanAccent,
            trailing: TextButton(
              onPressed: onOpenContacts,
              child: const Text('All Contacts'),
            ),
          ),
          const SizedBox(height: 10),
          if (provider.isLoading)
            const DashboardLoadingBlock()
          else if (!provider.recentContactsAvailable)
            const DashboardEmptyState(
              icon: Icons.contacts_outlined,
              title: 'Contacts API not connected',
              subtitle:
                  'Recent contacts and scanned cards will appear once the contacts backend is available.',
            )
          else if (provider.recentContacts.isEmpty)
            const DashboardEmptyState(
              icon: Icons.person_add_alt_1_outlined,
              title: 'No recent contacts or scans',
              subtitle:
                  'Add a contact or scan a visiting card to see it here.',
            )
          else
            Column(
              children: provider.recentContacts.map((contact) {
                final date = contact.addedAt.toLocal();
                final dateLabel =
                    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: onOpenContacts,
                  leading: Icon(
                    contact.isScannedCard
                        ? Icons.document_scanner_outlined
                        : Icons.person_outline_rounded,
                    color: AppColors.ceruleanAccent,
                  ),
                  title: Text(
                    contact.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${contact.businessOrProfession} • $dateLabel',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textMuted,
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}

class AreaPlotSnapshotSection extends StatelessWidget {
  const AreaPlotSnapshotSection({
    super.key,
    required this.onOpenMap,
  });

  final void Function(String? areaFilter) onOpenMap;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardSectionHeader(
            title: 'Area / Plot Snapshot',
            icon: Icons.location_on_outlined,
            accentColor: AppColors.success,
            trailing: TextButton.icon(
              onPressed: () => onOpenMap(null),
              icon: const Icon(Icons.map_outlined, size: 17),
              label: const Text('Open Map'),
            ),
          ),
          const SizedBox(height: 10),
          if (provider.isLoading)
            const DashboardLoadingBlock()
          else if (!provider.areasAvailable)
            const DashboardEmptyState(
              icon: Icons.map_outlined,
              title: 'Area snapshot API not connected',
              subtitle:
                  'Area-wise lead distribution will appear once location analytics are available.',
            )
          else if (provider.areas.isEmpty)
            const DashboardEmptyState(
              icon: Icons.layers_clear_outlined,
              title: 'No area lead data yet',
              subtitle:
                  'Lead distribution by area or location will appear here.',
            )
          else
            Column(
              children: provider.areas.map((area) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => onOpenMap(area.areaName),
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.place_outlined,
                      size: 18,
                      color: AppColors.success,
                    ),
                  ),
                  title: Text(
                    area.areaName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: area.plots.isNotEmpty
                      ? Text(
                          area.plots
                              .take(3)
                              .map((p) => '${p.plotNo} (${p.leadCount})')
                              .join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        )
                      : null,
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${area.leadCount} leads',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}
