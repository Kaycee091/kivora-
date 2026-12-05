import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/device_verification.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/widgets/kivora_states.dart';

/// GPS verification (M12): reads a real location fix and shows how it
/// compares with the branch geofence. This is a preview only; the server makes
/// the final decision when attendance is recorded.
class GpsVerificationScreen extends StatefulWidget {
  const GpsVerificationScreen({super.key});

  @override
  State<GpsVerificationScreen> createState() => _GpsVerificationScreenState();
}

class _GpsVerificationScreenState extends State<GpsVerificationScreen> {
  bool _busy = true;
  LocationCheck? _check;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final check = await DeviceVerification.readLocation();
    if (!mounted) return;
    setState(() {
      _check = check;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final branch = KivoraService().currentBranch;
    final pos = _check?.position;
    final hasFence = branch?.hasGeofence ?? false;
    final distance =
        DeviceVerification.distanceMeters(pos?.latitude, pos?.longitude, branch?.latitude, branch?.longitude);
    final radius = branch?.geofenceRadiusMeters ?? 0;
    final accuracy = pos?.accuracy ?? 0;

    String status;
    String title;
    String message;
    if (_busy) {
      status = 'verifying';
      title = 'Checking your location...';
      message = 'This can take a few seconds.';
    } else if (pos == null) {
      status = 'failed';
      title = 'Location unavailable';
      message = _check?.detail ?? 'Could not get your location.';
    } else if (pos.isMocked) {
      status = 'review';
      title = 'Simulated location detected';
      message = 'Attendance from a mocked location will be flagged for review.';
    } else if (!hasFence || distance == null) {
      status = 'unavailable';
      title = 'Branch location not set';
      message = 'Your manager has not set the branch location yet, so location can\'t be checked.';
    } else if (distance <= radius + accuracy) {
      status = 'passed';
      title = 'You are at ${branch!.name}';
      message = 'You are within the branch area.';
    } else {
      status = 'failed';
      title = 'Outside the branch area';
      message = 'You are about ${distance.round()} m away; the allowed radius is $radius m.';
    }

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'GPS Verification',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/attendance/check-in')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Center(
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(color: KivoraColors.primarySubtle, shape: BoxShape.circle),
            child: Icon(Icons.location_on, size: 64, color: KivoraColors.primary),
          ),
        ),
        const SizedBox(height: 20),
        KivoraVerificationItem(title: title, subtitle: message, icon: Icons.my_location, status: status),
        if (pos != null)
          KivoraCard(
            child: Column(children: [
              KivoraInfoRow(icon: Icons.gps_fixed, label: 'Accuracy', value: '±${pos.accuracy.round()} m'),
              if (distance != null)
                KivoraInfoRow(icon: Icons.straighten, label: 'Distance to branch', value: '${distance.round()} m'),
              if (hasFence) KivoraInfoRow(icon: Icons.radar, label: 'Allowed radius', value: '$radius m'),
              KivoraInfoRow(icon: Icons.schedule, label: 'Captured', value: kFormatTime(pos.timestamp.toLocal())),
            ]),
          ),
        const SizedBox(height: 12),
        Text(
          tr('Only the location captured when you check in or out is sent to the server.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary),
        ),
        const SizedBox(height: 24),
        KivoraButton(text: 'Check again', isOutline: true, onPressed: _busy ? null : _run),
        const SizedBox(height: 12),
        KivoraButton(text: 'Continue to check-in', onPressed: () => context.go('/member/attendance/check-in')),
      ]),
    );
  }
}
