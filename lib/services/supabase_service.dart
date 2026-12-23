import 'dart:io';

import 'package:logger/logger.dart';
import 'package:mi_chat_app/config/supabase_config.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/message_model.dart';
import 'package:mi_chat_app/models/status_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/services/local_media_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  SupabaseService._();
  static final SupabaseService instance = SupabaseService._();

  final Logger _logger = Logger();

  bool get isReady => SupabaseConfig.isConfigured;

  SupabaseClient get client => Supabase.instance.client;

  User? get currentAuthUser => isReady ? client.auth.currentUser : null;

  String? get currentUserId => currentAuthUser?.id;

  Stream<AuthState> get authStateChanges => client.auth.onAuthStateChange;

  // ---------------------------------------------------------------------------
  // AUTH (Mobile Number + Password - Zero SMS cost, instant Supabase Auth!)
  // ---------------------------------------------------------------------------

  String normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.startsWith('+')) return digits;
    if (digits.startsWith('0') && digits.length == 10) {
      // Default Sri Lanka (+94) normalization for local 07XXXXXXXX numbers
      return '+94${digits.substring(1)}';
    }
    return '+$digits';
  }

  String _phoneToSyntheticEmail(String normalizedPhone) {
    final cleanDigits = normalizedPhone.replaceAll(RegExp(r'[^\d]'), '');
    return '$cleanDigits@phone.michat.app';
  }

  Future<AuthResponse> signUpWithPhone({
    required String name,
    required String phone,
    required String password,
  }) async {
    final normalized = normalizePhone(phone);
    final syntheticEmail = _phoneToSyntheticEmail(normalized);

    final response = await client.auth.signUp(
      email: syntheticEmail,
      password: password,
      data: {
        'name': name.trim(),
        'phone': normalized,
      },
    );

    if (response.user != null && response.session != null) {
      await ensureProfileExists(
        user: response.user!,
        fallbackName: name.trim(),
        fallbackPhone: normalized,
      );
    }
    return response;
  }

  Future<AuthResponse> signInWithPhone({
    required String phone,
    required String password,
  }) async {
    final normalized = normalizePhone(phone);
    final syntheticEmail = _phoneToSyntheticEmail(normalized);

    final response = await client.auth.signInWithPassword(
      email: syntheticEmail,
      password: password,
    );

    if (response.user != null) {
      await ensureProfileExists(
        user: response.user!,
        fallbackPhone: normalized,
      );
      await updateOnlineStatus(true);
    }
    return response;
  }

  Future<void> signOut() async {
    try {
      await updateOnlineStatus(false);
    } catch (_) {}
    await client.auth.signOut();
  }

  Future<void> ensureProfileExists({
    required User user,
    String? fallbackName,
    String? fallbackPhone,
  }) async {
    final phone = fallbackPhone ?? user.userMetadata?['phone']?.toString() ?? '';
    final existing = await client
        .from('profiles')
        .select('id, phone')
        .eq('id', user.id)
        .maybeSingle();

    if (existing == null) {
      final name = fallbackName?.isNotEmpty == true
          ? fallbackName!
          : (user.userMetadata?['name']?.toString() ??
              (phone.isNotEmpty ? phone : 'User'));
      await client.from('profiles').insert({
        'id': user.id,
        'email': user.email ?? '',
        if (phone.isNotEmpty) 'phone': phone,
        'name': name,
        'avatar_url': user.userMetadata?['avatar_url']?.toString() ?? '',
        'is_online': true,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      });
    } else if (phone.isNotEmpty &&
        (existing['phone'] == null || existing['phone'].toString().isEmpty)) {
      await client.from('profiles').update({'phone': phone}).eq('id', user.id);
    }
  }

  // ---------------------------------------------------------------------------
  // PROFILES / PRIVACY
  // ---------------------------------------------------------------------------

  Future<UserModel?> getProfile(String userId) async {
    final data = await client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();
    if (data == null) return null;
    return UserModel.fromJson(data);
  }

  Stream<UserModel?> watchProfile(String userId) {
    return client
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', userId)
        .map((rows) => rows.isEmpty ? null : UserModel.fromJson(rows.first));
  }

  Stream<List<UserModel>> watchAllOtherUsers() {
    final myId = currentUserId;
    if (myId == null) return const Stream.empty();
    return client
        .from('profiles')
        .stream(primaryKey: ['id'])
        .order('name', ascending: true)
        .map((rows) => rows
            .where((row) => row['id'] != myId)
            .map(UserModel.fromJson)
            .toList());
  }

  Future<List<UserModel>> fetchAllProfiles() async {
    final rows = await client.from('profiles').select().order('name');
    return rows.map(UserModel.fromJson).toList();
  }

  Future<void> updateOnlineStatus(bool isOnline) async {
    final myId = currentUserId;
    if (myId == null) return;
    try {
      await client.from('profiles').update({
        'is_online': isOnline,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', myId);
    } catch (e) {
      _logger.w('Failed to update online status: $e');
    }
  }

  Future<UserModel?> updateProfile({
    String? name,
    String? bio,
    String? avatarUrl,
    bool? showLastSeen,
    bool? showOnlineStatus,
    bool? showReadReceipts,
  }) async {
    final myId = currentUserId;
    if (myId == null) return null;

    final updates = <String, dynamic>{
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (name != null) updates['name'] = name.trim();
    if (bio != null) updates['bio'] = bio.trim();
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;
    if (showLastSeen != null) updates['show_last_seen'] = showLastSeen;
    if (showOnlineStatus != null) updates['show_online_status'] = showOnlineStatus;
    if (showReadReceipts != null) updates['show_read_receipts'] = showReadReceipts;

    final data = await client
        .from('profiles')
        .update(updates)
        .eq('id', myId)
        .select()
        .single();
    return UserModel.fromJson(data);
  }

  // ---------------------------------------------------------------------------
  // STORAGE (AVATARS, IMAGES, VOICE NOTES, STATUSES)
  // ---------------------------------------------------------------------------

  Future<String> uploadMedia({
    required File file,
    required String folder, // 'avatars' | 'messages' | 'audio' | 'statuses'
    String? contentType,
  }) async {
    final myId = currentUserId;
    if (myId == null) throw Exception('Not authenticated');

    final ext = file.path.split('.').last.toLowerCase();
    final isAudio = folder == 'audio';
    final safeExt = isAudio
        ? (ext == 'm4a' || ext == 'aac' || ext == 'mp3' || ext == 'wav'
            ? ext
            : 'm4a')
        : (ext == 'png' || ext == 'webp' || ext == 'gif' ? ext : 'jpg');

    final path =
        '$myId/$folder/${DateTime.now().millisecondsSinceEpoch}.$safeExt';

    await client.storage.from(SupabaseConfig.mediaBucket).upload(
          path,
          file,
          fileOptions: FileOptions(
            upsert: true,
            contentType:
                contentType ?? (isAudio ? 'audio/$safeExt' : 'image/$safeExt'),
          ),
        );

    return client.storage.from(SupabaseConfig.mediaBucket).getPublicUrl(path);
  }

  // ---------------------------------------------------------------------------
  // CONVERSATIONS & GROUPS
  // ---------------------------------------------------------------------------

  Future<String> getOrCreateConversation(String otherUserId) async {
    final result = await client.rpc(
      'get_or_create_conversation',
      params: {'other_user_id': otherUserId},
    );
    return result.toString();
  }

  Future<String> createGroupConversation({
    required String name,
    String description = '',
    File? avatarFile,
    required List<String> memberIds,
  }) async {
    String avatarUrl = '';
    if (avatarFile != null) {
      avatarUrl = await uploadMedia(file: avatarFile, folder: 'avatars');
    }

    final result = await client.rpc(
      'create_group_conversation',
      params: {
        'p_name': name.trim(),
        'p_description': description.trim(),
        'p_avatar_url': avatarUrl,
        'p_member_ids': memberIds,
      },
    );
    return result.toString();
  }

  Future<List<UserModel>> getGroupMembers(String conversationId) async {
    final rows = await client
        .from('conversation_participants')
        .select('user_id')
        .eq('conversation_id', conversationId);
    final ids = rows.map((r) => r['user_id'].toString()).toList();
    if (ids.isEmpty) return [];
    final profiles =
        await client.from('profiles').select().inFilter('id', ids);
    return profiles.map(UserModel.fromJson).toList();
  }

  Future<List<ConversationModel>> fetchConversations() async {
    final myId = currentUserId;
    if (myId == null) return [];

    // Direct conversations
    final directRows = await client
        .from('conversations')
        .select()
        .or('user1_id.eq.$myId,user2_id.eq.$myId');

    // Group conversations (where user is a participant)
    List<Map<String, dynamic>> groupRows = [];
    try {
      final participations = await client
          .from('conversation_participants')
          .select('conversation_id')
          .eq('user_id', myId);
      final groupIds = participations
          .map((p) => p['conversation_id'].toString())
          .toList();
      if (groupIds.isNotEmpty) {
        final fetched = await client
            .from('conversations')
            .select()
            .inFilter('id', groupIds);
        groupRows = List<Map<String, dynamic>>.from(fetched);
      }
    } catch (e) {
      // Table might not exist yet if v2 SQL hasn't been run
      _logger.w('Group fetch skipped: $e');
    }

    final byId = <String, Map<String, dynamic>>{};
    for (final r in directRows) {
      byId[r['id'].toString()] = r;
    }
    for (final r in groupRows) {
      byId[r['id'].toString()] = r;
    }

    if (byId.isEmpty) return [];

    final rows = byId.values.toList()
      ..sort((a, b) {
        final da = DateTime.tryParse(a['last_message_at']?.toString() ?? '') ??
            DateTime(2000);
        final db = DateTime.tryParse(b['last_message_at']?.toString() ?? '') ??
            DateTime(2000);
        return db.compareTo(da);
      });

    final otherIds = rows
        .where((r) => r['is_group'] != true)
        .map((r) => r['user1_id'] == myId
            ? r['user2_id']?.toString()
            : r['user1_id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final profileMap = <String, UserModel>{};
    if (otherIds.isNotEmpty) {
      final profilesData =
          await client.from('profiles').select().inFilter('id', otherIds);
      for (final p in profilesData) {
        profileMap[p['id'].toString()] = UserModel.fromJson(p);
      }
    }

    final convIds = rows.map((r) => r['id'].toString()).toList();
    final unreadRows = await client
        .from('messages')
        .select('conversation_id')
        .inFilter('conversation_id', convIds)
        .neq('sender_id', myId)
        .eq('is_seen', false);

    final unreadMap = <String, int>{};
    for (final u in unreadRows) {
      final cid = u['conversation_id'].toString();
      unreadMap[cid] = (unreadMap[cid] ?? 0) + 1;
    }

    // Check whether the latest outgoing message in each conversation has been seen
    final latestSeenMap = <String, bool>{};
    try {
      final mySentRows = await client
          .from('messages')
          .select('conversation_id, is_seen, created_at')
          .inFilter('conversation_id', convIds)
          .eq('sender_id', myId)
          .order('created_at', ascending: false);
      for (final m in mySentRows) {
        final cid = m['conversation_id'].toString();
        latestSeenMap.putIfAbsent(cid, () => m['is_seen'] == true);
      }
    } catch (_) {}

    return rows.map((row) {
      final cid = row['id'].toString();
      final isGroup = row['is_group'] == true;
      final otherId = isGroup
          ? null
          : (row['user1_id'] == myId
              ? row['user2_id']?.toString()
              : row['user1_id']?.toString());
      return ConversationModel.fromJson(
        row,
        otherUser: otherId != null ? profileMap[otherId] : null,
        unreadCount: unreadMap[cid] ?? 0,
        lastMessageIsSeen: latestSeenMap[cid] ?? false,
      );
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // MESSAGES (Text, Image, Voice Note, Reply, Reactions, Delete)
  // ---------------------------------------------------------------------------

  Stream<List<MessageModel>> watchMessages(String conversationId) {
    return client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false)
        .map((rows) => rows.map(MessageModel.fromJson).toList());
  }

  Future<void> sendTextMessage({
    required String conversationId,
    required String text,
    String? replyToId,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    await client.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': myId,
      'content': trimmed,
      'message_type': 'text',
      if (replyToId != null) 'reply_to_id': replyToId,
    });
  }

  Future<void> sendImageMessage({
    required String conversationId,
    required File imageFile,
    String caption = '',
    String? replyToId,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;

    final imageUrl = await uploadMedia(file: imageFile, folder: 'messages');

    final inserted = await client
        .from('messages')
        .insert({
          'conversation_id': conversationId,
          'sender_id': myId,
          'content': caption.trim(),
          'message_type': 'image',
          'image_url': imageUrl,
          if (replyToId != null) 'reply_to_id': replyToId,
        })
        .select('id')
        .single();

    // Save sender's own copy locally right away (receiver downloads & deletes cloud copy!)
    await LocalMediaService.instance.saveSentFileLocally(
      key: inserted['id'].toString(),
      sourceFile: imageFile,
      extension: 'jpg',
    );
  }

  Future<void> sendAudioMessage({
    required String conversationId,
    required File audioFile,
    required int durationSec,
    String? replyToId,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;

    final audioUrl = await uploadMedia(
      file: audioFile,
      folder: 'audio',
      contentType: 'audio/m4a',
    );

    await client.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': myId,
      'content': 'Voice message',
      'message_type': 'audio',
      'audio_url': audioUrl,
      'audio_duration_sec': durationSec,
      if (replyToId != null) 'reply_to_id': replyToId,
    });
  }

  Future<void> toggleReaction({
    required MessageModel message,
    required String emoji,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;

    final updated = Map<String, String>.from(message.reactions);
    if (updated[myId] == emoji) {
      updated.remove(myId);
    } else {
      updated[myId] = emoji;
    }

    await client
        .from('messages')
        .update({'reactions': updated})
        .eq('id', message.id);
  }

  Future<void> markMessagesAsSeen(String conversationId) async {
    final myId = currentUserId;
    if (myId == null) return;
    try {
      await client
          .from('messages')
          .update({
            'is_seen': true,
            'seen_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('conversation_id', conversationId)
          .neq('sender_id', myId)
          .eq('is_seen', false);
    } catch (e) {
      _logger.w('Failed to mark messages seen: $e');
    }
  }

  Future<void> deleteMessage(String messageId) async {
    await client.from('messages').delete().eq('id', messageId);
  }

  // ---------------------------------------------------------------------------
  // STATUSES / STORIES (24h updates)
  // ---------------------------------------------------------------------------

  Future<List<StatusModel>> fetchActiveStatuses() async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rows = await client
        .from('statuses')
        .select()
        .gt('expires_at', nowIso)
        .order('created_at', ascending: false);

    if (rows.isEmpty) return [];

    final userIds = rows.map((r) => r['user_id'].toString()).toSet().toList();
    final profiles =
        await client.from('profiles').select().inFilter('id', userIds);
    final profileMap = <String, UserModel>{
      for (final p in profiles) p['id'].toString(): UserModel.fromJson(p),
    };

    return rows
        .map((r) => StatusModel.fromJson(
              r,
              user: profileMap[r['user_id'].toString()],
            ))
        .toList();
  }

  Future<void> createTextStatus({
    required String text,
    required String bgColorHex,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;
    await client.from('statuses').insert({
      'user_id': myId,
      'media_type': 'text',
      'text_content': text.trim(),
      'bg_color': bgColorHex,
    });
  }

  Future<void> createImageStatus({
    required File imageFile,
    String caption = '',
  }) async {
    final myId = currentUserId;
    if (myId == null) return;
    final url = await uploadMedia(file: imageFile, folder: 'statuses');
    await client.from('statuses').insert({
      'user_id': myId,
      'media_type': 'image',
      'text_content': caption.trim(),
      'image_url': url,
    });
  }

  Future<void> markStatusViewed(StatusModel status) async {
    final myId = currentUserId;
    if (myId == null || status.userId == myId) return;
    if (status.viewerIds.contains(myId)) return;
    final updated = [...status.viewerIds, myId];
    await client
        .from('statuses')
        .update({'viewer_ids': updated})
        .eq('id', status.id);
  }

  Future<void> deleteStatus(String statusId) async {
    await client.from('statuses').delete().eq('id', statusId);
  }

  // ---------------------------------------------------------------------------
  // TYPING INDICATOR (Supabase Realtime Broadcast)
  // ---------------------------------------------------------------------------

  RealtimeChannel subscribeToTyping({
    required String conversationId,
    required void Function(String userId, bool isTyping) onTypingChanged,
  }) {
    final channel = client.channel('typing:$conversationId');
    channel
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            final uid = payload['user_id']?.toString() ?? '';
            final isTyping = payload['is_typing'] == true;
            if (uid.isNotEmpty && uid != currentUserId) {
              onTypingChanged(uid, isTyping);
            }
          },
        )
        .subscribe();
    return channel;
  }

  Future<void> sendTypingEvent(
    RealtimeChannel channel, {
    required bool isTyping,
  }) async {
    final myId = currentUserId;
    if (myId == null) return;
    try {
      await channel.sendBroadcastMessage(
        event: 'typing',
        payload: {
          'user_id': myId,
          'is_typing': isTyping,
        },
      );
    } catch (_) {}
  }
}
