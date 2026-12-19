import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../data/models/meeting_models.dart';
import '../providers/meetings_provider.dart';
import 'create_meeting_page.dart';
import 'meeting_detail_page.dart';

class MeetingsPage extends StatefulWidget {
  const MeetingsPage({super.key});

  @override
  State<MeetingsPage> createState() => _MeetingsPageState();
}

class _MeetingsPageState extends State<MeetingsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<MeetingsProvider>().loadMeetings();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MeetingsProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Meeting Management'),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: 'All (${provider.meetings.length})'),
            Tab(text: 'Hosting (${provider.hostedMeetings.length})'),
            Tab(text: 'Invited (${provider.invitedMeetings.length})'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh meetings',
            onPressed:
                provider.isLoading ? null : () => provider.loadMeetings(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CreateMeetingPage()),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Schedule Meeting'),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: provider.isLoading && provider.meetings.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildList(provider.meetings, provider),
                    _buildList(provider.hostedMeetings, provider),
                    _buildList(provider.invitedMeetings, provider),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildList(List<MeetingModel> items, MeetingsProvider provider) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.groups_rounded,
                size: 48,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 12),
              const Text(
                'No meetings here yet',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Schedule a meeting and automatically invite your connections.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => provider.loadMeetings(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) {
          final m = items[i];
          final l = m.scheduledAt.toLocal();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Material(
                color: AppColors.surfaceWhite,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MeetingDetailPage(meeting: m),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.borderLight),
                      boxShadow: AppColors.softShadow(blur: 14, y: 5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                m.title,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (m.isCancelled
                                        ? AppColors.error
                                        : m.isHost
                                            ? AppColors.indigoPrimary
                                            : AppColors.ceruleanAccent)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                m.isCancelled
                                    ? 'Cancelled'
                                    : m.isHost
                                        ? 'Hosting'
                                        : (m.myInvitationStatus ?? 'Invited'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: m.isCancelled
                                      ? AppColors.error
                                      : m.isHost
                                          ? AppColors.indigoPrimary
                                          : AppColors.ceruleanAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${l.day}/${l.month}/${l.year} at ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')} • ${m.durationMinutes} min',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${m.acceptedCount} accepted • ${m.pendingCount} pending • ${m.declinedCount} declined',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.indigoPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
