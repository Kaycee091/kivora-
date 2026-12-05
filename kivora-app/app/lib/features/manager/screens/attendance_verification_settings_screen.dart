import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/device_verification.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Branch admins choose how check-ins are verified: approved Wi-Fi, location
/// (within a radius of up to 10 km) and fingerprint, in any combination.
/// The server checks only the methods turned on here, and never passes a
/// method it could not verify.
class AttendanceVerificationSettingsScreen extends StatefulWidget {
  const AttendanceVerificationSettingsScreen({super.key});
  @override
  State<AttendanceVerificationSettingsScreen> createState() => _AttendanceVerificationSettingsScreenState();
}

class _AttendanceVerificationSettingsScreenState extends State<AttendanceVerificationSettingsScreen> {
  final _service = BranchProfileService();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _radius = TextEditingController();
  bool _wifi = false;
  bool _location = false;
  bool _fingerprint = false;
  List<WifiNetwork> _networks = [];
  bool _loaded = false;
  bool _saving = false;
  bool _locating = false;
  String? _error;

  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _lat.dispose();
    _lng.dispose();
    _radius.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _branchId;
    if (id == null) return;
    try {
      final p = await _service.fetch(id);
      if (!mounted) return;
      setState(() {
        _wifi = p.verifyWifi;
        _location = p.verifyLocation;
        _fingerprint = p.verifyFingerprint;
        _networks = List.of(p.approvedWifi);
        _lat.text = p.latitude?.toStringAsFixed(6) ?? '';
        _lng.text = p.longitude?.toStringAsFixed(6) ?? '';
        _radius.text = '${p.radiusMeters}';
        _loaded = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load the branch settings.');
    }
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final loc = await DeviceVerification.readLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    final p = loc.position;
    if (p == null) {
      showKivoraSnack(context, loc.detail, error: true);
      return;
    }
    setState(() {
      _lat.text = p.latitude.toStringAsFixed(6);
      _lng.text = p.longitude.toStringAsFixed(6);
    });
    showKivoraSnack(context, 'Location filled in from this device (±${p.accuracy.round()} m).');
  }

  Future<void> _addCurrentWifi() async {
    final w = await DeviceVerification.readWifi();
    if (!mounted) return;
    if (!w.connected) {
      showKivoraSnack(context, w.detail, error: true);
      return;
    }
    await _editNetwork(WifiNetwork(ssid: w.ssid ?? '', bssid: w.bssid));
  }

  Future<void> _editNetwork([WifiNetwork? initial, int? index]) async {
    final result = await showDialog<WifiNetwork>(
      context: context,
      builder: (_) => _WifiDialog(initial: initial),
    );
    if (result == null) return;
    setState(() {
      if (index != null) {
        _networks[index] = result;
      } else if (!_networks.contains(result)) {
        _networks.add(result);
      }
    });
  }

  Future<void> _save() async {
    final id = _branchId;
    if (id == null) return;
    final lat = _lat.text.trim().isEmpty ? null : double.tryParse(_lat.text.trim());
    final lng = _lng.text.trim().isEmpty ? null : double.tryParse(_lng.text.trim());
    final radius = int.tryParse(_radius.text.trim());
    if ((_lat.text.trim().isNotEmpty && lat == null) || (_lng.text.trim().isNotEmpty && lng == null)) {
      showKivoraSnack(context, 'Latitude and longitude must be numbers.', error: true);
      return;
    }
    if (radius == null) {
      showKivoraSnack(context, 'Enter the radius in metres (1 to 10000).', error: true);
      return;
    }
    if (!_wifi && !_location && !_fingerprint) {
      final ok = await confirmKivora(context,
          title: 'Turn off all verification?',
          message: 'Check-ins will not be verified automatically. Every record will need an admin to review it.',
          confirmLabel: 'Save anyway');
      if (!ok) return;
    }
    setState(() => _saving = true);
    try {
      await _service.update(id, {
        'verify_wifi': _wifi,
        'verify_location': _location,
        'verify_fingerprint': _fingerprint,
        'approved_wifi': _networks.map((w) => w.toJson()).toList(),
        'latitude': lat,
        'longitude': lng,
        'geofence_radius_meters': radius,
      });
      if (mounted) showKivoraSnack(context, 'Attendance verification saved.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Attendance verification',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings')),
      body: _error != null
          ? KivoraErrorView(message: _error!, onRetry: _load)
          : !_loaded
              ? const KivoraLoadingView()
              : ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                    tr('Turn on any combination. A check-in passes only when every method you turn on is verified.'),
                    style: TextStyle(color: KivoraColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  _wifiCard(),
                  const SizedBox(height: 12),
                  _locationCard(),
                  const SizedBox(height: 12),
                  KivoraCard(
                    child: SwitchListTile.adaptive(
                      key: const Key('verify-fingerprint'),
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(Icons.fingerprint, color: KivoraColors.primary),
                      title: Text(tr('Fingerprint'), style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(tr('Members confirm with their fingerprint. Face unlock is not accepted.')),
                      value: _fingerprint,
                      onChanged: (v) => setState(() => _fingerprint = v),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('verify-save'),
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(tr('Save')),
                  ),
                ]),
    );
  }

  Widget _wifiCard() => KivoraCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile.adaptive(
            key: const Key('verify-wifi'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.wifi, color: KivoraColors.primary),
            title: Text(tr('Branch Wi-Fi'), style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(tr('Members must be connected to one of the approved networks.')),
            value: _wifi,
            onChanged: (v) => setState(() => _wifi = v),
          ),
          for (var i = 0; i < _networks.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.router_outlined),
              title: Text(_networks[i].ssid.isEmpty ? '(hidden network)' : _networks[i].ssid),
              subtitle: Text(_networks[i].bssid == null
                  ? 'Any access point with this name'
                  : 'Access point ${_networks[i].bssid}'),
              onTap: () => _editNetwork(_networks[i], i),
              trailing: IconButton(
                tooltip: 'Remove',
                icon: Icon(Icons.delete_outline, color: KivoraColors.error),
                onPressed: () => setState(() => _networks.removeAt(i)),
              ),
            ),
          if (_networks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(tr('No networks approved yet.'), style: TextStyle(color: KivoraColors.textMuted)),
            ),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _networks.length >= 20 ? null : _addCurrentWifi,
              icon: const Icon(Icons.wifi_find, size: 18),
              label: Text(tr('Add current Wi-Fi')),
            ),
            TextButton.icon(
              onPressed: _networks.length >= 20 ? null : () => _editNetwork(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add manually')),
            ),
          ]),
          Text(
            tr('Adding an access point address (BSSID) is stricter: a network with the same name elsewhere will not pass.'),
            style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted),
          ),
        ]),
      );

  Widget _locationCard() => KivoraCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile.adaptive(
            key: const Key('verify-location'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.location_on_outlined, color: KivoraColors.primary),
            title: Text(tr('Location'), style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(tr('Members must be within the radius of the branch.')),
            value: _location,
            onChanged: (v) => setState(() => _location = v),
          ),
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('verify-lat'),
                controller: _lat,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'Latitude'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const Key('verify-lng'),
                controller: _lng,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'Longitude'),
              ),
            ),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _locating ? null : _useMyLocation,
              icon: _locating
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location, size: 18),
              label: Text(tr('Use this device\'s location')),
            ),
          ),
          TextField(
            key: const Key('verify-radius'),
            controller: _radius,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Radius (metres)',
              helperText: 'From 1 m up to 10 km (10000 m).',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            for (final r in const [50, 100, 250, 500, 1000, 5000, 10000])
              ActionChip(
                label: Text(r >= 1000 ? '${r ~/ 1000} km' : '$r m'),
                onPressed: () => setState(() => _radius.text = '$r'),
              ),
          ]),
        ]),
      );
}

class _WifiDialog extends StatefulWidget {
  final WifiNetwork? initial;
  const _WifiDialog({this.initial});
  @override
  State<_WifiDialog> createState() => _WifiDialogState();
}

class _WifiDialogState extends State<_WifiDialog> {
  late final _ssid = TextEditingController(text: widget.initial?.ssid ?? '');
  late final _bssid = TextEditingController(text: widget.initial?.bssid ?? '');
  String? _error;

  @override
  void dispose() {
    _ssid.dispose();
    _bssid.dispose();
    super.dispose();
  }

  void _ok() {
    final ssid = _ssid.text.trim();
    final bssid = _bssid.text.trim().toLowerCase();
    if (ssid.isEmpty && bssid.isEmpty) {
      setState(() => _error = 'Enter the network name.');
      return;
    }
    if (ssid.length > 64) {
      setState(() => _error = 'Network names are at most 64 characters.');
      return;
    }
    if (bssid.isNotEmpty && !WifiNetwork.bssidPattern.hasMatch(bssid)) {
      setState(() => _error = 'Access point addresses look like aa:bb:cc:dd:ee:ff.');
      return;
    }
    Navigator.pop(context, WifiNetwork(ssid: ssid, bssid: bssid.isEmpty ? null : bssid));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Approved Wi-Fi')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _ssid, decoration: const InputDecoration(labelText: 'Network name (SSID)')),
          const SizedBox(height: 10),
          TextField(
            controller: _bssid,
            decoration:
                const InputDecoration(labelText: 'Access point (BSSID, optional)', hintText: 'aa:bb:cc:dd:ee:ff'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: KivoraColors.error)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _ok, child: Text(tr('Save'))),
        ],
      );
}
