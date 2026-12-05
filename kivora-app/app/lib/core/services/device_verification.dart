import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_auth/local_auth.dart';
import 'package:network_info_plus/network_info_plus.dart';

/// Device-side verification factors. The device only collects evidence; the
/// server (`record_attendance`) makes the attendance decision.
///
/// Factor outcomes follow the PRD: passed / failed / unavailable / review.

class LocationCheck {
  final Position? position;
  final String detail;
  final bool permissionDenied;
  const LocationCheck({this.position, required this.detail, this.permissionDenied = false});
  bool get ok => position != null;
}

class BiometricCheck {
  /// true = confirmed, false = failed or cancelled, null = not available here.
  final bool? verified;
  final String detail;
  const BiometricCheck({required this.verified, required this.detail});
}

/// The Wi-Fi network the device is connected to, as reported by the OS.
class WifiCheck {
  final String? ssid;
  final String? bssid;
  final String detail;
  const WifiCheck({this.ssid, this.bssid, required this.detail});
  bool get connected => ssid != null || bssid != null;
}

class DeviceVerification {
  DeviceVerification._();

  static Future<LocationCheck> readLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationCheck(detail: 'Location services are turned off');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return const LocationCheck(detail: 'Location permission was not granted', permissionDenied: true);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return LocationCheck(position: position, detail: 'Location captured (±${position.accuracy.round()} m)');
    } catch (e) {
      debugPrint('[DeviceVerification] location error: $e');
      return const LocationCheck(detail: 'Could not get your location');
    }
  }

  /// Straight-line distance in metres, or null when either point is missing.
  static double? distanceMeters(double? lat1, double? lng1, double? lat2, double? lng2) {
    if (lat1 == null || lng1 == null || lat2 == null || lng2 == null) return null;
    return Geolocator.distanceBetween(lat1, lng1, lat2, lng2);
  }

  /// Fingerprint check used for attendance (face unlock is not accepted).
  static Future<BiometricCheck> verifyBiometric({String reason = 'Confirm your fingerprint to record attendance'}) =>
      verifyFingerprint(reason: reason);

  /// Whether a fingerprint can be used here. Face unlock is never accepted:
  /// on iOS only Touch ID counts; on Android a fingerprint or another strong
  /// (class 3) biometric is required, since Android does not report which
  /// sensor a strong biometric uses.
  static Future<bool> fingerprintAvailable() async {
    if (kIsWeb) return false;
    try {
      final auth = LocalAuthentication();
      if (!await auth.isDeviceSupported() || !await auth.canCheckBiometrics) return false;
      final types = await auth.getAvailableBiometrics();
      if (defaultTargetPlatform == TargetPlatform.iOS) return types.contains(BiometricType.fingerprint);
      return types.contains(BiometricType.fingerprint) || types.contains(BiometricType.strong);
    } catch (e) {
      debugPrint('[DeviceVerification] fingerprint check error: $e');
      return false;
    }
  }

  /// Asks for the fingerprint (biometric only; no device PIN or face).
  static Future<BiometricCheck> verifyFingerprint({String reason = 'Use your fingerprint to continue'}) async {
    if (!await fingerprintAvailable()) {
      return const BiometricCheck(verified: null, detail: 'No fingerprint is set up on this device');
    }
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
      return BiometricCheck(
          verified: ok, detail: ok ? 'Fingerprint confirmed' : 'Fingerprint not recognised or cancelled');
    } catch (e) {
      debugPrint('[DeviceVerification] fingerprint error: $e');
      return const BiometricCheck(verified: null, detail: 'Fingerprint check could not run');
    }
  }

  static String? _cleanWifiValue(String? v) {
    if (v == null) return null;
    var t = v.trim();
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) t = t.substring(1, t.length - 1);
    if (t.isEmpty || t == '<unknown ssid>' || t == '02:00:00:00:00:00') return null;
    return t;
  }

  /// Reads the connected Wi-Fi network. Android and iOS only report it when
  /// location permission is granted (and on iOS with the Wi-Fi entitlement).
  static Future<WifiCheck> readWifi() async {
    if (kIsWeb) return const WifiCheck(detail: 'Wi-Fi details are not available in the browser');
    try {
      final info = NetworkInfo();
      final ssid = _cleanWifiValue(await info.getWifiName());
      final bssid = _cleanWifiValue(await info.getWifiBSSID())?.toLowerCase();
      if (ssid == null && bssid == null) {
        return const WifiCheck(detail: 'Not connected to Wi-Fi, or location permission is off');
      }
      return WifiCheck(ssid: ssid, bssid: bssid, detail: 'Connected to ${ssid ?? 'Wi-Fi'}');
    } catch (e) {
      debugPrint('[DeviceVerification] wifi error: $e');
      return const WifiCheck(detail: 'Could not read the Wi-Fi network');
    }
  }
}
