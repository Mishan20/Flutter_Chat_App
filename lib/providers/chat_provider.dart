import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/models/message_model.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatProvider extends ChangeNotifier {
  final SupabaseService _service = SupabaseService.instance;

  List<ConversationModel> _conversations = [];
  List<ConversationModel> get conversations => _conversations;

  bool _isLoadingConversations = false;
  bool get isLoadingConversations => _isLoadingConversations;

  bool _isSending = false;
  bool get isSending => _isSending;

  RealtimeChannel? _conversationsChannel;
  RealtimeChannel? _messagesRefreshChannel;
  RealtimeChannel? _profilesChannel;

  Future<void> loadConversations({bool showLoader = false}) async {
    if (!_service.isReady || _service.currentUserId == null) return;
    if (showLoader) {
      _isLoadingConversations = true;
      notifyListeners();
    }
    try {
      _conversations = await _service.fetchConversations();
    } catch (_) {
    } finally {
      _isLoadingConversations = false;
      notifyListeners();
    }
  }

  void startConversationsRealtime() {
    if (!_service.isReady || _service.currentUserId == null) return;
    stopConversationsRealtime();

    final client = _service.client;

    _conversationsChannel = client
        .channel('public:conversations_list')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversations',
          callback: (_) => loadConversations(),
        )
        .subscribe();

    _messagesRefreshChannel = client
        .channel('public:messages_unread_refresh')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: (_) => loadConversations(),
        )
        .subscribe();

    _profilesChannel = client
        .channel('public:profiles_presence_refresh')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'profiles',
          callback: (_) => loadConversations(),
        )
        .subscribe();
  }

  void stopConversationsRealtime() {
    _conversationsChannel?.unsubscribe();
    _messagesRefreshChannel?.unsubscribe();
    _profilesChannel?.unsubscribe();
    _conversationsChannel = null;
    _messagesRefreshChannel = null;
    _profilesChannel = null;
  }

  Future<String> getOrCreateConversation(String otherUserId) async {
    final convId = await _service.getOrCreateConversation(otherUserId);
    unawaited(loadConversations());
    return convId;
  }

  Stream<List<MessageModel>> watchMessages(String conversationId) {
    return _service.watchMessages(conversationId);
  }

  Future<bool> sendTextMessage({
    required String conversationId,
    required String text,
  }) async {
    if (text.trim().isEmpty) return false;
    _isSending = true;
    notifyListeners();
    try {
      await _service.sendTextMessage(
        conversationId: conversationId,
        text: text,
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  Future<bool> sendImageMessage({
    required String conversationId,
    required File imageFile,
    String caption = '',
  }) async {
    _isSending = true;
    notifyListeners();
    try {
      await _service.sendImageMessage(
        conversationId: conversationId,
        imageFile: imageFile,
        caption: caption,
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  Future<void> markAsSeen(String conversationId) async {
    await _service.markMessagesAsSeen(conversationId);
    unawaited(loadConversations());
  }

  Future<void> deleteMessage(String messageId) async {
    await _service.deleteMessage(messageId);
    unawaited(loadConversations());
  }

  void clear() {
    stopConversationsRealtime();
    _conversations = [];
    notifyListeners();
  }

  @override
  void dispose() {
    stopConversationsRealtime();
    super.dispose();
  }
}
