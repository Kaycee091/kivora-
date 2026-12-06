import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/device_verification.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/widgets/kivora_states.dart' show kFormatTime;

/// Check-in to (or check-out of) one published session. The device collects
/// only the evidence the branch asks for (Wi-Fi, location, fingerprint); the
/// server (`record_attendance`) decides, including whether the session is
/// still open. The button turns off by itself at the session's end time.
class CheckInScreen extends StatefulWidget {
  final CheckInTarget target;
  const CheckInScreen({super.key, required this.target});

  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> {
  final _branch = BranchProfileService();
  bool _isVerifying = false;
  Timer? _tick;
  bool get _checkOut => widget.target.action == 'check_out';
  bool get _ended => !_checkOut && !CheckInClock.now().isBefore(widget.target.endsAt);
  final _status = <String, String>{'gps': 'ready', 'bio': 'ready', 'wifi': 'ready'};
  final _detail = <String, String>{
    'gps': 'We check that you are at your branch',
    'bio': 'Confirm it\'s you with your fingerprint',
    'wifi': 'We check that you are on the branch Wi-Fi',
  };

  @override
  void initState() {
    super.initState();
    if (_branch.current == null) _branch.refresh();
    if (!_checkOut) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (_ended) _tick?.cancel();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _set(String key, String status, String detail) {
    if (!mounted) return;
    setState(() {
      _status[key] = status;
      _detail[key] = detail;
    });
  }

  Future<void> _start() async {
    final action = widget.target.action;
    if (_ended) return;
    final profile = _branch.current;
    final useGps = profile?.verifyLocation ?? true;
    final useBio = profile?.verifyFingerprint ?? false;
    final useWifi = profile?.verifyWifi ?? false;
    setState(() => _isVerifying = true);

    WifiCheck? wifi;
    if (useWifi) {
      _set('wifi', 'verifying', 'Reading the Wi-Fi network...');
      wifi = await DeviceVerification.readWifi();
      _set('wifi', wifi.connected ? 'passed' : 'failed', wifi.detail);
    }

    LocationCheck? loc;
    if (useGps) {
      _set('gps', 'verifying', 'Getting your location...');
      loc = await DeviceVerification.readLocation();
      _set('gps', loc.ok ? 'passed' : 'failed', loc.detail);
    }

    bool? bio;
    if (useBio) {
      _set('bio', 'verifying', 'Waiting for your fingerprint...');
      final check = await DeviceVerification.verifyFingerprint(reason: 'Confirm your fingerprint to record attendance');
      bio = check.verified;
      _set('bio', bio == true ? 'passed' : (bio == false ? 'failed' : 'unavailable'), check.detail);
    }
    if (!mounted) return;

    final position = loc?.position;
    try {
      final result = await KivoraService().recordAttendance(
        action: action,
        sessionId: widget.target.sessionId,
        latitude: position?.latitude,
        longitude: position?.longitude,
        accuracyMeters: position?.accuracy,
        biometricVerified: bio,
        wifiSsid: wifi?.ssid,
        wifiBssid: wifi?.bssid,
        clientMetadata: {
          'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
          if (position != null) 'mocked_location': position.isMocked,
        },
      );
      if (!mounted) return;
      context.go('/member/attendance/result', extra: {
        'isSuccess': result.success,
        'status': result.overall.toUpperCase(),
        'result': result,
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isVerifying = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is StateError ? e.message : 'Could not record attendance. Please try again.'),
        backgroundColor: KivoraColors.error,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.target.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/member/check-in'),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _branch,
          builder: (context, _) {
            final p = _branch.current;
            final useGps = p?.verifyLocation ?? true;
            final useBio = p?.verifyFingerprint ?? false;
            final useWifi = p?.verifyWifi ?? false;
            final none = p != null && !p.anyVerification;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      color: KivoraColors.primarySubtle,
                      shape: BoxShape.circle,
                      border: Border.all(color: KivoraColors.primaryLight, width: 3),
                    ),
                    child: Center(child: Icon(Icons.how_to_reg, size: 72, color: KivoraColors.primary)),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    tr(_ended ? 'This check-in session has ended.' : (_checkOut ? 'Ready to check out' : 'Ready for verification')),
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(none
                        ? 'Your branch has not turned on any verification method, so an admin will review this record.'
                        : 'Your branch checks the items below to record today\'s attendance.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: KivoraColors.textSecondary),
                  ),
                  const SizedBox(height: 32),
                  if (useWifi)
                    KivoraVerificationItem(
                      title: tr('Branch Wi-Fi'),
                      subtitle: tr(_detail['wifi']!),
                      icon: Icons.wifi,
                      status: _status['wifi']!,
                    ),
                  if (useGps)
                    KivoraVerificationItem(
                      title: tr('Location (GPS)'),
                      subtitle: tr(_detail['gps']!),
                      icon: Icons.location_on_outlined,
                      status: _status['gps']!,
                    ),
                  if (useBio)
                    KivoraVerificationItem(
                      title: tr('Fingerprint'),
                      subtitle: tr(_detail['bio']!),
                      icon: Icons.fingerprint,
                      status: _status['bio']!,
                    ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      if (useGps)
                        TextButton.icon(
                          onPressed: _isVerifying ? null : () => context.push('/member/attendance/gps'),
                          icon: const Icon(Icons.my_location, size: 18),
                          label: Text(tr('Test location')),
                        ),
                      if (useBio)
                        TextButton.icon(
                          onPressed: _isVerifying ? null : () => context.push('/member/attendance/biometric'),
                          icon: const Icon(Icons.fingerprint, size: 18),
                          label: Text(tr('Test fingerprint')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  if (!_checkOut && !_ended)
                    Text(
                      '${tr('Open until')} ${kFormatTime(widget.target.endsAt)}',
                      style: TextStyle(fontSize: 13, color: KivoraColors.textSecondary),
                    ),
                  const SizedBox(height: 12),
                  KivoraButton(
                    key: const Key('check-in-submit'),
                    text: tr(_isVerifying ? 'Verifying...' : (_checkOut ? 'Check Out' : 'Check In')),
                    isLoading: _isVerifying,
                    onPressed: _isVerifying || _ended ? null : _start,
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
