class UserModel {
  final String id;
  final String email;
  final String name;
  final String avatarUrl;
  final String bio;
  final bool isOnline;
  final DateTime lastSeen;

  const UserModel({
    required this.id,
    this.email = '',
    required this.name,
    this.avatarUrl = '',
    this.bio = 'Hey there! I am using MI Chat.',
    this.isOnline = false,
    required this.lastSeen,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      name: (json['name'] ?? 'User').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      bio: (json['bio'] ?? 'Hey there! I am using MI Chat.').toString(),
      isOnline: json['is_online'] == true,
      lastSeen: json['last_seen'] != null
          ? DateTime.tryParse(json['last_seen'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'name': name,
        'avatar_url': avatarUrl,
        'bio': bio,
        'is_online': isOnline,
        'last_seen': lastSeen.toUtc().toIso8601String(),
      };

  UserModel copyWith({
    String? id,
    String? email,
    String? name,
    String? avatarUrl,
    String? bio,
    bool? isOnline,
    DateTime? lastSeen,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}
