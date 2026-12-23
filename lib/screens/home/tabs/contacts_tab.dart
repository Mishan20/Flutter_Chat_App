import 'package:flutter/material.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/chat/chat_screen.dart';
import 'package:mi_chat_app/services/contacts_service.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timeago/timeago.dart' as timeago;

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key});

  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  List<ResolvedContact> _contacts = [];
  bool _loading = true;
  bool _openingChat = false;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    if (mounted) setState(() => _loading = true);
    try {
      final list = await ContactsService.instance.resolveSavedContacts();
      if (mounted) setState(() => _contacts = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showAddContactDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Contact'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Mobile Number',
                  hintText: '0771234567 or +94771234567',
                  prefixIcon: Icon(Icons.phone_android_rounded),
                ),
                validator: (v) {
                  final digits = (v ?? '').replaceAll(RegExp(r'[^\d]'), '');
                  if (digits.length < 9 || digits.length > 15) {
                    return 'Enter a valid mobile number';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (added == true && mounted) {
      await ContactsService.instance.addContact(
        name: nameCtrl.text,
        rawPhone: phoneCtrl.text,
      );
      await _loadContacts();
    }

    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  Future<void> _startChat(UserModel user) async {
    if (_openingChat) return;
    setState(() => _openingChat = true);
    try {
      final chatProvider = context.read<ChatProvider>();
      final convId = await chatProvider.getOrCreateConversation(user.id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: convId,
            otherUser: user,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open chat. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  void _inviteContact(SavedContact contact) {
    Share.share(
      'Hey ${contact.name}! I am using MI Chat. Join me to chat faster with voice notes, status & private messaging!',
      subject: 'Join me on MI Chat',
    );
  }

  Future<void> _deleteContact(SavedContact contact) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Contact'),
        content: Text('Remove ${contact.name} from your saved contacts?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await ContactsService.instance.removeContact(contact.phone);
      await _loadContacts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = context.watch<ThemeProvider>().accentColor;

    final filtered = _contacts.where((c) {
      if (_query.isEmpty) return true;
      return c.saved.name.toLowerCase().contains(_query) ||
          c.saved.phone.toLowerCase().contains(_query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          IconButton(
            tooltip: 'Add contact',
            onPressed: _showAddContactDialog,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadContacts,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search saved contacts...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            Icon(
                              Icons.contacts_outlined,
                              size: 56,
                              color: isDark
                                  ? AppColors.darkTextMuted
                                  : AppColors.lightTextMuted,
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'No saved contacts yet',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 36),
                              child: Text(
                                'Save a friend\'s mobile number to check if they are on MI Chat or invite them!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: isDark
                                      ? AppColors.darkTextMuted
                                      : AppColors.lightTextMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Center(
                              child: FilledButton.icon(
                                onPressed: _showAddContactDialog,
                                style: FilledButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.person_add_rounded),
                                label: const Text('Add Contact'),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 84),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final saved = item.saved;
                            final user = item.registeredUser;

                            return ListTile(
                              onLongPress: () => _deleteContact(saved),
                              onTap: user != null
                                  ? () => _startChat(user)
                                  : () => _inviteContact(saved),
                              leading: UserAvatar(
                                name: saved.name,
                                imageUrl: user?.avatarUrl ?? '',
                                radius: 24,
                                showOnlineBadge: user != null &&
                                    user.showOnlineStatus,
                                isOnline: user?.isActuallyOnline ?? false,
                              ),
                              title: Text(
                                saved.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                user != null
                                    ? (user.showOnlineStatus &&
                                            user.isActuallyOnline
                                        ? 'Online'
                                        : (user.showLastSeen
                                            ? 'Last seen ${timeago.format(user.lastSeen)}'
                                            : saved.phone))
                                    : '${saved.phone} • Not on MI Chat',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: user != null &&
                                          user.showOnlineStatus &&
                                          user.isActuallyOnline
                                      ? AppColors.secondary
                                      : (isDark
                                          ? AppColors.darkTextMuted
                                          : AppColors.lightTextMuted),
                                ),
                              ),
                              trailing: user != null
                                  ? Icon(
                                      Icons.chat_bubble_outline_rounded,
                                      color: accent,
                                      size: 20,
                                    )
                                  : OutlinedButton(
                                      onPressed: () => _inviteContact(saved),
                                      style: OutlinedButton.styleFrom(
                                        side: BorderSide(color: accent),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 6,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: Text(
                                        'Invite',
                                        style: TextStyle(
                                          color: accent,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddContactDialog,
        tooltip: 'Add contact',
        child: const Icon(Icons.person_add_rounded),
      ),
    );
  }
}
