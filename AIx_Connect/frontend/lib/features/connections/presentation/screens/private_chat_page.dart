import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/models/connection_models.dart';
import '../providers/connections_provider.dart';

class PrivateChatPage extends StatefulWidget {
  const PrivateChatPage({
    super.key,
    this.conversation,
    this.targetUser,
  }) : assert(
         conversation != null || targetUser != null,
         'Either conversation or targetUser must be provided.',
       );

  final ChatConversationModel? conversation;
  final PublicUserProfile? targetUser;

  @override
  State<PrivateChatPage> createState() => _PrivateChatPageState();
}

class _PrivateChatPageState extends State<PrivateChatPage> {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  ChatConversationModel? _conversation;
  List<ChatMessageModel> _messages = const [];
  bool _isLoading = true;
  bool _loadingInFlight = false;
  bool _isSending = false;
  bool _connectionLocked = false;
  String? _errorMessage;

  StreamSubscription<ChatMessageModel>? _msgSub;
  StreamSubscription<String>? _removedSub;

  PublicUserProfile get _otherUser =>
      _conversation?.otherUser ?? widget.targetUser!;

  @override
  void initState() {
    super.initState();
    _conversation = widget.conversation ??
        context.read<ConnectionsProvider>().getCachedConversation(
          widget.targetUser!.id,
        );
    _loadMessages();
    _subscribeRealtime();
  }

  void _subscribeRealtime() {
    final connProvider = context.read<ConnectionsProvider>();
    _msgSub = connProvider.incomingMessages.listen((msg) {
      if (!mounted) return;
      final activeConvId = _conversation?.id;
      final matchesConv = activeConvId != null && msg.conversationId == activeConvId;
      final matchesPeer = activeConvId == null &&
          (msg.senderId == _otherUser.id || msg.receiverId == _otherUser.id);
      if (!matchesConv && !matchesPeer) return;
      if (_messages.any((m) => m.id == msg.id)) return;
      setState(() {
        _messages = [..._messages, msg];
      });
      _scrollToBottom();
    });
    _removedSub = connProvider.removedConnections.listen((otherUserId) {
      if (!mounted) return;
      if (otherUserId == _otherUser.id) {
        setState(() {
          _connectionLocked = true;
          _errorMessage =
              'Connection removed. Private messaging is disabled.';
        });
      }
    });
  }

  Future<void> _loadMessages() async {
    if (_loadingInFlight) return;
    _loadingInFlight = true;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final provider = context.read<ConnectionsProvider>();
      var conv = _conversation;
      if (conv == null) {
        conv = await provider.openConversationWith(_otherUser.id);
        if (!mounted) return;
        if (conv == null) {
          setState(() {
            _errorMessage = provider.lastOpenConversationError ??
                'Unable to open private conversation.';
            if (provider.lastOpenConversationStatusCode == 403) {
              _connectionLocked = true;
            }
          });
          return;
        }
        setState(() {
          _conversation = conv;
        });
      }

      final result = await provider.repository.fetchMessages(conv.id);
      if (!mounted) return;
      setState(() {
        _conversation = result.conversation;
        _messages = result.items;
        _connectionLocked = false;
      });
      _scrollToBottom();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        if (e.statusCode == 403) {
          _connectionLocked = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to load messages right now.';
      });
    } finally {
      _loadingInFlight = false;
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final conv = _conversation;
    final text = _msgController.text.trim();
    if (conv == null || text.isEmpty || _isSending || _connectionLocked) return;

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    try {
      final created = await context
          .read<ConnectionsProvider>()
          .repository
          .sendMessage(
            conversationId: conv.id,
            content: text,
          );
      if (!mounted) return;
      _msgController.clear();
      if (!_messages.any((m) => m.id == created.id)) {
        setState(() {
          _messages = [..._messages, created];
        });
      }
      _scrollToBottom();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        setState(() => _connectionLocked = true);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to send message.'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _removedSub?.cancel();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.read<AuthProvider>().user?.id ?? '';
    final other = _otherUser;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: AppColors.indigoPrimary.withValues(alpha: 0.14),
              child: Text(
                other.fullName.isNotEmpty
                    ? other.fullName[0].toUpperCase()
                    : 'U',
                style: const TextStyle(
                  color: AppColors.indigoPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    other.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (other.username.isNotEmpty)
                    Text(
                      '@${other.username}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh chat',
            onPressed: _loadMessages,
            icon: const Icon(
              Icons.refresh_rounded,
              color: AppColors.indigoPrimary,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              color: AppColors.error.withValues(alpha: 0.10),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                _errorMessage!,
                style: const TextStyle(
                  color: AppColors.error,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.indigoPrimary,
                      ),
                    ),
                  )
                : _conversation == null && _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 42,
                                color: AppColors.error,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (!_connectionLocked) ...[
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: _loadMessages,
                                  icon: const Icon(Icons.refresh_rounded, size: 18),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                : _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 42,
                                color: AppColors.textMuted,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Say hello to ${other.fullName}!',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Start a private conversation with your connection.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        itemCount: _messages.length,
                        itemBuilder: (_, idx) {
                          final msg = _messages[idx];
                          final isMine = msg.senderId == currentUserId;
                          return Align(
                            alignment: isMine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(context).size.width * 0.74,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isMine
                                    ? AppColors.indigoPrimary
                                    : AppColors.surfaceWhite,
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(isMine ? 16 : 4),
                                  bottomRight: Radius.circular(isMine ? 4 : 16),
                                ),
                                border: isMine
                                    ? null
                                    : Border.all(color: AppColors.borderLight),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    msg.content,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: isMine
                                          ? Colors.white
                                          : AppColors.textPrimary,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _formatTime(msg.createdAt),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: isMine
                                          ? Colors.white70
                                          : AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: const BoxDecoration(
                color: AppColors.surfaceWhite,
                border: Border(top: BorderSide(color: AppColors.borderLight)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      enabled: !_connectionLocked && _conversation != null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _connectionLocked
                            ? 'Messaging disabled (not connected)'
                            : _conversation == null
                                ? 'Connecting to chat...'
                                : 'Write a message...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide:
                              const BorderSide(color: AppColors.borderLight),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(12),
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: (_isSending || _connectionLocked || _conversation == null)
                        ? null
                        : _send,
                    child: _isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 19),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
