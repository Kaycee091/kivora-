import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_details.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

// Single source of truth for branch records that are not part of the core
// membership flow: attendance correction requests, announcements,
// notifications, schedules/classes, roles, identity documents, audit and
// verification logs, and attendance details.
//
// LIVE mode reads and writes Supabase only (RLS + server functions enforce
// access). Without a backend (tests only) data lives in memory and starts empty.

DateTime? _ts(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
Map<String, dynamic>? _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : null;

/// Turns database errors into messages that are safe to show.
String friendlyDataError(Object e, String fallback) {
  if (e is StateError) return e.message;
  if (e is PostgrestException) {
    switch (e.code) {
      case '42501':
      case 'P0002':
      case '22023':
      case '23505':
        return e.message;
      case 'PGRST202':
        return 'The database needs to be updated (migrations 00015 and 00016). Please contact the administrator.';
      case 'PGRST116':
        return 'That record could not be found.';
    }
  }
  return fallback;
}

// ----------------------------------------------------------------------------
// Models
// ----------------------------------------------------------------------------

class PersonRef {
  final String id;
  final String name;
  final String email;
  final String? avatarRef;
  const PersonRef({required this.id, required this.name, this.email = '', this.avatarRef});

  factory PersonRef.from(String id, Map<String, dynamic>? p) => PersonRef(
        id: id,
        name: (p?['full_name'] as String?)?.trim().isNotEmpty == true ? p!['full_name'] as String : 'Member',
        email: p?['email'] as String? ?? '',
        avatarRef: p?['avatar_url'] as String?,
      );

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }
}

class CorrectionRequestItem {
  final String id;
  final String attendanceRecordId;
  final String? branchId;
  final PersonRef member;
  final DateTime? originalCheckIn;
  final DateTime? originalCheckOut;
  final DateTime? proposedCheckIn;
  final DateTime? proposedCheckOut;
  final String reason;
  final String status;
  final String? decisionReason;
  final DateTime? reviewedAt;
  final DateTime createdAt;

  const CorrectionRequestItem({
    required this.id,
    required this.attendanceRecordId,
    this.branchId,
    required this.member,
    this.originalCheckIn,
    this.originalCheckOut,
    this.proposedCheckIn,
    this.proposedCheckOut,
    required this.reason,
    required this.status,
    this.decisionReason,
    this.reviewedAt,
    required this.createdAt,
  });

  factory CorrectionRequestItem.fromRow(Map<String, dynamic> r) {
    final rec = _map(r['attendance_records']);
    return CorrectionRequestItem(
      id: r['id'] as String,
      attendanceRecordId: r['attendance_record_id'] as String,
      branchId: rec?['branch_id'] as String?,
      member: PersonRef.from(r['user_id'] as String, _map(r['member'])),
      originalCheckIn: _ts(rec?['check_in_time']),
      originalCheckOut: _ts(rec?['check_out_time']),
      proposedCheckIn: _ts(r['proposed_check_in']),
      proposedCheckOut: _ts(r['proposed_check_out']),
      reason: r['reason'] as String? ?? '',
      status: r['status'] as String? ?? 'pending',
      decisionReason: r['decision_reason'] as String?,
      reviewedAt: _ts(r['reviewed_at']),
      createdAt: _ts(r['created_at']) ?? DateTime.now(),
    );
  }
}

const kAnnouncementCategoryKeys = {'general', 'event', 'urgent', 'academic', 'reminder', 'celebration'};

class AnnouncementItem {
  final String id;
  final String branchId;
  final String authorName;
  final String targetRole;
  final String title;
  final String content;
  final DateTime createdAt;

  /// general | event | urgent | academic | reminder | celebration
  final String category;

  /// Optional emoji chosen by the author.
  final String? icon;

  const AnnouncementItem({
    this.category = 'general',
    this.icon,
    required this.id,
    required this.branchId,
    required this.authorName,
    required this.targetRole,
    required this.title,
    required this.content,
    required this.createdAt,
  });

  factory AnnouncementItem.fromRow(Map<String, dynamic> r) => AnnouncementItem(
        id: r['id'] as String,
        branchId: r['branch_id'] as String,
        authorName: _map(r['author'])?['full_name'] as String? ?? 'Branch manager',
        targetRole: r['target_role'] as String? ?? 'all',
        title: r['title'] as String? ?? '',
        content: r['content'] as String? ?? '',
        createdAt: _ts(r['created_at']) ?? DateTime.now(),
        category: r['category'] as String? ?? 'general',
        icon: (r['icon'] as String?)?.isEmpty ?? true ? null : r['icon'] as String,
      );

  /// Announcements stay on the home screen for 24 hours, then live on in
  /// notifications and the announcements list.
  bool isRecent([DateTime? now]) => (now ?? DateTime.now()).difference(createdAt) < const Duration(hours: 24);
}

class NotificationItem {
  final String id;
  final String category; // attendance | request | system | announcement
  final String title;
  final String body;
  bool isRead;
  final Map<String, dynamic> payload;
  final DateTime createdAt;

  NotificationItem({
    required this.id,
    required this.category,
    required this.title,
    required this.body,
    required this.isRead,
    this.payload = const {},
    required this.createdAt,
  });

  factory NotificationItem.fromRow(Map<String, dynamic> r) => NotificationItem(
        id: r['id'] as String,
        category: r['category'] as String? ?? 'system',
        title: r['title'] as String? ?? '',
        body: r['body'] as String? ?? '',
        isRead: r['is_read'] as bool? ?? false,
        payload: _map(r['data_payload']) ?? const {},
        createdAt: _ts(r['created_at']) ?? DateTime.now(),
      );
}

class ClassItem {
  final String id;
  final String branchId;
  final String name;
  final String? room;
  final String? departmentId;
  final String? departmentName;
  final String? instructorId;
  final String? instructorName;

  const ClassItem({
    required this.id,
    required this.branchId,
    required this.name,
    this.room,
    this.departmentId,
    this.departmentName,
    this.instructorId,
    this.instructorName,
  });

  factory ClassItem.fromRow(Map<String, dynamic> r) => ClassItem(
        id: r['id'] as String,
        branchId: r['branch_id'] as String,
        name: r['name'] as String? ?? 'Class',
        room: r['room'] as String?,
        departmentId: r['department_id'] as String?,
        departmentName: _map(r['departments'])?['name'] as String?,
        instructorId: r['instructor_id'] as String?,
        instructorName: _map(r['instructor'])?['full_name'] as String?,
      );
}

/// One attendance record as shown in a report drill-down.
class ReportRecord {
  final String id;
  final String userId;
  final String name;
  final String? avatarUrl;
  final DateTime checkIn;
  final DateTime? checkOut;
  final String status; // present | late | needs_review | …
  final String verification; // passed | needs_review | failed | …
  final int? durationSeconds;

  const ReportRecord({
    required this.id,
    required this.userId,
    required this.name,
    this.avatarUrl,
    required this.checkIn,
    this.checkOut,
    required this.status,
    required this.verification,
    this.durationSeconds,
  });

  bool get needsReview => verification == 'needs_review' || status == 'needs_review';
  bool get failed => verification == 'failed';
}

class SessionItem {
  final String id;
  final String branchId;
  final String? classId;
  final String? className;
  final String? room;
  final String title;
  final DateTime startTime;
  final DateTime endTime;
  final int windowBefore;
  final int windowAfter;
  final String status; // scheduled | in_progress | completed | cancelled
  final bool isAutoDaily;

  const SessionItem({
    required this.id,
    required this.branchId,
    this.classId,
    this.className,
    this.room,
    required this.title,
    required this.startTime,
    required this.endTime,
    this.windowBefore = 15,
    this.windowAfter = 30,
    this.status = 'scheduled',
    this.isAutoDaily = false,
  });

  factory SessionItem.fromRow(Map<String, dynamic> r) {
    final cls = _map(r['classes']);
    return SessionItem(
      id: r['id'] as String,
      branchId: r['branch_id'] as String,
      classId: r['class_id'] as String?,
      className: cls?['name'] as String?,
      room: cls?['room'] as String?,
      title: r['title'] as String? ?? 'Session',
      startTime: _ts(r['start_time']) ?? DateTime.now(),
      endTime: _ts(r['end_time']) ?? DateTime.now(),
      windowBefore: (r['check_in_window_minutes_before'] as num?)?.toInt() ?? 15,
      windowAfter: (r['check_in_window_minutes_after'] as num?)?.toInt() ?? 30,
      status: r['status'] as String? ?? 'scheduled',
      isAutoDaily: r['is_auto_daily'] as bool? ?? false,
    );
  }
}

class AuditLogItem {
  final String id;
  final String actorName;
  final String action;
  final String targetEntity;
  final String? targetId;
  final Map<String, dynamic> changes;
  final DateTime createdAt;

  const AuditLogItem({
    required this.id,
    required this.actorName,
    required this.action,
    required this.targetEntity,
    this.targetId,
    this.changes = const {},
    required this.createdAt,
  });

  factory AuditLogItem.fromRow(Map<String, dynamic> r) => AuditLogItem(
        id: r['id'] as String,
        actorName: _map(r['actor'])?['full_name'] as String? ?? 'System',
        action: r['action'] as String? ?? '',
        targetEntity: r['target_entity'] as String? ?? '',
        targetId: r['target_id'] as String?,
        changes: _map(r['changes']) ?? const {},
        createdAt: _ts(r['created_at']) ?? DateTime.now(),
      );

  /// "membership_request.approved" -> "Membership request approved"
  String get title {
    final s = action.replaceAll(RegExp(r'[._]'), ' ').trim();
    return s.isEmpty ? 'Action' : s[0].toUpperCase() + s.substring(1);
  }

  /// admins | members | requests | other (for filtering)
  String get group {
    if (action.startsWith('membership') || action.startsWith('member')) return 'members';
    if (action.contains('request')) return 'requests';
    if (action.startsWith('branch') ||
        action.startsWith('invite') ||
        action.startsWith('role') ||
        action.startsWith('schedule') ||
        action.startsWith('announcement')) {
      return 'admins';
    }
    return 'other';
  }
}

class VerificationLogItem {
  final String id;
  final String? attendanceRecordId;
  final PersonRef member;
  final String factor; // biometric | gps | network
  final String result; // passed | failed | unavailable | needs_review
  final String? failureReason;
  final Map<String, dynamic> evidence;
  final DateTime createdAt;

  const VerificationLogItem({
    required this.id,
    this.attendanceRecordId,
    required this.member,
    required this.factor,
    required this.result,
    this.failureReason,
    this.evidence = const {},
    required this.createdAt,
  });

  factory VerificationLogItem.fromRow(Map<String, dynamic> r) => VerificationLogItem(
        id: r['id'] as String,
        attendanceRecordId: r['attendance_record_id'] as String?,
        member: PersonRef.from(r['user_id'] as String, _map(r['profiles'])),
        factor: r['verification_factor'] as String? ?? 'gps',
        result: r['result'] as String? ?? 'unavailable',
        failureReason: r['failure_reason'] as String?,
        evidence: _map(r['evidence_summary']) ?? const {},
        createdAt: _ts(r['created_at']) ?? DateTime.now(),
      );
}

class PermissionItem {
  final String id;
  final String category;
  final String description;
  const PermissionItem({required this.id, required this.category, required this.description});
}

class RoleItem {
  final String id;
  final String? branchId;
  final String name;
  final String? description;
  final bool isSystemRole;
  final Set<String> permissionIds;

  /// Display colour, #RRGGBB.
  final String? color;

  const RoleItem({
    required this.id,
    this.branchId,
    required this.name,
    this.description,
    this.isSystemRole = false,
    this.permissionIds = const {},
    this.color,
  });

  /// Templates (no branch) and system roles are read-only for managers.
  bool get isEditable => branchId != null && !isSystemRole;
}

class IdentityDocumentItem {
  final String id;
  final String userId;
  final String documentType;
  final String filePath;
  final String reviewStatus; // pending_review | reviewed | rejected | needs_resubmission
  final String? rejectionReason;
  final DateTime? reviewedAt;
  final DateTime createdAt;
  String? signedUrl;

  IdentityDocumentItem({
    required this.id,
    required this.userId,
    required this.documentType,
    required this.filePath,
    required this.reviewStatus,
    this.rejectionReason,
    this.reviewedAt,
    required this.createdAt,
    this.signedUrl,
  });

  String get typeLabel =>
      const {
        'national_id': 'National ID',
        'student_id': 'Student / Staff ID',
        'birth_certificate': 'Birth Certificate',
        'passport': 'Passport',
        'other': 'Other Document',
        'id_photo': 'Identity Photo',
      }[documentType] ??
      'Document';

  factory IdentityDocumentItem.fromRow(Map<String, dynamic> r) => IdentityDocumentItem(
        id: r['id'] as String,
        userId: r['user_id'] as String,
        documentType: r['document_type'] as String? ?? 'other',
        filePath: r['file_path'] as String? ?? '',
        reviewStatus: r['review_status'] as String? ?? 'pending_review',
        rejectionReason: r['rejection_reason'] as String?,
        reviewedAt: _ts(r['reviewed_at']),
        createdAt: _ts(r['created_at']) ?? DateTime.now(),
      );
}

class AttendanceEventItem {
  final String type;
  final DateTime at;
  final Map<String, dynamic> metadata;
  const AttendanceEventItem({required this.type, required this.at, this.metadata = const {}});
}

class AttendanceDetail {
  final String id;
  final String branchId;
  final String? branchName;
  final PersonRef member;
  final String sessionTitle;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final int? durationSeconds;
  final String status;
  final String verificationStatus;
  final String? notes;
  final List<VerificationLogItem> verifications;
  final List<AttendanceEventItem> events;

  /// The member's 6-digit ID, when the viewer is allowed to see it.
  final String? memberId;

  const AttendanceDetail({
    this.memberId,
    required this.id,
    required this.branchId,
    this.branchName,
    required this.member,
    required this.sessionTitle,
    this.checkIn,
    this.checkOut,
    this.durationSeconds,
    required this.status,
    required this.verificationStatus,
    this.notes,
    this.verifications = const [],
    this.events = const [],
  });
}

class BranchMemberItem {
  final String assignmentId;
  final PersonRef person;
  final String? phone;
  final String? identifierCode;
  final String role;
  final bool isActive;
  final DateTime joinedAt;

  const BranchMemberItem({
    required this.assignmentId,
    required this.person,
    this.phone,
    this.identifierCode,
    required this.role,
    required this.isActive,
    required this.joinedAt,
  });
}

class BranchStats {
  final int activeMembers;
  final int pendingMembership;
  final int pendingCorrections;
  final int present;
  final int late;
  final int needsReview;
  final int failedVerifications;
  final int records;
  final int uniqueAttendees;
  final int totalDurationSeconds;
  final int sessions;

  const BranchStats({
    this.activeMembers = 0,
    this.pendingMembership = 0,
    this.pendingCorrections = 0,
    this.present = 0,
    this.late = 0,
    this.needsReview = 0,
    this.failedVerifications = 0,
    this.records = 0,
    this.uniqueAttendees = 0,
    this.totalDurationSeconds = 0,
    this.sessions = 0,
  });

  /// Share of active members who attended at least once in the period.
  double? get participationRate => activeMembers == 0 ? null : (uniqueAttendees / activeMembers).clamp(0, 1).toDouble();
  double? get onTimeRate => records == 0 ? null : present / records;
}

// ----------------------------------------------------------------------------
// Service
// ----------------------------------------------------------------------------

class BranchDataService extends ChangeNotifier {
  static final BranchDataService _instance = BranchDataService._();
  factory BranchDataService() => _instance;
  BranchDataService._();

  bool get isLive => AuthService().isLiveMode;
  SupabaseClient get _db {
    if (!AuthService().checkSupabaseReady()) {
      throw StateError('The app is not connected to the Kivora database.');
    }
    return Supabase.instance.client;
  }

  String get _uid => isLive
      ? (Supabase.instance.client.auth.currentUser?.id ?? (throw StateError('Please sign in again.')))
      : (AuthService().currentUserId ?? KivoraService().currentUserId);

  PersonRef get _me => PersonRef(
        id: _uid,
        name: KivoraService().currentUserName.isNotEmpty ? KivoraService().currentUserName : 'You',
        email: KivoraService().currentUserEmail,
      );

  // In-memory stores used only without a Supabase backend (tests). Live mode
  // never reads or writes these, and the app ships them empty.
  final List<CorrectionRequestItem> _demoCorrections = [];
  final List<NotificationItem> _demoNotifications = [];
  final List<AnnouncementItem> _demoAnnouncements = [];
  final List<SessionItem> _demoSessions = [];
  final List<ClassItem> _demoClasses = [];
  final List<RoleItem> _demoRoles = [];
  bool _demoSeeded = false;

  /// Demo fixtures are not tied to a user or branch id: [_demoSelf] stands for
  /// whoever is signed in to the demo and [_demoAnyBranch] for their branch.
  static const _demoSelf = '__demo_self__';
  static const _demoAnyBranch = '__demo_branch__';
  bool _isMe(PersonRef p) => p.id == _demoSelf || p.id == _uid;
  bool _inBranch(String? id, String branchId) => id == _demoAnyBranch || id == branchId;

  /// Clears demo-mode data (used when the demo is reset).
  void resetDemoData() {
    _demoCorrections.clear();
    _demoNotifications.clear();
    _demoAnnouncements.clear();
    _demoSessions.clear();
    _demoClasses.clear();
    _demoRoles.clear();
    _demoSeeded = false;
  }

  /// Set only by tests (test/support/offline_fixtures.dart): fills the in-memory
  /// stores with sample requests. The app ships no sample data.
  @visibleForTesting
  static void Function(BranchDataService service)? offlineFixtures;

  /// Fixture ids that stand for the signed-in user and their branch.
  @visibleForTesting
  static const offlineSelfId = _demoSelf;
  @visibleForTesting
  static const offlineAnyBranchId = _demoAnyBranch;

  /// Adds test fixture data to the in-memory stores.
  @visibleForTesting
  void loadOfflineFixtures({
    List<CorrectionRequestItem> corrections = const [],
    List<NotificationItem> notifications = const [],
  }) {
    _demoCorrections.addAll(corrections);
    _demoNotifications.addAll(notifications);
  }

  void _seedDemo() {
    if (_demoSeeded || isLive) return;
    _demoSeeded = true;
    offlineFixtures?.call(this);
  }

  Future<T> _guard<T>(Future<T> Function() op, String fallback) async {
    try {
      return await op();
    } catch (e) {
      debugPrint('[BranchData] $fallback: $e');
      throw StateError(friendlyDataError(e, fallback));
    }
  }

  Future<void> _audit(String? branchId, String action, String entity, String? targetId,
      [Map<String, dynamic> changes = const {}]) async {
    if (!isLive) return;
    try {
      await _db.from('audit_logs').insert({
        'actor_id': _uid,
        'branch_id': branchId,
        'action': action,
        'target_entity': entity,
        'target_id': targetId,
        'changes': changes,
      });
    } catch (e) {
      debugPrint('[BranchData] audit write skipped: $e');
    }
  }

  // ---------------- Attendance corrections ----------------

  static const _correctionSelect = 'id, attendance_record_id, user_id, proposed_check_in, proposed_check_out, reason, '
      'status, decision_reason, reviewed_at, created_at, '
      'member:profiles!correction_requests_user_id_fkey(full_name, email, avatar_url), '
      'attendance_records!inner(branch_id, check_in_time, check_out_time)';

  Future<List<CorrectionRequestItem>> fetchMyCorrections() => _guard(() async {
        if (!isLive) {
          _seedDemo();
          return _demoCorrections.where((c) => _isMe(c.member)).toList();
        }
        final rows = await _db
            .from('correction_requests')
            .select(_correctionSelect)
            .eq('user_id', _uid)
            .order('created_at', ascending: false);
        return rows.map(CorrectionRequestItem.fromRow).toList();
      }, 'Could not load your correction requests.');

  Future<List<CorrectionRequestItem>> fetchBranchCorrections(String branchId) => _guard(() async {
        if (!isLive) {
          _seedDemo();
          return _demoCorrections.where((c) => _inBranch(c.branchId, branchId)).toList();
        }
        final rows = await _db
            .from('correction_requests')
            .select(_correctionSelect)
            .eq('attendance_records.branch_id', branchId)
            .order('created_at', ascending: false);
        return rows.map(CorrectionRequestItem.fromRow).toList();
      }, 'Could not load correction requests.');

  Future<void> submitCorrection({
    required String attendanceRecordId,
    DateTime? proposedCheckIn,
    DateTime? proposedCheckOut,
    required String reason,
  }) =>
      _guard(() async {
        if (proposedCheckIn == null && proposedCheckOut == null) {
          throw StateError('Enter the corrected check-in or check-out time.');
        }
        if (proposedCheckIn != null && proposedCheckOut != null && !proposedCheckOut.isAfter(proposedCheckIn)) {
          throw StateError('Check-out must be after check-in.');
        }
        if (reason.trim().isEmpty) throw StateError('Please explain the correction.');
        if (!isLive) {
          final rec = KivoraService().attendanceRecords.where((r) => r.id == attendanceRecordId).firstOrNull;
          _demoCorrections.insert(
              0,
              CorrectionRequestItem(
                id: 'corr-${DateTime.now().microsecondsSinceEpoch}',
                attendanceRecordId: attendanceRecordId,
                branchId: rec?.branchId ?? KivoraService().currentBranchId,
                member: _me,
                originalCheckIn: rec?.signInTime,
                originalCheckOut: rec?.signOutTime,
                proposedCheckIn: proposedCheckIn,
                proposedCheckOut: proposedCheckOut,
                reason: reason.trim(),
                status: 'pending',
                createdAt: DateTime.now(),
              ));
          notifyListeners();
          return;
        }
        await _db.from('correction_requests').insert({
          'attendance_record_id': attendanceRecordId,
          'user_id': _uid,
          'proposed_check_in': proposedCheckIn?.toUtc().toIso8601String(),
          'proposed_check_out': proposedCheckOut?.toUtc().toIso8601String(),
          'reason': reason.trim(),
        });
        notifyListeners();
      }, 'Could not submit the correction request.');

  Future<void> reviewCorrection(String id, String decision, {String? reason}) => _guard(() async {
        if (!isLive) {
          final i = _demoCorrections.indexWhere((c) => c.id == id);
          if (i < 0) throw StateError('That request no longer exists.');
          final c = _demoCorrections[i];
          if (c.status != 'pending') throw StateError('This request has already been decided.');
          _demoCorrections[i] = CorrectionRequestItem(
              id: c.id,
              attendanceRecordId: c.attendanceRecordId,
              branchId: c.branchId,
              member: c.member,
              originalCheckIn: c.originalCheckIn,
              originalCheckOut: c.originalCheckOut,
              proposedCheckIn: c.proposedCheckIn,
              proposedCheckOut: c.proposedCheckOut,
              reason: c.reason,
              status: decision,
              decisionReason: reason,
              reviewedAt: DateTime.now(),
              createdAt: c.createdAt);
          notifyListeners();
          return;
        }
        await _db
            .rpc('review_correction_request', params: {'p_request_id': id, 'p_decision': decision, 'p_reason': reason});
        notifyListeners();
      }, 'Could not save the decision.');

  // ---------------- Announcements ----------------

  Future<List<AnnouncementItem>> fetchAnnouncements(String branchId, {int limit = 100}) => _guard(() async {
        if (!isLive) return _demoAnnouncements.where((a) => a.branchId == branchId).toList();
        const base = 'id, branch_id, author_id, target_role, title, content, created_at, author:profiles(full_name)';
        try {
          final rows = await _db
              .from('announcements')
              .select('$base, category, icon')
              .eq('branch_id', branchId)
              .order('created_at', ascending: false)
              .limit(limit);
          return rows.map(AnnouncementItem.fromRow).toList();
        } on PostgrestException catch (e) {
          // Database without migration 00017 (no category/icon yet): read the old columns.
          if (e.code != '42703') rethrow;
          final rows = await _db
              .from('announcements')
              .select(base)
              .eq('branch_id', branchId)
              .order('created_at', ascending: false)
              .limit(limit);
          return rows.map(AnnouncementItem.fromRow).toList();
        }
      }, 'Could not load announcements.');

  Future<void> postAnnouncement({
    required String branchId,
    required String title,
    required String content,
    String targetRole = 'all',
    String category = 'general',
    String? icon,
  }) =>
      _guard(() async {
        if (title.trim().isEmpty || content.trim().isEmpty) {
          throw StateError('Please enter a title and a message.');
        }
        if (!const {'all', 'member', 'manager'}.contains(targetRole)) throw StateError('Choose who should see it.');
        if (!kAnnouncementCategoryKeys.contains(category)) throw StateError('Choose a category.');
        final cleanIcon = (icon == null || icon.trim().isEmpty) ? null : icon.trim();
        if (cleanIcon != null && cleanIcon.length > 16) throw StateError('Choose a single icon.');
        if (!isLive) {
          _demoAnnouncements.insert(
              0,
              AnnouncementItem(
                id: 'ann-${DateTime.now().microsecondsSinceEpoch}',
                branchId: branchId,
                authorName: _me.name,
                targetRole: targetRole,
                title: title.trim(),
                content: content.trim(),
                createdAt: DateTime.now(),
                category: category,
                icon: cleanIcon,
              ));
          // Mirror the live notifications trigger so the demo member sees it too.
          _demoNotifications.insert(
              0,
              NotificationItem(
                id: 'demo-notif-${DateTime.now().microsecondsSinceEpoch}',
                category: 'announcement',
                title: title.trim(),
                body: content.trim(),
                isRead: false,
                createdAt: DateTime.now(),
              ));
          notifyListeners();
          return;
        }
        final row = await _db
            .from('announcements')
            .insert({
              'branch_id': branchId,
              'author_id': _uid,
              'target_role': targetRole,
              'title': title.trim(),
              'content': content.trim(),
              'category': category,
              if (cleanIcon != null) 'icon': cleanIcon,
            })
            .select('id')
            .single();
        await _audit(
            branchId, 'announcement.published', 'announcements', row['id'] as String?, {'title': title.trim()});
        notifyListeners();
      }, 'Could not publish the announcement.');

  Future<void> deleteAnnouncement(String branchId, String id) => _guard(() async {
        if (!isLive) {
          _demoAnnouncements.removeWhere((a) => a.id == id);
        } else {
          await _db.from('announcements').delete().eq('id', id);
          await _audit(branchId, 'announcement.deleted', 'announcements', id);
        }
        notifyListeners();
      }, 'Could not delete the announcement.');

  // ---------------- Notifications ----------------

  Future<List<NotificationItem>> fetchNotifications({int limit = 100}) => _guard(() async {
        if (!isLive) {
          _seedDemo();
          return List<NotificationItem>.of(_demoNotifications);
        }
        final rows = await _db
            .from('notifications')
            .select('id, category, title, body, is_read, data_payload, created_at')
            .eq('user_id', _uid)
            .order('created_at', ascending: false)
            .limit(limit);
        return rows.map(NotificationItem.fromRow).toList();
      }, 'Could not load notifications.');

  /// Bumped whenever my notifications change (read, deleted, or a realtime
  /// update), so the unread badge and the list refresh without reloading
  /// every other branch screen.
  final ValueNotifier<int> notificationsRevision = ValueNotifier(0);
  void notifyNotificationsChanged() => notificationsRevision.value++;

  /// Exact number of my unread notifications. Throws when it cannot be read,
  /// so callers keep the last known value instead of showing 0.
  Future<int> unreadNotificationCount() async {
    if (!isLive) {
      _seedDemo();
      return _demoNotifications.where((n) => !n.isRead).map((n) => n.id).toSet().length;
    }
    if (!AuthService().checkSupabaseReady()) return 0;
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return 0;
    return await _db.from('notifications').count(CountOption.exact).eq('user_id', uid).eq('is_read', false);
  }

  /// Marks every unread notification of mine as read (not just the ones loaded).
  Future<void> markAllNotificationsRead() => _guard(() async {
        if (!isLive) {
          for (final n in _demoNotifications) {
            n.isRead = true;
          }
        } else {
          await _db.from('notifications').update({'is_read': true}).eq('user_id', _uid).eq('is_read', false);
        }
        notifyNotificationsChanged();
        notifyListeners();
      }, 'Could not update notifications.');

  Future<void> markNotificationsRead(List<String> ids) => _guard(() async {
        if (ids.isEmpty) return;
        if (!isLive) {
          for (final n in _demoNotifications) {
            if (ids.contains(n.id)) n.isRead = true;
          }
          notifyNotificationsChanged();
          notifyListeners();
          return;
        }
        await _db.from('notifications').update({'is_read': true}).inFilter('id', ids);
        notifyNotificationsChanged();
        notifyListeners();
      }, 'Could not update notifications.');

  Future<void> deleteNotification(String id) => _guard(() async {
        if (!isLive) {
          _demoNotifications.removeWhere((n) => n.id == id);
          notifyNotificationsChanged();
          notifyListeners();
          return;
        }
        await _db.from('notifications').delete().eq('id', id);
        notifyNotificationsChanged();
        notifyListeners();
      }, 'Could not delete the notification.');

  // ---------------- Classes & schedules ----------------

  Future<List<ClassItem>> fetchClasses(String branchId) => _guard(() async {
        if (!isLive) return _demoClasses.where((c) => c.branchId == branchId).toList();
        final rows = await _db
            .from('classes')
            .select(
                'id, branch_id, name, room, department_id, instructor_id, departments(name), instructor:profiles(full_name)')
            .eq('branch_id', branchId)
            .order('name');
        return rows.map(ClassItem.fromRow).toList();
      }, 'Could not load classes.');

  Future<ClassItem?> fetchClass(String id) => _guard(() async {
        if (!isLive) return _demoClasses.where((c) => c.id == id).firstOrNull;
        final row = await _db
            .from('classes')
            .select(
                'id, branch_id, name, room, department_id, instructor_id, departments(name), instructor:profiles(full_name)')
            .eq('id', id)
            .maybeSingle();
        return row == null ? null : ClassItem.fromRow(row);
      }, 'Could not load the class.');

  Future<ClassItem> saveClass({required String branchId, String? id, required String name, String? room}) =>
      _guard(() async {
        if (name.trim().isEmpty) throw StateError('Please enter a class name.');
        if (!isLive) {
          final item = ClassItem(
              id: id ?? 'cls-${DateTime.now().microsecondsSinceEpoch}',
              branchId: branchId,
              name: name.trim(),
              room: room?.trim());
          _demoClasses.removeWhere((c) => c.id == item.id);
          _demoClasses.add(item);
          notifyListeners();
          return item;
        }
        final data = {
          'branch_id': branchId,
          'name': name.trim(),
          'room': room?.trim().isEmpty == true ? null : room?.trim()
        };
        final row = id == null
            ? await _db
                .from('classes')
                .insert(data)
                .select('id, branch_id, name, room, department_id, instructor_id')
                .single()
            : await _db
                .from('classes')
                .update(data)
                .eq('id', id)
                .select('id, branch_id, name, room, department_id, instructor_id')
                .single();
        await _audit(branchId, id == null ? 'schedule.class_created' : 'schedule.class_updated', 'classes',
            row['id'] as String?, {'name': name.trim()});
        notifyListeners();
        return ClassItem.fromRow(row);
      }, 'Could not save the class.');

  static const _sessionSelect = 'id, branch_id, class_id, title, start_time, end_time, check_in_window_minutes_before, '
      'check_in_window_minutes_after, status, is_auto_daily, classes(name, room)';

  Future<List<SessionItem>> fetchSessions(String branchId, {DateTime? from, DateTime? to, String? classId}) =>
      _guard(() async {
        if (!isLive) {
          return _demoSessions
              .where((s) =>
                  s.branchId == branchId &&
                  (from == null || !s.startTime.isBefore(from)) &&
                  (to == null || s.startTime.isBefore(to)) &&
                  (classId == null || s.classId == classId))
              .toList()
            ..sort((a, b) => a.startTime.compareTo(b.startTime));
        }
        var q = _db.from('schedule_sessions').select(_sessionSelect).eq('branch_id', branchId);
        if (from != null) q = q.gte('start_time', from.toUtc().toIso8601String());
        if (to != null) q = q.lt('start_time', to.toUtc().toIso8601String());
        if (classId != null) q = q.eq('class_id', classId);
        final rows = await q.order('start_time').limit(500);
        return rows.map(SessionItem.fromRow).toList();
      }, 'Could not load the schedule.');

  Future<void> saveSession({
    required String branchId,
    String? id,
    required String title,
    required DateTime start,
    required DateTime end,
    String? classId,
    int windowBefore = 15,
    int windowAfter = 15,
  }) =>
      _guard(() async {
        if (title.trim().isEmpty) throw StateError('Please enter a session title.');
        if (!end.isAfter(start)) throw StateError('The session must end after it starts.');
        if (!isLive) {
          final item = SessionItem(
              id: id ?? 'ses-${DateTime.now().microsecondsSinceEpoch}',
              branchId: branchId,
              classId: classId,
              className: _demoClasses.where((c) => c.id == classId).firstOrNull?.name,
              title: title.trim(),
              startTime: start,
              endTime: end,
              windowBefore: windowBefore,
              windowAfter: windowAfter);
          _demoSessions.removeWhere((s) => s.id == item.id);
          _demoSessions.add(item);
          notifyListeners();
          return;
        }
        final data = {
          'branch_id': branchId,
          'title': title.trim(),
          'start_time': start.toUtc().toIso8601String(),
          'end_time': end.toUtc().toIso8601String(),
          'class_id': classId,
          'check_in_window_minutes_before': windowBefore,
          'check_in_window_minutes_after': windowAfter,
        };
        final row = id == null
            ? await _db.from('schedule_sessions').insert(data).select('id').single()
            : await _db.from('schedule_sessions').update(data).eq('id', id).select('id').single();
        await _audit(branchId, id == null ? 'schedule.session_created' : 'schedule.session_updated',
            'schedule_sessions', row['id'] as String?, {'title': title.trim(), 'start': data['start_time']});
        notifyListeners();
      }, 'Could not save the session.');

  /// Sessions are cancelled, not deleted, so attendance history stays explainable.
  Future<void> cancelSession(String branchId, String id) => _guard(() async {
        if (!isLive) {
          final i = _demoSessions.indexWhere((s) => s.id == id);
          if (i != -1) {
            final s = _demoSessions[i];
            _demoSessions[i] = SessionItem(
                id: s.id,
                branchId: s.branchId,
                classId: s.classId,
                className: s.className,
                title: s.title,
                startTime: s.startTime,
                endTime: s.endTime,
                status: 'cancelled');
          }
        } else {
          await _db.from('schedule_sessions').update({'status': 'cancelled'}).eq('id', id);
          await _audit(branchId, 'schedule.session_cancelled', 'schedule_sessions', id);
        }
        notifyListeners();
      }, 'Could not cancel the session.');

  // ---------------- Attendance details ----------------

  /// People who have attended sessions of [classId], with attendance counts.
  /// There is no enrolment table, so the class roster is derived from
  /// attendance. RLS limits a member to their own records.
  Future<List<MapEntry<PersonRef, int>>> fetchClassAttendees(String classId) => _guard(() async {
        if (!isLive) return const <MapEntry<PersonRef, int>>[];
        final rows = await _db
            .from('attendance_records')
            .select(
                'user_id, member:profiles!attendance_records_user_id_fkey(full_name, email, avatar_url), schedule_sessions!inner(class_id)')
            .eq('schedule_sessions.class_id', classId)
            .limit(1000);
        final counts = <String, int>{};
        final people = <String, PersonRef>{};
        for (final r in rows) {
          final id = r['user_id'] as String;
          counts[id] = (counts[id] ?? 0) + 1;
          people[id] ??= PersonRef.from(id, _map(r['member']));
        }
        final list = people.entries.map((e) => MapEntry(e.value, counts[e.key]!)).toList()
          ..sort((a, b) => a.key.name.toLowerCase().compareTo(b.key.name.toLowerCase()));
        return list;
      }, 'Could not load class attendance.');

  Future<AttendanceDetail?> fetchAttendanceDetail(String recordId) => _guard(() async {
        if (!isLive) {
          final r = KivoraService().attendanceRecords.where((r) => r.id == recordId).firstOrNull;
          if (r == null) return null;
          return AttendanceDetail(
            id: r.id,
            branchId: r.branchId,
            branchName: KivoraService().getBranchById(r.branchId)?.name,
            member: PersonRef(id: r.memberId, name: r.memberName, email: r.memberEmail),
            sessionTitle: r.verificationMethod,
            checkIn: r.signInTime,
            checkOut: r.signOutTime,
            status: r.status,
            verificationStatus: r.verificationStatus,
          );
        }
        final row = await _db
            .from('attendance_records')
            .select('id, branch_id, user_id, check_in_time, check_out_time, duration_seconds, status, '
                'overall_verification_status, notes, profiles(full_name, email, avatar_url), '
                'schedule_sessions(title), branches(name)')
            .eq('id', recordId)
            .maybeSingle();
        if (row == null) return null;
        final logs = await _db
            .from('verification_logs')
            .select(
                'id, attendance_record_id, user_id, verification_factor, result, failure_reason, evidence_summary, created_at')
            .eq('attendance_record_id', recordId)
            .order('created_at');
        final events = await _db
            .from('attendance_events')
            .select('event_type, event_timestamp, client_metadata')
            .eq('attendance_record_id', recordId)
            .order('event_timestamp');
        final person = PersonRef.from(row['user_id'] as String, _map(row['profiles']));
        String? memberId;
        try {
          // RLS returns the row only to the member or people allowed to view IDs.
          final mid = await _db.from('member_ids').select('member_id').eq('user_id', person.id).maybeSingle();
          memberId = mid?['member_id'] as String?;
        } catch (_) {/* not visible, or migration 00017 not applied */}
        return AttendanceDetail(
          memberId: memberId,
          id: row['id'] as String,
          branchId: row['branch_id'] as String,
          branchName: _map(row['branches'])?['name'] as String?,
          member: person,
          sessionTitle: _map(row['schedule_sessions'])?['title'] as String? ?? 'Attendance',
          checkIn: _ts(row['check_in_time']),
          checkOut: _ts(row['check_out_time']),
          durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
          status: row['status'] as String? ?? 'present',
          verificationStatus: row['overall_verification_status'] as String? ?? 'passed',
          notes: row['notes'] as String?,
          verifications: logs.map((l) {
            final item = VerificationLogItem.fromRow(l);
            return VerificationLogItem(
                id: item.id,
                attendanceRecordId: item.attendanceRecordId,
                member: person,
                factor: item.factor,
                result: item.result,
                failureReason: item.failureReason,
                evidence: item.evidence,
                createdAt: item.createdAt);
          }).toList(),
          events: events
              .map((e) => AttendanceEventItem(
                  type: e['event_type'] as String? ?? '',
                  at: _ts(e['event_timestamp']) ?? DateTime.now(),
                  metadata: _map(e['client_metadata']) ?? const {}))
              .toList(),
        );
      }, 'Could not load the attendance record.');

  // ---------------- Logs ----------------

  Future<List<VerificationLogItem>> fetchVerificationLogs(String branchId, {int limit = 300}) => _guard(() async {
        if (!isLive) return const <VerificationLogItem>[];
        final rows = await _db
            .from('verification_logs')
            .select('id, attendance_record_id, user_id, verification_factor, result, failure_reason, evidence_summary, '
                'created_at, profiles(full_name, email, avatar_url), attendance_records!inner(branch_id)')
            .eq('attendance_records.branch_id', branchId)
            .order('created_at', ascending: false)
            .limit(limit);
        return rows.map(VerificationLogItem.fromRow).toList();
      }, 'Could not load verification logs.');

  Future<List<AuditLogItem>> fetchAuditLogs(String branchId, {int limit = 300}) => _guard(() async {
        if (!isLive) return const <AuditLogItem>[];
        final rows = await _db
            .from('audit_logs')
            .select('id, actor_id, action, target_entity, target_id, changes, created_at, actor:profiles(full_name)')
            .eq('branch_id', branchId)
            .order('created_at', ascending: false)
            .limit(limit);
        return rows.map(AuditLogItem.fromRow).toList();
      }, 'Could not load the audit history.');

  // ---------------- Roles & permissions ----------------

  Future<List<PermissionItem>> fetchPermissions() => _guard(() async {
        if (!isLive) return _defaultPermissions;
        final rows = await _db.from('permissions').select('id, category, description').order('category').order('id');
        final list = rows
            .map((r) => PermissionItem(
                id: r['id'] as String,
                category: r['category'] as String? ?? '',
                description: r['description'] as String? ?? ''))
            .toList();
        return list.isEmpty ? _defaultPermissions : list;
      }, 'Could not load permissions.');

  Future<List<RoleItem>> fetchRoles(String branchId) => _guard(() async {
        if (!isLive) return _demoRoles.where((r) => r.branchId == branchId).toList();
        final rows = await _db
            .from('role_definitions')
            .select('id, branch_id, name, description, is_system_role, color, role_permissions(permission_id)')
            .or('branch_id.is.null,branch_id.eq.$branchId')
            .order('is_system_role', ascending: false)
            .order('name');
        return rows
            .map((r) => RoleItem(
                  id: r['id'] as String,
                  branchId: r['branch_id'] as String?,
                  name: r['name'] as String? ?? 'Role',
                  description: r['description'] as String?,
                  isSystemRole: r['is_system_role'] as bool? ?? false,
                  color: r['color'] as String?,
                  permissionIds: ((r['role_permissions'] as List?) ?? const [])
                      .map((p) => (p as Map)['permission_id'] as String)
                      .toSet(),
                ))
            .toList();
      }, 'Could not load roles.');

  /// Creates or updates a branch role. Branch roles describe what a role is
  /// allowed to do; they cannot grant manager or admin database access.
  Future<void> saveRole({
    required String branchId,
    String? id,
    required String name,
    String? description,
    String? color,
    required Set<String> permissionIds,
  }) =>
      _guard(() async {
        if (name.trim().isEmpty) throw StateError('Please enter a role name.');
        if (!isLive) {
          final item = RoleItem(
              id: id ?? 'role-${DateTime.now().microsecondsSinceEpoch}',
              branchId: branchId,
              name: name.trim(),
              description: description?.trim(),
              color: color,
              permissionIds: Set.of(permissionIds));
          _demoRoles.removeWhere((r) => r.id == item.id);
          _demoRoles.add(item);
          notifyListeners();
          return;
        }
        final allPermissions = Set<String>.of(permissionIds);
        String roleId;
        if (id == null) {
          final row = await _db
              .from('role_definitions')
              .insert({
                'branch_id': branchId,
                'name': name.trim(),
                'description': description?.trim(),
                'color': color,
                'is_system_role': false,
              })
              .select('id')
              .single();
          roleId = row['id'] as String;
        } else {
          await _db
              .from('role_definitions')
              .update({'name': name.trim(), 'description': description?.trim(), 'color': color}).eq('id', id);
          roleId = id;
          final existing = {
            for (final r in await _db.from('role_permissions').select('permission_id').eq('role_id', roleId))
              r['permission_id'] as String
          };
          final removed = existing.difference(permissionIds);
          if (removed.isNotEmpty) {
            await _db.from('role_permissions').delete().eq('role_id', roleId).inFilter('permission_id', removed.toList());
          }
          permissionIds = permissionIds.difference(existing);
        }
        if (permissionIds.isNotEmpty) {
          await _db
              .from('role_permissions')
              .insert(permissionIds.map((p) => {'role_id': roleId, 'permission_id': p}).toList());
        }
        await _audit(branchId, id == null ? 'role.created' : 'role.updated', 'role_definitions', roleId,
            {'name': name.trim(), 'permissions': allPermissions.toList()});
        notifyListeners();
      }, 'Could not save the role.');

  Future<void> deleteRole(String branchId, String id) => _guard(() async {
        if (!isLive) {
          _demoRoles.removeWhere((r) => r.id == id);
        } else {
          await _db.from('role_definitions').delete().eq('id', id);
          await _audit(branchId, 'role.deleted', 'role_definitions', id);
        }
        notifyListeners();
      }, 'Could not delete the role.');

  static const _defaultPermissions = <PermissionItem>[
    PermissionItem(id: 'attendance.check_in', category: 'Attendance', description: 'Perform check-in verification'),
    PermissionItem(
        id: 'attendance.view_own', category: 'Attendance', description: 'View personal attendance history and totals'),
    PermissionItem(
        id: 'attendance.view_branch_logs',
        category: 'Attendance',
        description: 'View branch attendance logs and records'),
    PermissionItem(
        id: 'members.view_roster', category: 'Members', description: 'View member roster and profiles for branch'),
    PermissionItem(
        id: 'members.view_ids',
        category: 'Members',
        description: "View other members' member IDs and search by member ID"),
    PermissionItem(id: 'members.remove', category: 'Members', description: 'Remove members from the branch'),
    PermissionItem(
        id: 'reports.view_branch', category: 'Reports', description: 'View aggregated branch attendance reports'),
    PermissionItem(id: 'announcements.create', category: 'Communications', description: 'Create branch announcements'),
    PermissionItem(
        id: 'chat.send_when_locked',
        category: 'Communications',
        description: 'Send messages in branch chat while it is locked'),
    PermissionItem(
        id: 'chat.moderate',
        category: 'Communications',
        description: 'Pin messages, tag members and delete any chat message'),
    PermissionItem(
        id: 'schedules.create_session', category: 'Schedules', description: 'Create sessions and edit the timetable'),
    PermissionItem(
        id: 'roles.manage_permissions', category: 'Roles', description: 'Configure custom roles and delegated rights'),
  ];

  // ---------------- Members & documents ----------------

  Future<List<BranchMemberItem>> fetchBranchRoster(String branchId, {bool includeInactive = true}) => _guard(() async {
        if (!isLive) {
          return KivoraService()
              .members
              .where((m) => m.branchId == branchId)
              .map((m) => BranchMemberItem(
                    assignmentId: m.memberId,
                    person: PersonRef(id: m.memberId, name: m.name, email: m.email),
                    phone: m.phone,
                    role: m.role.toLowerCase(),
                    isActive: m.status == 'Active',
                    joinedAt: m.joinedAt,
                  ))
              .toList();
        }
        var q = _db
            .from('user_branch_assignments')
            .select('id, user_id, role, is_active, created_at, profiles(full_name, email, avatar_url)')
            .eq('branch_id', branchId);
        if (!includeInactive) q = q.eq('is_active', true);
        final rows = await q.order('created_at', ascending: false);
        final private = await PrivateDetails.ofBranch(_db, branchId, [for (final r in rows) r['user_id'] as String]);
        return rows.map((r) {
          final p = _map(r['profiles']);
          final extra = private[r['user_id'] as String];
          return BranchMemberItem(
            assignmentId: r['id'] as String,
            person: PersonRef.from(r['user_id'] as String, p),
            phone: extra?.phone,
            identifierCode: extra?.identifierCode,
            role: r['role'] as String? ?? 'member',
            isActive: r['is_active'] as bool? ?? false,
            joinedAt: _ts(r['created_at']) ?? DateTime.now(),
          );
        }).toList();
      }, 'Could not load members.');

  /// The member's most recent membership submission to [branchId]: the form
  /// answers and a signed URL for the photo (private bucket), or null.
  Future<({Map<String, dynamic> fields, String? photoUrl, String status, DateTime submittedAt})?> fetchMemberSubmission(
          String branchId, String userId) =>
      _guard(() async {
        if (!isLive) {
          final m = KivoraService().getMemberById(userId);
          if (m == null) return null;
          return (
            fields: Map<String, dynamic>.from(m.submittedFields),
            photoUrl: null,
            status: 'approved',
            submittedAt: m.joinedAt,
          );
        }
        final row = await _db
            .from('branch_membership_requests')
            .select('submitted_data, photo_url, status, created_at')
            .eq('branch_id', branchId)
            .eq('user_id', userId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (row == null) return null;
        final photo = row['photo_url'] as String?;
        return (
          fields: _map(row['submitted_data']) ?? const <String, dynamic>{},
          photoUrl: photo == null || photo.isEmpty ? null : await KivoraService().resolvePhotoUrl(photo),
          status: row['status'] as String? ?? 'pending',
          submittedAt: _ts(row['created_at']) ?? DateTime.now(),
        );
      }, 'Could not load the membership details.');

  /// Activates or deactivates a member's assignment (managers only; never their own).
  Future<void> setMemberActive({required String branchId, required String assignmentId, required bool active}) =>
      _guard(() async {
        if (!isLive) {
          final m = KivoraService().getMemberById(assignmentId);
          if (m != null) m.status = active ? 'Active' : 'Inactive';
          notifyListeners();
          return;
        }
        final rows = await _db
            .from('user_branch_assignments')
            .update({
              'is_active': active,
              'effective_to': active ? null : DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', assignmentId)
            .select('id');
        if (rows.isEmpty) throw StateError('Only a manager of this branch can change member status.');
        await _audit(
            branchId, active ? 'member.reactivated' : 'member.deactivated', 'user_branch_assignments', assignmentId);
        notifyListeners();
      }, 'Could not update the member.');

  Future<List<IdentityDocumentItem>> fetchIdentityDocuments(String userId) => _guard(() async {
        if (!isLive) return const <IdentityDocumentItem>[];
        final rows = await _db
            .from('identity_documents')
            .select('id, user_id, document_type, file_path, review_status, rejection_reason, reviewed_at, created_at')
            .eq('user_id', userId)
            .order('created_at', ascending: false);
        final docs = rows.map(IdentityDocumentItem.fromRow).toList();
        for (final d in docs) {
          d.signedUrl = await KivoraService().resolvePhotoUrl(d.filePath);
        }
        return docs;
      }, 'Could not load documents.');

  Future<void> reviewIdentityDocument({
    required String branchId,
    required String documentId,
    required String status, // reviewed | rejected | needs_resubmission
    String? reason,
  }) =>
      _guard(() async {
        final rows = await _db
            .from('identity_documents')
            .update({
              'review_status': status,
              'rejection_reason': status == 'reviewed' ? null : reason?.trim(),
              'reviewed_by': _uid,
              'reviewed_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', documentId)
            .select('id');
        if (rows.isEmpty) throw StateError('Only a manager of this member\'s branch can review documents.');
        await _audit(branchId, 'member.document_$status', 'identity_documents', documentId, {'reason': reason});
        notifyListeners();
      }, 'Could not save the review.');

  // ---------------- Reports ----------------

  // Screens shown together (dashboard counters and shortcuts) ask for the same
  // stats at the same moment; they share one request. Any data change clears it.
  final Map<String, (DateTime, Future<BranchStats>)> _statsShared = {};

  @override
  void notifyListeners() {
    _statsShared.clear();
    super.notifyListeners();
  }

  /// What changed most recently in the branch (live updates); screens may
  /// use it to skip reloads that do not concern them.
  Set<String> lastChangedTopics = const {};

  /// Called by the live-update service when other people changed branch data.
  void changed(Set<String> topics) {
    lastChangedTopics = topics;
    notifyListeners();
  }

  /// The attendance records behind the report numbers for [from]–[to]
  /// (same period and rules as [fetchBranchStats]), newest first.
  Future<List<ReportRecord>> fetchReportRecords(String branchId, {required DateTime from, required DateTime to}) =>
      _guard(() async {
        if (!isLive) {
          return KivoraService()
              .attendanceRecords
              .where((r) => r.branchId == branchId && !r.signInTime.isBefore(from) && r.signInTime.isBefore(to))
              .map((r) => ReportRecord(
                    id: r.id,
                    userId: r.memberId,
                    name: r.memberName,
                    checkIn: r.signInTime,
                    checkOut: r.signOutTime,
                    status: r.status,
                    verification: r.verificationStatus,
                    durationSeconds: r.signOutTime?.difference(r.signInTime).inSeconds,
                  ))
              .toList()
            ..sort((a, b) => b.checkIn.compareTo(a.checkIn));
        }
        final rows = await _db
            .from('attendance_records')
            .select(
                'id, user_id, check_in_time, check_out_time, duration_seconds, status, overall_verification_status, '
                'member:profiles!attendance_records_user_id_fkey(full_name, avatar_url)')
            .eq('branch_id', branchId)
            .gte('check_in_time', from.toUtc().toIso8601String())
            .lt('check_in_time', to.toUtc().toIso8601String())
            .order('check_in_time', ascending: false)
            .limit(5000);
        return [
          for (final r in rows)
            ReportRecord(
              id: r['id'] as String,
              userId: r['user_id'] as String,
              name: ((r['member'] as Map?)?['full_name'] as String?)?.trim().isNotEmpty == true
                  ? (r['member'] as Map)['full_name'] as String
                  : 'Member',
              avatarUrl: (r['member'] as Map?)?['avatar_url'] as String?,
              checkIn: DateTime.parse(r['check_in_time'] as String).toLocal(),
              checkOut: DateTime.tryParse(r['check_out_time']?.toString() ?? '')?.toLocal(),
              status: r['status'] as String? ?? '',
              verification: r['overall_verification_status'] as String? ?? '',
              durationSeconds: (r['duration_seconds'] as num?)?.toInt(),
            ),
        ];
      }, 'Could not load the report records.');

  Future<BranchStats> fetchBranchStats(String branchId, {required DateTime from, required DateTime to}) {
    final key = '$branchId|${from.toIso8601String()}|${to.toIso8601String()}';
    final hit = _statsShared[key];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(seconds: 5)) return hit.$2;
    final future = _fetchBranchStats(branchId, from: from, to: to);
    _statsShared[key] = (DateTime.now(), future);
    future.then<void>((_) {}, onError: (Object _) => _statsShared.remove(key));
    return future;
  }

  Future<BranchStats> _fetchBranchStats(String branchId, {required DateTime from, required DateTime to}) =>
      _guard(() async {
        if (!isLive) {
          final recs = KivoraService()
              .attendanceRecords
              .where((r) => r.branchId == branchId && !r.signInTime.isBefore(from) && r.signInTime.isBefore(to))
              .toList();
          return BranchStats(
            activeMembers: KivoraService().members.where((m) => m.branchId == branchId && m.status == 'Active').length,
            pendingMembership: KivoraService().getPendingApplications(branchId).length,
            present: recs.where((r) => r.status == 'present').length,
            late: recs.where((r) => r.status == 'late').length,
            needsReview: recs.where((r) => r.verificationStatus != 'passed').length,
            records: recs.length,
            uniqueAttendees: recs.map((r) => r.memberId).toSet().length,
          );
        }
        final f = from.toUtc().toIso8601String();
        final t = to.toUtc().toIso8601String();
        final results = await Future.wait([
          _db
              .from('user_branch_assignments')
              .select('id')
              .eq('branch_id', branchId)
              .eq('role', 'member')
              .eq('is_active', true),
          _db.from('branch_membership_requests').select('id').eq('branch_id', branchId).eq('status', 'pending'),
          _db
              .from('attendance_records')
              .select('user_id, status, overall_verification_status, duration_seconds')
              .eq('branch_id', branchId)
              .gte('check_in_time', f)
              .lt('check_in_time', t)
              .limit(5000),
          _db
              .from('schedule_sessions')
              .select('id')
              .eq('branch_id', branchId)
              .gte('start_time', f)
              .lt('start_time', t)
              .neq('status', 'cancelled'),
          _db
              .from('correction_requests')
              .select('id, attendance_records!inner(branch_id)')
              .eq('attendance_records.branch_id', branchId)
              .eq('status', 'pending'),
        ]);
        final recs = results[2];
        return BranchStats(
          activeMembers: results[0].length,
          pendingMembership: results[1].length,
          records: recs.length,
          present: recs.where((r) => r['status'] == 'present').length,
          late: recs.where((r) => r['status'] == 'late').length,
          needsReview: recs
              .where((r) => r['overall_verification_status'] == 'needs_review' || r['status'] == 'needs_review')
              .length,
          failedVerifications: recs.where((r) => r['overall_verification_status'] == 'failed').length,
          uniqueAttendees: recs.map((r) => r['user_id']).toSet().length,
          totalDurationSeconds: recs.fold<int>(0, (s, r) => s + ((r['duration_seconds'] as num?)?.toInt() ?? 0)),
          sessions: results[3].length,
          pendingCorrections: results[4].length,
        );
      }, 'Could not load branch statistics.');
}
