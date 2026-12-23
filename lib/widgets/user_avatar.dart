import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mi_chat_app/theme/app_theme.dart';

class UserAvatar extends StatelessWidget {
  final String name;
  final String imageUrl;
  final double radius;
  final bool showOnlineBadge;
  final bool isOnline;

  const UserAvatar({
    super.key,
    required this.name,
    this.imageUrl = '',
    this.radius = 24,
    this.showOnlineBadge = false,
    this.isOnline = false,
  });

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Color _avatarColor(String seed) {
    const palette = [
      Color(0xFF6366F1),
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFF0EA5E9),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFFEF4444),
      Color(0xFF14B8A6),
    ];
    final hash = seed.codeUnits.fold<int>(0, (acc, c) => acc + c);
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl.trim().isNotEmpty;
    final badgeSize = radius * 0.56;
    final bgColor = _avatarColor(name.isNotEmpty ? name : 'user');

    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: hasImage
                ? CachedNetworkImage(
                    imageUrl: imageUrl,
                    width: radius * 2,
                    height: radius * 2,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => _buildInitials(bgColor),
                    errorWidget: (_, __, ___) => _buildInitials(bgColor),
                  )
                : _buildInitials(bgColor),
          ),
          if (showOnlineBadge && isOnline)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: badgeSize.clamp(10, 16),
                height: badgeSize.clamp(10, 16),
                decoration: BoxDecoration(
                  color: AppColors.secondary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    width: 2.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInitials(Color bgColor) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      color: bgColor,
      alignment: Alignment.center,
      child: Text(
        _initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: (radius * 0.72).clamp(11, 28),
        ),
      ),
    );
  }
}
