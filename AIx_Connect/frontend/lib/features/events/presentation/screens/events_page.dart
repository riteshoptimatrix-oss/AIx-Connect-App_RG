import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/auth_network_image.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../data/models/event_models.dart';
import '../providers/events_provider.dart';
import 'create_event_page.dart';
import 'event_detail_page.dart';

class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EventsProvider>().loadEvents();
    });
  }

  Future<void> _openCreateEvent() async {
    await Navigator.of(context).push<EventModel?>(
      MaterialPageRoute<EventModel?>(builder: (_) => const CreateEventPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EventsProvider>();
    final events = provider.events;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Event Management'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: BrandSpectrumBar(height: 3),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh events',
            onPressed: provider.isLoading ? null : () => provider.loadEvents(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateEvent,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Create Event'),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: provider.isLoading && events.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : events.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: AppColors.indigoPrimary
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: const Icon(
                                Icons.event_available_rounded,
                                size: 36,
                                color: AppColors.indigoPrimary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No events published yet',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Create an event with a cover image to notify your connections and show it on the map.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: _openCreateEvent,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Create First Event'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => provider.loadEvents(),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                        itemCount: events.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (_, index) {
                          final event = events[index];
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 760),
                              child: _EventFeedCard(
                                event: event,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        EventDetailPage(event: event),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ),
    );
  }
}

class _EventFeedCard extends StatelessWidget {
  const _EventFeedCard({required this.event, required this.onTap});

  final EventModel event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final coverUrl = AppConfig.resolveUrl(event.coverImageUrl);
    return Material(
      color: AppColors.surfaceWhite,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.borderLight),
            boxShadow: AppColors.softShadow(blur: 16, y: 6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (coverUrl.isNotEmpty)
                SizedBox(
                  height: 160,
                  child: AuthNetworkImage(
                    url: coverUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: AppColors.surfaceSubtle,
                      child: const Icon(
                        Icons.event_rounded,
                        size: 40,
                        color: AppColors.indigoPrimary,
                      ),
                    ),
                  ),
                )
              else
                const BrandSpectrumBar(height: 4),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            event.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (event.hasCoordinates)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.ceruleanAccent
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.map_rounded,
                                  size: 12,
                                  color: AppColors.ceruleanAccent,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'On Map',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ceruleanAccent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'by ${event.creatorName}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.indigoPrimary,
                      ),
                    ),
                    if (event.locationText.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 15,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              event.locationText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
