class UserModel {
  final String id;
  final String email;
  final String phone;
  final String name;
  final String avatarUrl;
  final String bio;
  final bool isOnline;
  final DateTime lastSeen;
  final bool showLastSeen;
  final bool showOnlineStatus;
  final bool showReadReceipts;

  const UserModel({
    required this.id,
    this.email = '',
    this.phone = '',
    required this.name,
    this.avatarUrl = '',
    this.bio = 'Hey there! I am using MI Chat.',
    this.isOnline = false,
    required this.lastSeen,
    this.showLastSeen = true,
    this.showOnlineStatus = true,
    this.showReadReceipts = true,
  });

  bool get isActuallyOnline =>
      isOnline && DateTime.now().difference(lastSeen).inSeconds < 90;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      name: (json['name'] ?? 'User').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      bio: (json['bio'] ?? 'Hey there! I am using MI Chat.').toString(),
      isOnline: json['is_online'] == true,
      lastSeen: json['last_seen'] != null
          ? DateTime.tryParse(json['last_seen'].toString())?.toLocal() ??
              DateTime.now()
          : DateTime.now(),
      showLastSeen: json['show_last_seen'] != false,
      showOnlineStatus: json['show_online_status'] != false,
      showReadReceipts: json['show_read_receipts'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'phone': phone,
        'name': name,
        'avatar_url': avatarUrl,
        'bio': bio,
        'is_online': isOnline,
        'last_seen': lastSeen.toUtc().toIso8601String(),
        'show_last_seen': showLastSeen,
        'show_online_status': showOnlineStatus,
        'show_read_receipts': showReadReceipts,
      };

  UserModel copyWith({
    String? id,
    String? email,
    String? phone,
    String? name,
    String? avatarUrl,
    String? bio,
    bool? isOnline,
    DateTime? lastSeen,
    bool? showLastSeen,
    bool? showOnlineStatus,
    bool? showReadReceipts,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
      showLastSeen: showLastSeen ?? this.showLastSeen,
      showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
      showReadReceipts: showReadReceipts ?? this.showReadReceipts,
    );
  }
}
