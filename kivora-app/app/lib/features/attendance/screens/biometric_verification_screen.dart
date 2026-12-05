import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/device_verification.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/widgets/kivora_states.dart';

/// Biometric verification (M11): runs the device's fingerprint check (face unlock is not used).
/// No biometric data leaves the device; only the yes/no outcome is used when
/// attendance is recorded.
class BiometricVerificationScreen extends StatefulWidget {
  const BiometricVerificationScreen({super.key});

  @override
  State<BiometricVerificationScreen> createState() => _BiometricVerificationScreenState();
}

class _BiometricVerificationScreenState extends State<BiometricVerificationScreen> {
  bool _busy = false;
  BiometricCheck? _check;

  Future<void> _run() async {
    setState(() => _busy = true);
    final check = await DeviceVerification.verifyBiometric(reason: 'Confirm it\'s you');
    if (!mounted) return;
    setState(() {
      _check = check;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = _check?.verified;
    final status = _busy
        ? 'verifying'
        : _check == null
            ? 'ready'
            : v == true
                ? 'passed'
                : v == false
                    ? 'failed'
                    : 'unavailable';
    final subtitle =
        _busy ? 'Follow the prompt on your device' : _check?.detail ?? 'Tap "Verify" to use your fingerprint';

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Biometric Verification',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/attendance/check-in')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Center(
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              color: KivoraColors.primarySubtle,
              shape: BoxShape.circle,
              border: Border.all(color: KivoraColors.primaryLight, width: 3),
            ),
            child: Icon(Icons.fingerprint, size: 80, color: KivoraColors.primary),
          ),
        ),
        const SizedBox(height: 24),
        KivoraVerificationItem(title: 'Biometric', subtitle: subtitle, icon: Icons.fingerprint, status: status),
        if (v == null && _check != null)
          Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              tr('You can still check in; the record will show biometric as unavailable.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary),
            ),
          ),
        const SizedBox(height: 24),
        KivoraButton(
            text: v == null || v == false ? 'Verify' : 'Verify again',
            isLoading: _busy,
            onPressed: _busy ? null : _run),
        const SizedBox(height: 12),
        KivoraButton(
          text: 'Continue to check-in',
          isOutline: true,
          onPressed: () => context.go('/member/attendance/check-in'),
        ),
      ]),
    );
  }
}
