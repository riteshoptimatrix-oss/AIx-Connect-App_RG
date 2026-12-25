import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/admin_models.dart';
import '../providers/admin_provider.dart';

class AdminCategoriesView extends StatefulWidget {
  const AdminCategoriesView({super.key});

  @override
  State<AdminCategoriesView> createState() => _AdminCategoriesViewState();
}

class _AdminCategoriesViewState extends State<AdminCategoriesView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvider>().loadCategories();
    });
  }

  Future<void> _addCategoryDialog() async {
    final nameCtrl = TextEditingController();
    final kwCtrl = TextEditingController();
    final res = await showDialog<({String name, List<String> keywords})>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Add Business Category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Category Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: kwCtrl,
              decoration: const InputDecoration(
                labelText: 'Keywords (comma separated)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.length < 2) return;
              final kws = kwCtrl.text
                  .split(',')
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
              Navigator.of(dlgCtx).pop((name: name, keywords: kws));
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      kwCtrl.dispose();
    });
    if (res != null && mounted) {
      await context.read<AdminProvider>().createCategory(
            name: res.name,
            keywords: res.keywords,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${provider.categories.length} business categories',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _addCategoryDialog,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Category'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (provider.isLoading && provider.categories.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          ...provider.categories.map(
            (cat) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: AppColors.surfaceWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: AppColors.borderLight.withValues(alpha: 0.75),
                    width: 0.8,
                  ),
                ),
                elevation: 1,
                shadowColor: AppColors.indigoPrimary.withValues(alpha: 0.12),
                child: ListTile(
                  title: Text(
                    cat.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    cat.keywords.isEmpty ? cat.slug : cat.keywords.join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: cat.isEnabled,
                        onChanged: (v) => provider.toggleCategory(
                          cat.slug,
                          isEnabled: v,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete category',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.error,
                          size: 20,
                        ),
                        onPressed: () => provider.deleteCategory(cat.slug),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AdminConnectionsView extends StatefulWidget {
  const AdminConnectionsView({super.key});

  @override
  State<AdminConnectionsView> createState() => _AdminConnectionsViewState();
}

class _AdminConnectionsViewState extends State<AdminConnectionsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvider>().loadConnectionsMonitor();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final data = provider.connectionsMonitor;
    if (provider.isLoading && data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MiniStat(
              label: 'Accepted Connections',
              value: '${data?.totalConnections ?? 0}',
              color: AppColors.success,
            ),
            _MiniStat(
              label: 'Pending Requests',
              value: '${data?.pendingRequests ?? 0}',
              color: AppColors.warning,
            ),
            _MiniStat(
              label: 'Rejected',
              value: '${data?.rejectedRequests ?? 0}',
              color: AppColors.error,
            ),
            _MiniStat(
              label: 'Cancelled',
              value: '${data?.cancelledRequests ?? 0}',
              color: AppColors.textSecondary,
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Top Ask My Network Searches',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (data == null || data.topSearches.isEmpty)
          const Text(
            'No Ask My Network search trends recorded yet.',
            style: TextStyle(color: AppColors.textSecondary),
          )
        else
          ...data.topSearches.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                tileColor: AppColors.surfaceWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: AppColors.borderLight.withValues(alpha: 0.75),
                    width: 0.8,
                  ),
                ),
                leading: const Icon(
                  Icons.trending_up_rounded,
                  color: AppColors.ceruleanAccent,
                ),
                title: Text(s.query),
                trailing: Text(
                  '${s.count}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AdminMediaView extends StatefulWidget {
  const AdminMediaView({super.key});

  @override
  State<AdminMediaView> createState() => _AdminMediaViewState();
}

class _AdminMediaViewState extends State<AdminMediaView> {
  String _mediaType = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (mounted) context.read<AdminProvider>().loadMedia(mediaType: _mediaType);
  }

  IconData _mediaIcon(String type) {
    switch (type.toLowerCase()) {
      case 'image':
        return Icons.image_outlined;
      case 'video':
        return Icons.videocam_outlined;
      case 'document':
        return Icons.description_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  Future<void> _openMediaUrl(AdminMediaItem m) async {
    final url = AppConfig.resolveUrl(m.downloadPath);
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open media file URL.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _previewMedia(AdminMediaItem m) {
    final fullUrl = AppConfig.resolveUrl(m.downloadPath);
    final isImage = m.mediaType.toLowerCase() == 'image' ||
        m.contentType.toLowerCase().startsWith('image/');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          m.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isImage && fullUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 320),
                      color: AppColors.surfaceSubtle,
                      child: Image.network(
                        fullUrl,
                        fit: BoxFit.contain,
                        loadingBuilder: (_, child, progress) {
                          if (progress == null) return child;
                          return const SizedBox(
                            height: 180,
                            child: Center(child: CircularProgressIndicator()),
                          );
                        },
                        errorBuilder: (_, _, _) => const SizedBox(
                          height: 160,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.broken_image_outlined,
                                  size: 40,
                                  color: AppColors.textMuted,
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'Preview unavailable',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _mediaIcon(m.mediaType),
                            size: 42,
                            color: AppColors.indigoPrimary,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            m.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  'Owner: ${m.ownerName.isNotEmpty ? m.ownerName : m.ownerEmail}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (m.ownerEmail.isNotEmpty)
                  Text(
                    m.ownerEmail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Chip(label: Text(m.mediaType.toUpperCase())),
                    Chip(label: Text(m.formattedSize)),
                    Chip(label: Text(m.visibility)),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (fullUrl.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _openMediaUrl(m),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text('Open / Download'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final res = provider.mediaResult;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Text(
          '${res.totalCount} file(s) • ${res.formattedTotalSize} used in GridFS',
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final e in const [
                ('all', 'All'),
                ('document', 'Documents'),
                ('image', 'Images'),
                ('video', 'Videos'),
                ('other', 'Other'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(e.$2),
                    selected: _mediaType == e.$1,
                    onSelected: (_) {
                      setState(() => _mediaType = e.$1);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (provider.isLoading && res.items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (res.items.isEmpty)
          const Text(
            'No media files uploaded in this category.',
            style: TextStyle(color: AppColors.textSecondary),
          )
        else
          ...res.items.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => _previewMedia(m),
                tileColor: AppColors.surfaceWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: AppColors.borderLight.withValues(alpha: 0.75),
                    width: 0.8,
                  ),
                ),
                leading: CircleAvatar(
                  backgroundColor:
                      AppColors.indigoPrimary.withValues(alpha: 0.11),
                  child: Icon(
                    _mediaIcon(m.mediaType),
                    size: 20,
                    color: AppColors.indigoPrimary,
                  ),
                ),
                title: Text(
                  m.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${m.mediaType.toUpperCase()} • ${m.formattedSize} • ${m.visibility} • ${m.ownerEmail}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'View uploaded file',
                      icon: const Icon(
                        Icons.visibility_outlined,
                        color: AppColors.indigoPrimary,
                      ),
                      onPressed: () => _previewMedia(m),
                    ),
                    IconButton(
                      tooltip: 'Delete file',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                      ),
                      onPressed: () => provider.deleteMedia(m.id),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AdminBroadcastView extends StatefulWidget {
  const AdminBroadcastView({super.key});

  @override
  State<AdminBroadcastView> createState() => _AdminBroadcastViewState();
}

class _AdminBroadcastViewState extends State<AdminBroadcastView> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _audience = 'all';
  bool _sending = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.length < 2 || body.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter both title and message.')),
      );
      return;
    }
    setState(() => _sending = true);
    final count = await context.read<AdminProvider>().sendBroadcast(
          audience: _audience,
          title: title,
          body: body,
        );
    if (!mounted) return;
    setState(() => _sending = false);
    if (count != null) {
      _titleCtrl.clear();
      _bodyCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Broadcast sent to $count user(s).'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Material(
          color: AppColors.surfaceWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: AppColors.borderLight.withValues(alpha: 0.75),
              width: 0.8,
            ),
          ),
          elevation: 1.5,
          shadowColor: AppColors.indigoPrimary.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Send Platform Announcement',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final e in const [
                      ('all', 'All Users'),
                      ('business_owner', 'Business Owners'),
                      ('explorer', 'Explorers'),
                    ])
                      ChoiceChip(
                        label: Text(e.$2),
                        selected: _audience == e.$1,
                        onSelected: (_) => setState(() => _audience = e.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _bodyCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.campaign_rounded, size: 18),
                  label: Text(_sending ? 'Sending...' : 'Send Notification'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class AdminMessagesStatsView extends StatefulWidget {
  const AdminMessagesStatsView({super.key});

  @override
  State<AdminMessagesStatsView> createState() => _AdminMessagesStatsViewState();
}

class _AdminMessagesStatsViewState extends State<AdminMessagesStatsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvider>().loadMessagesStats();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminProvider>();
    final data = provider.messagesStats;
    if (provider.isLoading && data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MiniStat(
              label: 'Total Conversations',
              value: '${data?.totalConversations ?? 0}',
              color: AppColors.indigoPrimary,
            ),
            _MiniStat(
              label: 'Total Messages',
              value: '${data?.totalMessages ?? 0}',
              color: AppColors.ceruleanAccent,
            ),
            _MiniStat(
              label: 'Messages (24h)',
              value: '${data?.messagesLast24h ?? 0}',
              color: AppColors.success,
            ),
            _MiniStat(
              label: 'Active Users (7d)',
              value: '${data?.activeParticipants7d ?? 0}',
              color: AppColors.warning,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            data?.note ??
                'Private message contents are hidden to protect user privacy.',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 164,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.borderLight.withValues(alpha: 0.75),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
