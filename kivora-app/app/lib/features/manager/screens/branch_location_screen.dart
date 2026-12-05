import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

/// Lets a branch manager set where members must be to check in (the geofence).
/// Until a location is set, check-ins are recorded without a GPS check.
class BranchLocationScreen extends StatefulWidget {
  const BranchLocationScreen({super.key});

  @override
  State<BranchLocationScreen> createState() => _BranchLocationScreenState();
}

class _BranchLocationScreenState extends State<BranchLocationScreen> {
  static const _radiusOptions = [50, 100, 200, 300, 500, 1000];

  double? _latitude;
  double? _longitude;
  double? _accuracy;
  int _radius = 100;
  bool _isLocating = false;
  bool _isSaving = false;

  BranchModel? get _branch {
    final id = KivoraService().currentBranchId;
    return id != null ? KivoraService().getBranchById(id) : null;
  }

  @override
  void initState() {
    super.initState();
    final b = _branch;
    if (b != null) {
      _latitude = b.latitude;
      _longitude = b.longitude;
      _radius = _radiusOptions.contains(b.geofenceRadiusMeters) ? b.geofenceRadiusMeters : 100;
    }
  }

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? KivoraColors.error : KivoraColors.primary,
    ));
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _isLocating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast('Please turn on location services.', error: true);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        _toast('Location permission is needed to set the branch location.', error: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 30)),
      );
      if (!mounted) return;
      setState(() {
        _latitude = pos.latitude;
        _longitude = pos.longitude;
        _accuracy = pos.accuracy;
      });
    } catch (e) {
      debugPrint('[BranchLocation] $e');
      if (mounted) _toast('Could not get your location. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _save() async {
    final branch = _branch;
    if (branch == null || _latitude == null || _longitude == null) return;
    setState(() => _isSaving = true);
    try {
      await KivoraService().updateBranchLocation(
        branchId: branch.id,
        latitude: _latitude!,
        longitude: _longitude!,
        radiusMeters: _radius,
      );
      if (!mounted) return;
      _toast('Check-in location saved. Members must be within $_radius m to pass the GPS check.');
    } catch (e) {
      if (mounted) _toast(e is StateError ? e.message : 'Could not save the location.', error: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasLocation = _latitude != null && _longitude != null;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Check-in Location'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              tr('Stand at your branch and tap "Use my current location". Members will only pass the '
                  'GPS check when they are within the radius you choose.'),
              style: TextStyle(fontSize: 13.5, color: KivoraColors.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Row(
                children: [
                  Icon(hasLocation ? Icons.location_on : Icons.location_off,
                      color: hasLocation ? KivoraColors.primary : KivoraColors.textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      hasLocation
                          ? '${_latitude!.toStringAsFixed(6)}, ${_longitude!.toStringAsFixed(6)}'
                              '${_accuracy != null ? '\nAccuracy ±${_accuracy!.round()} m' : ''}'
                          : 'No location set — check-ins are recorded without a GPS check.',
                      style: TextStyle(fontSize: 13.5, color: KivoraColors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _isLocating ? null : _useCurrentLocation,
              icon: _isLocating
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location),
              label: Text(_isLocating ? 'Getting location...' : 'Use my current location'),
            ),
            const SizedBox(height: 24),
            Text(tr('Allowed radius'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _radiusOptions
                  .map((r) => ChoiceChip(
                        label: Text(r >= 1000 ? '${r ~/ 1000} km' : '$r m'),
                        selected: _radius == r,
                        onSelected: (_) => setState(() => _radius = r),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: (!hasLocation || _isSaving) ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: KivoraColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(_isSaving ? 'Saving...' : 'Save location'),
            ),
          ],
        ),
      ),
    );
  }
}
