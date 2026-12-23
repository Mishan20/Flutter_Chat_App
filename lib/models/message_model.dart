class MessageModel {
  final String id;
  final String conversationId;
  final String senderId;
  final String content;
  final String messageType; // 'text' | 'image' | 'audio'
  final String? imageUrl;
  final String? audioUrl;
  final int? audioDurationSec;
  final String? replyToId;
  final Map<String, String> reactions; // {userId: emoji}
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
    this.audioUrl,
    this.audioDurationSec,
    this.replyToId,
    this.reactions = const {},
    this.isSeen = false,
    this.seenAt,
    required this.createdAt,
  });

  bool get isImage => messageType == 'image' && (imageUrl?.isNotEmpty ?? false);
  bool get isAudio => messageType == 'audio' && (audioUrl?.isNotEmpty ?? false);

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    final rawReactions = json['reactions'];
    final parsedReactions = <String, String>{};
    if (rawReactions is Map) {
      rawReactions.forEach((k, v) {
        if (k != null && v != null) {
          parsedReactions[k.toString()] = v.toString();
        }
      });
    }

    return MessageModel(
      id: (json['id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      senderId: (json['sender_id'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      messageType: (json['message_type'] ?? 'text').toString(),
      imageUrl: json['image_url']?.toString(),
      audioUrl: json['audio_url']?.toString(),
      audioDurationSec: json['audio_duration_sec'] is int
          ? json['audio_duration_sec'] as int
          : int.tryParse(json['audio_duration_sec']?.toString() ?? ''),
      replyToId: json['reply_to_id']?.toString(),
      reactions: parsedReactions,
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
}
