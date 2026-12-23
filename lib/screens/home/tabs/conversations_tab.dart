import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/providers/user_provider.dart';
import 'package:mi_chat_app/screens/chat/chat_screen.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';

class ConversationsTab extends StatefulWidget {
  final VoidCallback onStartNewChat;
  const ConversationsTab({super.key, required this.onStartNewChat});

  @override
  State<ConversationsTab> createState() => _ConversationsTabState();
}

class _ConversationsTabState extends State<ConversationsTab> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) {
      return DateFormat('HH:mm').format(dt);
    }
    if (diff.inDays < 2 &&
        DateTime(now.year, now.month, now.day)
                .difference(DateTime(dt.year, dt.month, dt.day))
                .inDays ==
            1) {
      return 'Yesterday';
    }
    if (diff.inDays < 7) {
      return DateFormat('EEE').format(dt);
    }
    return DateFormat('dd/MM/yy').format(dt);
  }

  Future<void> _openChat(UserModel user, {String? conversationId}) async {
    final chatProvider = context.read<ChatProvider>();
    final convId = conversationId ??
        await chatProvider.getOrCreateConversation(user.id);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          conversationId: convId,
          otherUser: user,
        ),
      ),
    );
    if (!mounted) return;
    chatProvider.loadConversations();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeProvider = context.watch<ThemeProvider>();
    final chatProvider = context.watch<ChatProvider>();
    final myId = SupabaseService.instance.currentUserId;

    final filtered = chatProvider.conversations.where((c) {
      if (_query.isEmpty) return true;
      final name = c.otherUser?.name.toLowerCase() ?? '';
      final msg = c.lastMessage.toLowerCase();
      return name.contains(_query) || msg.contains(_query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('MI Chat'),
        actions: [
          IconButton(
            onPressed: themeProvider.toggleTheme,
            tooltip: isDark ? 'Light mode' : 'Dark mode',
            icon: Icon(
              isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => chatProvider.loadConversations(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // Search Bar
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: 'Search chats or messages...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
                ),
              ),
            ),

            // Online Users Row
            SliverToBoxAdapter(
              child: StreamBuilder<List<UserModel>>(
                stream: context.read<UserProvider>().watchContacts(),
                builder: (context, snapshot) {
                  final onlineUsers = (snapshot.data ?? [])
                      .where((u) => u.isOnline)
                      .toList();
                  if (onlineUsers.isEmpty) return const SizedBox.shrink();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                        child: Text(
                          'Active now',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 84,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: onlineUsers.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 14),
                          itemBuilder: (context, index) {
                            final u = onlineUsers[index];
                            return GestureDetector(
                              onTap: () => _openChat(u),
                              child: SizedBox(
                                width: 60,
                                child: Column(
                                  children: [
                                    UserAvatar(
                                      name: u.name,
                                      imageUrl: u.avatarUrl,
                                      radius: 26,
                                      showOnlineBadge: true,
                                      isOnline: true,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      u.name.split(' ').first,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

            // Conversations List
            if (chatProvider.isLoadingConversations)
              SliverToBoxAdapter(child: _buildShimmer(isDark))
            else if (filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyState(isDark),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final conv = filtered[index];
                    return _ConversationTile(
                      conversation: conv,
                      isMine: conv.lastMessageSenderId == myId,
                      formattedTime: _formatTime(conv.lastMessageAt),
                      onTap: () {
                        if (conv.otherUser != null) {
                          _openChat(conv.otherUser!, conversationId: conv.id);
                        }
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: widget.onStartNewChat,
        tooltip: 'New chat',
        child: const Icon(Icons.edit_rounded),
      ),
    );
  }

  Widget _buildShimmer(bool isDark) {
    final baseColor = isDark ? AppColors.darkCard : const Color(0xFFE2E8F0);
    final highlightColor =
        isDark ? AppColors.darkBorder : const Color(0xFFF1F5F9);
    return Shimmer.fromColors(
      baseColor: baseColor,
      highlightColor: highlightColor,
      child: Column(
        children: List.generate(
          6,
          (_) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const CircleAvatar(radius: 26),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 14,
                        width: 130,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 12,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.forum_outlined,
                size: 46,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _query.isNotEmpty ? 'No matching chats' : 'No conversations yet',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _query.isNotEmpty
                  ? 'Try searching for another name or message.'
                  : 'Tap the button below to message someone from Contacts.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark
                    ? AppColors.darkTextMuted
                    : AppColors.lightTextMuted,
              ),
            ),
            if (_query.isEmpty) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: widget.onStartNewChat,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.person_search_rounded),
                label: const Text('Browse Contacts'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  final ConversationModel conversation;
  final bool isMine;
  final String formattedTime;
  final VoidCallback onTap;

  const _ConversationTile({
    required this.conversation,
    required this.isMine,
    required this.formattedTime,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = conversation.otherUser;
    final name = user?.name ?? 'Unknown User';
    final hasUnread = conversation.unreadCount > 0;
    final isImage = conversation.lastMessageType == 'image';

    return Material(
      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              UserAvatar(
                name: name,
                imageUrl: user?.avatarUrl ?? '',
                radius: 26,
                showOnlineBadge: true,
                isOnline: user?.isOnline ?? false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight:
                                  hasUnread ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formattedTime,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                hasUnread ? FontWeight.w700 : FontWeight.w400,
                            color: hasUnread
                                ? AppColors.primary
                                : (isDark
                                    ? AppColors.darkTextMuted
                                    : AppColors.lightTextMuted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (isMine && conversation.lastMessage.isNotEmpty) ...[
                          const Icon(
                            Icons.done_all_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        if (isImage) ...[
                          Icon(
                            Icons.photo_rounded,
                            size: 15,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            conversation.lastMessage.isEmpty
                                ? 'Say hello!'
                                : conversation.lastMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: hasUnread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: hasUnread
                                  ? (isDark
                                      ? AppColors.darkText
                                      : AppColors.lightText)
                                  : (isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted),
                            ),
                          ),
                        ),
                        if (hasUnread) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              conversation.unreadCount > 99
                                  ? '99+'
                                  : '${conversation.unreadCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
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
