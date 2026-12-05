import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/widgets/kivora_states.dart';
import '../widgets/password_reset_sheet.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _emailError;
  String? _passwordError;
  bool _obscurePassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool _validateInputs() {
    String? emailError;
    String? passwordError;
    final id = _emailController.text.trim();
    final password = _passwordController.text;

    if (id.isEmpty) {
      emailError = 'Enter your email or 6-digit member ID.';
    } else if (!AuthService.looksLikeMemberId(id) && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(id)) {
      emailError = 'Enter a valid email address or a 6-digit member ID.';
    }
    if (password.isEmpty) passwordError = 'Please enter your password';

    setState(() {
      _emailError = emailError;
      _passwordError = passwordError;
    });
    return emailError == null && passwordError == null;
  }

  void _handleSignIn() async {
    if (!_validateInputs()) return;

    final identifier = _emailController.text.trim().toLowerCase();
    final byMemberId = AuthService.looksLikeMemberId(identifier);
    final password = _passwordController.text;
    setState(() => _isLoading = true);

    if (AuthService().isLiveMode) {
      if (!AuthService().isLiveBackendConfigured) {
        setState(() {
          _isLoading = false;
          _passwordError = AuthService().liveInitError ?? 'Cannot sign in: the Kivora server is not configured.';
        });
        return;
      }

      final res = byMemberId
          ? await AuthService().signInWithMemberId(memberId: identifier, password: password)
          : await AuthService().signInWithPassword(email: identifier, password: password);
      if (!mounted) return;

      if (res.needsEmailVerification && !byMemberId) {
        // Send a fresh code (a cooldown error is fine: a recent code is still valid).
        await AuthService().resendOtp(email: identifier);
        if (!mounted) return;
        setState(() => _isLoading = false);
        context.go('/auth/verify-email?email=${Uri.encodeComponent(identifier)}', extra: {'email': identifier});
        return;
      }

      if (!res.isSuccess) {
        setState(() {
          _isLoading = false;
          _passwordError =
              res.errorMessage ?? (byMemberId ? 'Incorrect member ID or password.' : 'Incorrect email or password.');
        });
        return;
      }

      try {
        await KivoraService().resolveLiveUserState();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _passwordError = 'Unable to load your branch. ${kErrorText(e)}';
        });
        return;
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      final service = KivoraService();
      if (service.isManagerOrAdmin) {
        context.go('/manager/dashboard');
      } else if (service.membershipStatus == 'approved' && service.currentBranchId != null) {
        context.go('/member/home');
      } else if (service.membershipStatus == 'pending' || service.membershipStatus == 'rejected') {
        context.go('/branch/status');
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
        _passwordError = 'Sign-in is unavailable right now. Please try again later.';
      });
      return;
    }
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _isLoading = false);
      context.go(offlineSignIn(identifier, managerPortal: false));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/welcome'),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: KivoraColors.kivoraTeal,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Center(
                        child:
                            Text('K', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(tr('Kivora'),
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                  ],
                ),
                const SizedBox(height: 24),
                Text(tr('Sign In'),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                const SizedBox(height: 6),
                Text(tr('Welcome back! Sign in with your email or member ID.'),
                    style: TextStyle(color: KivoraColors.textSecondary, fontSize: 14)),
                const SizedBox(height: 32),
                TextField(
                  key: const Key('sign-in-identifier'),
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email, AutofillHints.username],
                  decoration: InputDecoration(
                    labelText: 'Email or member ID *',
                    hintText: 'name@domain.com or 123456',
                    errorText: _emailError,
                    prefixIcon: Icon(Icons.person_outline, color: KivoraColors.textMuted),
                  ),
                  onChanged: (_) {
                    if (_emailError != null) setState(() => _emailError = null);
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('sign-in-password'),
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _isLoading ? null : _handleSignIn(),
                  decoration: InputDecoration(
                    labelText: 'Password *',
                    hintText: 'Enter password',
                    errorText: _passwordError,
                    prefixIcon: Icon(Icons.lock_outline, color: KivoraColors.textMuted),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                      icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off,
                          color: KivoraColors.textMuted),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  onChanged: (_) {
                    if (_passwordError != null) setState(() => _passwordError = null);
                  },
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => showPasswordResetSheet(context, initialEmail: _emailController.text.trim()),
                    child: Text(tr('Forgot password?'),
                        style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(height: 24),
                KivoraButton(
                  text: tr('Sign In'),
                  isLoading: _isLoading,
                  icon: const Icon(Icons.arrow_forward, color: Colors.white, size: 20),
                  onPressed: _isLoading ? null : _handleSignIn,
                ),
                const SizedBox(height: 16),
                Center(
                  child: TextButton.icon(
                    onPressed: () => context.go('/branch/gateway'),
                    icon: Icon(Icons.domain, size: 16, color: KivoraColors.primary),
                    label: Text(
                      tr('Setup or Switch Branch'),
                      style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text("Don't have an account? ", style: TextStyle(color: KivoraColors.textSecondary)),
                    GestureDetector(
                      onTap: () => context.go('/auth/register'),
                      child: Text(tr('Create account'),
                          style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
