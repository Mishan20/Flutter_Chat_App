import 'package:flutter/material.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider extends ChangeNotifier {
  static const String _modeKey = 'mi_chat_theme_mode';
  static const String _presetKey = 'mi_chat_theme_preset';
  static const String _biometricKey = 'mi_chat_biometric_lock';

  ThemeMode _themeMode = ThemeMode.dark;
  AppThemePreset _preset = AppThemePreset.whatsappGreen;
  bool _biometricLockEnabled = false;
  bool _isLocked = false;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  AppThemePreset get preset => _preset;
  Color get accentColor => _preset.accent;
  bool get biometricLockEnabled => _biometricLockEnabled;
  bool get isLocked => _isLocked;

  Color bubbleMineColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? _preset.darkBubbleMine
        : _preset.lightBubbleMine;
  }

  ThemeProvider() {
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMode = prefs.getString(_modeKey);
    _themeMode = savedMode == 'light' ? ThemeMode.light : ThemeMode.dark;

    final savedPreset = prefs.getString(_presetKey);
    if (savedPreset != null) {
      _preset = AppThemePreset.values.firstWhere(
        (p) => p.name == savedPreset,
        orElse: () => AppThemePreset.whatsappGreen,
      );
    }

    _biometricLockEnabled = prefs.getBool(_biometricKey) ?? false;
    _isLocked = _biometricLockEnabled;
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    _themeMode = isDarkMode ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, isDarkMode ? 'dark' : 'light');
  }

  Future<void> setPreset(AppThemePreset newPreset) async {
    _preset = newPreset;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_presetKey, newPreset.name);
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    _biometricLockEnabled = enabled;
    if (!enabled) _isLocked = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_biometricKey, enabled);
  }

  void lockApp() {
    if (_biometricLockEnabled && !_isLocked) {
      _isLocked = true;
      notifyListeners();
    }
  }

  void unlockApp() {
    if (_isLocked) {
      _isLocked = false;
      notifyListeners();
    }
  }
}
