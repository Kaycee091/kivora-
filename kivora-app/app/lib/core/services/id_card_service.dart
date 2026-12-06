import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';

/// Result of checking a scanned digital ID with the Kivora server.
class IdVerification {
  final bool valid;
  final String message;
  final String? fullName;
  final String? avatarUrl;
  final String? className;
  final String? memberId;
  final String? branchName;

  const IdVerification({
    required this.valid,
    required this.message,
    this.fullName,
    this.avatarUrl,
    this.className,
    this.memberId,
    this.branchName,
  });

  factory IdVerification.fromJson(Map<String, dynamic> j) {
    final m = (j['member'] as Map?)?.cast<String, dynamic>() ?? const {};
    return IdVerification(
      valid: j['valid'] == true,
      message: j['message'] as String? ?? (j['valid'] == true ? 'Verified member.' : 'Not a valid Kivora ID.'),
      fullName: m['full_name'] as String?,
      avatarUrl: m['avatar_url'] as String?,
      className: m['class_name'] as String?,
      memberId: m['member_id'] as String?,
      branchName: m['branch_name'] as String?,
    );
  }
}

/// Digital ID QR codes. The server signs a token holding only opaque ids and
/// timestamps; scanning it shows details only to people in the same branch.
class IdCardService {
  IdCardService._();

  static Future<String> issueToken(String branchId) async {
    final r = await AuthService().postJson('/api/id/token', {'branchId': branchId}, authenticated: true);
    final token = r.data['token'];
    if (!r.isSuccess || token is! String) {
      throw StateError(r.error ?? 'Could not create your ID code. Please try again.');
    }
    return token;
  }

  /// Looks a member up by the 6-digit member ID in one indexed database call.
  /// Only people allowed to see member IDs may do this (checked by the server).
  static Future<IdVerification> verifyMemberId(String branchId, String memberId) async {
    try {
      final r = await Supabase.instance.client
          .rpc('verify_branch_member', params: {'p_branch_id': branchId, 'p_member_id': memberId.trim()});
      return IdVerification.fromJson((r as Map).cast<String, dynamic>());
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw StateError('Member ID lookup needs the latest database update (migration 00019).');
      }
      throw StateError(e.code == '42501' ? e.message : 'Could not check this member ID. Please try again.');
    }
  }

  static Future<IdVerification> verify(String token) async {
    final r = await AuthService().postJson('/api/id/verify', {'token': token.trim()}, authenticated: true);
    if (!r.isSuccess) throw StateError(r.error ?? 'Could not check this ID. Please try again.');
    return IdVerification.fromJson(r.data);
  }
}
