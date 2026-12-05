import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';

/// Shows the outcome of a check-in or check-out. When [result] is given (the
/// normal case), every factor shows what the server actually decided.
class VerificationResultScreen extends StatelessWidget {
  final bool isSuccess;
  final String status;
  final AttendanceResult? result;

  const VerificationResultScreen({
    super.key,
    required this.isSuccess,
    required this.status,
    this.result,
  });

  String _formatTime(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    final needsReview = r != null && r.success && r.overall == 'needs_review';
    final primaryColor = !isSuccess ? KivoraColors.error : (needsReview ? KivoraColors.warning : KivoraColors.success);
    final surfaceColor = !isSuccess
        ? KivoraColors.errorSurface
        : (needsReview ? KivoraColors.warningSurface : KivoraColors.successSurface);
    final isCheckOut = r?.action == 'check_out';

    final String title;
    final String message;
    if (!isSuccess) {
      title = 'Verification Failed';
      message =
          r?.message ?? 'We couldn\'t verify your attendance. Please try again or contact your branch administrator.';
    } else if (r?.alreadyRecorded == true) {
      title = isCheckOut ? 'Already Checked Out' : 'Already Checked In';
      message = 'Your attendance for ${r?.sessionTitle ?? 'this session'} was already recorded.';
    } else if (isCheckOut) {
      title = 'Checked Out';
      message = r?.durationSeconds != null
          ? 'You were present for ${_formatDuration(r!.durationSeconds!)}.'
          : 'Your check-out has been recorded.';
    } else {
      title = needsReview ? 'Recorded for Review' : 'Verification Successful!';
      final when = r?.checkInTime != null ? ' at ${_formatTime(r!.checkInTime!)}' : '';
      final what = r?.sessionTitle ?? 'today\'s session';
      final late = r?.status == 'late' ? ' You were marked late.' : '';
      final review = needsReview ? ' A manager will confirm it because not every check could be completed.' : '';
      message = 'Your attendance has been recorded for $what$when.$late$review';
    }

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            children: [
              const SizedBox(height: 30),
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(color: surfaceColor, shape: BoxShape.circle),
                child: Center(
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(color: primaryColor, shape: BoxShape.circle),
                    child: Icon(
                      !isSuccess ? Icons.close : (needsReview ? Icons.hourglass_top : Icons.check),
                      color: Colors.white,
                      size: 48,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: KivoraColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 36),
              if (!isCheckOut)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                  decoration: BoxDecoration(
                    color: KivoraColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: KivoraColors.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _FactorOutcome(
                        icon: Icons.location_on,
                        label: 'Location',
                        outcome: r?.gps ?? (isSuccess ? 'passed' : 'failed'),
                        detail: r?.distanceMeters != null ? '${r!.distanceMeters!.round()} m away' : null,
                      ),
                      _FactorOutcome(
                        icon: Icons.fingerprint,
                        label: 'Biometric',
                        outcome: r?.biometric ?? (isSuccess ? 'passed' : 'failed'),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              if (isSuccess) ...[
                KivoraButton(
                  text: 'View Details',
                  onPressed: () => context.push('/member/attendance/history'),
                ),
                const SizedBox(height: 12),
                KivoraButton(
                  text: 'Back to Dashboard',
                  isOutline: true,
                  onPressed: () => context.go('/member/home'),
                ),
              ] else ...[
                KivoraButton(
                  text: 'Try Again',
                  onPressed: () => context.go('/member/attendance/check-in'),
                ),
                const SizedBox(height: 12),
                KivoraButton(
                  text: 'Contact Support',
                  isOutline: true,
                  onPressed: () => context.push('/member/settings/help'),
                ),
              ],
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _FactorOutcome extends StatelessWidget {
  final IconData icon;
  final String label;

  /// 'passed' | 'failed' | 'unavailable' | 'skipped'
  final String outcome;
  final String? detail;

  const _FactorOutcome({required this.icon, required this.label, required this.outcome, this.detail});

  @override
  Widget build(BuildContext context) {
    final Color color;
    final Color surface;
    final String text;
    switch (outcome) {
      case 'passed':
        color = KivoraColors.success;
        surface = KivoraColors.successSurface;
        text = 'Verified';
        break;
      case 'failed':
        color = KivoraColors.error;
        surface = KivoraColors.errorSurface;
        text = 'Failed';
        break;
      default:
        color = KivoraColors.textMuted;
        surface = KivoraColors.surfaceMuted;
        text = 'Not checked';
    }
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: surface, shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
        Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold)),
        if (detail != null) Text(detail!, style: TextStyle(fontSize: 10.5, color: KivoraColors.textSecondary)),
      ],
    );
  }
}
