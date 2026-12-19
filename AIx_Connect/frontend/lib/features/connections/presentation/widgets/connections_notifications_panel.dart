import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../meetings/presentation/providers/meetings_provider.dart';
import '../../data/models/connection_models.dart';
import '../providers/connections_provider.dart';

Future<void> showConnectionsNotificationsPanel(
  BuildContext context, {
  required Future<void> Function(AppNotificationModel notif)
      onNotificationSelected,
}) {
  context.read<ConnectionsProvider>().loadNotifications(silent: false);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceWhite,
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      var unreadOnly = false;
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final provider = ctx.watch<ConnectionsProvider>();
          final allItems = provider.notifications;
          final filtered = unreadOnly
              ? allItems.where((n) => !n.isRead).toList()
              : allItems;
          final unreadCount = provider.unreadNotificationCount;

          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderLight,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 6),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color:
                                AppColors.indigoPrimary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.notifications_rounded,
                            color: AppColors.indigoPrimary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Notifications',
                                style: TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                unreadCount > 0
                                    ? '$unreadCount unread notification${unreadCount == 1 ? '' : 's'}'
                                    : 'All caught up',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: unreadCount > 0
                                      ? AppColors.indigoPrimary
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: unreadCount > 0
                              ? () => provider.markAllNotificationsRead()
                              : null,
                          icon: const Icon(Icons.done_all_rounded, size: 17),
                          label: const Text('Mark all read'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: Text('All (${allItems.length})'),
                          selected: !unreadOnly,
                          onSelected: (_) =>
                              setSheetState(() => unreadOnly = false),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Unread ($unreadCount)'),
                          selected: unreadOnly,
                          onSelected: (_) =>
                              setSheetState(() => unreadOnly = true),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Refresh notifications',
                          onPressed: provider.isLoadingNotifications
                              ? null
                              : () => provider.loadNotifications(),
                          icon: const Icon(
                            Icons.refresh_rounded,
                            size: 20,
                            color: AppColors.indigoPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 12, color: AppColors.borderLight),
                  Expanded(
                    child: provider.isLoadingNotifications && allItems.isEmpty
                        ? const Center(child: CircularProgressIndicator())
                        : filtered.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.notifications_none_rounded,
                                        size: 46,
                                        color: AppColors.textMuted,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        unreadOnly
                                            ? 'No unread notifications'
                                            : 'No notifications yet',
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'New messages and connection request updates appear here in real time.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 20),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  final item = filtered[idx];
                                  return _NotificationTile(
                                    notification: item,
                                    onTap: () async {
                                      await provider
                                          .markNotificationRead(item.id);
                                      if (!sheetCtx.mounted) return;
                                      Navigator.of(sheetCtx).pop();
                                      await onNotificationSelected(item);
                                    },
                                    onMarkRead: item.isRead
                                        ? null
                                        : () => provider
                                            .markNotificationRead(item.id),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.onTap,
    this.onMarkRead,
  });

  final AppNotificationModel notification;
  final VoidCallback onTap;
  final VoidCallback? onMarkRead;

  (String, Color, IconData) _typeMeta() {
    switch (notification.type) {
      case 'new_message':
        return ('New Message', AppColors.indigoPrimary, Icons.chat_rounded);
      case 'connection_request':
        return (
          'Connection Request',
          AppColors.ceruleanAccent,
          Icons.person_add_alt_1_rounded,
        );
      case 'connection_accepted':
        return ('Accepted', AppColors.success, Icons.check_circle_rounded);
      case 'connection_rejected':
        return ('Declined', AppColors.magentaRose, Icons.cancel_outlined);
      case 'new_event':
        return ('New Event', AppColors.amberGold, Icons.event_rounded);
      case 'meeting_invite':
        return ('Meeting Invite', AppColors.indigoPrimary, Icons.groups_rounded);
      case 'meeting_rsvp':
        return ('Meeting RSVP', AppColors.success, Icons.how_to_reg_rounded);
      case 'meeting_updated':
        return ('Rescheduled', AppColors.warning, Icons.update_rounded);
      case 'meeting_cancelled':
        return ('Cancelled', AppColors.error, Icons.event_busy_rounded);
      default:
        return ('Update', AppColors.textSecondary, Icons.notifications_rounded);
    }
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final (typeLabel, typeColor, typeIcon) = _typeMeta();
    final isUnread = !notification.isRead;
    final resolvedAvatarUrl =
        AppConfig.resolveUrl(notification.senderAvatarUrl);
    final hasAvatarUrl = resolvedAvatarUrl.isNotEmpty;
    final resolvedEventCoverUrl =
        AppConfig.resolveUrl(notification.eventCoverUrl);

    return Material(
      color: isUnread
          ? AppColors.indigoPrimary.withValues(alpha: 0.06)
          : AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isUnread
              ? AppColors.indigoPrimary.withValues(alpha: 0.30)
              : AppColors.borderLight,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: typeColor.withValues(alpha: 0.14),
                    child: hasAvatarUrl
                        ? ClipOval(
                            child: Image.network(
                              resolvedAvatarUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Text(
                                notification.senderName.isNotEmpty
                                    ? notification.senderName[0].toUpperCase()
                                    : 'U',
                                style: TextStyle(
                                  color: typeColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          )
                        : Text(
                            notification.senderName.isNotEmpty
                                ? notification.senderName[0].toUpperCase()
                                : 'U',
                            style: TextStyle(
                              color: typeColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: typeColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Icon(typeIcon, size: 10, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: typeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            typeLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: typeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _formatTimestamp(notification.createdAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const Spacer(),
                        if (isUnread)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.indigoPrimary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      notification.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            isUnread ? FontWeight.w700 : FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (notification.messagePreview.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        notification.messagePreview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (notification.isEventNotification &&
                        (resolvedEventCoverUrl.isNotEmpty ||
                            notification.eventLocation.isNotEmpty)) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.borderLight),
                        ),
                        child: Row(
                          children: [
                            if (resolvedEventCoverUrl.isNotEmpty) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                  resolvedEventCoverUrl,
                                  width: 48,
                                  height: 36,
                                  fit: BoxFit.cover,
                                  cacheWidth: 120,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 48,
                                    height: 36,
                                    color: AppColors.indigoPrimary
                                        .withValues(alpha: 0.12),
                                    child: const Icon(
                                      Icons.event_rounded,
                                      size: 18,
                                      color: AppColors.indigoPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                notification.eventLocation.isNotEmpty
                                    ? notification.eventLocation
                                    : notification.eventTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (notification.isMeetingInviteNotification &&
                        (notification.meetingId?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              backgroundColor:
                                  AppColors.success.withValues(alpha: 0.14),
                              foregroundColor: AppColors.success,
                            ),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                final res = await context
                                    .read<MeetingsProvider>()
                                    .respond(
                                      meetingId: notification.meetingId!,
                                      status: 'ACCEPTED',
                                    );
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      res != null
                                          ? 'Meeting accepted!'
                                          : 'Could not accept meeting.',
                                    ),
                                    backgroundColor: res != null
                                        ? AppColors.success
                                        : AppColors.error,
                                  ),
                                );
                              } on ProviderNotFoundException {
                                // Optional in isolated widget tests
                              }
                            },
                            child: const Text(
                              'Accept',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              foregroundColor: AppColors.error,
                            ),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                final res = await context
                                    .read<MeetingsProvider>()
                                    .respond(
                                      meetingId: notification.meetingId!,
                                      status: 'DECLINED',
                                    );
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      res != null
                                          ? 'Meeting declined.'
                                          : 'Could not decline meeting.',
                                    ),
                                    backgroundColor: res != null
                                        ? AppColors.warning
                                        : AppColors.error,
                                  ),
                                );
                              } on ProviderNotFoundException {
                                // Optional in isolated widget tests
                              }
                            },
                            child: const Text(
                              'Decline',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (notification.senderUsername.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '@${notification.senderUsername}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.indigoPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onMarkRead != null)
                IconButton(
                  tooltip: 'Mark as read',
                  visualDensity: VisualDensity.compact,
                  onPressed: onMarkRead,
                  icon: const Icon(
                    Icons.mark_email_read_outlined,
                    size: 18,
                    color: AppColors.indigoPrimary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
