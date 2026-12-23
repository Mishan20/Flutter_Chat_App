import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mi_chat_app/config/supabase_config.dart';
import 'package:mi_chat_app/providers/auth_provider.dart';
import 'package:mi_chat_app/providers/theme_provider.dart';
import 'package:mi_chat_app/screens/home/home_shell.dart';
import 'package:mi_chat_app/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  static const String _savedPhoneKey = 'mi_chat_saved_phone';
  static const String _savedPassKey = 'mi_chat_saved_pass';

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _localAuth = LocalAuthentication();

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _hasSavedBiometricLogin = false;
  String _savedPhone = '';
  bool _biometricBusy = false;

  @override
  void initState() {
    super.initState();
    _loadSavedBiometricState();
  }

  Future<void> _loadSavedBiometricState() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString(_savedPhoneKey) ?? '';
    final pass = prefs.getString(_savedPassKey) ?? '';
    if (mounted) {
      setState(() {
        _savedPhone = phone;
        _hasSavedBiometricLogin = phone.isNotEmpty && pass.isNotEmpty;
        if (phone.isNotEmpty && _phoneCtrl.text.isEmpty) {
          _phoneCtrl.text = phone;
        }
      });
    }
  }

  Future<void> _saveCredentialsForBiometrics(String phone, String pass) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_savedPhoneKey, phone.trim());
    await prefs.setString(_savedPassKey, pass);
  }

  Future<void> _loginWithBiometrics() async {
    if (_biometricBusy) return;
    if (!_hasSavedBiometricLogin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sign in once with your mobile number & password to enable quick Face ID / Fingerprint login.',
          ),
        ),
      );
      return;
    }

    setState(() => _biometricBusy = true);
    try {
      final supported = await _localAuth.canCheckBiometrics ||
          await _localAuth.isDeviceSupported();
      if (!supported) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Biometric login is not supported on this device.'),
            ),
          );
        }
        return;
      }

      final didAuth = await _localAuth.authenticate(
        localizedReason: 'Sign in to MI Chat as $_savedPhone',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!didAuth || !mounted) return;

      final prefs = await SharedPreferences.getInstance();
      final phone = prefs.getString(_savedPhoneKey) ?? '';
      final pass = prefs.getString(_savedPassKey) ?? '';

      final auth = context.read<AuthProvider>();
      final ok = await auth.signInWithPhone(phone: phone, password: pass);
      if (!mounted) return;
      if (ok) {
        context.read<ThemeProvider>().unlockApp();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeShell()),
        );
      } else if (auth.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(auth.errorMessage!)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Biometric login failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _biometricBusy = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!SupabaseConfig.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please add your Supabase URL & Anon Key in lib/config/supabase_config.dart first.',
          ),
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final auth = context.read<AuthProvider>();
    if (_isSignUp) {
      final result = await auth.signUpWithPhone(
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        password: _passwordCtrl.text,
      );
      if (!mounted) return;
      if (result == SignUpResult.signedIn) {
        await _saveCredentialsForBiometrics(_phoneCtrl.text, _passwordCtrl.text);
        if (!mounted) return;
        context.read<ThemeProvider>().unlockApp();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeShell()),
        );
      } else if (result == SignUpResult.needsEmailVerification) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Account created! Turn OFF "Confirm email" in Supabase Auth settings to sign in instantly.',
            ),
          ),
        );
        setState(() => _isSignUp = false);
      } else if (auth.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(auth.errorMessage!)),
        );
      }
    } else {
      final ok = await auth.signInWithPhone(
        phone: _phoneCtrl.text,
        password: _passwordCtrl.text,
      );
      if (!mounted) return;
      if (ok) {
        await _saveCredentialsForBiometrics(_phoneCtrl.text, _passwordCtrl.text);
        if (!mounted) return;
        context.read<ThemeProvider>().unlockApp();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeShell()),
        );
      } else if (auth.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(auth.errorMessage!)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeProvider = context.watch<ThemeProvider>();
    final accent = themeProvider.accentColor;
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [Color(0xFF0B141A), Color(0xFF11222C)]
                : const [Color(0xFFF0F4F8), Color(0xFFE0F7EF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton.filledTonal(
                    onPressed: themeProvider.toggleTheme,
                    tooltip:
                        isDark ? 'Switch to light mode' : 'Switch to dark mode',
                    icon: Icon(
                      isDark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 78,
                  height: 78,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent, AppColors.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.35),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Image.asset(
                    'assets/splash/chat_app_icon.png',
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _isSignUp ? 'Create Account' : 'Welcome to MI Chat',
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isSignUp
                      ? 'Register with your mobile number to start chatting'
                      : 'Sign in with your mobile number or biometrics',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark
                        ? AppColors.darkTextMuted
                        : AppColors.lightTextMuted,
                  ),
                ),
                const SizedBox(height: 22),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_isSignUp) ...[
                            TextFormField(
                              controller: _nameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Full Name',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                              validator: (v) {
                                if (_isSignUp &&
                                    (v == null || v.trim().length < 2)) {
                                  return 'Enter your name';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Mobile Number',
                              hintText: '0771234567 or +94771234567',
                              prefixIcon: Icon(Icons.phone_android_rounded),
                            ),
                            validator: (v) {
                              final digits =
                                  (v ?? '').replaceAll(RegExp(r'[^\d]'), '');
                              if (digits.length < 9 || digits.length > 15) {
                                return 'Enter a valid mobile number';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordCtrl,
                            obscureText: _obscurePassword,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon:
                                  const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword),
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 52,
                            child: FilledButton(
                              onPressed: auth.isLoading ? null : _submit,
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              child: auth.isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      _isSignUp ? 'Create Account' : 'Sign In',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                          if (!_isSignUp) ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 48,
                              child: OutlinedButton.icon(
                                onPressed: (_biometricBusy || auth.isLoading)
                                    ? null
                                    : _loginWithBiometrics,
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: accent, width: 1.3),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon: Icon(Icons.fingerprint_rounded,
                                    color: accent, size: 22),
                                label: Text(
                                  _biometricBusy
                                      ? 'Verifying...'
                                      : 'Login with Face ID / Fingerprint',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextButton(
                  onPressed: auth.isLoading
                      ? null
                      : () {
                          auth.clearError();
                          setState(() => _isSignUp = !_isSignUp);
                        },
                  child: Text(
                    _isSignUp
                        ? 'Already have an account? Sign In'
                        : "Don't have an account? Create one",
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
