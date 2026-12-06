import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Phone numbers and identifiers are private: the database only gives them to
/// the person themself and to people allowed to see member details
/// (migration 00019). Before that migration is applied the old columns are
/// still readable, so these helpers fall back to them.
class PrivateDetails {
  const PrivateDetails(this.phone, this.identifierCode);
  final String? phone;
  final String? identifierCode;

  static bool _missingFunction(PostgrestException e) => e.code == 'PGRST202' || e.code == '42883';

  /// The signed-in person's own phone number and identifier.
  static Future<PrivateDetails> mine(SupabaseClient db, String uid) async {
    try {
      final rows = await db.rpc('my_private_profile') as List;
      if (rows.isEmpty) return const PrivateDetails(null, null);
      final r = rows.first as Map<String, dynamic>;
      return PrivateDetails(r['phone_number'] as String?, r['identifier_code'] as String?);
    } on PostgrestException catch (e) {
      if (!_missingFunction(e)) rethrow;
      final r = await db.from('profiles').select('phone_number, identifier_code').eq('id', uid).maybeSingle();
      return PrivateDetails(r?['phone_number'] as String?, r?['identifier_code'] as String?);
    }
  }

  /// Private details of a branch's members, keyed by user id. Empty for people
  /// who are not allowed to see them.
  static Future<Map<String, PrivateDetails>> ofBranch(SupabaseClient db, String branchId, List<String> userIds) async {
    try {
      final rows = await db.rpc('branch_members_private', params: {'p_branch_id': branchId}) as List;
      return {
        for (final r in rows.cast<Map<String, dynamic>>())
          r['user_id'] as String: PrivateDetails(r['phone_number'] as String?, r['identifier_code'] as String?),
      };
    } on PostgrestException catch (e) {
      if (!_missingFunction(e) || userIds.isEmpty) {
        debugPrint('[Kivora] member details unavailable: ${e.code}');
        return const {};
      }
      final rows = await db.from('profiles').select('id, phone_number, identifier_code').inFilter('id', userIds);
      return {
        for (final r in rows)
          r['id'] as String: PrivateDetails(r['phone_number'] as String?, r['identifier_code'] as String?),
      };
    }
  }
}
