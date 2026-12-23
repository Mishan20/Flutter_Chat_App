import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/message_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/providers/auth_provider.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/chat/image_editor_screen.dart';
import 'package:mi_chat_app/screens/chat/image_viewer_screen.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/typing_indicator.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:mi_chat_app/widgets/voice_message_bubble.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timeago/timeago.dart' as timeago;

class ChatScreen extends StatefulWidget {
  final String conversationId;
  final UserModel? otherUser;
  final ConversationModel? conversation;

  const ChatScreen({
    super.key,
    required this.conversationId,
    this.otherUser,
    this.conversation,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  final _service = SupabaseService.instance;

  Stream<UserModel?>? _otherUserStream;
  late final Stream<List<MessageModel>> _messagesStream;
  Map<String, UserModel> _groupMembers = {};

  RealtimeChannel? _typingChannel;
  bool _otherUserTyping = false;
  bool _isMeTyping = false;
  Timer? _typingStopTimer;
  Timer? _remoteTypingClearTimer;

  // Voice recording state
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  // Reply state
  MessageModel? _replyingTo;

  bool get _isGroup => widget.conversation?.isGroup == true;

  @override
  void initState() {
    super.initState();
    _messagesStream = _service.watchMessages(widget.conversationId);

    if (!_isGroup && widget.otherUser != null) {
      _otherUserStream = _service.watchProfile(widget.otherUser!.id);
    } else if (_isGroup) {
      _loadGroupMembers();
    }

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

  Future<void> _loadGroupMembers() async {
    try {
      final members = await _service.getGroupMembers(widget.conversationId);
      if (mounted) {
        setState(() {
          _groupMembers = {for (final m in members) m.id: m};
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _typingStopTimer?.cancel();
    _remoteTypingClearTimer?.cancel();
    _recordTimer?.cancel();
    _recorder.dispose();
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

  Future<void> _sendTextMessage() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;

    final replyId = _replyingTo?.id;
    _msgCtrl.clear();
    setState(() => _replyingTo = null);

    _typingStopTimer?.cancel();
    if (_isMeTyping && _typingChannel != null) {
      _isMeTyping = false;
      _service.sendTypingEvent(_typingChannel!, isTyping: false);
    }

    final ok = await context.read<ChatProvider>().sendTextMessage(
          conversationId: widget.conversationId,
          text: text,
          replyToId: replyId,
        );
    if (!ok && mounted) {
      final err = context.read<ChatProvider>().lastError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err ?? 'Failed to send message.')),
      );
    }
  }

  Future<void> _pickAndEditImage(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 88,
    );
    if (picked == null || !mounted) return;

    // Open WhatsApp-style Image Preview & Editor before sending!
    final result = await Navigator.of(context).push<EditedImageResult>(
      MaterialPageRoute(
        builder: (_) => ImageEditorScreen(imageFile: File(picked.path)),
      ),
    );
    if (result == null || !mounted) return;

    final replyId = _replyingTo?.id;
    setState(() => _replyingTo = null);

    final ok = await context.read<ChatProvider>().sendImageMessage(
          conversationId: widget.conversationId,
          imageFile: result.file,
          caption: result.caption,
          replyToId: replyId,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to send image.')),
      );
    }
  }

  Future<void> _startVoiceRecording() async {
    try {
      final hasPermission = await _recorder.hasPermission();
      if (!hasPermission) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Microphone permission required.')),
          );
        }
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final path =
          '${tempDir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: path,
      );

      setState(() {
        _isRecording = true;
        _recordSeconds = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSeconds++);
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start voice recording.')),
        );
      }
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _recordTimer?.cancel();
    try {
      final path = await _recorder.stop();
      if (path != null) {
        final f = File(path);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
    }
  }

  Future<void> _stopAndSendVoiceNote() async {
    _recordTimer?.cancel();
    final duration = _recordSeconds < 1 ? 1 : _recordSeconds;
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
    }

    if (path == null || !mounted) return;
    final file = File(path);
    if (!await file.exists()) return;

    final replyId = _replyingTo?.id;
    setState(() => _replyingTo = null);

    final ok = await context.read<ChatProvider>().sendAudioMessage(
          conversationId: widget.conversationId,
          audioFile: file,
          durationSec: duration,
          replyToId: replyId,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to send voice note. Run schema_v2_upgrade.sql!'),
        ),
      );
    }
  }

  void _showAttachmentSheet() {
    final accent = context.read<ThemeProvider>().accentColor;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachmentOption(
                icon: Icons.photo_library_rounded,
                label: 'Gallery',
                color: accent,
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndEditImage(ImageSource.gallery);
                },
              ),
              _AttachmentOption(
                icon: Icons.camera_alt_rounded,
                label: 'Camera',
                color: const Color(0xFFEC4899),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndEditImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMessageActions(MessageModel message) {
    final isMine = message.senderId == _service.currentUserId;
    const quickEmojis = ['❤️', '👍', '😂', '😮', '😢', '🙏'];

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Emoji reaction bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: quickEmojis.map((emoji) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () {
                      Navigator.pop(ctx);
                      context
                          .read<ChatProvider>()
                          .toggleReaction(message, emoji);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(emoji, style: const TextStyle(fontSize: 26)),
                    ),
                  );
                }).toList(),
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _replyingTo = message);
              },
            ),
            if (!message.isImage && !message.isAudio)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: message.content));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied to clipboard')),
                  );
                },
              ),
            if (isMine)
              ListTile(
                leading:
                    const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                title: const Text('Delete message',
                    style: TextStyle(color: AppColors.danger)),
                onTap: () {
                  Navigator.pop(ctx);
                  context.read<ChatProvider>().deleteMessage(message.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showGroupInfo() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.conversation?.displayName ?? 'Group Info',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              if (widget.conversation?.groupDescription.isNotEmpty == true) ...[
                const SizedBox(height: 4),
                Text(widget.conversation!.groupDescription),
              ],
              const SizedBox(height: 14),
              Text(
                'Members (${_groupMembers.length})',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: _groupMembers.values.map((m) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: UserAvatar(
                        name: m.name,
                        imageUrl: m.avatarUrl,
                        radius: 20,
                        showOnlineBadge: m.showOnlineStatus,
                        isOnline: m.isOnline,
                      ),
                      title: Text(m.name),
                      subtitle: Text(m.bio, maxLines: 1, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

  String _formatRecordTime(int sec) {
    final m = (sec ~/ 60).toString();
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = context.watch<ThemeProvider>();
    final accent = theme.accentColor;
    final myId = _service.currentUserId;
    final myProfile = context.watch<AuthProvider>().profile;
    final isSending = context.watch<ChatProvider>().isSending;
    final showReadReceipts = myProfile?.showReadReceipts ?? true;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightChatBg,
      appBar: AppBar(
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        titleSpacing: 0,
        title: _isGroup
            ? InkWell(
                onTap: _showGroupInfo,
                child: Row(
                  children: [
                    UserAvatar(
                      name: widget.conversation?.displayName ?? 'Group',
                      imageUrl: widget.conversation?.displayAvatar ?? '',
                      radius: 19,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.conversation?.displayName ?? 'Group',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _otherUserTyping
                                ? 'someone is typing...'
                                : '${_groupMembers.length} members • Tap for info',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: _otherUserTyping
                                  ? accent
                                  : (isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : StreamBuilder<UserModel?>(
                stream: _otherUserStream,
                initialData: widget.otherUser,
                builder: (context, snapshot) {
                  final user = snapshot.data ?? widget.otherUser;
                  if (user == null) return const Text('Chat');

                  String statusText = '';
                  Color statusColor = isDark
                      ? AppColors.darkTextMuted
                      : AppColors.lightTextMuted;

                  if (_otherUserTyping) {
                    statusText = 'typing...';
                    statusColor = accent;
                  } else if (user.showOnlineStatus && user.isOnline) {
                    statusText = 'online';
                    statusColor = AppColors.secondary;
                  } else if (user.showLastSeen) {
                    statusText = 'last seen ${timeago.format(user.lastSeen)}';
                  }

                  return Row(
                    children: [
                      UserAvatar(
                        name: user.name,
                        imageUrl: user.avatarUrl,
                        radius: 19,
                        showOnlineBadge: user.showOnlineStatus,
                        isOnline: user.isOnline,
                      ),
                      const SizedBox(width: 11),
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
                            if (statusText.isNotEmpty)
                              Text(
                                statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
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
          // Messages List
          Expanded(
            child: StreamBuilder<List<MessageModel>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data ?? [];
                final msgById = {for (final m in messages) m.id: m};

                final hasUnreadIncoming = showReadReceipts &&
                    messages.any((m) => m.senderId != myId && !m.isSeen);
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
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkSurface
                            : Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text('No messages yet. Say hello!'),
                    ),
                  );
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  itemCount: messages.length + (_otherUserTyping ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_otherUserTyping && index == 0) {
                      return const TypingIndicatorBubble();
                    }

                    final msgIndex = _otherUserTyping ? index - 1 : index;
                    final msg = messages[msgIndex];
                    final isMine = msg.senderId == myId;
                    final repliedMsg = msg.replyToId != null
                        ? msgById[msg.replyToId!]
                        : null;
                    final senderName = _isGroup && !isMine
                        ? _groupMembers[msg.senderId]?.name
                        : null;

                    final showDateHeader = msgIndex == messages.length - 1 ||
                        !_isSameDay(
                          msg.createdAt,
                          messages[msgIndex + 1].createdAt,
                        );

                    return Column(
                      children: [
                        if (showDateHeader)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkSurface
                                    : Colors.white.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(10),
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
                        _WhatsAppBubble(
                          message: msg,
                          isMine: isMine,
                          senderName: senderName,
                          repliedMessage: repliedMsg,
                          bubbleMineColor: theme.bubbleMineColor(context),
                          accentColor: accent,
                          onLongPress: () => _showMessageActions(msg),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          if (isSending) const LinearProgressIndicator(minHeight: 2),

          // Reply Preview Bar
          if (_replyingTo != null)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              color: isDark ? AppColors.darkSurface : Colors.white,
              child: Row(
                children: [
                  Container(width: 4, height: 38, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _replyingTo!.senderId == myId ? 'You' : 'Reply',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          _replyingTo!.isImage
                              ? 'Photo'
                              : (_replyingTo!.isAudio
                                  ? 'Voice message'
                                  : _replyingTo!.content),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() => _replyingTo = null),
                  ),
                ],
              ),
            ),

          // WhatsApp Composer (Text + Camera/Gallery + Voice Recording)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: _isRecording
                  ? Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSurface
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.mic_rounded,
                                    color: AppColors.danger),
                                const SizedBox(width: 8),
                                Text(
                                  'Recording ${_formatRecordTime(_recordSeconds)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: _cancelVoiceRecording,
                                  child: const Text('Cancel',
                                      style: TextStyle(color: AppColors.danger)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: accent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: _stopAndSendVoiceNote,
                            customBorder: const CircleBorder(),
                            child: const SizedBox(
                              width: 48,
                              height: 48,
                              child:
                                  Icon(Icons.send_rounded, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSurface
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                IconButton(
                                  onPressed:
                                      isSending ? null : _showAttachmentSheet,
                                  icon: const Icon(Icons.attach_file_rounded),
                                  color: isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted,
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: _msgCtrl,
                                    onChanged: _onTextChanged,
                                    minLines: 1,
                                    maxLines: 5,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    decoration: const InputDecoration(
                                      hintText: 'Message',
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: isSending
                                      ? null
                                      : () => _pickAndEditImage(
                                          ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt_outlined),
                                  color: isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: accent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: _msgCtrl.text.trim().isNotEmpty
                                ? _sendTextMessage
                                : _startVoiceRecording,
                            customBorder: const CircleBorder(),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Icon(
                                _msgCtrl.text.trim().isNotEmpty
                                    ? Icons.send_rounded
                                    : Icons.mic_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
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

class _WhatsAppBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMine;
  final String? senderName;
  final MessageModel? repliedMessage;
  final Color bubbleMineColor;
  final Color accentColor;
  final VoidCallback onLongPress;

  const _WhatsAppBubble({
    required this.message,
    required this.isMine,
    this.senderName,
    this.repliedMessage,
    required this.bubbleMineColor,
    required this.accentColor,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isMine
        ? bubbleMineColor
        : (isDark ? AppColors.darkBubbleOther : AppColors.lightBubbleOther);
    final textColor = isDark ? AppColors.darkText : AppColors.lightText;
    final metaColor = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    final reactionCounts = <String, int>{};
    for (final e in message.reactions.values) {
      reactionCounts[e] = (reactionCounts[e] ?? 0) + 1;
    }

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          margin: const EdgeInsets.symmetric(vertical: 2.5),
          padding: message.isImage
              ? const EdgeInsets.all(4)
              : const EdgeInsets.fromLTRB(12, 8, 10, 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(isMine ? 14 : 3),
              bottomRight: Radius.circular(isMine ? 3 : 14),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.05),
                blurRadius: 2,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (senderName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3, left: 2),
                  child: Text(
                    senderName!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                  ),
                ),

              if (repliedMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.06),
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(color: accentColor, width: 3),
                    ),
                  ),
                  child: Text(
                    repliedMessage!.isImage
                        ? 'Photo'
                        : (repliedMessage!.isAudio
                            ? 'Voice message'
                            : repliedMessage!.content),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: metaColor,
                    ),
                  ),
                ),

              if (message.isAudio)
                VoiceMessageBubble(
                  audioUrl: message.audioUrl!,
                  durationSec: message.audioDurationSec ?? 0,
                  isMine: isMine,
                  accentColor: accentColor,
                )
              else if (message.isImage) ...[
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
                    borderRadius: BorderRadius.circular(11),
                    child: Hero(
                      tag: message.imageUrl!,
                      child: CachedNetworkImage(
                        imageUrl: message.imageUrl!,
                        width: 235,
                        height: 235,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          width: 235,
                          height: 180,
                          color: Colors.black12,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  ),
                ),
                if (message.content.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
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

              const SizedBox(height: 3),
              Row(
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
                      color: message.isSeen ? AppColors.readTick : metaColor,
                    ),
                  ],
                ],
              ),

              if (reactionCounts.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  children: reactionCounts.entries.map((entry) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkBg.withValues(alpha: 0.7)
                            : Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        entry.value > 1
                            ? '${entry.key} ${entry.value}'
                            : entry.key,
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  }).toList(),
                ),
              ],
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
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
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
