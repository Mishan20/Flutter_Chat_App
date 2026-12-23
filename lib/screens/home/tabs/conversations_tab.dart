import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/chat/chat_screen.dart';
import 'package:mi_chat_app/screens/home/create_group_screen.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';

enum _ChatFilter { all, unread, groups }

class ConversationsTab extends StatefulWidget {
  final VoidCallback onStartNewChat;
  const ConversationsTab({super.key, required this.onStartNewChat});

  @override
  State<ConversationsTab> createState() => _ConversationsTabState();
}

class _ConversationsTabState extends State<ConversationsTab> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  _ChatFilter _filter = _ChatFilter.all;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) {
      return DateFormat('HH:mm').format(dt);
    }
    if (DateTime(now.year, now.month, now.day)
            .difference(DateTime(dt.year, dt.month, dt.day))
            .inDays ==
        1) {
      return 'Yesterday';
    }
    if (now.difference(dt).inDays < 7) {
      return DateFormat('EEE').format(dt);
    }
    return DateFormat('dd/MM/yy').format(dt);
  }

  Future<void> _openConversation(ConversationModel conv) async {
    final chatProvider = context.read<ChatProvider>();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          conversationId: conv.id,
          otherUser: conv.otherUser,
          conversation: conv,
        ),
      ),
    );
    if (!mounted) return;
    chatProvider.loadConversations();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = context.watch<ThemeProvider>();
    final accent = theme.accentColor;
    final chatProvider = context.watch<ChatProvider>();
    final myId = SupabaseService.instance.currentUserId;

    final filtered = chatProvider.conversations.where((c) {
      if (_filter == _ChatFilter.unread && c.unreadCount == 0) return false;
      if (_filter == _ChatFilter.groups && !c.isGroup) return false;
      if (_query.isEmpty) return true;
      final name = c.displayName.toLowerCase();
      final msg = c.lastMessage.toLowerCase();
      return name.contains(_query) || msg.contains(_query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'MI Chat',
          style: TextStyle(
            color: isDark ? AppColors.darkText : accent,
            fontWeight: FontWeight.w800,
            fontSize: 24,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'New group',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
              );
            },
            icon: const Icon(Icons.group_add_outlined),
          ),
          IconButton(
            onPressed: theme.toggleTheme,
            tooltip: isDark ? 'Light mode' : 'Dark mode',
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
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
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: 'Search chats, groups or messages...',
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

            // WhatsApp Filter Chips (All / Unread / Groups)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    _FilterChip(
                      label: 'All',
                      selected: _filter == _ChatFilter.all,
                      accent: accent,
                      onTap: () => setState(() => _filter = _ChatFilter.all),
                    ),
                    _FilterChip(
                      label: 'Unread',
                      selected: _filter == _ChatFilter.unread,
                      accent: accent,
                      onTap: () => setState(() => _filter = _ChatFilter.unread),
                    ),
                    _FilterChip(
                      label: 'Groups',
                      selected: _filter == _ChatFilter.groups,
                      accent: accent,
                      onTap: () => setState(() => _filter = _ChatFilter.groups),
                    ),
                  ],
                ),
              ),
            ),

            // Conversations List
            if (chatProvider.isLoadingConversations)
              SliverToBoxAdapter(child: _buildShimmer(isDark))
            else if (filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyState(isDark, accent),
              )
            else
              SliverList.builder(
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final conv = filtered[index];
                  return _WhatsAppChatTile(
                    conversation: conv,
                    isMine: conv.lastMessageSenderId == myId,
                    formattedTime: _formatTime(conv.lastMessageAt),
                    accentColor: accent,
                    onTap: () => _openConversation(conv),
                  );
                },
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: widget.onStartNewChat,
        tooltip: 'New chat',
        child: const Icon(Icons.chat_rounded),
      ),
    );
  }

  Widget _buildShimmer(bool isDark) {
    final baseColor = isDark ? AppColors.darkSurface : const Color(0xFFE2E8F0);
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
                        width: 140,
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

  Widget _buildEmptyState(bool isDark, Color accent) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.forum_outlined, size: 46, color: accent),
            ),
            const SizedBox(height: 16),
            Text(
              _query.isNotEmpty || _filter != _ChatFilter.all
                  ? 'No matching chats'
                  : 'Start a conversation',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _filter == _ChatFilter.groups
                  ? 'Tap the group icon at the top to create a new group!'
                  : 'Tap the chat button to message someone from Contacts.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color:
                    isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: accent.withValues(alpha: isDark ? 0.3 : 0.2),
      backgroundColor: isDark ? AppColors.darkSurface : const Color(0xFFF0F2F5),
      labelStyle: TextStyle(
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected
            ? accent
            : (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted),
      ),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }
}

class _WhatsAppChatTile extends StatelessWidget {
  final ConversationModel conversation;
  final bool isMine;
  final String formattedTime;
  final Color accentColor;
  final VoidCallback onTap;

  const _WhatsAppChatTile({
    required this.conversation,
    required this.isMine,
    required this.formattedTime,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final UserModel? user = conversation.otherUser;
    final hasUnread = conversation.unreadCount > 0;
    final isImage = conversation.lastMessageType == 'image';
    final isAudio = conversation.lastMessageType == 'audio';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            UserAvatar(
              name: conversation.displayName,
              imageUrl: conversation.displayAvatar,
              radius: 26,
              showOnlineBadge:
                  !conversation.isGroup && (user?.showOnlineStatus ?? false),
              isOnline: user?.isActuallyOnline ?? false,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (conversation.isGroup) ...[
                        Icon(Icons.group_rounded,
                            size: 16,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          conversation.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight:
                                hasUnread ? FontWeight.w700 : FontWeight.w600,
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
                              ? accentColor
                              : (isDark
                                  ? AppColors.darkTextMuted
                                  : AppColors.lightTextMuted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (isMine && conversation.lastMessage.isNotEmpty) ...[
                        Icon(
                          conversation.lastMessageIsSeen
                              ? Icons.done_all_rounded
                              : Icons.done_rounded,
                          size: 16,
                          color: conversation.lastMessageIsSeen
                              ? AppColors.readTick
                              : (isDark
                                  ? AppColors.darkTextMuted
                                  : AppColors.lightTextMuted),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (isImage) ...[
                        Icon(Icons.photo_rounded,
                            size: 15,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted),
                        const SizedBox(width: 4),
                      ] else if (isAudio) ...[
                        Icon(Icons.mic_rounded,
                            size: 15, color: accentColor),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          conversation.lastMessage.isEmpty
                              ? 'Say hello!'
                              : conversation.lastMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor,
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
    );
  }
}
