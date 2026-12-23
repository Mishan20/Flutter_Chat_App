import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/providers/user_provider.dart';
import 'package:mi_chat_app/screens/home/tabs/contacts_tab.dart';
import 'package:mi_chat_app/screens/home/tabs/conversations_tab.dart';
import 'package:mi_chat_app/screens/home/tabs/profile_tab.dart';
import 'package:mi_chat_app/screens/home/tabs/status_tab.dart';
import 'package:mi_chat_app/services/notification_service.dart';
import 'package:mi_chat_app/services/update_service.dart';
import 'package:mi_chat_app/widgets/biometric_lock_screen.dart';
import 'package:mi_chat_app/widgets/update_dialog.dart';
import 'package:provider/provider.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  Timer? _presenceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<UserProvider>().updateOnlineStatus(true);
      _startPresenceHeartbeat();
      final chat = context.read<ChatProvider>();
      chat.loadConversations(showLoader: true);
      chat.startConversationsRealtime();
      NotificationService.instance.init().then((_) {
        NotificationService.instance.startListeningForMessages();
      });
      _checkForAppUpdate();
    });
  }

  void _startPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        context.read<UserProvider>().updateOnlineStatus(true);
      }
    });
  }

  void _stopPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  Future<void> _checkForAppUpdate() async {
    try {
      final release = await UpdateService.instance.checkForUpdate();
      if (release != null && mounted) {
        await showUpdateDialog(context, release);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _stopPresenceHeartbeat();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final userProvider = context.read<UserProvider>();
    final themeProvider = context.read<ThemeProvider>();
    if (state == AppLifecycleState.resumed) {
      userProvider.updateOnlineStatus(true);
      _startPresenceHeartbeat();
    } else if (state == AppLifecycleState.paused) {
      _stopPresenceHeartbeat();
      userProvider.updateOnlineStatus(false);
      themeProvider.lockApp();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _stopPresenceHeartbeat();
      userProvider.updateOnlineStatus(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();

    if (themeProvider.isLocked) {
      return BiometricLockScreen(
        onUnlocked: themeProvider.unlockApp,
      );
    }

    final totalUnread = context
        .watch<ChatProvider>()
        .conversations
        .fold<int>(0, (sum, c) => sum + c.unreadCount);

    final pages = [
      ConversationsTab(
        onStartNewChat: () => setState(() => _currentIndex = 2),
      ),
      const StatusTab(),
      const ContactsTab(),
      const ProfileTab(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).dividerTheme.color ?? Colors.transparent,
              width: 0.7,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) =>
              setState(() => _currentIndex = index),
          destinations: [
            NavigationDestination(
              icon: Badge(
                isLabelVisible: totalUnread > 0,
                label: Text(totalUnread > 99 ? '99+' : '$totalUnread'),
                child: const Icon(Icons.chat_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: totalUnread > 0,
                label: Text(totalUnread > 99 ? '99+' : '$totalUnread'),
                child: const Icon(Icons.chat_rounded),
              ),
              label: 'Chats',
            ),
            const NavigationDestination(
              icon: Icon(Icons.track_changes_outlined),
              selectedIcon: Icon(Icons.track_changes_rounded),
              label: 'Updates',
            ),
            const NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'Contacts',
            ),
            const NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
