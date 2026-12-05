import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../authentication/widgets/password_reset_sheet.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ManagerSignInScreen extends StatefulWidget {
  const ManagerSignInScreen({super.key});

  @override
  State<ManagerSignInScreen> createState() => _ManagerSignInScreenState();
}

class _ManagerSignInScreenState extends State<ManagerSignInScreen> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  String? _emailError;
  String? _passError;
  bool _rememberMe = true;
  bool _isLoading = false;

  void _handleSignIn() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;

    setState(() {
      _emailError = null;
      _passError = null;
    });

    bool hasError = false;
    if (email.isEmpty) {
      _emailError = 'Please enter your email address';
      hasError = true;
    } else if (!email.contains('@') || !email.contains('.')) {
      _emailError = 'Please enter a valid email address';
      hasError = true;
    }

    if (pass.isEmpty) {
      _passError = 'Please enter your password';
      hasError = true;
    }

    if (hasError) {
      setState(() {});
      return;
    }

    setState(() => _isLoading = true);

    if (AuthService().isLiveMode) {
      if (!AuthService().isLiveBackendConfigured) {
        setState(() {
          _isLoading = false;
          _passError = AuthService().liveInitError ?? 'Cannot sign in: the Kivora server is not configured.';
        });
        return;
      }

      final res = await AuthService().signInWithPassword(email: email, password: pass);
      if (!mounted) return;

      if (!res.isSuccess) {
        setState(() {
          _isLoading = false;
          _passError = res.errorMessage ?? 'Invalid manager credentials.';
        });
        return;
      }

      // Resolve live user state directly from database tables
      try {
        await KivoraService().resolveLiveUserState();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _passError = 'Unable to load manager assignment: $e';
        });
        return;
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      final service = KivoraService();
      if (service.isManagerOrAdmin) {
        context.go('/manager/dashboard');
      } else {
        context.go('/branch/gateway');
      }
      return;
    }

    // Without Supabase (tests only) a test fixture decides where the account lands.
    final offlineSignIn = KivoraService.offlineSignIn;
    if (offlineSignIn == null) {
      setState(() {
        _isLoading = false;
        _passError = 'Sign-in is unavailable right now. Please try again later.';
      });
      return;
    }
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _isLoading = false);
      context.go(offlineSignIn(email, managerPortal: true));
    });
  }

  void _handleForgotPassword() => showPasswordResetSheet(context, initialEmail: _emailCtrl.text.trim());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.surface,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.go('/welcome'),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Logo
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: KivoraColors.primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Center(
                        child: Text(
                          'K',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr('Kivora'),
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('Manage. Track. Grow.'),
                      style: TextStyle(fontSize: 12, color: KivoraColors.primary, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 36),

              Text(
                tr('Branch Manager Sign In'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Access your branch dashboard and manage your organization.'),
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
              ),

              const SizedBox(height: 28),

              // Email
              Text(tr('Email address'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                onChanged: (_) {
                  if (_emailError != null) setState(() => _emailError = null);
                },
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.email_outlined, size: 18, color: KivoraColors.textMuted),
                  filled: true,
                  fillColor: KivoraColors.background,
                  errorText: _emailError,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: KivoraColors.border)),
                ),
              ),

              const SizedBox(height: 16),

              // Password
              Text(tr('Password'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                onChanged: (_) {
                  if (_passError != null) setState(() => _passError = null);
                },
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.lock_outline, size: 18, color: KivoraColors.textMuted),
                  filled: true,
                  fillColor: KivoraColors.background,
                  errorText: _passError,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: KivoraColors.border)),
                ),
              ),

              const SizedBox(height: 14),

              // Remember Me & Forgot Password
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Checkbox(
                        value: _rememberMe,
                        activeColor: KivoraColors.primary,
                        onChanged: (val) => setState(() => _rememberMe = val ?? true),
                      ),
                      Text(tr('Remember me'), style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
                    ],
                  ),
                  TextButton(
                    onPressed: _handleForgotPassword,
                    child: Text(tr('Forgot password?'), style: TextStyle(fontSize: 12, color: KivoraColors.primary)),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Sign In Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _handleSignIn,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text(tr('Sign In'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),

              const SizedBox(height: 24),

              // Create branch footer
              Center(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text("Don't have an account? ", style: TextStyle(fontSize: 13, color: KivoraColors.textMuted)),
                    GestureDetector(
                      onTap: () => context.push('/manager/branch-gateway'),
                      child: Text(
                        tr('Create Branch'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
