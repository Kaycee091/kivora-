import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

/// An approved Wi-Fi network for attendance. When [bssid] is set the access
/// point must match it; otherwise the network name (SSID) is enough.
class WifiNetwork {
  final String ssid;
  final String? bssid;
  const WifiNetwork({required this.ssid, this.bssid});

  static final bssidPattern = RegExp(r'^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$');

  factory WifiNetwork.fromJson(Map<String, dynamic> j) => WifiNetwork(
        ssid: (j['ssid'] as String? ?? '').trim(),
        bssid: (j['bssid'] as String?)?.trim().isEmpty ?? true ? null : (j['bssid'] as String).trim().toLowerCase(),
      );
  Map<String, dynamic> toJson() => {'ssid': ssid, if (bssid != null) 'bssid': bssid};

  @override
  bool operator ==(Object other) => other is WifiNetwork && other.ssid == ssid && other.bssid == bssid;
  @override
  int get hashCode => Object.hash(ssid, bssid);
}

/// Branch details used across the app: information, attendance verification
/// settings, chat settings and branding.
class BranchProfile {
  static const maxRadiusMeters = 10000;
  static const logoPositions = ['left', 'center', 'right'];
  static const minLogoSize = 24;
  static const maxLogoSize = 96;

  final String id;
  final String name;
  final String? displayName;
  final String description;
  final String address;
  final String contactEmail;
  final String contactPhone;
  final String? branchCode;
  final double? latitude;
  final double? longitude;
  final int radiusMeters;
  final bool verifyLocation;
  final bool verifyFingerprint;
  final bool verifyWifi;
  final List<WifiNetwork> approvedWifi;
  final bool chatLocked;
  final bool chatAllowDeleteForEveryone;
  final String? logoUrl;
  final String logoPosition;

  /// Logo height in the home header, in logical pixels (24–96).
  final int logoSize;
  final Color? brandPrimary;
  final Color? brandSecondary;

  /// Home banner text set by the branch admins (null = [defaultBanner]).
  final String? bannerText;

  /// Shown when the branch has not set its own banner text.
  static const defaultBanner = 'Every presence builds a better tomorrow';
  static const maxBannerLength = 120;

  /// The banner text to show (the branch's own, else the default).
  String get banner => (bannerText?.trim().isNotEmpty ?? false) ? bannerText!.trim() : defaultBanner;
  bool get hasCustomBanner => bannerText?.trim().isNotEmpty ?? false;

  const BranchProfile({
    required this.id,
    required this.name,
    this.displayName,
    this.description = '',
    this.address = '',
    this.contactEmail = '',
    this.contactPhone = '',
    this.branchCode,
    this.latitude,
    this.longitude,
    this.radiusMeters = 100,
    this.verifyLocation = false,
    this.verifyFingerprint = false,
    this.verifyWifi = false,
    this.approvedWifi = const [],
    this.chatLocked = false,
    this.chatAllowDeleteForEveryone = true,
    this.logoUrl,
    this.logoPosition = 'left',
    this.logoSize = 40,
    this.brandPrimary,
    this.brandSecondary,
    this.bannerText,
  });

  /// Name shown in the app: the custom display name, else the branch name.
  String get shownName => (displayName?.trim().isNotEmpty ?? false) ? displayName!.trim() : name;
  bool get hasLocation => latitude != null && longitude != null;
  bool get anyVerification => verifyLocation || verifyFingerprint || verifyWifi;
  bool get isCustomized => displayName != null || logoUrl != null || brandPrimary != null;

  static const columns = 'id, name, display_name, description, address, contact_email, contact_phone, branch_code, '
      'latitude, longitude, geofence_radius_meters, verify_location, verify_fingerprint, verify_wifi, approved_wifi, '
      'chat_locked, chat_allow_delete_for_everyone, logo_url, logo_position, brand_primary, brand_secondary';

  /// [columns] plus `logo_size` (migration 00019).
  static const columnsWithSize = '$columns, logo_size';

  /// [columnsWithSize] plus `banner_text` (migration 00020).
  static const columnsFull = '$columnsWithSize, banner_text';

  static Color? parseHex(String? hex) {
    if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
    return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
  }

  static String toHex(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  factory BranchProfile.fromRow(Map<String, dynamic> r) => BranchProfile(
        id: r['id'] as String,
        name: r['name'] as String? ?? 'Branch',
        displayName: r['display_name'] as String?,
        description: r['description'] as String? ?? '',
        address: r['address'] as String? ?? '',
        contactEmail: r['contact_email'] as String? ?? '',
        contactPhone: r['contact_phone'] as String? ?? '',
        branchCode: r['branch_code'] as String?,
        latitude: (r['latitude'] as num?)?.toDouble(),
        longitude: (r['longitude'] as num?)?.toDouble(),
        radiusMeters: (r['geofence_radius_meters'] as num?)?.toInt() ?? 100,
        verifyLocation: r['verify_location'] as bool? ?? false,
        verifyFingerprint: r['verify_fingerprint'] as bool? ?? false,
        verifyWifi: r['verify_wifi'] as bool? ?? false,
        approvedWifi: (r['approved_wifi'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => WifiNetwork.fromJson(Map<String, dynamic>.from(m)))
            .where((w) => w.ssid.isNotEmpty || w.bssid != null)
            .toList(),
        chatLocked: r['chat_locked'] as bool? ?? false,
        chatAllowDeleteForEveryone: r['chat_allow_delete_for_everyone'] as bool? ?? true,
        logoUrl: r['logo_url'] as String?,
        logoPosition: logoPositions.contains(r['logo_position']) ? r['logo_position'] as String : 'left',
        logoSize: ((r['logo_size'] as num?)?.toInt() ?? 40).clamp(minLogoSize, maxLogoSize),
        brandPrimary: parseHex(r['brand_primary'] as String?),
        brandSecondary: parseHex(r['brand_secondary'] as String?),
        bannerText: r['banner_text'] as String?,
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'name': name,
        'display_name': displayName,
        'description': description,
        'address': address,
        'contact_email': contactEmail,
        'contact_phone': contactPhone,
        'branch_code': branchCode,
        'latitude': latitude,
        'longitude': longitude,
        'geofence_radius_meters': radiusMeters,
        'verify_location': verifyLocation,
        'verify_fingerprint': verifyFingerprint,
        'verify_wifi': verifyWifi,
        'approved_wifi': approvedWifi.map((w) => w.toJson()).toList(),
        'chat_locked': chatLocked,
        'chat_allow_delete_for_everyone': chatAllowDeleteForEveryone,
        'logo_url': logoUrl,
        'logo_position': logoPosition,
        'logo_size': logoSize,
        'brand_primary': brandPrimary == null ? null : toHex(brandPrimary!),
        'brand_secondary': brandSecondary == null ? null : toHex(brandSecondary!),
        'banner_text': bannerText,
      };

  /// Checks a set of column changes before they are saved. Returns a message or null.
  static String? validateChanges(Map<String, dynamic> changes) {
    if (changes.containsKey('name') && (changes['name'] as String? ?? '').trim().isEmpty) {
      return 'The branch name cannot be empty.';
    }
    if (changes.containsKey('geofence_radius_meters')) {
      final r = changes['geofence_radius_meters'];
      if (r is! int || r < 1 || r > maxRadiusMeters) return 'The radius must be between 1 m and 10 km.';
    }
    for (final k in ['brand_primary', 'brand_secondary']) {
      final v = changes[k];
      if (v != null && parseHex(v as String) == null) return 'Colours must look like #0D9488.';
    }
    if (changes.containsKey('logo_position') && !logoPositions.contains(changes['logo_position'])) {
      return 'Choose left, centre or right for the logo.';
    }
    if (changes.containsKey('logo_size')) {
      final v = changes['logo_size'];
      if (v is! int || v < minLogoSize || v > maxLogoSize) return 'The logo size must be between 24 and 96.';
    }
    if (changes.containsKey('banner_text') && ((changes['banner_text'] as String?)?.trim().length ?? 0) > maxBannerLength) {
      return 'The banner text can be at most $maxBannerLength characters.';
    }
    if (changes.containsKey('display_name') && ((changes['display_name'] as String?)?.length ?? 0) > 60) {
      return 'The display name can be at most 60 characters.';
    }
    // A turned-on method that cannot pass would fail every member's check-in.
    if (changes['verify_location'] == true &&
        changes.containsKey('latitude') &&
        (changes['latitude'] == null || changes['longitude'] == null)) {
      return 'Set the branch location before turning on location checks.';
    }
    for (final k in ['latitude', 'longitude']) {
      final v = changes[k];
      if (v != null && (v is! num || (k == 'latitude' ? v.abs() > 90 : v.abs() > 180))) {
        return 'Enter a valid latitude (−90 to 90) and longitude (−180 to 180).';
      }
    }
    final wifi = changes['approved_wifi'];
    if (changes['verify_wifi'] == true && wifi is List && wifi.isEmpty) {
      return 'Add at least one Wi-Fi network before turning on Wi-Fi checks.';
    }
    if (wifi is List) {
      if (wifi.length > 20) return 'You can approve at most 20 Wi-Fi networks.';
      for (final w in wifi) {
        final m = w as Map;
        final ssid = (m['ssid'] as String? ?? '').trim();
        final bssid = m['bssid'] as String?;
        if (ssid.isEmpty && bssid == null) return 'Each Wi-Fi network needs a name.';
        if (bssid != null && !WifiNetwork.bssidPattern.hasMatch(bssid)) {
          return 'Access point addresses look like aa:bb:cc:dd:ee:ff.';
        }
      }
    }
    return null;
  }
}

/// Loads the current branch's [BranchProfile], keeps it current through
/// realtime updates (so a chat lock or new branding reaches every member
/// immediately) and saves changes made by branch admins.
class BranchProfileService extends ChangeNotifier {
  static final BranchProfileService _instance = BranchProfileService._();
  factory BranchProfileService() => _instance;
  BranchProfileService._() {
    KivoraService().addListener(_followBranch);
  }

  BranchProfile? _current;
  String? _loadedFor;
  RealtimeChannel? _channel;
  final Map<String, BranchProfile> _memory = {};

  BranchProfile? get current => _current;
  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;

  /// Branding for the app shell (null = Kivora defaults).
  Color? get brandPrimary => _current?.brandPrimary;
  Color? get brandSecondary => _current?.brandSecondary;

  void _followBranch() {
    final id = KivoraService().currentBranchId;
    if (id != _loadedFor) unawaited(load(id));
  }

  Future<void> load(String? branchId) async {
    _loadedFor = branchId;
    await _unsubscribe();
    if (branchId == null) {
      _set(null);
      return;
    }
    try {
      final profile = await fetch(branchId);
      if (_loadedFor == branchId) _set(profile);
      _subscribe(branchId);
    } catch (e) {
      debugPrint('[Kivora] branch profile load failed: $e');
    }
  }

  Future<void> refresh() => load(_loadedFor ?? KivoraService().currentBranchId);

  /// Which optional columns the database has: 2 = logo size and banner text
  /// (00020), 1 = logo size only (00019), 0 = neither. Lowered when a query
  /// reports a missing column, so older databases keep working.
  int _columnLevel = 2;
  bool get _hasLogoSize => _columnLevel >= 1;
  bool get _hasBanner => _columnLevel >= 2;
  String get _columns => switch (_columnLevel) {
        2 => BranchProfile.columnsFull,
        1 => BranchProfile.columnsWithSize,
        _ => BranchProfile.columns,
      };

  Future<BranchProfile> fetch(String branchId) async {
    if (!_live) {
      return _memory[branchId] ?? _fromLocalBranch(branchId);
    }
    while (true) {
      try {
        final row = await _db.from('branches').select(_columns).eq('id', branchId).single();
        return BranchProfile.fromRow(row);
      } on PostgrestException catch (e) {
        if (e.code != '42703' || _columnLevel == 0) rethrow;
        _columnLevel--; // older database: drop the newest optional column
      }
    }
  }

  BranchProfile _fromLocalBranch(String branchId) {
    final b = KivoraService().branches.where((b) => b.id == branchId).firstOrNull;
    final p = BranchProfile(
      id: branchId,
      name: b?.name ?? 'Branch',
      description: b?.description ?? '',
      address: b?.address ?? '',
      contactEmail: b?.contactEmail ?? '',
      contactPhone: b?.contactPhone ?? '',
      branchCode: b?.inviteCode,
      latitude: b?.latitude,
      longitude: b?.longitude,
      radiusMeters: b?.geofenceRadiusMeters ?? 100,
      verifyLocation: b?.hasGeofence ?? false,
      verifyFingerprint: !(b?.hasGeofence ?? false),
    );
    _memory[branchId] = p;
    return p;
  }

  /// Saves [changes] (database column names) for [branchId].
  Future<BranchProfile> update(String branchId, Map<String, dynamic> changes) async {
    // A blank banner means "use the default".
    if (changes['banner_text'] is String && (changes['banner_text'] as String).trim().isEmpty) {
      changes = {...changes, 'banner_text': null};
    } else if (changes['banner_text'] is String) {
      changes = {...changes, 'banner_text': (changes['banner_text'] as String).trim()};
    }
    final problem = BranchProfile.validateChanges(changes);
    if (problem != null) throw StateError(problem);
    BranchProfile updated;
    if (!_live) {
      final row = (await fetch(branchId)).toRow()..addAll(changes);
      updated = BranchProfile.fromRow(row);
      _memory[branchId] = updated;
    } else {
      try {
        if (!_hasLogoSize && changes.containsKey('logo_size')) {
          throw StateError('Changing the logo size needs the latest Kivora database update.');
        }
        if (!_hasBanner && changes.containsKey('banner_text')) {
          throw StateError('Changing the banner text needs the latest Kivora database update.');
        }
        final row = await _db.from('branches').update(changes).eq('id', branchId).select(_columns).single();
        updated = BranchProfile.fromRow(row);
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] branch update failed: ${e.code} ${e.message}');
        if (e.code == '42703' || e.code == 'PGRST204') {
          final banner = changes.containsKey('banner_text');
          if (_columnLevel > 0) _columnLevel--;
          throw StateError(banner
              ? 'Changing the banner text needs the latest Kivora database update.'
              : 'Changing the logo size needs the latest Kivora database update.');
        }
        if (e.code == 'PGRST116') throw StateError('Only branch admins can change these settings.');
        if (e.code == '23514') throw StateError('One of the values is not allowed (for example a radius above 10 km).');
        if (e.code == '23505') throw StateError('That branch code is already in use.');
        throw StateError('Could not save the branch settings. Please try again.');
      }
    }
    if (branchId == _loadedFor) _set(updated);
    return updated;
  }

  /// Uploads a logo image and returns its public URL (not yet saved on the branch).
  Future<String> uploadLogo(String branchId, List<int> bytes, String extension) async {
    final ext = extension.toLowerCase().replaceAll('.', '');
    const allowed = {'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'webp': 'image/webp'};
    final mime = allowed[ext];
    if (mime == null) throw StateError('Use a PNG, JPG or WebP image for the logo.');
    if (bytes.length > 2 * 1024 * 1024) throw StateError('The logo must be 2 MB or smaller.');
    if (!_live) return 'memory://branch-logos/$branchId/logo.$ext';
    final path = '$branchId/logo-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await _db.storage
          .from('branch-logos')
          .uploadBinary(path, Uint8List.fromList(bytes), fileOptions: FileOptions(contentType: mime, upsert: true));
    } on StorageException catch (e) {
      debugPrint('[Kivora] logo upload failed: ${e.message}');
      throw StateError('Could not upload the logo. Only branch admins can change it.');
    }
    return _db.storage.from('branch-logos').getPublicUrl(path);
  }

  void _subscribe(String branchId) {
    if (!_live) return;
    _channel = _db
        .channel('branch-profile-$branchId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'branches',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: branchId),
          callback: (payload) {
            if (_loadedFor != branchId) return;
            try {
              _set(BranchProfile.fromRow(payload.newRecord));
            } catch (_) {
              unawaited(refresh());
            }
          },
        )
        .subscribe();
  }

  Future<void> _unsubscribe() async {
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        await _db.removeChannel(ch);
      } catch (_) {}
    }
  }

  void _set(BranchProfile? p) {
    _current = p;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _memory.clear();
    _current = null;
    _loadedFor = null;
  }
}
