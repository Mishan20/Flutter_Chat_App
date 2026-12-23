import 'dart:convert';

import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedContact {
  final String name;
  final String phone; // normalized e.g. +94771234567

  const SavedContact({required this.name, required this.phone});

  Map<String, dynamic> toJson() => {'name': name, 'phone': phone};

  factory SavedContact.fromJson(Map<String, dynamic> json) => SavedContact(
        name: (json['name'] ?? '').toString(),
        phone: (json['phone'] ?? '').toString(),
      );
}

class ResolvedContact {
  final SavedContact saved;
  final UserModel? registeredUser; // null = not on MI Chat yet -> show Invite!

  const ResolvedContact({required this.saved, this.registeredUser});

  bool get isOnApp => registeredUser != null;
}

class ContactsService {
  ContactsService._();
  static final ContactsService instance = ContactsService._();

  static const String _key = 'mi_chat_saved_contacts';

  Future<List<SavedContact>> getSavedContacts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => SavedContact.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> addContact({required String name, required String rawPhone}) async {
    final normalized = SupabaseService.instance.normalizePhone(rawPhone);
    final contacts = await getSavedContacts();
    contacts.removeWhere((c) => c.phone == normalized);
    contacts.add(SavedContact(name: name.trim(), phone: normalized));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(contacts.map((c) => c.toJson()).toList()),
    );
  }

  Future<void> removeContact(String normalizedPhone) async {
    final contacts = await getSavedContacts();
    contacts.removeWhere((c) => c.phone == normalizedPhone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(contacts.map((c) => c.toJson()).toList()),
    );
  }

  /// Checks Supabase ONLY for the phone numbers the user saved locally.
  /// Never exposes unrelated users in the database!
  Future<List<ResolvedContact>> resolveSavedContacts() async {
    final saved = await getSavedContacts();
    if (saved.isEmpty) return [];

    final service = SupabaseService.instance;
    final phones = saved.map((c) => c.phone).toList();
    final userMap = <String, UserModel>{};

    try {
      final rows = await service.client
          .from('profiles')
          .select()
          .inFilter('phone', phones);
      for (final row in rows) {
        final u = UserModel.fromJson(row);
        if (u.id != service.currentUserId && u.phone.isNotEmpty) {
          userMap[u.phone] = u;
        }
      }
    } catch (_) {}

    return saved
        .map((c) => ResolvedContact(
              saved: c,
              registeredUser: userMap[c.phone],
            ))
        .toList();
  }
}
