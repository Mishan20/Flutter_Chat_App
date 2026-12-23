import 'package:flutter/material.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/services/supabase_service.dart';

class UserProvider extends ChangeNotifier {
  final SupabaseService _service = SupabaseService.instance;

  Future<void> updateOnlineStatus(bool isOnline) async {
    if (!_service.isReady) return;
    await _service.updateOnlineStatus(isOnline);
  }

  Stream<List<UserModel>> watchContacts() {
    if (!_service.isReady) return const Stream.empty();
    return _service.watchAllOtherUsers();
  }
}
