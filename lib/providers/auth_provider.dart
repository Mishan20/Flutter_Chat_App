import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mi_chat_app/models/user_model.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthProvider extends ChangeNotifier {
  final SupabaseService _service = SupabaseService.instance;

  UserModel? _profile;
  UserModel? get profile => _profile;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _service.isReady && _service.currentAuthUser != null;

  StreamSubscription<AuthState>? _authSub;

  AuthProvider() {
    if (_service.isReady) {
      _initAuthListener();
    }
  }

  void _initAuthListener() {
    if (_service.currentUserId != null) {
      loadMyProfile();
    }
    _authSub = _service.authStateChanges.listen((data) async {
      final event = data.event;
      if (event == AuthChangeEvent.signedIn ||
          event == AuthChangeEvent.tokenRefreshed) {
        await loadMyProfile();
      } else if (event == AuthChangeEvent.signedOut) {
        _profile = null;
        notifyListeners();
      }
    });
  }

  Future<void> loadMyProfile() async {
    final uid = _service.currentUserId;
    if (uid == null) return;
    try {
      final user = _service.currentAuthUser;
      if (user != null) {
        await _service.ensureProfileExists(user: user);
      }
      _profile = await _service.getProfile(uid);
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> signInWithPhone({
    required String phone,
    required String password,
  }) async {
    _setLoading(true);
    _errorMessage = null;
    try {
      await _service.signInWithPhone(phone: phone, password: password);
      await loadMyProfile();
      _setLoading(false);
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message.replaceAll('email', 'mobile number');
      _setLoading(false);
      return false;
    } on PostgrestException catch (e) {
      _errorMessage = 'Database error: ${e.message}';
      _setLoading(false);
      return false;
    } catch (e) {
      _errorMessage = 'Sign in failed: $e';
      _setLoading(false);
      return false;
    }
  }

  Future<SignUpResult> signUpWithPhone({
    required String name,
    required String phone,
    required String password,
  }) async {
    _setLoading(true);
    _errorMessage = null;
    try {
      final response = await _service.signUpWithPhone(
        name: name,
        phone: phone,
        password: password,
      );
      if (response.session != null) {
        await loadMyProfile();
        _setLoading(false);
        return SignUpResult.signedIn;
      }
      _setLoading(false);
      return SignUpResult.needsEmailVerification;
    } on AuthException catch (e) {
      _errorMessage = e.message.replaceAll('email', 'mobile number');
      _setLoading(false);
      return SignUpResult.failed;
    } on PostgrestException catch (e) {
      _errorMessage = 'Database error: ${e.message}';
      _setLoading(false);
      return SignUpResult.failed;
    } catch (e) {
      _errorMessage = 'Sign up failed: $e';
      _setLoading(false);
      return SignUpResult.failed;
    }
  }

  Future<bool> updateProfile({
    String? name,
    String? bio,
    bool? showLastSeen,
    bool? showOnlineStatus,
    bool? showReadReceipts,
  }) async {
    _setLoading(true);
    try {
      final updated = await _service.updateProfile(
        name: name,
        bio: bio,
        showLastSeen: showLastSeen,
        showOnlineStatus: showOnlineStatus,
        showReadReceipts: showReadReceipts,
      );
      if (updated != null) {
        _profile = updated;
      }
      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = 'Could not update profile.';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> uploadAvatar(File imageFile) async {
    _setLoading(true);
    try {
      final url = await _service.uploadMedia(
        file: imageFile,
        folder: 'avatars',
      );
      final updated = await _service.updateProfile(avatarUrl: url);
      if (updated != null) {
        _profile = updated;
      }
      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = 'Could not upload avatar.';
      _setLoading(false);
      return false;
    }
  }

  Future<void> signOut() async {
    _setLoading(true);
    try {
      await _service.signOut();
      _profile = null;
    } finally {
      _setLoading(false);
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}

enum SignUpResult { signedIn, needsEmailVerification, failed }
