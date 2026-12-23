import 'package:mi_chat_app/models/user_model.dart';

class ConversationModel {
  final String id;
  final String user1Id;
  final String user2Id;
  final String lastMessage;
  final String lastMessageType; // 'text' | 'image'
  final String? lastMessageSenderId;
  final DateTime lastMessageAt;
  final UserModel? otherUser;
  final int unreadCount;

  const ConversationModel({
    required this.id,
    required this.user1Id,
    required this.user2Id,
    this.lastMessage = '',
    this.lastMessageType = 'text',
    this.lastMessageSenderId,
    required this.lastMessageAt,
    this.otherUser,
    this.unreadCount = 0,
  });

  factory ConversationModel.fromJson(
    Map<String, dynamic> json, {
    UserModel? otherUser,
    int unreadCount = 0,
  }) {
    return ConversationModel(
      id: (json['id'] ?? '').toString(),
      user1Id: (json['user1_id'] ?? '').toString(),
      user2Id: (json['user2_id'] ?? '').toString(),
      lastMessage: (json['last_message'] ?? '').toString(),
      lastMessageType: (json['last_message_type'] ?? 'text').toString(),
      lastMessageSenderId: json['last_message_sender_id']?.toString(),
      lastMessageAt: json['last_message_at'] != null
          ? DateTime.tryParse(json['last_message_at'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      otherUser: otherUser,
      unreadCount: unreadCount,
    );
  }

  String otherUserId(String myId) => user1Id == myId ? user2Id : user1Id;

  ConversationModel copyWith({
    UserModel? otherUser,
    int? unreadCount,
  }) {
    return ConversationModel(
      id: id,
      user1Id: user1Id,
      user2Id: user2Id,
      lastMessage: lastMessage,
      lastMessageType: lastMessageType,
      lastMessageSenderId: lastMessageSenderId,
      lastMessageAt: lastMessageAt,
      otherUser: otherUser ?? this.otherUser,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}
