import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../data/models/connection_models.dart';
import '../../../events/presentation/screens/event_detail_page.dart';
import '../../../meetings/presentation/screens/meeting_detail_page.dart';
import '../providers/connections_provider.dart';
import '../widgets/connections_notifications_panel.dart';
import 'private_chat_page.dart';

class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({super.key, this.isActive = false});

  final bool isActive;

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  late final TabController _tabController;
  Timer? _searchDebounce;
  bool _lastActive = false;
  bool _isOpeningChat = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _lastActive = widget.isActive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ConnectionsProvider>().initialize();
    });
  }

  @override
  void didUpdateWidget(covariant ConnectionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !_lastActive) {
      _lastActive = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final provider = context.read<ConnectionsProvider>();
        provider.refreshAll(force: true);
        provider.loadNotifications(silent: true);
      });
    } else if (!widget.isActive) {
      _lastActive = false;
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Future<void> _handleSessionExpired() async {
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      context.read<ConnectionsProvider>().searchUsers(query: value, reset: true);
      if (value.trim().isNotEmpty && _tabController.index != 3) {
        _tabController.animateTo(3);
      }
    });
  }

  Future<void> _connectWithUser(PublicUserProfile user) async {
    final provider = context.read<ConnectionsProvider>();
    final res = await provider.sendRequest(user.id);
    if (!mounted) return;
    if (res == null) {
      _showSnackBar(
        provider.errorMessage ?? 'Could not send connection request.',
        isError: true,
      );
      return;
    }
    _showSnackBar(res.message.isNotEmpty ? res.message : 'Connection request sent.');
  }

  Future<void> _acceptRequest(ConnectionRequestModel req) async {
    final provider = context.read<ConnectionsProvider>();
    final ok = await provider.acceptRequest(req.id);
    if (!mounted) return;
    if (ok) {
      _showSnackBar('You are now connected with ${req.user.fullName}.');
    } else {
      _showSnackBar(
        provider.errorMessage ?? 'Failed to accept request.',
        isError: true,
      );
    }
  }

  Future<void> _rejectRequest(ConnectionRequestModel req) async {
    final confirmed = await _confirmAction(
      title: 'Ignore Request',
      message: 'Reject connection request from ${req.user.fullName}?',
      confirmLabel: 'Reject',
      confirmColor: AppColors.error,
    );
    if (!confirmed || !mounted) return;

    final provider = context.read<ConnectionsProvider>();
    final ok = await provider.rejectRequest(req.id);
    if (!mounted) return;
    if (ok) {
      _showSnackBar('Connection request rejected.');
    } else {
      _showSnackBar(
        provider.errorMessage ?? 'Failed to reject request.',
        isError: true,
      );
    }
  }

  Future<void> _cancelRequest(ConnectionRequestModel req) async {
    final confirmed = await _confirmAction(
      title: 'Cancel Request',
      message: 'Withdraw pending connection request to ${req.user.fullName}?',
      confirmLabel: 'Cancel Request',
      confirmColor: AppColors.amberGold,
    );
    if (!confirmed || !mounted) return;

    final provider = context.read<ConnectionsProvider>();
    final ok = await provider.cancelSentRequest(req.id);
    if (!mounted) return;
    if (ok) {
      _showSnackBar('Connection request cancelled.');
    } else {
      _showSnackBar(
        provider.errorMessage ?? 'Failed to cancel request.',
        isError: true,
      );
    }
  }

  Future<void> _removeConnection(PublicUserProfile user) async {
    final confirmed = await _confirmAction(
      title: 'Remove Connection',
      message:
          'Remove ${user.fullName} from My Connections? Private messaging will also be disabled.',
      confirmLabel: 'Remove',
      confirmColor: AppColors.error,
    );
    if (!confirmed || !mounted) return;

    final provider = context.read<ConnectionsProvider>();
    final ok = await provider.removeConnection(user.id);
    if (!mounted) return;
    if (ok) {
      _showSnackBar('Removed ${user.fullName} from connections.');
    } else {
      _showSnackBar(
        provider.errorMessage ?? 'Failed to remove connection.',
        isError: true,
      );
    }
  }

  Future<void> _openPrivateChat(PublicUserProfile user) async {
    if (_isOpeningChat) return;
    setState(() => _isOpeningChat = true);
    try {
      final provider = context.read<ConnectionsProvider>();
      final cached = provider.getCachedConversation(user.id);
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: '/private-chat/${user.id}'),
          builder: (_) => PrivateChatPage(
            conversation: cached,
            targetUser: user,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOpeningChat = false);
      } else {
        _isOpeningChat = false;
      }
    }
  }

  Future<void> _openNotificationsPanel() async {
    await showConnectionsNotificationsPanel(
      context,
      onNotificationSelected: _handleNotificationTap,
    );
  }

  Future<void> _handleNotificationTap(AppNotificationModel notif) async {
    if (!mounted) return;
    final provider = context.read<ConnectionsProvider>();

    if (notif.isMessageNotification) {
      final matchingConn = provider.connections
          .where((c) => c.user.id == notif.senderId)
          .toList();
      final targetUser = matchingConn.isNotEmpty
          ? matchingConn.first.user
          : PublicUserProfile(
              id: notif.senderId,
              fullName: notif.senderName,
              username: notif.senderUsername,
              avatarUrl: notif.senderAvatarUrl,
              relationshipStatus: 'CONNECTED',
              connectionId: notif.connectionId,
            );
      await _openPrivateChat(targetUser);
      return;
    }

    if (notif.isEventNotification &&
        (notif.eventId?.isNotEmpty ?? false)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EventDetailPage(eventId: notif.eventId),
        ),
      );
      return;
    }

    if (notif.isMeetingNotification &&
        (notif.meetingId?.isNotEmpty ?? false)) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MeetingDetailPage(meetingId: notif.meetingId),
        ),
      );
      return;
    }

    if (notif.isConnectionRequestNotification) {
      _tabController.animateTo(1);
      await provider.refreshAll(force: true);
      return;
    }

    if (notif.isAcceptedNotification) {
      _tabController.animateTo(0);
      await provider.refreshAll(force: true);
      return;
    }

    _tabController.animateTo(3);
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: confirmColor),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _showUserProfileSheet(PublicUserProfile user) {
    var sheetActionStarted = false;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                const SizedBox(height: 16),
                Row(
                  children: [
                    _UserAvatar(user: user, radius: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.fullName,
                            style: const TextStyle(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (user.username.isNotEmpty)
                            Text(
                              '@${user.username}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.indigoPrimary,
                              ),
                            ),
                          if (user.headline.isNotEmpty || user.company.isNotEmpty)
                            Text(
                              [user.headline, user.company]
                                  .where((s) => s.isNotEmpty)
                                  .join(' • '),
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (user.email.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.mail_outline_rounded,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            user.email,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (user.isConnected)
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _isOpeningChat
                              ? null
                              : () {
                                  if (sheetActionStarted) return;
                                  sheetActionStarted = true;
                                  Navigator.of(sheetCtx).pop();
                                  _openPrivateChat(user);
                                },
                          icon: const Icon(Icons.chat_outlined, size: 18),
                          label: const Text('Message'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                        ),
                        onPressed: () {
                          if (sheetActionStarted) return;
                          sheetActionStarted = true;
                          Navigator.of(sheetCtx).pop();
                          _removeConnection(user);
                        },
                        icon: const Icon(Icons.person_remove_outlined, size: 18),
                        label: const Text('Remove'),
                      ),
                    ],
                  )
                else if (user.isPendingSent)
                  const OutlinedButton(
                    onPressed: null,
                    child: Text('Connection Request Pending'),
                  )
                else if (user.isPendingReceived)
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.of(sheetCtx).pop();
                      await _connectWithUser(user);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Accept Request'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
                      _connectWithUser(user);
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Connect'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ConnectionsProvider>();
    if (provider.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSessionExpired();
      });
    }

    return LayoutBuilder(
      builder: (context, viewport) {
        final horizontalPadding = viewport.maxWidth >= 600 ? 24.0 : 16.0;
        final isWide = viewport.maxWidth >= 760;

        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                14,
                horizontalPadding,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Gradient Header Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.people_alt_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Connections',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${provider.summary.connectionsCount} connected • '
                                '${provider.receivedPendingCount} received • '
                                '${provider.summary.sentPendingCount} sent',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.90),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Notifications',
                          onPressed: _openNotificationsPanel,
                          icon: Badge.count(
                            count: provider.unreadNotificationCount,
                            isLabelVisible:
                                provider.unreadNotificationCount > 0,
                            backgroundColor: AppColors.magentaRose,
                            child: Icon(
                              provider.unreadNotificationCount > 0
                                  ? Icons.notifications_active_rounded
                                  : Icons.notifications_none_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh network',
                          onPressed: () {
                            provider.refreshAll(force: true);
                            provider.loadNotifications(silent: true);
                            provider.searchUsers(
                              query: _searchController.text,
                              reset: true,
                            );
                          },
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Search bar
                  Material(
                    color: AppColors.surfaceWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.borderLight),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        onSubmitted: (val) =>
                            provider.searchUsers(query: val, reset: true),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Search people by name or username...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    provider.searchUsers(query: '', reset: true);
                                    setState(() {});
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Tabs
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWhite,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.borderLight),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelColor: AppColors.indigoPrimary,
                      unselectedLabelColor: AppColors.textSecondary,
                      indicatorColor: AppColors.indigoPrimary,
                      dividerColor: Colors.transparent,
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                      tabs: [
                        Tab(
                          text:
                              'My Connections (${provider.connections.length})',
                        ),
                        Tab(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Received Requests'),
                              if (provider.receivedPendingCount > 0) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.magentaRose,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${provider.receivedPendingCount}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Tab(
                          text: 'Sent Requests (${provider.sentRequests.length})',
                        ),
                        const Tab(text: 'Discover'),
                      ],
                    ),
                  ),
                  if (provider.errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        provider.errorMessage!,
                        style: const TextStyle(
                          color: AppColors.error,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildMyConnectionsTab(
                    provider,
                    horizontalPadding,
                    isWide,
                  ),
                  _buildReceivedRequestsTab(
                    provider,
                    horizontalPadding,
                    isWide,
                  ),
                  _buildSentRequestsTab(
                    provider,
                    horizontalPadding,
                    isWide,
                  ),
                  _buildDiscoverTab(
                    provider,
                    horizontalPadding,
                    isWide,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMyConnectionsTab(
    ConnectionsProvider provider,
    double padding,
    bool isWide,
  ) {
    if (provider.isLoadingData && !provider.hasLoaded) {
      return _ConnectionsSkeletonList(padding: padding);
    }
    if (provider.connections.isEmpty) {
      return _EmptyStateCard(
        icon: Icons.people_outline_rounded,
        title: "You haven't connected with anyone yet. Start discovering people!",
        actionLabel: 'Discover People',
        onAction: () => _tabController.animateTo(3),
      );
    }

    return _ResponsiveCardsList(
      padding: padding,
      isWide: isWide,
      itemCount: provider.connections.length,
      itemBuilder: (_, idx) {
        final item = provider.connections[idx];
        final user = item.user;
        final busy = provider.isUserBusy(user.id);
        return _UserNetworkCard(
          user: user,
          onTap: () => _showUserProfileSheet(user),
          actions: [
            OutlinedButton(
              onPressed: () => _showUserProfileSheet(user),
              child: const Text('View Profile'),
            ),
            FilledButton.icon(
              onPressed: _isOpeningChat ? null : () => _openPrivateChat(user),
              icon: const Icon(Icons.chat_outlined, size: 16),
              label: const Text('Message'),
            ),
            IconButton(
              tooltip: 'Remove connection',
              onPressed: busy ? null : () => _removeConnection(user),
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.person_remove_outlined,
                      color: AppColors.error,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildReceivedRequestsTab(
    ConnectionsProvider provider,
    double padding,
    bool isWide,
  ) {
    if (provider.isLoadingData && !provider.hasLoaded) {
      return _ConnectionsSkeletonList(padding: padding);
    }
    if (provider.receivedRequests.isEmpty) {
      return const _EmptyStateCard(
        icon: Icons.mark_email_read_outlined,
        title: "You don't have any connection requests right now.",
      );
    }

    return _ResponsiveCardsList(
      padding: padding,
      isWide: isWide,
      itemCount: provider.receivedRequests.length,
      itemBuilder: (_, idx) {
        final req = provider.receivedRequests[idx];
        final busy = provider.isRequestBusy(req.id);
        return _UserNetworkCard(
          user: req.user,
          onTap: () => _showUserProfileSheet(req.user),
          actions: [
            FilledButton.icon(
              onPressed: busy ? null : () => _acceptRequest(req),
              icon: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_rounded, size: 16),
              label: const Text('Accept'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
              onPressed: busy ? null : () => _rejectRequest(req),
              icon: const Icon(Icons.close_rounded, size: 16),
              label: const Text('Reject'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSentRequestsTab(
    ConnectionsProvider provider,
    double padding,
    bool isWide,
  ) {
    if (provider.isLoadingData && !provider.hasLoaded) {
      return _ConnectionsSkeletonList(padding: padding);
    }
    if (provider.sentRequests.isEmpty) {
      return _EmptyStateCard(
        icon: Icons.send_outlined,
        title: "You haven't sent any connection requests yet.",
        actionLabel: 'Find People',
        onAction: () => _tabController.animateTo(3),
      );
    }

    return _ResponsiveCardsList(
      padding: padding,
      isWide: isWide,
      itemCount: provider.sentRequests.length,
      itemBuilder: (_, idx) {
        final req = provider.sentRequests[idx];
        final busy = provider.isRequestBusy(req.id);
        return _UserNetworkCard(
          user: req.user,
          onTap: () => _showUserProfileSheet(req.user),
          trailingBadge: const _StatusPill(
            label: 'Pending',
            color: AppColors.amberGold,
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: busy ? null : () => _cancelRequest(req),
              icon: const Icon(Icons.cancel_outlined, size: 16),
              label: const Text('Cancel Request'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDiscoverTab(
    ConnectionsProvider provider,
    double padding,
    bool isWide,
  ) {
    if (provider.isLoadingDiscover) {
      return _ConnectionsSkeletonList(padding: padding);
    }
    if (provider.discoverUsers.isEmpty) {
      return _EmptyStateCard(
        icon: Icons.person_search_outlined,
        title: provider.searchQuery.isNotEmpty
            ? 'No registered users matched "${provider.searchQuery}".'
            : 'No other registered users found yet.',
      );
    }

    return _ResponsiveCardsList(
      padding: padding,
      isWide: isWide,
      itemCount:
          provider.discoverUsers.length + (provider.hasMoreDiscover ? 1 : 0),
      itemBuilder: (_, idx) {
        if (idx >= provider.discoverUsers.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: OutlinedButton(
                onPressed: provider.isLoadingMoreDiscover
                    ? null
                    : () => provider.searchUsers(reset: false),
                child: provider.isLoadingMoreDiscover
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Load More Users'),
              ),
            ),
          );
        }

        final user = provider.discoverUsers[idx];
        final busy = provider.isUserBusy(user.id);
        return _UserNetworkCard(
          user: user,
          onTap: () => _showUserProfileSheet(user),
          actions: _buildDiscoverActions(user, busy),
        );
      },
    );
  }

  List<Widget> _buildDiscoverActions(PublicUserProfile user, bool busy) {
    if (user.isConnected) {
      return [
        FilledButton.icon(
          onPressed: _isOpeningChat ? null : () => _openPrivateChat(user),
          icon: const Icon(Icons.chat_outlined, size: 16),
          label: const Text('Message'),
        ),
        const _StatusPill(label: 'Connected', color: AppColors.success),
      ];
    }
    if (user.isPendingSent) {
      return [
        const OutlinedButton(
          onPressed: null,
          child: Text('Pending'),
        ),
      ];
    }
    if (user.isPendingReceived) {
      return [
        FilledButton.icon(
          onPressed: busy ? null : () => _connectWithUser(user),
          icon: const Icon(Icons.check_rounded, size: 16),
          label: const Text('Accept'),
        ),
      ];
    }
    return [
      FilledButton.icon(
        onPressed: busy ? null : () => _connectWithUser(user),
        icon: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.person_add_alt_1_rounded, size: 16),
        label: const Text('Connect'),
      ),
    ];
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.user, this.radius = 24});

  final PublicUserProfile user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.indigoPrimary.withValues(alpha: 0.12),
      child: Text(
        user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U',
        style: TextStyle(
          color: AppColors.indigoPrimary,
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.72,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _UserNetworkCard extends StatelessWidget {
  const _UserNetworkCard({
    required this.user,
    required this.onTap,
    required this.actions,
    this.trailingBadge,
  });

  final PublicUserProfile user;
  final VoidCallback onTap;
  final List<Widget> actions;
  final Widget? trailingBadge;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (user.username.isNotEmpty) '@${user.username}',
      if (user.headline.isNotEmpty) user.headline,
      if (user.company.isNotEmpty) user.company,
    ].join(' • ');

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _UserAvatar(user: user),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?trailingBadge,
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResponsiveCardsList extends StatelessWidget {
  const _ResponsiveCardsList({
    required this.padding,
    required this.isWide,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double padding;
  final bool isWide;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (isWide) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(padding, 8, padding, 24),
        itemCount: itemCount,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          mainAxisExtent: 192,
        ),
        itemBuilder: itemBuilder,
      );
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(padding, 8, padding, 24),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: itemBuilder,
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Material(
          color: AppColors.surfaceWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: AppColors.borderLight),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 46, color: AppColors.textMuted),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: onAction,
                    icon: const Icon(Icons.person_search_rounded, size: 18),
                    label: Text(actionLabel!),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionsSkeletonList extends StatelessWidget {
  const _ConnectionsSkeletonList({required this.padding});

  final double padding;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(padding, 8, padding, 24),
      itemCount: 4,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => Container(
        height: 108,
        decoration: BoxDecoration(
          color: AppColors.surfaceWhite,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderLight),
        ),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                color: AppColors.surfaceSubtle,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    height: 14,
                    width: 150,
                    color: AppColors.surfaceSubtle,
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 12,
                    width: 110,
                    color: AppColors.surfaceSubtle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
