import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mi_chat_app/models/conversation_model.dart';
import 'package:mi_chat_app/providers/chat_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/chat/chat_screen.dart';
import 'package:mi_chat_app/services/contacts_service.dart';
import 'package:mi_chat_app/widgets/user_avatar.dart';
import 'package:provider/provider.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _picker = ImagePicker();
  final Set<String> _selectedIds = {};

  File? _groupAvatar;
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      imageQuality: 80,
    );
    if (picked != null && mounted) {
      setState(() => _groupAvatar = File(picked.path));
    }
  }

  Future<void> _createGroup() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a group name.')),
      );
      return;
    }
    if (_selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least 1 member.')),
      );
      return;
    }

    setState(() => _creating = true);
    try {
      final convId = await context.read<ChatProvider>().createGroupConversation(
            name: name,
            description: _descCtrl.text.trim(),
            avatarFile: _groupAvatar,
            memberIds: _selectedIds.toList(),
          );
      if (!mounted) return;
      final groupConv = ConversationModel(
        id: convId,
        isGroup: true,
        groupName: name,
        groupDescription: _descCtrl.text.trim(),
        lastMessageAt: DateTime.now(),
      );
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: convId,
            conversation: groupConv,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not create group. Did you run schema_v2_upgrade.sql?'),
        ),
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.watch<ThemeProvider>().accentColor;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Group'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _pickAvatar,
                  child: CircleAvatar(
                    radius: 30,
                    backgroundColor: accent.withValues(alpha: 0.16),
                    backgroundImage:
                        _groupAvatar != null ? FileImage(_groupAvatar!) : null,
                    child: _groupAvatar == null
                        ? Icon(Icons.camera_alt_rounded, color: accent)
                        : null,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Group name',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _descCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Description (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Select members (${_selectedIds.length} selected)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<ResolvedContact>>(
              future: ContactsService.instance.resolveSavedContacts(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final registered = (snapshot.data ?? [])
                    .where((c) => c.isOnApp)
                    .toList();
                if (registered.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No saved MI Chat contacts yet. Add friends in the Contacts tab first!',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: registered.length,
                  itemBuilder: (context, i) {
                    final item = registered[i];
                    final u = item.registeredUser!;
                    final selected = _selectedIds.contains(u.id);
                    return CheckboxListTile(
                      value: selected,
                      activeColor: accent,
                      secondary: UserAvatar(
                        name: item.saved.name,
                        imageUrl: u.avatarUrl,
                        radius: 22,
                      ),
                      title: Text(item.saved.name),
                      subtitle: Text(
                        item.saved.phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _selectedIds.add(u.id);
                          } else {
                            _selectedIds.remove(u.id);
                          }
                        });
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _creating ? null : _createGroup,
        icon: _creating
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.check_rounded),
        label: Text(_creating ? 'Creating...' : 'Create Group'),
      ),
    );
  }
}
