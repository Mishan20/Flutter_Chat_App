import 'dart:io';

import 'package:logger/logger.dart';
import 'package:mi_chat_app/config/supabase_config.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/message_model.dart';
import 'package:mi_chat_app/models/user_model.dart';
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
  // AUTH
  // ---------------------------------------------------------------------------

  Future<AuthResponse> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final response = await client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'name': name.trim()},
    );

    if (response.user != null && response.session != null) {
      await ensureProfileExists(
        user: response.user!,
        fallbackName: name.trim(),
      );
    }
    return response;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    final response = await client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );

    if (response.user != null) {
      await ensureProfileExists(user: response.user!);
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
  }) async {
    final existing = await client
        .from('profiles')
        .select('id')
        .eq('id', user.id)
        .maybeSingle();

    if (existing == null) {
      final name = fallbackName?.isNotEmpty == true
          ? fallbackName!
          : (user.userMetadata?['name']?.toString() ??
              user.email?.split('@').first ??
              'User');
      await client.from('profiles').insert({
        'id': user.id,
        'email': user.email ?? '',
        'name': name,
        'avatar_url': user.userMetadata?['avatar_url']?.toString() ?? '',
        'is_online': true,
        'last_seen': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  // ---------------------------------------------------------------------------
  // PROFILES / USERS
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
  }) async {
    final myId = currentUserId;
    if (myId == null) return null;

    final updates = <String, dynamic>{
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (name != null) updates['name'] = name.trim();
    if (bio != null) updates['bio'] = bio.trim();
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;

    final data = await client
        .from('profiles')
        .update(updates)
        .eq('id', myId)
        .select()
        .single();
    return UserModel.fromJson(data);
  }

  // ---------------------------------------------------------------------------
  // STORAGE (AVATARS & CHAT IMAGES)
  // ---------------------------------------------------------------------------

  Future<String> uploadImage({
    required File file,
    required String folder, // 'avatars' | 'messages'
  }) async {
    final myId = currentUserId;
    if (myId == null) throw Exception('Not authenticated');

    final ext = file.path.split('.').last.toLowerCase();
    final safeExt = (ext == 'png' || ext == 'webp' || ext == 'gif') ? ext : 'jpg';
    final path =
        '$myId/$folder/${DateTime.now().millisecondsSinceEpoch}.$safeExt';

    await client.storage.from(SupabaseConfig.mediaBucket).upload(
          path,
          file,
          fileOptions: FileOptions(
            upsert: true,
            contentType: 'image/$safeExt',
          ),
        );

    return client.storage.from(SupabaseConfig.mediaBucket).getPublicUrl(path);
  }

  // ---------------------------------------------------------------------------
  // CONVERSATIONS
  // ---------------------------------------------------------------------------

  Future<String> getOrCreateConversation(String otherUserId) async {
    final result = await client.rpc(
      'get_or_create_conversation',
      params: {'other_user_id': otherUserId},
    );
    return result.toString();
  }

  Future<List<ConversationModel>> fetchConversations() async {
    final myId = currentUserId;
    if (myId == null) return [];

    final rows = await client
        .from('conversations')
        .select()
        .or('user1_id.eq.$myId,user2_id.eq.$myId')
        .order('last_message_at', ascending: false);

    if (rows.isEmpty) return [];

    final otherIds = rows
        .map((r) => r['user1_id'] == myId
            ? r['user2_id'].toString()
            : r['user1_id'].toString())
        .toSet()
        .toList();

    final profilesData = await client
        .from('profiles')
        .select()
        .inFilter('id', otherIds);

    final profileMap = <String, UserModel>{
      for (final p in profilesData) p['id'].toString(): UserModel.fromJson(p),
    };

    // Fetch unread counts in one query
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

    return rows.map((row) {
      final cid = row['id'].toString();
      final otherId = row['user1_id'] == myId
          ? row['user2_id'].toString()
          : row['user1_id'].toString();
      return ConversationModel.fromJson(
        row,
        otherUser: profileMap[otherId],
        unreadCount: unreadMap[cid] ?? 0,
      );
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // MESSAGES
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
    });
  }

  Future<void> sendImageMessage({
    required String conversationId,
    required File imageFile,
    String caption = '',
  }) async {
    final myId = currentUserId;
    if (myId == null) return;

    final imageUrl = await uploadImage(file: imageFile, folder: 'messages');

    await client.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': myId,
      'content': caption.trim(),
      'message_type': 'image',
      'image_url': imageUrl,
    });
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
  // TYPING INDICATOR (Supabase Realtime Broadcast - zero DB writes!)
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
