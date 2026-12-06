import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'push_service.dart';
import 'storage_service.dart';

enum AppMode {
  live,
  demo,
}

class AuthResult {
  final bool isSuccess;
  final String? errorMessage;
  final String? successMessage;
  final String? email;
  final bool isUnconfigured;
  final bool needsEmailVerification;

  const AuthResult._({
    required this.isSuccess,
    this.errorMessage,
    this.successMessage,
    this.email,
    this.isUnconfigured = false,
    this.needsEmailVerification = false,
  });

  factory AuthResult.success({String? message, String? email}) {
    return AuthResult._(
      isSuccess: true,
      successMessage: message,
      email: email,
    );
  }

  factory AuthResult.failure(String error) {
    return AuthResult._(
      isSuccess: false,
      errorMessage: error,
    );
  }

  factory AuthResult.emailNotVerified(String email) {
    return AuthResult._(
      isSuccess: false,
      errorMessage: 'Please verify your email address to continue.',
      email: email,
      needsEmailVerification: true,
    );
  }

  factory AuthResult.unconfigured(String message) {
    return AuthResult._(
      isSuccess: false,
      errorMessage: message,
      isUnconfigured: true,
    );
  }
}

/// Minimum password length, kept in sync with web/admin (email-verification.ts).
const int kMinPasswordLength = 8;

class ApiResponse {
  final int statusCode;
  final Map<String, dynamic> data;
  const ApiResponse(this.statusCode, this.data);

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
  String? get error => data['error'] as String?;
}

class ApiUnreachableException implements Exception {
  final String message;
  const ApiUnreachableException(this.message);
  @override
  String toString() => message;
}

class AuthService extends ChangeNotifier {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  // Explicit App Mode: LIVE by default
  AppMode _appMode = AppMode.live;
  AppMode get appMode => _appMode;
  bool get isLiveMode => _appMode == AppMode.live;
  bool get isDemoMode => _appMode == AppMode.demo;

  bool _isLiveBackendConfigured = false;
  bool get isLiveBackendConfigured => _isLiveBackendConfigured;

  String? _liveInitError;
  String? get liveInitError => _liveInitError;

  // Active OTP expiration and tracking for demo mode
  String? _demoEmail;
  String? get demoEmail => _demoEmail;
  String _demoOtp = '123456';
  DateTime? _demoOtpExpiresAt;

  void setAppMode(AppMode mode) {
    _appMode = mode;
    notifyListeners();
  }

  /// Runs the app on the in-memory store with no backend. Tests only: the app
  /// itself always starts in live mode (see bootstrap.dart).
  @visibleForTesting
  void switchToDemoMode() {
    _appMode = AppMode.demo;
    notifyListeners();
  }

  void switchToLiveMode() {
    _appMode = AppMode.live;
    notifyListeners();
  }

  void setLiveBackendConfigured(bool configured) {
    _isLiveBackendConfigured = configured;
    if (configured) {
      _liveInitError = null;
    }
    notifyListeners();
  }

  void setLiveInitError(String? error) {
    _liveInitError = error;
    notifyListeners();
  }

  /// Check if Supabase client is actually initialized and responsive
  bool checkSupabaseReady() {
    if (!_isLiveBackendConfigured) return false;
    try {
      final _ = Supabase.instance.client;
      return true;
    } catch (_) {
      _isLiveBackendConfigured = false;
      return false;
    }
  }

  /// The signed-in Supabase user, if any. Read-only: unlike
  /// [checkSupabaseReady] it never changes the configured flag, so widgets can
  /// call it while building.
  User? get currentSupabaseUser {
    if (!_isLiveBackendConfigured) return null;
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  String? get currentUserId => currentSupabaseUser?.id;
  String? get currentUserEmail => currentSupabaseUser?.email ?? _demoEmail;

  /// Kivora web server that sends verification email through Brevo SMTP.
  static const String apiBaseUrl = String.fromEnvironment(
    'KIVORA_API_URL',
    defaultValue: 'http://localhost:3000',
  );

  // Held in memory only, so the user is signed in right after verifying.
  String? _pendingEmail;
  String? _pendingPassword;

  void _rememberPendingCredentials(String email, String password) {
    _pendingEmail = email;
    _pendingPassword = password;
  }

  /// POSTs JSON to the Kivora server (web/admin). When [authenticated] is true
  /// the caller's Supabase access token is sent so the server can identify them;
  /// the server never trusts a user id from the body.
  ///
  /// Throws [ApiUnreachableException] when the server cannot be reached at all,
  /// so callers can decide whether a direct database fallback is appropriate.
  Future<ApiResponse> postJson(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (authenticated) {
      final token = checkSupabaseReady() ? Supabase.instance.client.auth.currentSession?.accessToken : null;
      if (token == null) {
        return const ApiResponse(401, {'error': 'Your session has expired. Please sign in again.'});
      }
      headers['Authorization'] = 'Bearer $token';
    }

    final http.Response response;
    try {
      response =
          await http.post(Uri.parse('$apiBaseUrl$path'), headers: headers, body: jsonEncode(body)).timeout(timeout);
    } on TimeoutException {
      throw const ApiUnreachableException('The Kivora server took too long to respond. Please try again.');
    } catch (e) {
      throw ApiUnreachableException(
          'Could not reach the Kivora server at $apiBaseUrl. Check your connection and try again.');
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    return ApiResponse(response.statusCode, data);
  }

  Future<AuthResult> _postToEmailApi(String path, Map<String, String> body, String fallbackError) async {
    try {
      final response = await postJson(path, body);
      if (response.isSuccess) {
        return AuthResult.success(
          message: response.data['message'] as String?,
          email: response.data['email'] as String? ?? body['email'],
        );
      }
      return AuthResult.failure(response.error ?? fallbackError);
    } on ApiUnreachableException catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  /// Request registration and email verification code
  Future<AuthResult> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    // 1. LIVE Mode
    if (isLiveMode) {
      if (!checkSupabaseReady()) {
        return AuthResult.unconfigured(
          _liveInitError ??
              'Email verification service is not configured: Live Supabase backend is not configured. Please supply SUPABASE_URL and SUPABASE_ANON_KEY (or SUPABASE_PUBLISHABLE_KEY).',
        );
      }

      final result = await _postToEmailApi(
        '/api/auth/register',
        {'email': cleanEmail, 'password': password, 'fullName': fullName.trim()},
        'Registration failed. Please verify your details.',
      );
      if (result.isSuccess) {
        _rememberPendingCredentials(cleanEmail, password);
      }
      return result;
    }

    // 2. DEMO Mode
    return startDemoRegistration(email: cleanEmail, fullName: fullName);
  }

  /// Sign in with password
  Future<AuthResult> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    // 1. LIVE Mode
    if (isLiveMode) {
      if (!checkSupabaseReady()) {
        return AuthResult.unconfigured(
          _liveInitError ??
              'Cannot sign in in LIVE mode: Live Supabase backend is not configured. Please supply SUPABASE_URL and SUPABASE_ANON_KEY (or SUPABASE_PUBLISHABLE_KEY).',
        );
      }

      try {
        final res = await Supabase.instance.client.auth.signInWithPassword(
          email: cleanEmail,
          password: password,
        );

        if (res.user != null) {
          return AuthResult.success(
            message: 'Signed in successfully',
            email: cleanEmail,
          );
        } else {
          return AuthResult.failure('Invalid email or password.');
        }
      } on AuthException catch (e) {
        if (e.code == 'email_not_confirmed' || e.message.toLowerCase().contains('email not confirmed')) {
          _rememberPendingCredentials(cleanEmail, password);
          return AuthResult.emailNotVerified(cleanEmail);
        }
        if (e.code == 'user_banned' || e.message.toLowerCase().contains('banned')) {
          return AuthResult.failure(deactivatedMessage);
        }
        return AuthResult.failure(e.message);
      } catch (e) {
        return AuthResult.failure('Authentication network failure: $e');
      }
    }

    // 2. DEMO Mode
    if (password.length >= 6) {
      return AuthResult.success(
        message: 'Signed in successfully.',
        email: cleanEmail,
      );
    }
    return AuthResult.failure('Invalid demo password (must be at least 6 characters).');
  }

  /// True when [input] looks like a 6-digit member ID rather than an email.
  static bool looksLikeMemberId(String input) => RegExp(r'^\d{6}$').hasMatch(input.trim());

  /// Signs in with a member ID. The Kivora server maps the ID to the account
  /// (the app never sees the email) and returns a normal Supabase session.
  Future<AuthResult> signInWithMemberId({required String memberId, required String password}) async {
    final id = memberId.trim();
    if (!looksLikeMemberId(id)) return AuthResult.failure('Member ID must be 6 digits.');
    if (!isLiveMode) {
      return AuthResult.failure('Member ID sign-in needs the Kivora server.');
    }
    if (!checkSupabaseReady()) {
      return AuthResult.unconfigured(_liveInitError ?? 'The app is not connected to the Kivora database.');
    }
    try {
      final response = await postJson('/api/auth/sign-in-member-id', {'memberId': id, 'password': password});
      if (!response.isSuccess) {
        if (response.statusCode == 403) {
          return AuthResult.failure(response.error ?? 'Please verify your email address before signing in.');
        }
        return AuthResult.failure(response.error ?? 'Incorrect member ID or password.');
      }
      final refresh = response.data['refresh_token'] as String?;
      if (refresh == null) return AuthResult.failure('Sign-in failed. Please try again.');
      final res = await Supabase.instance.client.auth.setSession(refresh);
      final email = res.user?.email;
      if (email == null) return AuthResult.failure('Sign-in failed. Please try again.');
      notifyListeners();
      return AuthResult.success(message: 'Signed in successfully', email: email);
    } on ApiUnreachableException catch (e) {
      return AuthResult.failure(e.message);
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  /// Emails a single-use code for resetting the app-lock PIN to the signed-in account.
  Future<AuthResult> requestAppLockReset() async {
    try {
      final r = await postJson('/api/auth/app-lock-reset', const {}, authenticated: true);
      return r.isSuccess
          ? AuthResult.success(message: r.data['message'] as String?, email: currentUserEmail)
          : AuthResult.failure(r.error ?? 'Could not send the code. Please try again.');
    } on ApiUnreachableException catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  /// Checks the emailed code; on success the app may let the user choose a new PIN.
  Future<AuthResult> confirmAppLockReset(String code) async {
    try {
      final r = await postJson('/api/auth/app-lock-reset/confirm', {'code': code.trim()}, authenticated: true);
      return r.isSuccess && r.data['verified'] == true
          ? AuthResult.success(message: r.data['message'] as String?, email: currentUserEmail)
          : AuthResult.failure(r.error ?? 'That code is not valid.');
    } on ApiUnreachableException catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  VoidCallback? _onSignOutCallback;

  /// Register a callback invoked when the user signs out
  void registerSignOutHandler(VoidCallback handler) {
    _onSignOutCallback = handler;
  }

  /// Sign out
  static const deactivatedMessage =
      'This account has been deactivated, so it cannot sign in. If this is a mistake, contact your branch admin.';

  /// Deactivates my own account. The Kivora server checks [password], ends my
  /// memberships and roles (history is kept), blocks sign-in and ends every
  /// session on every device; then this device signs out. Nothing is deleted.
  Future<void> deactivateAccount(String password) async {
    if (password.isEmpty) throw StateError('Enter your password to confirm.');
    if (!isLiveMode) {
      await signOut();
      return;
    }
    final ApiResponse res;
    try {
      res = await postJson('/api/account/deactivate', {'password': password}, authenticated: true);
    } on ApiUnreachableException catch (e) {
      throw StateError(e.message);
    }
    if (!res.isSuccess) throw StateError(res.error ?? 'Could not deactivate the account. Please try again.');
    await signOut();
  }

  Future<void> signOut() async {
    if (checkSupabaseReady()) {
      // Stop pushes to this phone while the session is still valid.
      await PushService().unregister();
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }
    await StorageService().clearSession();
    _onSignOutCallback?.call();
    notifyListeners();
  }

  /// Restore active session from Supabase on reload
  Future<String?> restoreSession() async {
    if (isLiveMode && checkSupabaseReady()) {
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        return user.email;
      }
    }
    return null;
  }

  /// Explicit Demo Mode registration (clearly separated from live auth)
  AuthResult startDemoRegistration({
    required String email,
    required String fullName,
  }) {
    final cleanEmail = email.trim().toLowerCase();
    _demoEmail = cleanEmail;
    _demoOtp = '123456';
    _demoOtpExpiresAt = DateTime.now().add(const Duration(minutes: 10));

    return AuthResult.success(
      message: 'Verification code sent to $cleanEmail.',
      email: cleanEmail,
    );
  }

  /// Verify 6-digit OTP code against real auth provider or strict demo mode
  Future<AuthResult> verifyOtp({
    required String email,
    required String token,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanToken = token.trim();

    if (cleanToken.length != 6) {
      return AuthResult.failure('Verification code must be exactly 6 digits.');
    }

    // 1. LIVE Mode
    if (isLiveMode) {
      if (!checkSupabaseReady()) {
        return AuthResult.unconfigured(
          _liveInitError ?? 'Authentication backend is not configured to verify codes in LIVE mode.',
        );
      }

      final result = await _postToEmailApi(
        '/api/auth/verify-email',
        {'email': cleanEmail, 'code': cleanToken},
        'Invalid or expired verification code.',
      );
      if (!result.isSuccess) return result;

      // Email is confirmed server-side; open a session with the password from registration.
      final password = _pendingEmail == cleanEmail ? _pendingPassword : null;
      _pendingEmail = null;
      _pendingPassword = null;
      if (password != null) {
        final signIn = await signInWithPassword(email: cleanEmail, password: password);
        if (signIn.isSuccess) return AuthResult.success(email: cleanEmail);
      }
      return AuthResult.success(
        message: 'Email verified. Please sign in to continue.',
        email: cleanEmail,
      );
    }

    // 2. DEMO Mode
    if (_demoOtpExpiresAt != null && DateTime.now().isAfter(_demoOtpExpiresAt!)) {
      return AuthResult.failure('Verification code has expired. Please request a new code.');
    }

    if (cleanToken == _demoOtp) {
      return AuthResult.success(
        message: 'Email successfully verified in demo mode.',
        email: cleanEmail,
      );
    } else {
      return AuthResult.failure('Invalid verification code.');
    }
  }

  /// Resend verification code
  Future<AuthResult> resendOtp({
    required String email,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    if (isLiveMode) {
      if (!checkSupabaseReady()) {
        return AuthResult.unconfigured('Email delivery provider is not configured in LIVE mode.');
      }

      return _postToEmailApi(
        '/api/auth/resend-code',
        {'email': cleanEmail},
        'Failed to resend code.',
      );
    }

    _demoOtp = '123456';
    _demoOtpExpiresAt = DateTime.now().add(const Duration(minutes: 10));
    return AuthResult.success(
      message: 'A new verification code has been sent.',
      email: cleanEmail,
    );
  }

  /// Request password reset email with 6-digit verification code
  Future<AuthResult> requestPasswordReset(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return AuthResult.failure('Please enter a valid email address.');
    }

    if (isLiveMode) {
      return _postToEmailApi(
        '/api/auth/password-reset',
        {'email': cleanEmail},
        'Failed to send password reset code.',
      );
    }

    return AuthResult.success(
      message: 'Password reset code sent.',
      email: cleanEmail,
    );
  }

  /// Confirm password reset with 6-digit code and new password
  Future<AuthResult> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (code.trim().length != 6) {
      return AuthResult.failure('Reset code must be 6 digits.');
    }
    if (newPassword.length < kMinPasswordLength) {
      return AuthResult.failure('Password must be at least $kMinPasswordLength characters.');
    }

    if (isLiveMode) {
      return _postToEmailApi(
        '/api/auth/password-reset/confirm',
        {
          'email': cleanEmail,
          'code': code.trim(),
          'newPassword': newPassword,
        },
        'Failed to confirm password reset.',
      );
    }

    return AuthResult.success(
      message: 'Password successfully updated.',
      email: cleanEmail,
    );
  }

  /// Changes the signed-in user's password. The current password is checked
  /// first so a borrowed, unlocked phone cannot be used to take over the account.
  Future<AuthResult> changePassword({required String currentPassword, required String newPassword}) async {
    if (newPassword.length < kMinPasswordLength) {
      return AuthResult.failure('New password must be at least $kMinPasswordLength characters.');
    }
    if (newPassword == currentPassword) {
      return AuthResult.failure('Choose a password different from your current one.');
    }
    if (!isLiveMode) {
      return AuthResult.success(message: 'Password changed.');
    }
    if (!checkSupabaseReady()) return AuthResult.unconfigured('The live backend is not configured.');
    final client = Supabase.instance.client;
    final email = client.auth.currentUser?.email;
    if (email == null) return AuthResult.failure('Please sign in again.');
    try {
      await client.auth.signInWithPassword(email: email, password: currentPassword);
    } on AuthException {
      return AuthResult.failure('Your current password is incorrect.');
    } catch (_) {
      return AuthResult.failure('Could not reach the server. Check your connection.');
    }
    try {
      await client.auth.updateUser(UserAttributes(password: newPassword));
      return AuthResult.success(message: 'Password updated.', email: email);
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    } catch (_) {
      return AuthResult.failure('Could not update your password. Please try again.');
    }
  }
}
