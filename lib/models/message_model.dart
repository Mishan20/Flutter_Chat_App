class MessageModel {
  final String id;
  final String conversationId;
  final String senderId;
  final String content;
  final String messageType; // 'text' | 'image'
  final String? imageUrl;
  final String? replyToId;
  final bool isSeen;
  final DateTime? seenAt;
  final DateTime createdAt;

  const MessageModel({
    required this.id,
    required this.conversationId,
    required this.senderId,
    this.content = '',
    this.messageType = 'text',
    this.imageUrl,
    this.replyToId,
    this.isSeen = false,
    this.seenAt,
    required this.createdAt,
  });

  bool get isImage => messageType == 'image' && (imageUrl?.isNotEmpty ?? false);

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      id: (json['id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      messageType: (json['message_type'] ?? 'text').toString(),
      imageUrl: json['image_url']?.toString(),
      replyToId: json['reply_to_id']?.toString(),
      isSeen: json['is_seen'] == true,
      seenAt: json['seen_at'] != null
          ? DateTime.tryParse(json['seen_at'].toString())?.toLocal()
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toInsertJson() => {
        'conversation_id': conversationId,
        'sender_id': senderId,
        'content': content,
        'message_type': messageType,
        if (imageUrl != null) 'image_url': imageUrl,
        if (replyToId != null) 'reply_to_id': replyToId,
      };
}
