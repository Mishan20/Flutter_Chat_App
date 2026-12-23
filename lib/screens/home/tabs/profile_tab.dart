import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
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
  final _localAuth = LocalAuthentication();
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

  Future<void> _toggleBiometric(bool enable) async {
    final theme = context.read<ThemeProvider>();
    if (!enable) {
      await theme.setBiometricLockEnabled(false);
      return;
    }

    try {
      final supported = await _localAuth.canCheckBiometrics ||
          await _localAuth.isDeviceSupported();
      if (!supported) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Biometrics / device lock not available on this phone.'),
            ),
          );
        }
        return;
      }

      final ok = await _localAuth.authenticate(
        localizedReason: 'Confirm Face ID or Fingerprint to enable App Lock',
        options: const AuthenticationOptions(biometricOnly: false),
      );
      if (ok && mounted) {
        await theme.setBiometricLockEnabled(true);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Biometric App Lock enabled!')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not enable biometric lock.')),
      );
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
          maxLines: title.contains('About') ? 3 : 1,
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
    final accent = theme.accentColor;
    final profile = auth.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Profile Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Stack(
                    children: [
                      UserAvatar(
                        name: profile?.name ?? 'User',
                        imageUrl: profile?.avatarUrl ?? '',
                        radius: 34,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Material(
                          color: accent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: auth.isLoading ? null : _pickAndUploadAvatar,
                            customBorder: const CircleBorder(),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(
                                Icons.camera_alt_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile?.name ?? 'Loading...',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          profile?.bio ?? 'Hey there! I am using MI Chat.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _editField(
                      title: 'Display Name',
                      initialValue: profile?.name ?? '',
                      onSave: (v) => auth.updateProfile(name: v),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const _SectionHeader('Account'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('About'),
                  subtitle: Text(profile?.bio ?? ''),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _editField(
                    title: 'About / Bio',
                    initialValue: profile?.bio ?? '',
                    onSave: (v) => auth.updateProfile(bio: v),
                  ),
                ),
              ],
            ),
          ),

          const _SectionHeader('Appearance & Themes'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  ),
                  title: const Text('Dark Mode'),
                  subtitle: Text(isDark ? 'Dark theme active' : 'Light theme active'),
                  value: isDark,
                  onChanged: (_) => theme.toggleTheme(),
                ),
                const Divider(indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Chat Accent Theme',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: AppThemePreset.values.map((preset) {
                          final selected = theme.preset == preset;
                          return GestureDetector(
                            onTap: () => theme.setPreset(preset),
                            child: Column(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: preset.accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? (isDark ? Colors.white : Colors.black)
                                          : Colors.transparent,
                                      width: 3,
                                    ),
                                  ),
                                  child: selected
                                      ? const Icon(Icons.check_rounded,
                                          color: Colors.white, size: 20)
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  preset.label.split(' ').last,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const _SectionHeader('Privacy & Security'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: const Text('Biometric App Lock'),
                  subtitle: const Text('Face ID / Fingerprint to unlock'),
                  value: theme.biometricLockEnabled,
                  onChanged: _toggleBiometric,
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.access_time_rounded),
                  title: const Text('Show Last Seen'),
                  subtitle: const Text('Let others see when you were last active'),
                  value: profile?.showLastSeen ?? true,
                  onChanged: (v) => auth.updateProfile(showLastSeen: v),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.circle_outlined),
                  title: const Text('Show Online Status'),
                  subtitle: const Text('Display green dot while active'),
                  value: profile?.showOnlineStatus ?? true,
                  onChanged: (v) => auth.updateProfile(showOnlineStatus: v),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.done_all_rounded),
                  title: const Text('Read Receipts'),
                  subtitle: const Text('Show blue double-ticks when read'),
                  value: profile?.showReadReceipts ?? true,
                  onChanged: (v) => auth.updateProfile(showReadReceipts: v),
                ),
              ],
            ),
          ),

          const _SectionHeader('App'),
          Card(
            child: Column(
              children: [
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
                const Divider(indent: 56),
                ListTile(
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
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
        ),
      ),
    );
  }
}
