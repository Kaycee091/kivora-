import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';

/// A scheduled verification: a `schedule_sessions` row of kind 'verification'
/// with its chosen members in `session_assignments`. Members verify through the
/// normal check-in, so results come from `attendance_records`.
class VerificationSession {
  final String id;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;

  /// scheduled, open, closed or cancelled.
  final String status;
  final String? notes;
  final bool includesAllMembers;
  final int participants;
  final int verified;
  final int needsReview;
  final String? cancelReason;

  const VerificationSession({
    required this.id,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    this.notes,
    this.includesAllMembers = false,
    this.participants = 0,
    this.verified = 0,
    this.needsReview = 0,
    this.cancelReason,
  });

  factory VerificationSession.fromRow(Map<String, dynamic> r) => VerificationSession(
        id: r['session_id'] as String,
        title: r['title'] as String? ?? '',
        startsAt: DateTime.parse(r['starts_at'] as String).toLocal(),
        endsAt: DateTime.parse(r['ends_at'] as String).toLocal(),
        status: r['status'] as String? ?? 'scheduled',
        notes: r['notes'] as String?,
        includesAllMembers: r['includes_all_members'] as bool? ?? false,
        participants: (r['participants'] as num?)?.toInt() ?? 0,
        verified: (r['verified'] as num?)?.toInt() ?? 0,
        needsReview: (r['needs_review'] as num?)?.toInt() ?? 0,
        cancelReason: r['cancel_reason'] as String?,
      );
}

/// One chosen member and their result.
class VerificationParticipant {
  final String userId;
  final String name;
  final String? avatarUrl;
  final String? className;
  final String? memberId;
  final String? attendanceStatus;
  final String? verificationStatus;
  final DateTime? checkedInAt;

  const VerificationParticipant({
    required this.userId,
    required this.name,
    this.avatarUrl,
    this.className,
    this.memberId,
    this.attendanceStatus,
    this.verificationStatus,
    this.checkedInAt,
  });

  /// Not yet, verified, needs review or failed.
  String get resultLabel => switch (verificationStatus) {
        null => 'Not verified yet',
        'passed' => 'Verified',
        'needs_review' => 'Needs review',
        'failed' => 'Failed',
        final s => s,
      };

  factory VerificationParticipant.fromRow(Map<String, dynamic> r) => VerificationParticipant(
        userId: r['user_id'] as String,
        name: r['full_name'] as String? ?? 'Member',
        avatarUrl: r['avatar_url'] as String?,
        className: r['class_name'] as String?,
        memberId: r['member_id'] as String?,
        attendanceStatus: r['attendance_status'] as String?,
        verificationStatus: r['verification_status'] as String?,
        checkedInAt: r['checked_in_at'] == null ? null : DateTime.parse(r['checked_in_at'] as String).toLocal(),
      );
}

/// The signed-in member's own verification and their result.
class MyVerification {
  final VerificationSession session;
  final String? verificationStatus;
  final DateTime? checkedInAt;
  const MyVerification(this.session, this.verificationStatus, this.checkedInAt);
}

class VerificationSessionService {
  static final VerificationSessionService _instance = VerificationSessionService._();
  factory VerificationSessionService() => _instance;
  VerificationSessionService._();

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;

  // In-memory store used only when the app runs without the backend (tests).
  final List<VerificationSession> _offline = [];
  final Map<String, List<String>> _offlineMembers = {};

  static String _message(PostgrestException e, String fallback) {
    if (e.code == 'PGRST202' || e.code == '42883') {
      return 'Verification sessions need the latest database update (migration 00019).';
    }
    if (e.code == '42501' || e.code == '22023' || e.code == 'P0002') return e.message;
    debugPrint('[Kivora] verification sessions: ${e.code} ${e.message}');
    return fallback;
  }

  Future<List<VerificationSession>> overview(String branchId) async {
    if (!_live) return List.unmodifiable(_offline.reversed);
    try {
      final rows = await _db.rpc('verification_sessions_overview', params: {'p_branch_id': branchId}) as List;
      return [for (final r in rows) VerificationSession.fromRow((r as Map).cast<String, dynamic>())];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load verification sessions.'));
    }
  }

  Future<List<VerificationParticipant>> participants(String sessionId) async {
    if (!_live) {
      return [
        for (final id in _offlineMembers[sessionId] ?? const <String>[]) VerificationParticipant(userId: id, name: id),
      ];
    }
    try {
      final rows = await _db.rpc('verification_session_participants', params: {'p_session_id': sessionId}) as List;
      return [for (final r in rows) VerificationParticipant.fromRow((r as Map).cast<String, dynamic>())];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load the participants.'));
    }
  }

  /// Creates a session, or edits [sessionId]. [memberIds] null means every
  /// active member of the branch. Times are sent as UTC instants.
  Future<String> save({
    required String branchId,
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    List<String>? memberIds,
    String? notes,
    String? sessionId,
  }) async {
    final error = validate(title: title, startsAt: startsAt, endsAt: endsAt, memberIds: memberIds);
    if (error != null) throw StateError(error);
    if (!_live) {
      final id = sessionId ?? 'offline-${_offline.length + 1}';
      _offline.removeWhere((s) => s.id == id);
      _offline.add(VerificationSession(
        id: id,
        title: title.trim(),
        startsAt: startsAt,
        endsAt: endsAt,
        status: 'scheduled',
        notes: notes,
        includesAllMembers: memberIds == null,
        participants: memberIds?.length ?? 0,
      ));
      _offlineMembers[id] = memberIds ?? const [];
      return id;
    }
    try {
      final id = await _db.rpc('save_verification_session', params: {
        'p_branch_id': branchId,
        'p_title': title.trim(),
        'p_starts_at': startsAt.toUtc().toIso8601String(),
        'p_ends_at': endsAt.toUtc().toIso8601String(),
        'p_member_ids': memberIds,
        'p_notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
        'p_session_id': sessionId,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not save the verification.'));
    }
  }

  Future<void> cancel(String sessionId, {String? reason}) async {
    if (!_live) {
      final i = _offline.indexWhere((s) => s.id == sessionId);
      if (i >= 0) {
        final s = _offline[i];
        _offline[i] = VerificationSession(
            id: s.id,
            title: s.title,
            startsAt: s.startsAt,
            endsAt: s.endsAt,
            status: 'cancelled',
            cancelReason: reason);
      }
      return;
    }
    try {
      await _db.rpc('cancel_verification_session', params: {'p_session_id': sessionId, 'p_reason': reason});
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not cancel the verification.'));
    }
  }

  Future<List<MyVerification>> mine() async {
    if (!_live) return const [];
    try {
      final rows = await _db.rpc('my_verification_sessions') as List;
      return [
        for (final r in rows.cast<Map<String, dynamic>>())
          MyVerification(
            VerificationSession.fromRow(r),
            r['verification_status'] as String?,
            r['checked_in_at'] == null ? null : DateTime.parse(r['checked_in_at'] as String).toLocal(),
          ),
      ];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load your verifications.'));
    }
  }

  /// Same rules as the database, checked before sending.
  static String? validate({
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    List<String>? memberIds,
  }) {
    final t = title.trim();
    if (t.isEmpty || t.length > 120) return 'Give the verification a title (up to 120 characters).';
    if (!endsAt.isAfter(startsAt)) return 'The end time must be after the start time.';
    if (endsAt.difference(startsAt) > const Duration(days: 7)) return 'A verification can last at most 7 days.';
    if (memberIds != null && memberIds.isEmpty) return 'Choose at least one member.';
    return null;
  }

  @visibleForTesting
  void resetForTests() {
    _offline.clear();
    _offlineMembers.clear();
  }
}
