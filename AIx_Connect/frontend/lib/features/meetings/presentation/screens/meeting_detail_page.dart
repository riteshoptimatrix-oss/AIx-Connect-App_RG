import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../../data/models/meeting_models.dart';
import '../providers/meetings_provider.dart';

class MeetingDetailPage extends StatefulWidget {
  const MeetingDetailPage({super.key, this.meeting, this.meetingId});

  final MeetingModel? meeting;
  final String? meetingId;

  @override
  State<MeetingDetailPage> createState() => _MeetingDetailPageState();
}

class _MeetingDetailPageState extends State<MeetingDetailPage> {
  MeetingModel? _meeting;
  bool _loading = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _meeting = widget.meeting;
    final id = widget.meeting?.id ?? widget.meetingId;
    if (id != null && id.isNotEmpty) {
      _refresh(id);
    }
  }

  Future<void> _refresh(String id) async {
    setState(() => _loading = _meeting == null);
    final detail = await context.read<MeetingsProvider>().fetchDetail(id);
    if (!mounted) return;
    setState(() {
      if (detail != null) _meeting = detail;
      _loading = false;
    });
  }

  String _formatDateTime(DateTime dt) {
    final l = dt.toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final ap = l.hour >= 12 ? 'PM' : 'AM';
    final m = l.minute.toString().padLeft(2, '0');
    return '${months[l.month - 1]} ${l.day}, ${l.year} • $h:$m $ap';
  }

  Future<void> _respond(String status) async {
    final meeting = _meeting;
    if (meeting == null || _busy) return;
    setState(() => _busy = true);
    final updated = await context
        .read<MeetingsProvider>()
        .respond(meetingId: meeting.id, status: status);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (updated != null) _meeting = updated;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updated != null
              ? 'Invitation ${status == 'ACCEPTED' ? 'accepted' : 'declined'}.'
              : (context.read<MeetingsProvider>().errorMessage ??
                  'Could not update response.'),
        ),
        backgroundColor: updated != null ? AppColors.success : AppColors.error,
      ),
    );
  }

  Future<void> _cancelMeeting() async {
    final meeting = _meeting;
    if (meeting == null || _busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Cancel Meeting'),
        content: Text(
          'Cancel "${meeting.title}"? All invited participants will be notified.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('Cancel Meeting'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    final updated =
        await context.read<MeetingsProvider>().cancelMeeting(meeting.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (updated != null) _meeting = updated;
    });
  }

  Future<void> _openInviteMoreSheet() async {
    final meeting = _meeting;
    if (meeting == null) return;
    final connProvider = context.read<ConnectionsProvider>();
    if (connProvider.connections.isEmpty) {
      await connProvider.refreshAll();
    }
    if (!mounted) return;
    final alreadyInvited = meeting.participants.map((p) => p.userId).toSet();
    final eligible = connProvider.connections
        .where((c) => !alreadyInvited.contains(c.user.id))
        .toList();

    if (eligible.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All eligible connections are already invited.'),
        ),
      );
      return;
    }

    final selected = <String>{};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Invite More Connections',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setSheet(() {
                        if (selected.length == eligible.length) {
                          selected.clear();
                        } else {
                          selected.addAll(eligible.map((c) => c.user.id));
                        }
                      }),
                      child: Text(
                        selected.length == eligible.length
                            ? 'Clear'
                            : 'Select All',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: eligible.length,
                    itemBuilder: (_, i) {
                      final u = eligible[i].user;
                      final isSel = selected.contains(u.id);
                      return CheckboxListTile(
                        value: isSel,
                        title: Text(u.fullName),
                        subtitle: u.username.isNotEmpty
                            ? Text('@${u.username}')
                            : null,
                        onChanged: (v) => setSheet(() {
                          if (v == true) {
                            selected.add(u.id);
                          } else {
                            selected.remove(u.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () async {
                          Navigator.of(sheetCtx).pop();
                          final updated = await context
                              .read<MeetingsProvider>()
                              .inviteMore(
                                meetingId: meeting.id,
                                invitedUserIds: selected.toList(),
                              );
                          if (!mounted || updated == null) return;
                          setState(() => _meeting = updated);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Invitations sent!'),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        },
                  child: Text('Invite (${selected.length})'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLocationOrLink(MeetingModel meeting) async {
    final raw = meeting.locationOrLink.trim();
    if (raw.isEmpty) return;
    final uri = raw.startsWith('http://') || raw.startsWith('https://')
        ? Uri.parse(raw)
        : Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(raw)}',
          );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'ACCEPTED':
        return AppColors.success;
      case 'DECLINED':
        return AppColors.error;
      default:
        return AppColors.warning;
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _meeting;
    return Scaffold(
      appBar: AppBar(
        title: Text(m?.title ?? 'Meeting Details'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: BrandSpectrumBar(height: 3),
        ),
        actions: [
          if (m != null && m.isHost && !m.isCancelled)
            IconButton(
              tooltip: 'Cancel meeting',
              onPressed: _busy ? null : _cancelMeeting,
              icon: const Icon(
                Icons.cancel_outlined,
                color: AppColors.error,
              ),
            ),
        ],
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : m == null
                  ? const Center(child: Text('Meeting not found.'))
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceWhite,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: AppColors.borderLight,
                                  ),
                                  boxShadow:
                                      AppColors.softShadow(blur: 18, y: 6),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        _badge(
                                          m.isOnline ? 'Online' : 'In-Person',
                                          m.isOnline
                                              ? AppColors.ceruleanAccent
                                              : AppColors.magentaRose,
                                        ),
                                        if (m.isCancelled)
                                          _badge('Cancelled', AppColors.error)
                                        else if (m.status == 'rescheduled')
                                          _badge(
                                            'Rescheduled',
                                            AppColors.warning,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      m.title,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Hosted by ${m.hostName}',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.indigoPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.schedule_rounded,
                                          size: 18,
                                          color: AppColors.indigoPrimary,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${_formatDateTime(m.scheduledAt)} (${m.durationMinutes} min)',
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (m.locationOrLink.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Icon(
                                            m.isOnline
                                                ? Icons.videocam_rounded
                                                : Icons.location_on_rounded,
                                            size: 18,
                                            color: AppColors.ceruleanAccent,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              m.locationOrLink,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      OutlinedButton.icon(
                                        onPressed: () => _openLocationOrLink(m),
                                        icon: Icon(
                                          m.isOnline
                                              ? Icons.open_in_new_rounded
                                              : Icons.directions_rounded,
                                          size: 17,
                                        ),
                                        label: Text(
                                          m.isOnline
                                              ? 'Join Meeting Link'
                                              : 'Open Location',
                                        ),
                                      ),
                                    ],
                                    if (m.description.isNotEmpty) ...[
                                      const SizedBox(height: 14),
                                      const Divider(),
                                      const SizedBox(height: 10),
                                      Text(
                                        m.description,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          color: AppColors.textSecondary,
                                          height: 1.45,
                                        ),
                                      ),
                                    ],
                                    if (!m.isHost && !m.isCancelled) ...[
                                      const SizedBox(height: 18),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: FilledButton.icon(
                                              onPressed: _busy ||
                                                      m.myInvitationStatus ==
                                                          'ACCEPTED'
                                                  ? null
                                                  : () => _respond('ACCEPTED'),
                                              style: FilledButton.styleFrom(
                                                backgroundColor:
                                                    AppColors.success,
                                              ),
                                              icon: const Icon(
                                                Icons.check_rounded,
                                                size: 18,
                                              ),
                                              label: Text(
                                                m.myInvitationStatus ==
                                                        'ACCEPTED'
                                                    ? 'Accepted'
                                                    : 'Accept',
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: _busy ||
                                                      m.myInvitationStatus ==
                                                          'DECLINED'
                                                  ? null
                                                  : () => _respond('DECLINED'),
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 18,
                                                color: AppColors.error,
                                              ),
                                              label: Text(
                                                m.myInvitationStatus ==
                                                        'DECLINED'
                                                    ? 'Declined'
                                                    : 'Decline',
                                                style: const TextStyle(
                                                  color: AppColors.error,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceWhite,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: AppColors.borderLight,
                                  ),
                                  boxShadow:
                                      AppColors.softShadow(blur: 16, y: 6),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Participants',
                                            style: TextStyle(
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        if (m.isHost && !m.isCancelled)
                                          TextButton.icon(
                                            onPressed: _openInviteMoreSheet,
                                            icon: const Icon(
                                              Icons.person_add_alt_1_rounded,
                                              size: 17,
                                            ),
                                            label: const Text('Invite More'),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        _badge(
                                          'Accepted: ${m.acceptedCount}',
                                          AppColors.success,
                                        ),
                                        _badge(
                                          'Pending: ${m.pendingCount}',
                                          AppColors.warning,
                                        ),
                                        _badge(
                                          'Declined: ${m.declinedCount}',
                                          AppColors.error,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    if (m.participants.isEmpty)
                                      const Text(
                                        'No connections invited yet.',
                                        style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 13.5,
                                        ),
                                      )
                                    else
                                      ...m.participants.map((p) {
                                        final av = AppConfig.resolveUrl(
                                          p.avatarUrl,
                                        );
                                        final sc = _statusColor(p.status);
                                        return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: CircleAvatar(
                                            backgroundColor:
                                                sc.withValues(alpha: 0.14),
                                            child: av.isNotEmpty
                                                ? ClipOval(
                                                    child: Image.network(
                                                      av,
                                                      width: 40,
                                                      height: 40,
                                                      fit: BoxFit.cover,
                                                      errorBuilder:
                                                          (_, _, _) => Text(
                                                        p.fullName.isNotEmpty
                                                            ? p.fullName[0]
                                                                .toUpperCase()
                                                            : 'U',
                                                      ),
                                                    ),
                                                  )
                                                : Text(
                                                    p.fullName.isNotEmpty
                                                        ? p.fullName[0]
                                                            .toUpperCase()
                                                        : 'U',
                                                  ),
                                          ),
                                          title: Text(
                                            p.fullName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          subtitle: p.username.isNotEmpty
                                              ? Text('@${p.username}')
                                              : null,
                                          trailing: _badge(p.status, sc),
                                        );
                                      }),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
