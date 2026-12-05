import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/strings.dart';
import '../theme/kivora_theme.dart';
import 'auth_service.dart';
import 'device_verification.dart';
import 'storage_service.dart';

/// Hashing for the 6-digit app-lock PIN: PBKDF2-HMAC-SHA256 with a random
/// salt. Only the hash is stored (in the platform's secure storage).
class PinHasher {
  PinHasher._();

  /// Lowered in tests so they run quickly.
  static int iterations = 60000;

  static final _digits = RegExp(r'^\d{6}$');

  /// Returns why [pin] is not acceptable, or null.
  static String? problem(String pin) {
    if (!_digits.hasMatch(pin)) return 'The PIN must be exactly 6 digits.';
    if (RegExp(r'^(\d)\1{5}$').hasMatch(pin)) return 'Avoid a PIN made of one repeated digit.';
    const asc = '0123456789';
    const desc = '9876543210';
    if (asc.contains(pin) || desc.contains(pin)) return 'Avoid a PIN of consecutive digits.';
    return null;
  }

  static List<int> _pbkdf2(List<int> password, List<int> salt, int rounds) {
    final hmac = Hmac(sha256, password);
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = List<int>.from(u);
    for (var i = 1; i < rounds; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  static String hash(String pin, {List<int>? salt, int? rounds}) {
    final r = rounds ?? iterations;
    final s = salt ?? List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final key = _pbkdf2(utf8.encode(pin), s, r);
    return 'pbkdf2-sha256\$$r\$${base64Encode(s)}\$${base64Encode(key)}';
  }

  static bool verify(String pin, String stored) {
    final parts = stored.split('\$');
    if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
    final rounds = int.tryParse(parts[1]);
    if (rounds == null || rounds < 1) return false;
    final expected = base64Decode(parts[3]);
    final actual = _pbkdf2(utf8.encode(pin), base64Decode(parts[2]), rounds);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }
}

/// App lock: a 6-digit PIN (always set when the lock is on) with optional
/// fingerprint unlock. Settings belong to the signed-in user on this device.
///
/// The app locks when it is opened from closed (if [lockOnReopen]) and when it
/// returns from the background after [lockAfterMinutes].
class AppLockService extends ChangeNotifier {
  static final AppLockService _instance = AppLockService._();
  factory AppLockService() => _instance;
  AppLockService._() {
    AuthService().addListener(_onAuthChanged);
  }

  static const lockAfterChoices = [0, 1, 5, 15, 30];
  static const _maxFreeAttempts = 5;

  String? _userId;
  bool _enabled = false;
  bool _fingerprint = false;
  bool _lockOnReopen = true;
  int _lockAfterMinutes = 1;
  String? _pinHash;
  int _failedAttempts = 0;
  DateTime? _blockedUntil;
  bool _locked = false;
  bool _loaded = false;
  DateTime? _pausedAt;
  DateTime? _resetAllowedUntil;

  bool get enabled => _enabled && _pinHash != null;
  bool get fingerprintEnabled => _fingerprint;
  bool get lockOnReopen => _lockOnReopen;
  int get lockAfterMinutes => _lockAfterMinutes;
  bool get hasPin => _pinHash != null;
  bool get locked => _locked && enabled && AuthService().currentUserId != null;
  DateTime? get blockedUntil => _blockedUntil != null && _blockedUntil!.isAfter(DateTime.now()) ? _blockedUntil : null;

  String _k(String name) => 'kivora_applock_${_userId}_$name';

  void _onAuthChanged() {
    final uid = AuthService().currentUserId;
    if (uid != _userId) {
      _loaded = false;
      init();
    }
  }

  Future<void> init() async {
    final uid = AuthService().currentUserId;
    if (_loaded && uid == _userId) return;
    _userId = uid;
    _loaded = true;
    if (uid == null) {
      _enabled = false;
      _pinHash = null;
      _locked = false;
      notifyListeners();
      return;
    }
    final s = StorageService();
    _pinHash = await s.getString(_k('pin'));
    _enabled = (await s.getString(_k('enabled'))) == 'true' && _pinHash != null;
    _fingerprint = (await s.getString(_k('fingerprint'))) == 'true';
    _lockOnReopen = (await s.getString(_k('on_reopen'))) != 'false';
    _lockAfterMinutes = int.tryParse(await s.getString(_k('after_min')) ?? '') ?? 1;
    _failedAttempts = int.tryParse(await s.getString(_k('failed')) ?? '') ?? 0;
    final blocked = await s.getString(_k('blocked_until'));
    _blockedUntil = blocked == null ? null : DateTime.tryParse(blocked);
    // Opening the app from closed.
    _locked = _enabled && _lockOnReopen;
    notifyListeners();
  }

  Future<String> _hash(String pin) => kIsWeb ? Future.value(PinHasher.hash(pin)) : compute(PinHasher.hash, pin);

  Future<bool> _check(String pin) async {
    final stored = _pinHash;
    if (stored == null) return false;
    if (kIsWeb) return PinHasher.verify(pin, stored);
    return compute((List<String> a) => PinHasher.verify(a[0], a[1]), [pin, stored]);
  }

  /// Turns the lock on with a new PIN. Returns an error message or null.
  Future<String?> enable(String pin, {bool fingerprint = false}) async {
    if (_userId == null) return 'Sign in first.';
    final p = PinHasher.problem(pin);
    if (p != null) return p;
    if (fingerprint) {
      final check = await DeviceVerification.verifyFingerprint(reason: 'Confirm your fingerprint for the app lock');
      if (check.verified != true) return check.detail;
    }
    _pinHash = await _hash(pin);
    _enabled = true;
    _fingerprint = fingerprint;
    _locked = false;
    final s = StorageService();
    await s.setString(_k('pin'), _pinHash!);
    await s.setString(_k('enabled'), 'true');
    await s.setString(_k('fingerprint'), fingerprint.toString());
    await _resetAttempts();
    notifyListeners();
    return null;
  }

  /// Turns the lock off after confirming the current PIN.
  Future<String?> disable(String pin) async {
    final err = await _verifyPinAttempt(pin);
    if (err != null) return err;
    _enabled = false;
    _fingerprint = false;
    _pinHash = null;
    _locked = false;
    final s = StorageService();
    await s.remove(_k('pin'));
    await s.setString(_k('enabled'), 'false');
    await s.setString(_k('fingerprint'), 'false');
    notifyListeners();
    return null;
  }

  Future<String?> changePin(String currentPin, String newPin) async {
    final p = PinHasher.problem(newPin);
    if (p != null) return p;
    final err = await _verifyPinAttempt(currentPin);
    if (err != null) return err;
    _pinHash = await _hash(newPin);
    await StorageService().setString(_k('pin'), _pinHash!);
    notifyListeners();
    return null;
  }

  Future<String?> setFingerprint(bool on) async {
    if (on) {
      final check = await DeviceVerification.verifyFingerprint(reason: 'Confirm your fingerprint for the app lock');
      if (check.verified != true) return check.detail;
    }
    _fingerprint = on;
    await StorageService().setString(_k('fingerprint'), on.toString());
    notifyListeners();
    return null;
  }

  Future<void> setLockOnReopen(bool on) async {
    _lockOnReopen = on;
    await StorageService().setString(_k('on_reopen'), on.toString());
    notifyListeners();
  }

  Future<void> setLockAfterMinutes(int minutes) async {
    if (!lockAfterChoices.contains(minutes)) return;
    _lockAfterMinutes = minutes;
    await StorageService().setString(_k('after_min'), minutes.toString());
    notifyListeners();
  }

  void onPaused() => _pausedAt = DateTime.now();

  void onResumed() {
    final at = _pausedAt;
    _pausedAt = null;
    if (enabled && at != null && DateTime.now().difference(at) >= Duration(minutes: _lockAfterMinutes)) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<String?> _verifyPinAttempt(String pin) async {
    final until = blockedUntil;
    if (until != null) {
      final secs = until.difference(DateTime.now()).inSeconds + 1;
      return 'Too many wrong PINs. Try again in $secs s, or reset your PIN by email.';
    }
    if (await _check(pin)) {
      await _resetAttempts();
      return null;
    }
    _failedAttempts++;
    final s = StorageService();
    await s.setString(_k('failed'), _failedAttempts.toString());
    if (_failedAttempts >= _maxFreeAttempts) {
      final wait = Duration(seconds: 30 * (1 << min(_failedAttempts - _maxFreeAttempts, 5)));
      _blockedUntil = DateTime.now().add(wait);
      await s.setString(_k('blocked_until'), _blockedUntil!.toIso8601String());
      notifyListeners();
      return 'Wrong PIN. Try again in ${wait.inSeconds} s, or reset your PIN by email.';
    }
    final left = _maxFreeAttempts - _failedAttempts;
    return 'Wrong PIN. $left attempt${left == 1 ? '' : 's'} left before a short wait.';
  }

  Future<void> _resetAttempts() async {
    _failedAttempts = 0;
    _blockedUntil = null;
    final s = StorageService();
    await s.remove(_k('failed'));
    await s.remove(_k('blocked_until'));
  }

  /// Returns an error message, or null when unlocked.
  Future<String?> unlockWithPin(String pin) async {
    final err = await _verifyPinAttempt(pin);
    if (err == null) {
      _locked = false;
      notifyListeners();
    }
    return err;
  }

  Future<String?> unlockWithFingerprint() async {
    if (!_fingerprint) return 'Fingerprint unlock is off. Use your PIN.';
    final check = await DeviceVerification.verifyFingerprint(reason: 'Unlock Kivora');
    if (check.verified == true) {
      _locked = false;
      await _resetAttempts();
      notifyListeners();
      return null;
    }
    return check.verified == null
        ? '${check.detail}. Use your PIN.'
        : 'Fingerprint not recognised. Try again or use your PIN.';
  }

  /// Step 1 of "Forgot PIN": email a code to the account.
  Future<String?> sendResetCode() async {
    final r = await AuthService().requestAppLockReset();
    return r.isSuccess ? null : r.errorMessage;
  }

  /// Step 2: check the emailed code. On success a new PIN may be set for 10 minutes.
  Future<String?> verifyResetCode(String code) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code.trim())) return 'The code must be 6 digits.';
    final r = await AuthService().confirmAppLockReset(code);
    if (!r.isSuccess) return r.errorMessage;
    _resetAllowedUntil = DateTime.now().add(const Duration(minutes: 10));
    return null;
  }

  /// Step 3: set the new PIN (only right after [verifyResetCode] succeeded).
  Future<String?> setPinAfterReset(String newPin) async {
    final allowed = _resetAllowedUntil;
    if (allowed == null || allowed.isBefore(DateTime.now())) {
      return 'Please verify the code from your email first.';
    }
    final p = PinHasher.problem(newPin);
    if (p != null) return p;
    _pinHash = await _hash(newPin);
    _resetAllowedUntil = null;
    _enabled = true;
    _locked = false;
    final s = StorageService();
    await s.setString(_k('pin'), _pinHash!);
    await s.setString(_k('enabled'), 'true');
    await _resetAttempts();
    notifyListeners();
    return null;
  }

  /// Signing out removes the lock screen (the next user starts unlocked).
  void clearLock() {
    _locked = false;
    notifyListeners();
  }

  @visibleForTesting
  void allowResetForTests() => _resetAllowedUntil = DateTime.now().add(const Duration(minutes: 10));

  @visibleForTesting
  void lockForTests() {
    _locked = true;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _loaded = false;
    _userId = null;
    _enabled = false;
    _fingerprint = false;
    _pinHash = null;
    _locked = false;
    _failedAttempts = 0;
    _blockedUntil = null;
    _resetAllowedUntil = null;
  }
}

/// Six-digit PIN entry with its own keypad (no system keyboard).
class PinPad extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;
  const PinPad({super.key, required this.value, required this.onChanged, this.enabled = true});

  void _tap(String d) {
    if (!enabled || value.length >= 6) return;
    HapticFeedback.selectionClick();
    onChanged(value + d);
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String label, {VoidCallback? onTap, IconData? icon, String? semantics}) => Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            width: 68,
            height: 56,
            child: TextButton(
              onPressed: enabled ? onTap : null,
              style: TextButton.styleFrom(
                foregroundColor: KivoraColors.textPrimary,
                backgroundColor: icon == null ? KivoraColors.surfaceMuted : Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: icon != null
                  ? Icon(icon, semanticLabel: semantics)
                  : Text(label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            ),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: '${value.length} of 6 digits entered',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 6; i++)
            Container(
              width: 14,
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < value.length ? KivoraColors.primary : Colors.transparent,
                border: Border.all(color: KivoraColors.primary, width: 2),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      for (final row in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
      ])
        Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) key(d, onTap: () => _tap(d))]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 80),
        key('0', onTap: () => _tap('0')),
        key('',
            icon: Icons.backspace_outlined,
            semantics: 'Delete digit',
            onTap: value.isEmpty ? null : () => onChanged(value.substring(0, value.length - 1))),
      ]),
    ]);
  }
}

/// Covers the app with the unlock screen while [AppLockService.locked].
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  final _lock = AppLockService();
  String _pin = '';
  String? _message;
  bool _busy = false;
  bool _askedFingerprint = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.init();
    _lock.addListener(_onLockChange);
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChange);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onLockChange() {
    if (!_lock.locked) {
      _askedFingerprint = false;
      _pin = '';
      _message = null;
    } else if (_lock.fingerprintEnabled && !_askedFingerprint) {
      _askedFingerprint = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fingerprint());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _lock.onPaused();
    if (state == AppLifecycleState.resumed) _lock.onResumed();
  }

  Future<void> _fingerprint() async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final err = await _lock.unlockWithFingerprint();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = err;
    });
  }

  Future<void> _onPin(String v) async {
    setState(() {
      _pin = v;
      _message = null;
    });
    if (v.length < 6) return;
    setState(() => _busy = true);
    final err = await _lock.unlockWithPin(v);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _pin = '';
      _message = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _lock,
      builder: (context, child) => Stack(children: [
        child!,
        if (_lock.locked)
          Positioned.fill(
            child: Material(
              color: KivoraColors.background,
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.lock_outline, size: 52, color: KivoraColors.primary),
                      const SizedBox(height: 12),
                      Text(tr('Kivora is locked'),
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                      const SizedBox(height: 6),
                      Text(tr('Enter your 6-digit PIN'), style: TextStyle(color: KivoraColors.textSecondary)),
                      const SizedBox(height: 20),
                      PinPad(value: _pin, onChanged: _onPin, enabled: !_busy && _lock.blockedUntil == null),
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        Text(_message!, textAlign: TextAlign.center, style: TextStyle(color: KivoraColors.error)),
                      ],
                      const SizedBox(height: 12),
                      if (_lock.fingerprintEnabled)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _fingerprint,
                          icon: const Icon(Icons.fingerprint),
                          label: Text(tr('Unlock with fingerprint')),
                        ),
                      TextButton(
                        onPressed: _busy ? null : () => showPinResetSheet(context),
                        child: Text(tr('Forgot app-lock PIN?')),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                _lock.clearLock();
                                await AuthService().signOut();
                              },
                        child: Text(tr('Sign out instead')),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
      child: widget.child,
    );
  }
}

/// "Forgot PIN": email a code to the account, check it, then set a new PIN.
Future<void> showPinResetSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _PinResetSheet(),
    );

class _PinResetSheet extends StatefulWidget {
  const _PinResetSheet();
  @override
  State<_PinResetSheet> createState() => _PinResetSheetState();
}

class _PinResetSheetState extends State<_PinResetSheet> {
  final _lock = AppLockService();
  final _code = TextEditingController();
  int _step = 0; // 0 send, 1 code, 2 new pin, 3 confirm pin
  String _newPin = '';
  String _confirm = '';
  String? _error;
  String? _info;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() op, int next, {String? info}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await op();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
      if (err == null) {
        _step = next;
        _info = info;
      }
    });
  }

  Future<void> _finish() async {
    if (_confirm != _newPin) {
      setState(() {
        _error = 'The PINs do not match. Enter the new PIN again.';
        _step = 2;
        _newPin = '';
        _confirm = '';
      });
      return;
    }
    setState(() => _busy = true);
    final err = await _lock.setPinAfterReset(_newPin);
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Your app-lock PIN was reset.')));
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = AuthService().currentUserEmail ?? 'your email address';
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Forgot app-lock PIN?'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
        const SizedBox(height: 12),
        if (_step == 0) ...[
          Text('We will email a one-time code to $email. It expires in 10 minutes.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : () => _run(_lock.sendResetCode, 1, info: 'Code sent. Check your inbox.'),
            child: const Text('Email me a code'),
          ),
        ] else if (_step == 1) ...[
          if (_info != null) Text(_info!, style: TextStyle(color: KivoraColors.success)),
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: '6-digit code from the email'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _run(() => _lock.verifyResetCode(_code.text), 2),
            child: const Text('Verify code'),
          ),
          TextButton(
            onPressed: _busy ? null : () => _run(_lock.sendResetCode, 1, info: 'A new code was sent.'),
            child: const Text('Send a new code'),
          ),
        ] else ...[
          Text(_step == 2 ? 'Choose a new 6-digit PIN' : 'Enter the new PIN again'),
          const SizedBox(height: 12),
          PinPad(
            value: _step == 2 ? _newPin : _confirm,
            enabled: !_busy,
            onChanged: (v) {
              setState(() {
                _error = null;
                if (_step == 2) {
                  _newPin = v;
                } else {
                  _confirm = v;
                }
              });
              if (v.length == 6) {
                if (_step == 2) {
                  final p = PinHasher.problem(v);
                  setState(() {
                    if (p != null) {
                      _error = p;
                      _newPin = '';
                    } else {
                      _step = 3;
                    }
                  });
                } else {
                  _finish();
                }
              }
            },
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: KivoraColors.error)),
        ],
      ]),
    );
  }
}
