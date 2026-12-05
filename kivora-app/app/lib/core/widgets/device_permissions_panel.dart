import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/device_verification.dart';
import '../theme/kivora_theme.dart';
import 'kivora_states.dart';

/// Real device permission status with a button to grant it (or open the
/// system settings when it was permanently denied). Permissions cannot be
/// revoked from inside an app, so there are no on/off switches here.
class DevicePermissionsPanel extends StatefulWidget {
  const DevicePermissionsPanel({super.key});

  @override
  State<DevicePermissionsPanel> createState() => _DevicePermissionsPanelState();
}

class _DevicePermissionsPanelState extends State<DevicePermissionsPanel> with WidgetsBindingObserver {
  // Android's system file picker gives Kivora only the file the user picks,
  // so no photo/storage permission is needed there; iOS asks for photo access.
  static bool get _photosNeedPermission => defaultTargetPlatform == TargetPlatform.iOS;

  static List<(String, String, IconData, Permission)> get _items => [
        (
          'Location',
          'Confirms you are at your branch; also lets Kivora read the Wi-Fi name for check-in',
          Icons.location_on_outlined,
          Permission.locationWhenInUse
        ),
        ('Camera', 'Profile photo and identity document capture', Icons.camera_alt_outlined, Permission.camera),
        (
          'Notifications',
          'Request decisions and branch announcements',
          Icons.notifications_none,
          Permission.notification
        ),
        ('Photos & files', 'Choosing a photo or document to upload', Icons.photo_library_outlined, Permission.photos),
      ].where((i) => i.$4 != Permission.photos || _photosNeedPermission).toList();

  final Map<Permission, PermissionStatus> _status = {};
  String _biometric = 'Checking…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (kIsWeb) {
      if (mounted) setState(() => _biometric = 'Not available in the browser');
      return;
    }
    for (final i in _items) {
      try {
        _status[i.$4] = await i.$4.status;
      } catch (_) {/* not supported on this platform */}
    }
    final bio = await DeviceVerification.fingerprintAvailable() ? 'Available' : 'No fingerprint set up on this device';
    if (mounted) setState(() => _biometric = bio);
  }

  Future<void> _grant(Permission p) async {
    final s = _status[p];
    if (s == PermissionStatus.permanentlyDenied || s == PermissionStatus.restricted) {
      final opened = await openAppSettings();
      if (!opened && mounted) showKivoraSnack(context, 'Open your device settings to change this permission.');
      return;
    }
    final result = await p.request();
    if (mounted) setState(() => _status[p] = result);
  }

  static String _label(PermissionStatus? s) => switch (s) {
        PermissionStatus.granted => 'Allowed',
        PermissionStatus.limited => 'Limited',
        PermissionStatus.provisional => 'Provisional',
        PermissionStatus.denied => 'Not allowed',
        PermissionStatus.permanentlyDenied => 'Blocked in settings',
        PermissionStatus.restricted => 'Restricted',
        null => 'Not available on this device',
      };

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (kIsWeb)
        KivoraCard(
          child: Text(
            'In the browser, permissions are managed by the browser itself. You will be asked when a feature needs one.',
            style: TextStyle(color: KivoraColors.textSecondary),
          ),
        )
      else
        KivoraCard(
          child: Column(children: [
            for (final i in _items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(i.$3, color: KivoraColors.primary),
                title: Text(i.$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${i.$2}\n${_label(_status[i.$4])}', style: const TextStyle(fontSize: 12)),
                isThreeLine: true,
                trailing: _status[i.$4]?.isGranted == true
                    ? Icon(Icons.check_circle, color: KivoraColors.success)
                    : TextButton(
                        onPressed: () => _grant(i.$4),
                        child: Text(_status[i.$4] == PermissionStatus.permanentlyDenied ? 'Settings' : 'Allow'),
                      ),
              ),
            if (!_photosNeedPermission)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.photo_library_outlined, color: KivoraColors.primary),
                title: const Text('Photos & files', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text(
                    'No permission needed: Android lets you pick each photo or file, and Kivora only sees what you choose.',
                    style: TextStyle(fontSize: 12)),
                trailing: Icon(Icons.check_circle, color: KivoraColors.success),
              ),
          ]),
        ),
      const SizedBox(height: 12),
      KivoraCard(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.fingerprint, color: KivoraColors.primary),
          title: const Text('Fingerprint', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('Used for app lock and, when your branch requires it, check-in\n$_biometric',
              style: const TextStyle(fontSize: 12)),
          isThreeLine: true,
        ),
      ),
      if (!kIsWeb) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: openAppSettings,
          icon: const Icon(Icons.settings_outlined),
          label: const Text('Open device settings'),
        ),
      ],
    ]);
  }
}
