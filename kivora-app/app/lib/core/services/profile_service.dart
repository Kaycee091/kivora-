import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_details.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

/// The signed-in user's own profile.
class UserProfile {
  final String id;
  final String fullName;
  final String email;
  final String phone;
  final String identifierCode;
  final String className;
  final String? avatarUrl;
  final String? memberId;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.phone = '',
    this.identifierCode = '',
    this.className = '',
    this.avatarUrl,
    this.memberId,
  });

  UserProfile copyWith({
    String? fullName,
    String? phone,
    String? identifierCode,
    String? className,
    String? avatarUrl,
    String? memberId,
  }) =>
      UserProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        phone: phone ?? this.phone,
        identifierCode: identifierCode ?? this.identifierCode,
        className: className ?? this.className,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        memberId: memberId ?? this.memberId,
      );
}

/// Kinds of image accepted for profile photos and logos, detected from the
/// file's first bytes (the file name is not trusted).
enum ImageKind { png, jpeg, webp }

ImageKind? detectImageKind(Uint8List b) {
  if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return ImageKind.png;
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return ImageKind.jpeg;
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return ImageKind.webp;
  }
  return null;
}

/// Loads and saves the signed-in user's profile and profile photo.
class ProfileService extends ChangeNotifier {
  static final ProfileService _instance = ProfileService._();
  factory ProfileService() => _instance;
  ProfileService._();

  static const maxAvatarBytes = 5 * 1024 * 1024;
  static final phonePattern = RegExp(r'^\+?[0-9 ()-]{6,20}$');

  UserProfile? _profile;
  UserProfile? get profile => _profile;

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;

  Future<UserProfile> load() async {
    final svc = KivoraService();
    if (!_live) {
      _profile ??= UserProfile(
        id: svc.currentUserId,
        fullName: svc.currentUserName,
        email: svc.currentUserEmail,
      );
      // Notify after the current frame so callers may load from initState.
      await Future<void>.delayed(Duration.zero);
      notifyListeners();
      return _profile!;
    }
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw StateError('Please sign in again.');
    try {
      const base = 'id, full_name, email, avatar_url';
      Map<String, dynamic> row;
      try {
        row = await _db.from('profiles').select('$base, class_name').eq('id', uid).single();
      } on PostgrestException catch (e) {
        // Database without migration 00017 has no class_name column yet.
        if (e.code != '42703') rethrow;
        row = await _db.from('profiles').select(base).eq('id', uid).single();
      }
      final private = await PrivateDetails.mine(_db, uid);
      Map<String, dynamic>? mid;
      try {
        mid = await _db.from('member_ids').select('member_id').eq('user_id', uid).maybeSingle();
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] member id unavailable: ${e.code}');
      }
      _profile = UserProfile(
        id: uid,
        fullName: row['full_name'] as String? ?? '',
        email: row['email'] as String? ?? svc.currentUserEmail,
        phone: private.phone ?? '',
        identifierCode: private.identifierCode ?? '',
        className: row['class_name'] as String? ?? '',
        avatarUrl: row['avatar_url'] as String?,
        memberId: mid?['member_id'] as String?,
      );
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] profile load failed: ${e.code} ${e.message}');
      throw StateError('Could not load your profile. Check your connection and try again.');
    }
    notifyListeners();
    return _profile!;
  }

  /// Checks the editable fields. Returns field → message for each problem.
  static Map<String, String> validate({
    required String fullName,
    required String phone,
    required String identifierCode,
    required String className,
  }) {
    final errors = <String, String>{};
    final name = fullName.trim();
    if (name.isEmpty) {
      errors['fullName'] = 'Enter your full name.';
    } else if (name.length > 120) {
      errors['fullName'] = 'Keep your name under 120 characters.';
    }
    if (phone.trim().isNotEmpty && !phonePattern.hasMatch(phone.trim())) {
      errors['phone'] = 'Enter a valid phone number (digits, spaces, + and dashes).';
    }
    if (identifierCode.trim().length > 40) errors['identifierCode'] = 'Keep this under 40 characters.';
    if (className.trim().length > 80) errors['className'] = 'Keep the class under 80 characters.';
    return errors;
  }

  Future<UserProfile> save({
    required String fullName,
    required String phone,
    required String identifierCode,
    required String className,
  }) async {
    final errors = validate(fullName: fullName, phone: phone, identifierCode: identifierCode, className: className);
    if (errors.isNotEmpty) throw StateError(errors.values.first);
    final current = _profile ?? await load();
    final changes = {
      'full_name': fullName.trim(),
      'phone_number': phone.trim().isEmpty ? null : phone.trim(),
      'identifier_code': identifierCode.trim().isEmpty ? null : identifierCode.trim(),
      'class_name': className.trim().isEmpty ? null : className.trim(),
    };
    if (_live) {
      try {
        await _db.from('profiles').update(changes).eq('id', current.id);
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] profile save failed: ${e.code} ${e.message}');
        throw StateError('Could not save your profile. Please try again.');
      }
    }
    _profile = current.copyWith(
      fullName: fullName.trim(),
      phone: phone.trim(),
      identifierCode: identifierCode.trim(),
      className: className.trim(),
    );
    KivoraService().applyCurrentUserName(fullName.trim());
    notifyListeners();
    return _profile!;
  }

  /// Validates and uploads a new profile photo, then saves it on the profile.
  Future<String> uploadAvatar(Uint8List bytes) async {
    final kind = detectImageKind(bytes);
    if (kind == null) throw StateError('Choose a PNG, JPG or WebP image.');
    if (bytes.length > maxAvatarBytes) throw StateError('The photo must be 5 MB or smaller.');
    final current = _profile ?? await load();
    final ext = switch (kind) { ImageKind.png => 'png', ImageKind.jpeg => 'jpg', ImageKind.webp => 'webp' };
    final mime =
        switch (kind) { ImageKind.png => 'image/png', ImageKind.jpeg => 'image/jpeg', ImageKind.webp => 'image/webp' };
    String url;
    if (_live) {
      final path = '${current.id}/avatar-${DateTime.now().millisecondsSinceEpoch}.$ext';
      try {
        await _db.storage.from('avatars').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
        url = _db.storage.from('avatars').getPublicUrl(path);
        await _db.from('profiles').update({'avatar_url': url}).eq('id', current.id);
      } on StorageException catch (e) {
        debugPrint('[Kivora] avatar upload failed: ${e.message}');
        throw StateError('Could not upload the photo. Please try again.');
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] avatar save failed: ${e.message}');
        throw StateError('The photo was uploaded but could not be saved on your profile.');
      }
      final old = current.avatarUrl;
      final marker = '/storage/v1/object/public/avatars/';
      if (old != null && old.contains(marker)) {
        final oldPath = Uri.decodeComponent(old.split(marker).last);
        if (oldPath.startsWith('${current.id}/')) {
          try {
            await _db.storage.from('avatars').remove([oldPath]);
          } catch (_) {/* the old file is only clutter; never block the change */}
        }
      }
    } else {
      url = 'memory://avatars/${current.id}/avatar.$ext';
    }
    _profile = current.copyWith(avatarUrl: url);
    notifyListeners();
    return url;
  }

  void clear() {
    _profile = null;
    notifyListeners();
  }
}
