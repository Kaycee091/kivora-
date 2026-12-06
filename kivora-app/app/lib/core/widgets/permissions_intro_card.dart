import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../services/preferences_service.dart';
import '../theme/kivora_theme.dart';
import 'kivora_states.dart';

/// First-launch introduction to the device permissions Kivora may ask for.
/// Shown on the home screen until the user reviews them or dismisses it.
/// Nothing is requested here: each permission is asked for when a feature
/// needs it, or from the Device Permissions page.
class PermissionsIntroCard extends StatelessWidget {
  const PermissionsIntroCard({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = PreferencesService();
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        // Browsers manage permissions themselves.
        if (kIsWeb || prefs.permissionsIntroDone) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: KivoraCard(
            key: const Key('permissions-intro'),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.security, color: KivoraColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Set up device access',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: KivoraColors.textPrimary)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                'Kivora can use your location and Wi-Fi name to confirm check-ins, your fingerprint for app lock '
                'and check-in, the camera for photos and ID scans, and notifications for branch news. '
                'You choose what to allow.',
                style: TextStyle(
                    fontSize: 12.5,
                    color: KivoraColors.textSecondary,
                    height: 1.35),
              ),
              const SizedBox(height: 8),
              Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        await prefs.markPermissionsIntroDone();
                        if (context.mounted) {
                          context.push('/member/settings/permissions');
                        }
                      },
                      child: const Text('Review permissions'),
                    ),
                    TextButton(
                        onPressed: prefs.markPermissionsIntroDone,
                        child: const Text('Not now')),
                  ]),
            ]),
          ),
        );
      },
    );
  }
}
