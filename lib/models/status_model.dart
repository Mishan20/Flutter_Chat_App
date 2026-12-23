import 'package:mi_chat_app/models/user_model.dart';

class StatusModel {
  final String id;
  final String userId;
  final String mediaType; // 'text' | 'image'
  final String textContent;
  final String? imageUrl;
  final String bgColor;
  final List<String> viewerIds;
  final DateTime createdAt;
  final DateTime expiresAt;
  final UserModel? user;

  const StatusModel({
    required this.id,
    required this.userId,
    this.mediaType = 'text',
    this.textContent = '',
    this.imageUrl,
    this.bgColor = '#075E54',
    this.viewerIds = const [],
    required this.createdAt,
    required this.expiresAt,
    this.user,
  });

  bool get isImage => mediaType == 'image' && (imageUrl?.isNotEmpty ?? false);

  factory StatusModel.fromJson(Map<String, dynamic> json, {UserModel? user}) {
    final viewers = (json['viewer_ids'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    return StatusModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      mediaType: (json['media_type'] ?? 'text').toString(),
      textContent: (json['text_content'] ?? '').toString(),
      imageUrl: json['image_url']?.toString(),
      bgColor: (json['bg_color'] ?? '#075E54').toString(),
      viewerIds: viewers,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'].toString())?.toLocal() ??
              DateTime.now().add(const Duration(hours: 24))
          : DateTime.now().add(const Duration(hours: 24)),
      user: user,
    );
  }
}
