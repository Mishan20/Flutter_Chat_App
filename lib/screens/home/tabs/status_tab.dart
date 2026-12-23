import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mi_chat_app/models/status_model.dart';
import 'package:mi_chat_app/providers/auth_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/chat/image_editor_screen.dart';
import 'package:mi_chat_app/services/contacts_service.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:timeago/timeago.dart' as timeago;

class StatusTab extends StatefulWidget {
  const StatusTab({super.key});

  @override
  State<StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<StatusTab> {
  final _service = SupabaseService.instance;
  final _picker = ImagePicker();

  List<StatusModel> _statuses = [];
  bool _loading = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _loadStatuses();
  }

  Future<void> _loadStatuses() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final list = await _service.fetchActiveStatuses();
      final saved = await ContactsService.instance.resolveSavedContacts();
      final allowedUserIds = saved
          .where((c) => c.isOnApp)
          .map((c) => c.registeredUser!.id)
          .toSet();
      final myId = _service.currentUserId;

      final filtered = list
          .where((s) => s.userId == myId || allowedUserIds.contains(s.userId))
          .toList();
      if (mounted) setState(() => _statuses = filtered);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createImageStatus(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1440,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    final result = await Navigator.of(context).push<EditedImageResult>(
      MaterialPageRoute(
        builder: (_) => ImageEditorScreen(
          imageFile: File(picked.path),
          sendButtonTooltip: 'Post Status',
        ),
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _uploading = true);
    try {
      await _service.createImageStatus(
        imageFile: result.file,
        caption: result.caption,
      );
      await _loadStatuses();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Status posted!')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not post status. Did you run schema_v2_upgrade.sql?'),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _createTextStatus() async {
    final ctrl = TextEditingController();
    final bgOptions = [
      '#075E54',
      '#1D4ED8',
      '#7C3AED',
      '#BE123C',
      '#B45309',
      '#0F172A',
    ];
    String selectedBg = bgOptions.first;

    final posted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('New Text Status'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _hexToColor(selectedBg),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TextField(
                  controller: ctrl,
                  maxLines: 4,
                  minLines: 3,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Type a status...',
                    hintStyle: TextStyle(color: Colors.white60),
                    border: InputBorder.none,
                    filled: false,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: bgOptions.map((hex) {
                  return GestureDetector(
                    onTap: () => setDialogState(() => selectedBg = hex),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: _hexToColor(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selectedBg == hex
                              ? Colors.white
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Post'),
            ),
          ],
        ),
      ),
    );

    if (posted == true && ctrl.text.trim().isNotEmpty && mounted) {
      setState(() => _uploading = true);
      try {
        await _service.createTextStatus(
          text: ctrl.text.trim(),
          bgColorHex: selectedBg,
        );
        await _loadStatuses();
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not post status. Did you run schema_v2_upgrade.sql?'),
          ),
        );
      } finally {
        if (mounted) setState(() => _uploading = false);
      }
    }
    ctrl.dispose();
  }

  void _openViewer(List<StatusModel> group) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _StatusViewerScreen(
          statuses: group,
          onViewed: (s) => _service.markStatusViewed(s),
          onDelete: (s) async {
            await _service.deleteStatus(s.id);
            await _loadStatuses();
          },
        ),
      ),
    ).then((_) => _loadStatuses());
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.watch<ThemeProvider>().accentColor;
    final me = context.watch<AuthProvider>().profile;
    final myId = _service.currentUserId;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final myStatuses = _statuses.where((s) => s.userId == myId).toList();
    final otherStatuses = _statuses.where((s) => s.userId != myId).toList();

    final groupedOthers = <String, List<StatusModel>>{};
    for (final s in otherStatuses) {
      groupedOthers.putIfAbsent(s.userId, () => []).add(s);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Updates'),
        actions: [
          IconButton(
            onPressed: _createTextStatus,
            tooltip: 'Text status',
            icon: const Icon(Icons.edit_rounded),
          ),
          IconButton(
            onPressed: () => _createImageStatus(ImageSource.camera),
            tooltip: 'Camera status',
            icon: const Icon(Icons.camera_alt_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadStatuses,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_uploading) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 10),
            ],
            Text(
              'Status',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.darkText : AppColors.lightText,
              ),
            ),
            const SizedBox(height: 10),

            // My Status tile
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              onTap: () {
                if (myStatuses.isNotEmpty) {
                  _openViewer(myStatuses);
                } else {
                  _createImageStatus(ImageSource.gallery);
                }
              },
              leading: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: myStatuses.isNotEmpty
                            ? accent
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: UserAvatar(
                      name: me?.name ?? 'Me',
                      imageUrl: me?.avatarUrl ?? '',
                      radius: 26,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      onTap: () => _createImageStatus(ImageSource.gallery),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              title: const Text(
                'My status',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                myStatuses.isNotEmpty
                    ? '${myStatuses.length} update${myStatuses.length > 1 ? 's' : ''} • ${timeago.format(myStatuses.first.createdAt)}'
                    : 'Tap to add status update',
                style: TextStyle(
                  color: isDark
                      ? AppColors.darkTextMuted
                      : AppColors.lightTextMuted,
                ),
              ),
              trailing: myStatuses.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.add_a_photo_outlined),
                      onPressed: () => _createImageStatus(ImageSource.gallery),
                    )
                  : null,
            ),

            const Divider(height: 24),
            Text(
              'Recent updates',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color:
                    isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
            const SizedBox(height: 8),

            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (groupedOthers.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    'No status updates from contacts yet.',
                    style: TextStyle(
                      color: isDark
                          ? AppColors.darkTextMuted
                          : AppColors.lightTextMuted,
                    ),
                  ),
                ),
              )
            else
              ...groupedOthers.entries.map((entry) {
                final items = entry.value;
                final first = items.first;
                final user = first.user;
                final allViewed =
                    items.every((s) => s.viewerIds.contains(myId));

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  onTap: () => _openViewer(items),
                  leading: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: allViewed ? Colors.grey : accent,
                        width: 2.5,
                      ),
                    ),
                    child: UserAvatar(
                      name: user?.name ?? 'User',
                      imageUrl: user?.avatarUrl ?? '',
                      radius: 26,
                    ),
                  ),
                  title: Text(
                    user?.name ?? 'User',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    timeago.format(first.createdAt),
                    style: TextStyle(
                      color: isDark
                          ? AppColors.darkTextMuted
                          : AppColors.lightTextMuted,
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            heroTag: 'status_text_fab',
            backgroundColor: isDark ? AppColors.darkSurface : Colors.grey.shade200,
            foregroundColor: isDark ? Colors.white : Colors.black87,
            onPressed: _createTextStatus,
            child: const Icon(Icons.edit_rounded),
          ),
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: 'status_cam_fab',
            onPressed: () => _createImageStatus(ImageSource.gallery),
            child: const Icon(Icons.add_photo_alternate_rounded),
          ),
        ],
      ),
    );
  }
}

Color _hexToColor(String hex) {
  final clean = hex.replaceAll('#', '');
  final value = int.tryParse(clean, radix: 16) ?? 0x075E54;
  return Color(0xFF000000 | value);
}

class _StatusViewerScreen extends StatefulWidget {
  final List<StatusModel> statuses;
  final void Function(StatusModel status) onViewed;
  final Future<void> Function(StatusModel status) onDelete;

  const _StatusViewerScreen({
    required this.statuses,
    required this.onViewed,
    required this.onDelete,
  });

  @override
  State<_StatusViewerScreen> createState() => _StatusViewerScreenState();
}

class _StatusViewerScreenState extends State<_StatusViewerScreen> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _markAndStartTimer();
  }

  void _markAndStartTimer() {
    widget.onViewed(widget.statuses[_index]);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 5), _next);
  }

  void _next() {
    if (_index < widget.statuses.length - 1) {
      setState(() => _index++);
      _markAndStartTimer();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _prev() {
    if (_index > 0) {
      setState(() => _index--);
      _markAndStartTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.statuses[_index];
    final isMine = s.userId == SupabaseService.instance.currentUserId;

    return Scaffold(
      backgroundColor: s.isImage ? Colors.black : _hexToColor(s.bgColor),
      body: SafeArea(
        child: GestureDetector(
          onTapUp: (details) {
            final w = MediaQuery.of(context).size.width;
            if (details.globalPosition.dx < w * 0.35) {
              _prev();
            } else {
              _next();
            }
          },
          child: Stack(
            children: [
              // Content
              Center(
                child: s.isImage
                    ? CachedNetworkImage(
                        imageUrl: s.imageUrl!,
                        fit: BoxFit.contain,
                        width: double.infinity,
                      )
                    : Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          s.textContent,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
              ),

              // Top Progress Bars + User Header
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: Column(
                  children: [
                    Row(
                      children: List.generate(widget.statuses.length, (i) {
                        return Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            height: 3,
                            decoration: BoxDecoration(
                              color: i <= _index
                                  ? Colors.white
                                  : Colors.white38,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        UserAvatar(
                          name: s.user?.name ?? 'User',
                          imageUrl: s.user?.avatarUrl ?? '',
                          radius: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isMine ? 'My status' : (s.user?.name ?? 'User'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                timeago.format(s.createdAt),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isMine)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.white),
                            onPressed: () async {
                              _timer?.cancel();
                              await widget.onDelete(s);
                              if (mounted) Navigator.of(context).pop();
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Image Caption / Viewer Count
              if (s.isImage && s.textContent.isNotEmpty)
                Positioned(
                  bottom: isMine ? 54 : 24,
                  left: 20,
                  right: 20,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      s.textContent,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ),
                ),

              if (isMine)
                Positioned(
                  bottom: 14,
                  left: 0,
                  right: 0,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.visibility_rounded,
                          color: Colors.white70, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        '${s.viewerIds.length} view${s.viewerIds.length == 1 ? '' : 's'}',
                        style: const TextStyle(color: Colors.white70),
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
