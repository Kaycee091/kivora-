import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ManagerVerifyEmailScreen extends StatelessWidget {
  final String email;
  const ManagerVerifyEmailScreen({super.key, required this.email});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.surface,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: KivoraColors.primarySubtle,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(Icons.mark_email_read_outlined, size: 54, color: KivoraColors.primaryDark),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                tr('Verify Your Email'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 12),
              Text(
                "We've sent a verification link to\n$email\n\nPlease check your inbox and click the link to continue. If you don't see it, check your spam folder.",
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted, height: 1.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 36),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => context.go('/branch/gateway'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: Text(tr('Continue to Branch Setup'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final result = await AuthService().resendOtp(email: email);
                  messenger.showSnackBar(SnackBar(
                    content: Text(result.isSuccess
                        ? (result.successMessage ?? 'A new verification code was sent to $email.')
                        : (result.errorMessage ?? 'Could not resend the email.')),
                    backgroundColor: result.isSuccess ? null : KivoraColors.error,
                  ));
                },
                child: Text(
                  tr('Resend Email'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
