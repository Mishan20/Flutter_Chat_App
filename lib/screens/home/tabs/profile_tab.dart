import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mi_chat_app/providers/auth_provider.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/auth/sign_in_page.dart';
import 'package:mi_chat_app/services/update_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/update_dialog.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final _picker = ImagePicker();
  String _appVersion = '...';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    UpdateService.instance.getCurrentVersion().then((v) {
      if (mounted) setState(() => _appVersion = v);
    }).catchError((_) {});
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final release = await UpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (release != null) {
        await showUpdateDialog(context, release);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('You are on the latest version (v$_appVersion)!')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not check for updates right now.')),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _pickAndUploadAvatar() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      imageQuality: 80,
    );
    if (picked == null || !mounted) return;

    final ok = await context.read<AuthProvider>().uploadAvatar(File(picked.path));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Profile photo updated!' : 'Failed to upload photo.'),
      ),
    );
  }

  Future<void> _editField({
    required String title,
    required String initialValue,
    required Future<bool> Function(String value) onSave,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: title.contains('Bio') ? 3 : 1,
          decoration: InputDecoration(hintText: 'Enter $title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true && ctrl.text.trim().isNotEmpty && mounted) {
      final ok = await onSave(ctrl.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? 'Updated!' : 'Update failed.')),
      );
    }
    ctrl.dispose();
  }

  Future<void> _confirmSignOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out of MI Chat?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );

    if (yes == true && mounted) {
      context.read<ChatProvider>().clear();
      await context.read<AuthProvider>().signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SignInPage()),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final theme = context.watch<ThemeProvider>();
    final isDark = theme.isDarkMode;
    final profile = auth.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Profile Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Stack(
                    children: [
                      UserAvatar(
                        name: profile?.name ?? 'User',
                        imageUrl: profile?.avatarUrl ?? '',
                        radius: 46,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Material(
                          color: AppColors.primary,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: auth.isLoading ? null : _pickAndUploadAvatar,
                            customBorder: const CircleBorder(),
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.camera_alt_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    profile?.name ?? 'Loading...',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profile?.email ?? '',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: isDark
                          ? AppColors.darkTextMuted
                          : AppColors.lightTextMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    profile?.bio ?? 'Hey there! I am using MI Chat.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: isDark
                          ? AppColors.darkTextMuted
                          : AppColors.lightTextMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Settings Card
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Display Name'),
                  subtitle: Text(profile?.name ?? ''),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _editField(
                    title: 'Display Name',
                    initialValue: profile?.name ?? '',
                    onSave: (v) => auth.updateProfile(name: v),
                  ),
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('Bio / Status'),
                  subtitle: Text(profile?.bio ?? ''),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _editField(
                    title: 'Bio / Status',
                    initialValue: profile?.bio ?? '',
                    onSave: (v) => auth.updateProfile(bio: v),
                  ),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  ),
                  title: const Text('Dark Mode'),
                  subtitle: Text(isDark ? 'Dark theme enabled' : 'Light theme enabled'),
                  value: isDark,
                  onChanged: (_) => theme.toggleTheme(),
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: const Icon(Icons.system_update_rounded),
                  title: const Text('Check for Updates'),
                  subtitle: Text('Current version: v$_appVersion'),
                  trailing: _checkingUpdate
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _checkingUpdate ? null : _checkForUpdates,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Sign Out Button
          Card(
            child: ListTile(
              leading: const Icon(Icons.logout_rounded, color: AppColors.danger),
              title: const Text(
                'Sign Out',
                style: TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: _confirmSignOut,
            ),
          ),
        ],
      ),
    );
  }
}
