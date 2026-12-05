import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/app_lock_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/device_verification.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Security: app lock (PIN with optional fingerprint) and password change.
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  final _lock = AppLockService();
  final _show = <String, bool>{'current': false, 'new': false, 'confirm': false};
  bool _saving = false;
  bool _fingerprintAvailable = false;

  @override
  void initState() {
    super.initState();
    _lock.init();
    DeviceVerification.fingerprintAvailable().then((v) {
      if (mounted) setState(() => _fingerprintAvailable = v);
    });
  }

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Asks for a 6-digit PIN in a sheet; [twice] asks again to confirm.
  Future<String?> _askPin(String title, {bool twice = false}) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _PinSheet(title: title, twice: twice),
      );

  Future<void> _turnOn() async {
    final pin = await _askPin('Choose a 6-digit PIN', twice: true);
    if (pin == null || !mounted) return;
    var fingerprint = false;
    if (_fingerprintAvailable) {
      fingerprint = await confirmKivora(context,
          title: 'Use your fingerprint too?',
          message: 'Unlock with your fingerprint, and use the PIN when the fingerprint is not available.',
          confirmLabel: 'Use fingerprint');
    }
    final err = await _lock.enable(pin, fingerprint: fingerprint);
    if (mounted) showKivoraSnack(context, err ?? 'App lock turned on.', error: err != null);
  }

  Future<void> _turnOff() async {
    final pin = await _askPin('Enter your PIN to turn the lock off');
    if (pin == null) return;
    final err = await _lock.disable(pin);
    if (mounted) showKivoraSnack(context, err ?? 'App lock turned off.', error: err != null);
  }

  Future<void> _changePin() async {
    final current = await _askPin('Enter your current PIN');
    if (current == null) return;
    final next = await _askPin('Choose a new 6-digit PIN', twice: true);
    if (next == null) return;
    final err = await _lock.changePin(current, next);
    if (mounted) showKivoraSnack(context, err ?? 'PIN changed.', error: err != null);
  }

  Future<void> _toggleFingerprint(bool on) async {
    final err = await _lock.setFingerprint(on);
    if (mounted && err != null) showKivoraSnack(context, err, error: true);
  }

  Future<void> _changePassword() async {
    if (_current.text.isEmpty) {
      showKivoraSnack(context, 'Enter your current password.', error: true);
      return;
    }
    if (_new.text.length < kMinPasswordLength) {
      showKivoraSnack(context, 'The new password must be at least $kMinPasswordLength characters.', error: true);
      return;
    }
    if (_new.text != _confirm.text) {
      showKivoraSnack(context, 'The new passwords do not match.', error: true);
      return;
    }
    setState(() => _saving = true);
    final result = await AuthService().changePassword(currentPassword: _current.text, newPassword: _new.text);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.isSuccess) {
      _current.clear();
      _new.clear();
      _confirm.clear();
      showKivoraSnack(context, result.successMessage ?? 'Password updated.');
    } else {
      showKivoraSnack(context, result.errorMessage ?? 'Could not update your password.', error: true);
    }
  }

  String _afterLabel(int m) => m == 0 ? 'Immediately' : '$m minute${m == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Security & App Lock'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: ListenableBuilder(
        listenable: _lock,
        builder: (context, _) => ListView(padding: const EdgeInsets.all(20), children: [
          KivoraCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(Icons.lock_outline, color: KivoraColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(tr('App lock'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                ),
                KivoraStatusPill(status: _lock.enabled ? 'active' : 'inactive', label: _lock.enabled ? 'On' : 'Off'),
              ]),
              const SizedBox(height: 8),
              Text(tr('Protect Kivora with a 6-digit PIN. You can also unlock with your fingerprint.'),
                  style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
              const SizedBox(height: 12),
              if (!_lock.enabled)
                FilledButton(onPressed: _turnOn, child: Text(tr('Turn on app lock')))
              else ...[
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.fingerprint),
                  title: Text(tr('Unlock with fingerprint')),
                  subtitle: Text(_fingerprintAvailable
                      ? 'Face unlock is not used.'
                      : 'No fingerprint is set up on this device. Use your PIN.'),
                  value: _lock.fingerprintEnabled,
                  onChanged: _fingerprintAvailable || _lock.fingerprintEnabled ? _toggleFingerprint : null,
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.restart_alt),
                  title: Text(tr('Lock when the app is closed and reopened')),
                  value: _lock.lockOnReopen,
                  onChanged: _lock.setLockOnReopen,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined),
                  title: Text('${tr('Lock after')} (in the background)'),
                  trailing: DropdownButton<int>(
                    value: _lock.lockAfterMinutes,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final m in AppLockService.lockAfterChoices)
                        DropdownMenuItem(value: m, child: Text(_afterLabel(m))),
                    ],
                    onChanged: (m) {
                      if (m != null) _lock.setLockAfterMinutes(m);
                    },
                  ),
                ),
                const Divider(),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  OutlinedButton(onPressed: _changePin, child: Text(tr('Change PIN'))),
                  TextButton(onPressed: () => showPinResetSheet(context), child: Text(tr('Forgot app-lock PIN?'))),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: KivoraColors.error),
                    onPressed: _turnOff,
                    child: Text(tr('Turn off')),
                  ),
                ]),
              ],
            ]),
          ),
          const SizedBox(height: 20),
          KivoraCard(
            child: AutofillGroup(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Change Password'),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                const SizedBox(height: 16),
                _passwordField('current', 'Current Password', _current, const [AutofillHints.password]),
                const SizedBox(height: 14),
                _passwordField('new', tr('New Password'), _new, const [AutofillHints.newPassword],
                    helper: 'At least $kMinPasswordLength characters.'),
                const SizedBox(height: 14),
                _passwordField('confirm', tr('Confirm New Password'), _confirm, const [AutofillHints.newPassword]),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _saving ? null : _changePassword,
                  child: _saving
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text(tr('Update Password')),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _passwordField(String key, String label, TextEditingController c, List<String> hints, {String? helper}) =>
      TextField(
        controller: c,
        obscureText: !(_show[key] ?? false),
        autofillHints: hints,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixIcon: IconButton(
            tooltip: (_show[key] ?? false) ? 'Hide password' : 'Show password',
            icon: Icon((_show[key] ?? false) ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _show[key] = !(_show[key] ?? false)),
          ),
        ),
      );
}

class _PinSheet extends StatefulWidget {
  final String title;
  final bool twice;
  const _PinSheet({required this.title, required this.twice});
  @override
  State<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends State<_PinSheet> {
  String _first = '';
  String _value = '';
  bool _confirming = false;
  String? _error;

  void _changed(String v) {
    setState(() {
      _value = v;
      _error = null;
    });
    if (v.length < 6) return;
    if (widget.twice && !_confirming) {
      final p = PinHasher.problem(v);
      if (p != null) {
        setState(() {
          _error = p;
          _value = '';
        });
        return;
      }
      setState(() {
        _first = v;
        _value = '';
        _confirming = true;
      });
      return;
    }
    if (widget.twice && v != _first) {
      setState(() {
        _error = 'The PINs do not match. Start again.';
        _first = '';
        _value = '';
        _confirming = false;
      });
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_confirming ? 'Enter the PIN again' : widget.title,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          const SizedBox(height: 16),
          PinPad(value: _value, onChanged: _changed),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: KivoraColors.error)),
          ],
        ]),
      );
}
