import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/kivora_theme.dart';

/// "Forgot password?": email → emailed 6-digit code + new password + confirm.
/// The first step always reports the same message, so it never reveals
/// whether an account exists for an email.
Future<void> showPasswordResetSheet(BuildContext context, {String initialEmail = ''}) {
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PasswordResetSheet(
      initialEmail: initialEmail.contains('@') ? initialEmail : '',
      onDone: () => messenger.showSnackBar(SnackBar(
        content: Text(tr('Password updated. Please sign in with your new password.')),
        backgroundColor: KivoraColors.success,
      )),
    ),
  );
}

class PasswordResetSheet extends StatefulWidget {
  final String initialEmail;
  final VoidCallback? onDone;
  const PasswordResetSheet({super.key, this.initialEmail = '', this.onDone});

  @override
  State<PasswordResetSheet> createState() => _PasswordResetSheetState();
}

class _PasswordResetSheetState extends State<PasswordResetSheet> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirm = false;
  String? _info;
  String? _error;
  final _fieldErrors = <String, String?>{};

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _fieldErrors['email'] = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors.clear();
    });
    final res = await AuthService().requestPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res.isSuccess) {
        _codeSent = true;
        _info = 'If an account exists for $email, we have sent it a 6-digit code. It expires in 10 minutes.';
      } else {
        _error = res.errorMessage ?? 'Could not send the code. Please try again.';
      }
    });
  }

  /// Field-level validation; returns true when everything is ready to submit.
  bool _validate() {
    final errs = <String, String?>{};
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) errs['code'] = 'Enter the 6-digit code from the email.';
    if (_password.text.length < kMinPasswordLength) {
      errs['password'] = 'Use at least $kMinPasswordLength characters.';
    }
    if (_confirm.text.isEmpty) {
      errs['confirm'] = 'Enter the new password again.';
    } else if (_confirm.text != _password.text) {
      errs['confirm'] = 'The passwords do not match.';
    }
    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errs);
    });
    return errs.isEmpty;
  }

  Future<void> _submit() async {
    if (!_validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await AuthService().confirmPasswordReset(
      email: _email.text.trim(),
      code: _code.text.trim(),
      newPassword: _password.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isSuccess) {
      Navigator.of(context).pop();
      widget.onDone?.call();
    } else {
      setState(() => _error = res.errorMessage ?? 'The code is incorrect or has expired.');
    }
  }

  Widget _eye(bool shown, VoidCallback toggle) => IconButton(
        tooltip: shown ? 'Hide password' : 'Show password',
        icon: Icon(shown ? Icons.visibility_off : Icons.visibility),
        onPressed: toggle,
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(_codeSent ? 'Enter the code' : tr('Forgot password?'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          const SizedBox(height: 8),
          Text(
            _info ?? 'Enter the email for your Kivora account and we will send you a code to choose a new password.',
            style: TextStyle(fontSize: 13, color: KivoraColors.textSecondary),
          ),
          const SizedBox(height: 18),
          TextField(
            key: const Key('reset-email'),
            controller: _email,
            enabled: !_codeSent,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: tr('Email'),
              prefixIcon: const Icon(Icons.email_outlined),
              errorText: _fieldErrors['email'],
            ),
          ),
          if (_codeSent) ...[
            const SizedBox(height: 14),
            TextField(
              key: const Key('reset-code'),
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              autofillHints: const [AutofillHints.oneTimeCode],
              decoration: InputDecoration(
                labelText: 'Reset code',
                prefixIcon: const Icon(Icons.key),
                errorText: _fieldErrors['code'],
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('reset-password'),
              controller: _password,
              obscureText: !_showPassword,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: tr('New Password'),
                prefixIcon: const Icon(Icons.lock_outline),
                helperText: 'At least $kMinPasswordLength characters.',
                errorText: _fieldErrors['password'],
                suffixIcon: _eye(_showPassword, () => setState(() => _showPassword = !_showPassword)),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('reset-confirm'),
              controller: _confirm,
              obscureText: !_showConfirm,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: tr('Confirm New Password'),
                prefixIcon: const Icon(Icons.lock_outline),
                errorText: _fieldErrors['confirm'],
                suffixIcon: _eye(_showConfirm, () => setState(() => _showConfirm = !_showConfirm)),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: KivoraColors.error, fontSize: 13)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _busy ? null : (_codeSent ? _submit : _send),
            child: _busy
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_codeSent ? 'Update password' : 'Send code'),
          ),
          if (_codeSent)
            TextButton(
              onPressed: _busy ? null : _send,
              child: Text(tr('Send a new code')),
            ),
        ]),
      ),
    );
  }
}
