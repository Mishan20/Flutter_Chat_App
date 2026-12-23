import 'package:mi_chat_app/models/user_model.dart';

class ConversationModel {
  final String id;
  final String? user1Id;
  final String? user2Id;
  final bool isGroup;
  final String? groupName;
  final String groupAvatarUrl;
  final String groupDescription;
  final String? createdBy;
  final String lastMessage;
  final String lastMessageType; // 'text' | 'image' | 'audio'
  final String? lastMessageSenderId;
  final bool lastMessageIsSeen;
  final DateTime lastMessageAt;
  final UserModel? otherUser;
  final int unreadCount;

  const ConversationModel({
    required this.id,
    this.user1Id,
    this.user2Id,
    this.isGroup = false,
    this.groupName,
    this.groupAvatarUrl = '',
    this.groupDescription = '',
    this.createdBy,
    this.lastMessage = '',
    this.lastMessageType = 'text',
    this.lastMessageSenderId,
    this.lastMessageIsSeen = false,
    required this.lastMessageAt,
    this.otherUser,
    this.unreadCount = 0,
  });

  String get displayName =>
      isGroup ? (groupName?.isNotEmpty == true ? groupName! : 'Group') : (otherUser?.name ?? 'User');

  String get displayAvatar =>
      isGroup ? groupAvatarUrl : (otherUser?.avatarUrl ?? '');

  factory ConversationModel.fromJson(
    Map<String, dynamic> json, {
    UserModel? otherUser,
    int unreadCount = 0,
    bool lastMessageIsSeen = false,
  }) {
    return ConversationModel(
      id: (json['id'] ?? '').toString(),
      user1Id: json['user1_id']?.toString(),
      user2Id: json['user2_id']?.toString(),
      isGroup: json['is_group'] == true,
      groupName: json['group_name']?.toString(),
      groupAvatarUrl: (json['group_avatar_url'] ?? '').toString(),
      groupDescription: (json['group_description'] ?? '').toString(),
      createdBy: json['created_by']?.toString(),
      lastMessage: (json['last_message'] ?? '').toString(),
      lastMessageType: (json['last_message_type'] ?? 'text').toString(),
      lastMessageSenderId: json['last_message_sender_id']?.toString(),
      lastMessageIsSeen: lastMessageIsSeen,
      lastMessageAt: json['last_message_at'] != null
          ? DateTime.tryParse(json['last_message_at'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      otherUser: otherUser,
      unreadCount: unreadCount,
    );
  }

  String otherUserId(String myId) => user1Id == myId ? (user2Id ?? '') : (user1Id ?? '');
}
