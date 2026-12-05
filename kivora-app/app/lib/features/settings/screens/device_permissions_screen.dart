import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/device_permissions_panel.dart';
import '../../../core/widgets/kivora_states.dart';

/// Member: what the device lets Kivora use, with the real current status.
class DevicePermissionsScreen extends StatelessWidget {
  const DevicePermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Device Permissions',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(tr('Manage what your device can access.'),
            style: TextStyle(fontSize: 13, color: KivoraColors.textSecondary)),
        SizedBox(height: 16),
        DevicePermissionsPanel(),
      ]),
    );
  }
}
