import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:mi_chat_app/models/message_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/screens/chat/image_viewer_screen.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/typing_indicator.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timeago/timeago.dart' as timeago;

class ChatScreen extends StatefulWidget {
  final String conversationId;
  final UserModel otherUser;

  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUser,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _picker = ImagePicker();
  final _service = SupabaseService.instance;

  late final Stream<UserModel?> _otherUserStream;
  late final Stream<List<MessageModel>> _messagesStream;

  RealtimeChannel? _typingChannel;
  bool _otherUserTyping = false;
  bool _isMeTyping = false;
  Timer? _typingStopTimer;
  Timer? _remoteTypingClearTimer;

  @override
  void initState() {
    super.initState();
    _otherUserStream = _service.watchProfile(widget.otherUser.id);
    _messagesStream = _service.watchMessages(widget.conversationId);

    _typingChannel = _service.subscribeToTyping(
      conversationId: widget.conversationId,
      onTypingChanged: (_, isTyping) {
        if (!mounted) return;
        setState(() => _otherUserTyping = isTyping);
        _remoteTypingClearTimer?.cancel();
        if (isTyping) {
          _remoteTypingClearTimer = Timer(const Duration(seconds: 4), () {
            if (mounted) setState(() => _otherUserTyping = false);
          });
        }
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ChatProvider>().markAsSeen(widget.conversationId);
      }
    });
  }

  @override
  void dispose() {
    _typingStopTimer?.cancel();
    _remoteTypingClearTimer?.cancel();
    if (_typingChannel != null) {
      if (_isMeTyping) {
        _service.sendTypingEvent(_typingChannel!, isTyping: false);
      }
      _typingChannel!.unsubscribe();
    }
    _msgCtrl.dispose();
    super.dispose();
  }

  void _onTextChanged(String text) {
    final hasText = text.trim().isNotEmpty;
    setState(() {});

    if (_typingChannel == null) return;

    if (hasText && !_isMeTyping) {
      _isMeTyping = true;
      _service.sendTypingEvent(_typingChannel!, isTyping: true);
    }

    _typingStopTimer?.cancel();
    if (hasText) {
      _typingStopTimer = Timer(const Duration(seconds: 2), () {
        if (_isMeTyping && _typingChannel != null) {
          _isMeTyping = false;
          _service.sendTypingEvent(_typingChannel!, isTyping: false);
        }
      });
    } else if (_isMeTyping) {
      _isMeTyping = false;
      _service.sendTypingEvent(_typingChannel!, isTyping: false);
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;

    _msgCtrl.clear();
    setState(() {});
    _typingStopTimer?.cancel();
    if (_isMeTyping && _typingChannel != null) {
      _isMeTyping = false;
      _service.sendTypingEvent(_typingChannel!, isTyping: false);
    }

    final ok = await context.read<ChatProvider>().sendTextMessage(
          conversationId: widget.conversationId,
          text: text,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to send message.')),
      );
    }
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1440,
      imageQuality: 80,
    );
    if (picked == null || !mounted) return;

    final file = File(picked.path);
    final ok = await context.read<ChatProvider>().sendImageMessage(
          conversationId: widget.conversationId,
          imageFile: file,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to send image.')),
      );
    }
  }

  void _showAttachmentSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachmentOption(
                icon: Icons.photo_library_rounded,
                label: 'Gallery',
                color: AppColors.primary,
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendImage(ImageSource.gallery);
                },
              ),
              _AttachmentOption(
                icon: Icons.camera_alt_rounded,
                label: 'Camera',
                color: AppColors.secondary,
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(MessageModel message) async {
    if (message.senderId != _service.currentUserId) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('This message will be removed for everyone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await context.read<ChatProvider>().deleteMessage(message.id);
    }
  }

  String _dateLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(date).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('MMM d, yyyy').format(dt);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myId = _service.currentUserId;
    final isSending = context.watch<ChatProvider>().isSending;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: StreamBuilder<UserModel?>(
          stream: _otherUserStream,
          initialData: widget.otherUser,
          builder: (context, snapshot) {
            final user = snapshot.data ?? widget.otherUser;
            final statusText = _otherUserTyping
                ? 'typing...'
                : (user.isOnline
                    ? 'Online'
                    : 'Last seen ${timeago.format(user.lastSeen)}');
            final statusColor = _otherUserTyping
                ? AppColors.primary
                : (user.isOnline
                    ? AppColors.secondary
                    : (isDark
                        ? AppColors.darkTextMuted
                        : AppColors.lightTextMuted));

            return Row(
              children: [
                UserAvatar(
                  name: user.name,
                  imageUrl: user.avatarUrl,
                  radius: 20,
                  showOnlineBadge: true,
                  isOnline: user.isOnline,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: _otherUserTyping
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
      body: Column(
        children: [
          // Messages list
          Expanded(
            child: StreamBuilder<List<MessageModel>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data ?? [];

                // Mark unread incoming messages as seen whenever list updates
                final hasUnreadIncoming = messages.any(
                  (m) => m.senderId != myId && !m.isSeen,
                );
                if (hasUnreadIncoming) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      context
                          .read<ChatProvider>()
                          .markAsSeen(widget.conversationId);
                    }
                  });
                }

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.waving_hand_rounded,
                          size: 40,
                          color: AppColors.primary.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Say hello to ${widget.otherUser.name}!',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  itemCount: messages.length + (_otherUserTyping ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_otherUserTyping && index == 0) {
                      return const TypingIndicatorBubble();
                    }

                    final msgIndex = _otherUserTyping ? index - 1 : index;
                    final msg = messages[msgIndex];
                    final isMine = msg.senderId == myId;

                    final showDateHeader = msgIndex == messages.length - 1 ||
                        !_isSameDay(
                          msg.createdAt,
                          messages[msgIndex + 1].createdAt,
                        );

                    return Column(
                      children: [
                        if (showDateHeader)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkCard
                                    : const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _dateLabel(msg.createdAt),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted,
                                ),
                              ),
                            ),
                          ),
                        _MessageBubble(
                          message: msg,
                          isMine: isMine,
                          onLongPress: () => _confirmDelete(msg),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          // Upload progress bar
          if (isSending)
            const LinearProgressIndicator(minHeight: 2),

          // Modern Floating Composer
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).dividerTheme.color ??
                        Colors.transparent,
                    width: 0.8,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: isSending ? null : _showAttachmentSheet,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    color: AppColors.primary,
                    tooltip: 'Send image',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      onChanged: _onTextChanged,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Message...',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _msgCtrl.text.trim().isNotEmpty
                          ? AppColors.primary
                          : (isDark
                              ? AppColors.darkCard
                              : const Color(0xFFE2E8F0)),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      onPressed:
                          _msgCtrl.text.trim().isNotEmpty ? _sendMessage : null,
                      icon: Icon(
                        Icons.send_rounded,
                        size: 20,
                        color: _msgCtrl.text.trim().isNotEmpty
                            ? Colors.white
                            : (isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted),
                      ),
                    ),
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

class _MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMine;
  final VoidCallback onLongPress;

  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = isMine
        ? AppColors.primary
        : (isDark ? AppColors.darkBubbleOther : AppColors.lightBubbleOther);
    final textColor = isMine
        ? Colors.white
        : (isDark ? AppColors.darkText : AppColors.lightText);
    final metaColor = isMine
        ? Colors.white.withValues(alpha: 0.78)
        : (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted);

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: isMine ? onLongPress : null,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.76,
          ),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: message.isImage
              ? const EdgeInsets.all(5)
              : const EdgeInsets.fromLTRB(14, 10, 12, 8),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isMine ? 18 : 4),
              bottomRight: Radius.circular(isMine ? 4 : 18),
            ),
          ),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (message.isImage) ...[
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ImageViewerScreen(
                          imageUrl: message.imageUrl!,
                          caption: message.content,
                        ),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Hero(
                      tag: message.imageUrl!,
                      child: CachedNetworkImage(
                        imageUrl: message.imageUrl!,
                        width: 230,
                        height: 230,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          width: 230,
                          height: 180,
                          color: Colors.black12,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          width: 230,
                          height: 140,
                          color: Colors.black12,
                          alignment: Alignment.center,
                          child: const Icon(Icons.broken_image_rounded),
                        ),
                      ),
                    ),
                  ),
                ),
                if (message.content.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
                    child: Text(
                      message.content,
                      style: TextStyle(color: textColor, fontSize: 15),
                    ),
                  ),
              ] else
                Text(
                  message.content,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 15,
                    height: 1.32,
                  ),
                ),
              const SizedBox(height: 4),
              Padding(
                padding: message.isImage
                    ? const EdgeInsets.only(right: 6, bottom: 2)
                    : EdgeInsets.zero,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateFormat('HH:mm').format(message.createdAt),
                      style: TextStyle(fontSize: 10.5, color: metaColor),
                    ),
                    if (isMine) ...[
                      const SizedBox(width: 4),
                      Icon(
                        message.isSeen
                            ? Icons.done_all_rounded
                            : Icons.done_rounded,
                        size: 14,
                        color: message.isSeen
                            ? const Color(0xFF93C5FD)
                            : metaColor,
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

class _AttachmentOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _AttachmentOption({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
