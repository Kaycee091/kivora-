import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'kivora_service.dart';

/// Status of a check-in session. The database decides it from its own clock
/// (`check_in_state`); the app recomputes it with [CheckInClock] so a page
/// left open turns "active" into "expired" at the end time by itself.
enum CheckInState { upcoming, active, expired, cancelled }

CheckInState checkInStateFrom(String? s) => switch (s) {
      'cancelled' => CheckInState.cancelled,
      'active' => CheckInState.active,
      'expired' => CheckInState.expired,
      _ => CheckInState.upcoming,
    };

/// Server time as the app sees it: the device clock corrected by the offset
/// measured on the last load (`server_now`). A wrong phone clock therefore
/// neither opens a session early nor keeps it open late.
class CheckInClock {
  CheckInClock._();

  static Duration _offset = Duration.zero;

  /// Replaced in tests to move time forward.
  @visibleForTesting
  static DateTime Function() deviceNow = DateTime.now;

  static DateTime now() => deviceNow().add(_offset);

  static void syncWith(DateTime serverNow) => _offset = serverNow.difference(deviceNow());

  @visibleForTesting
  static void reset() {
    _offset = Duration.zero;
    deviceNow = DateTime.now;
  }
}

/// A check-in session an admin published (a `schedule_sessions` row of kind
/// 'verification'). Members check in to it through `record_attendance`.
class VerificationSession {
  final String id;
  final String branchId;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool cancelled;
  final String? notes;
  final bool includesAllMembers;
  final int participants;
  final int checkedIn;
  final int needsReview;
  final String? cancelReason;

  const VerificationSession({
    required this.id,
    this.branchId = '',
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.cancelled = false,
    this.notes,
    this.includesAllMembers = false,
    this.participants = 0,
    this.checkedIn = 0,
    this.needsReview = 0,
    this.cancelReason,
  });

  int get notCheckedIn => participants - checkedIn < 0 ? 0 : participants - checkedIn;

  /// Same rule as the database: [start, end) is active.
  CheckInState stateAt(DateTime now) {
    if (cancelled) return CheckInState.cancelled;
    if (now.isBefore(startsAt)) return CheckInState.upcoming;
    if (now.isBefore(endsAt)) return CheckInState.active;
    return CheckInState.expired;
  }

  CheckInState get state => stateAt(CheckInClock.now());

  VerificationSession copyWith({bool? cancelled, String? cancelReason, int? participants, int? checkedIn}) =>
      VerificationSession(
        id: id,
        branchId: branchId,
        title: title,
        startsAt: startsAt,
        endsAt: endsAt,
        cancelled: cancelled ?? this.cancelled,
        notes: notes,
        includesAllMembers: includesAllMembers,
        participants: participants ?? this.participants,
        checkedIn: checkedIn ?? this.checkedIn,
        needsReview: needsReview,
        cancelReason: cancelReason ?? this.cancelReason,
      );

  factory VerificationSession.fromRow(Map<String, dynamic> r) => VerificationSession(
        id: r['session_id'] as String,
        branchId: r['branch_id'] as String? ?? '',
        title: r['title'] as String? ?? '',
        startsAt: DateTime.parse(r['starts_at'] as String).toLocal(),
        endsAt: DateTime.parse(r['ends_at'] as String).toLocal(),
        cancelled: r['status'] == 'cancelled',
        notes: r['notes'] as String?,
        includesAllMembers: r['includes_all_members'] as bool? ?? false,
        participants: (r['participants'] as num?)?.toInt() ?? 0,
        checkedIn: (r['checked_in'] as num?)?.toInt() ?? 0,
        needsReview: (r['needs_review'] as num?)?.toInt() ?? 0,
        cancelReason: r['cancel_reason'] as String?,
      );
}

/// One person expected at a session and whether they checked in.
class VerificationParticipant {
  final String userId;
  final String name;
  final String? avatarUrl;
  final String? className;
  final String? memberId;
  final bool checkedIn;
  final String? attendanceStatus;
  final String? verificationStatus;
  final DateTime? checkedInAt;

  const VerificationParticipant({
    required this.userId,
    required this.name,
    this.avatarUrl,
    this.className,
    this.memberId,
    this.checkedIn = false,
    this.attendanceStatus,
    this.verificationStatus,
    this.checkedInAt,
  });

  String get resultLabel => !checkedIn
      ? 'Not checked in'
      : switch (verificationStatus) {
          'needs_review' => 'Needs review',
          'failed' => 'Failed',
          _ => 'Checked in',
        };

  factory VerificationParticipant.fromRow(Map<String, dynamic> r) => VerificationParticipant(
        userId: r['user_id'] as String,
        name: r['full_name'] as String? ?? 'Member',
        avatarUrl: r['avatar_url'] as String?,
        className: r['class_name'] as String?,
        memberId: r['member_id'] as String?,
        checkedIn: r['checked_in'] as bool? ?? r['checked_in_at'] != null,
        attendanceStatus: r['attendance_status'] as String?,
        verificationStatus: r['verification_status'] as String?,
        checkedInAt: r['checked_in_at'] == null ? null : DateTime.parse(r['checked_in_at'] as String).toLocal(),
      );
}

/// The signed-in member's own session and whether they checked in.
class MyCheckIn {
  final VerificationSession session;
  final String? verificationStatus;
  final DateTime? checkedInAt;
  final DateTime? checkedOutAt;
  const MyCheckIn(this.session, {this.verificationStatus, this.checkedInAt, this.checkedOutAt});

  bool get checkedIn => checkedInAt != null;
}

/// What the check-in page needs to know about the session it checks in to.
class CheckInTarget {
  final String sessionId;
  final String title;
  final DateTime endsAt;

  /// 'check_in' or 'check_out'.
  final String action;
  const CheckInTarget({required this.sessionId, required this.title, required this.endsAt, this.action = 'check_in'});
}

/// One check-in time of a recurring schedule, "HH:MM" in the schedule's
/// time zone.
class CheckInSlot {
  final String start;
  final String end;
  const CheckInSlot(this.start, this.end);

  static int minutes(String hhmm) => int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3, 5));
  int get startMinutes => minutes(start);
  int get endMinutes => minutes(end);

  Map<String, String> toJson() => {'start': start, 'end': end};

  static String fmt(int h, int m) => '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is CheckInSlot && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
}

/// A recurring check-in schedule (`check_in_schedules`). The database turns
/// it into ordinary check-in sessions for the next 7 days.
class CheckInSchedule {
  final String id;
  final String branchId;
  final String title;
  final String? notes;

  /// IANA name, e.g. Africa/Lagos. Null means "the branch's time zone".
  final String? timezone;

  /// ISO weekdays, 1 = Monday ... 7 = Sunday.
  final List<int> days;
  final int weekInterval;
  final List<CheckInSlot> slots;
  final DateTime startsOn;
  final DateTime? endsOn;

  /// Null means every member of the branch.
  final List<String>? memberIds;

  /// active, paused or cancelled.
  final String status;
  final String? summary;
  final DateTime? nextStart;
  final DateTime? nextEnd;

  const CheckInSchedule({
    required this.id,
    this.branchId = '',
    required this.title,
    this.notes,
    this.timezone,
    required this.days,
    this.weekInterval = 1,
    required this.slots,
    required this.startsOn,
    this.endsOn,
    this.memberIds,
    this.status = 'active',
    this.summary,
    this.nextStart,
    this.nextEnd,
  });

  static const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "Every day · 08:00–09:00, 17:00–18:00", in the same words as the server.
  String get describe {
    final d = days.length == 7 ? 'Every day' : ([...days]..sort()).map((x) => dayNames[x - 1]).join(', ');
    final every = weekInterval > 1 ? ' (every $weekInterval weeks)' : '';
    final s = ([...slots]..sort((a, b) => a.startMinutes - b.startMinutes)).map((x) => '${x.start}–${x.end}').join(', ');
    return '$d$every · $s${timezone == null ? '' : ' ($timezone)'}';
  }

  CheckInSchedule copyWith({String? status, DateTime? nextStart, DateTime? nextEnd}) => CheckInSchedule(
        id: id,
        branchId: branchId,
        title: title,
        notes: notes,
        timezone: timezone,
        days: days,
        weekInterval: weekInterval,
        slots: slots,
        startsOn: startsOn,
        endsOn: endsOn,
        memberIds: memberIds,
        status: status ?? this.status,
        summary: summary,
        nextStart: nextStart,
        nextEnd: nextEnd,
      );

  factory CheckInSchedule.fromRow(Map<String, dynamic> r) => CheckInSchedule(
        id: r['schedule_id'] as String,
        branchId: r['branch_id'] as String? ?? '',
        title: r['title'] as String? ?? '',
        notes: r['notes'] as String?,
        timezone: r['timezone'] as String?,
        days: [for (final d in (r['days_of_week'] as List? ?? const [])) (d as num).toInt()],
        weekInterval: (r['week_interval'] as num?)?.toInt() ?? 1,
        slots: [
          for (final s in (r['slots'] as List? ?? const []))
            CheckInSlot((s as Map)['start'] as String, s['end'] as String),
        ],
        startsOn: DateTime.parse(r['starts_on'] as String),
        endsOn: r['ends_on'] == null ? null : DateTime.parse(r['ends_on'] as String),
        memberIds: (r['member_ids'] as List?)?.map((e) => e.toString()).toList(),
        status: r['status'] as String? ?? 'active',
        summary: r['summary'] as String?,
        nextStart: r['next_start'] == null ? null : DateTime.parse(r['next_start'] as String).toLocal(),
        nextEnd: r['next_end'] == null ? null : DateTime.parse(r['next_end'] as String).toLocal(),
      );

  /// Same rules as `save_check_in_schedule`, checked before sending.
  static String? validate({
    required String title,
    required List<int> days,
    required List<CheckInSlot> slots,
    required DateTime startsOn,
    DateTime? endsOn,
    int weekInterval = 1,
    List<String>? memberIds,
  }) {
    final t = title.trim();
    if (t.isEmpty || t.length > 120) return 'Give the check-in a title (up to 120 characters).';
    if (days.isEmpty) return 'Choose at least one day of the week.';
    if (weekInterval < 1 || weekInterval > 4) return 'A schedule repeats every 1 to 4 weeks.';
    if (slots.isEmpty || slots.length > 12) return 'Add between 1 and 12 check-in times.';
    for (final s in slots) {
      if (s.endMinutes <= s.startMinutes) return 'Each end time must be after its start time.';
    }
    for (var i = 0; i < slots.length; i++) {
      for (var j = i + 1; j < slots.length; j++) {
        final a = slots[i], b = slots[j];
        if (a.startMinutes < b.endMinutes && b.startMinutes < a.endMinutes) return 'Check-in times must not overlap.';
      }
    }
    if (endsOn != null && _dateOnly(endsOn).isBefore(_dateOnly(startsOn))) {
      return 'The last date must not be before the first date.';
    }
    if (memberIds != null && memberIds.isEmpty) return 'Choose at least one member.';
    return null;
  }
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Time zones offered in the schedule editor (the database accepts any valid
/// IANA name).
const kCheckInTimezones = [
  'UTC',
  'Africa/Lagos',
  'Africa/Accra',
  'Africa/Abidjan',
  'Africa/Douala',
  'Africa/Kinshasa',
  'Africa/Nairobi',
  'Africa/Johannesburg',
  'Africa/Cairo',
  'Europe/London',
  'Europe/Paris',
  'Europe/Berlin',
  'America/New_York',
  'America/Chicago',
  'America/Denver',
  'America/Los_Angeles',
  'America/Toronto',
  'America/Sao_Paulo',
  'Asia/Dubai',
  'Asia/Kolkata',
  'Asia/Singapore',
  'Asia/Tokyo',
  'Australia/Sydney',
];

class VerificationSessionService {
  static final VerificationSessionService _instance = VerificationSessionService._();
  factory VerificationSessionService() => _instance;
  VerificationSessionService._();

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;

  // In-memory store used only when the app runs without the backend (demo
  // mode and tests). It follows the same rules as the database.
  final List<VerificationSession> _offline = [];
  final Map<String, List<String>> _offlineMembers = {};
  final Map<String, Map<String, DateTime>> _offlineCheckIns = {};
  final Map<String, Map<String, DateTime>> _offlineCheckOuts = {};

  // Offline the signed-in person is the one KivoraService was given.
  String? get _me => AuthService().currentUserId ?? KivoraService().currentUserId;

  static String _message(PostgrestException e, String fallback) {
    if (e.code == 'PGRST202' || e.code == '42883') {
      return 'Check-in sessions need the latest database update (migration 00021).';
    }
    if (const {'42501', '22023', 'P0002', '55000', '23505'}.contains(e.code)) return e.message;
    debugPrint('[Kivora] check-in sessions: ${e.code} ${e.message}');
    return fallback;
  }

  static void _sync(List rows) {
    if (rows.isEmpty) return;
    final now = (rows.first as Map)['server_now'];
    if (now is String) CheckInClock.syncWith(DateTime.parse(now));
  }

  /// Every check-in session of the branch with its totals (admins).
  Future<List<VerificationSession>> overview(String branchId) async {
    if (!_live) {
      _offlineGenerateAll(); // as the server does when the list is read
      return [
        for (final s in _offline.reversed.where((s) => s.branchId == branchId || s.branchId.isEmpty))
          s.copyWith(
            participants: _offlinePeople(s).length,
            checkedIn: (_offlineCheckIns[s.id] ?? const {}).length,
          ),
      ];
    }
    try {
      final rows = await _db.rpc('verification_sessions_overview', params: {'p_branch_id': branchId}) as List;
      _sync(rows);
      return [for (final r in rows) VerificationSession.fromRow((r as Map).cast<String, dynamic>())];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load check-in sessions.'));
    }
  }

  /// Everyone expected at [sessionId], those who have not checked in first.
  Future<List<VerificationParticipant>> participants(String sessionId) async {
    if (!_live) {
      final s = _offline.where((x) => x.id == sessionId).firstOrNull;
      if (s == null) return const [];
      final ins = _offlineCheckIns[sessionId] ?? const {};
      final people = _offlinePeople(s).toList()..sort((a, b) => (ins.containsKey(a) ? 1 : 0) - (ins.containsKey(b) ? 1 : 0));
      return [
        for (final id in people)
          VerificationParticipant(
            userId: id,
            name: id == _me ? KivoraService().currentUserName : id,
            checkedIn: ins.containsKey(id),
            verificationStatus: ins.containsKey(id) ? 'passed' : null,
            checkedInAt: ins[id],
          ),
      ];
    }
    try {
      final rows = await _db.rpc('verification_session_participants', params: {'p_session_id': sessionId}) as List;
      return [for (final r in rows) VerificationParticipant.fromRow((r as Map).cast<String, dynamic>())];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load who checked in.'));
    }
  }

  Set<String> _offlinePeople(VerificationSession s) => {
        ...(_offlineMembers[s.id] ?? const <String>[]),
        if (s.includesAllMembers && _me != null) _me!,
        ...(_offlineCheckIns[s.id] ?? const <String, DateTime>{}).keys,
      };

  /// Publishes a session, or edits [sessionId]. [memberIds] null means every
  /// member of the branch. Times are sent as UTC instants.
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
      final now = CheckInClock.now();
      final old = _offline.where((s) => s.id == sessionId).firstOrNull;
      if (old != null) {
        if (old.cancelled) throw StateError('This check-in session was cancelled and can no longer be changed.');
        if (!old.endsAt.isAfter(now)) throw StateError('This check-in session has ended and can no longer be changed.');
        if (!old.startsAt.isAfter(now) && startsAt != old.startsAt) {
          throw StateError('This check-in session has started; its start time can no longer change.');
        }
      }
      if (!endsAt.isAfter(now)) throw StateError('The end time must be in the future.');
      final id = sessionId ?? 'offline-session-${_offline.length + 1}';
      _offline.removeWhere((s) => s.id == id);
      _offline.add(VerificationSession(
        id: id,
        branchId: branchId,
        title: title.trim(),
        startsAt: startsAt,
        endsAt: endsAt,
        notes: (notes ?? '').trim().isEmpty ? null : notes!.trim(),
        includesAllMembers: memberIds == null,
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
      throw StateError(_message(e, 'Could not save the check-in session.'));
    }
  }

  Future<void> cancel(String sessionId, {String? reason}) async {
    if (!_live) {
      final i = _offline.indexWhere((s) => s.id == sessionId);
      if (i < 0) throw StateError('Check-in session not found.');
      final s = _offline[i];
      if (s.cancelled) return;
      if (!s.endsAt.isAfter(CheckInClock.now())) throw StateError('This check-in session has already ended.');
      _offline[i] = s.copyWith(cancelled: true, cancelReason: reason);
      return;
    }
    try {
      await _db.rpc('cancel_verification_session', params: {'p_session_id': sessionId, 'p_reason': reason});
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not cancel the check-in session.'));
    }
  }

  /// The signed-in member's sessions in [branchId]: upcoming, active and the
  /// last 30 days.
  Future<List<MyCheckIn>> mine({String? branchId}) async {
    if (!_live) {
      _offlineGenerateAll();
      final me = _me;
      return [
        for (final s in _offline.where((s) =>
            (branchId == null || s.branchId == branchId) &&
            (s.includesAllMembers ||
                (_offlineMembers[s.id] ?? const []).contains(me) ||
                (_offlineCheckIns[s.id] ?? const {}).containsKey(me))))
          MyCheckIn(s,
              verificationStatus: _offlineCheckIns[s.id]?[me] == null ? null : 'passed',
              checkedInAt: _offlineCheckIns[s.id]?[me],
              checkedOutAt: _offlineCheckOuts[s.id]?[me]),
      ]..sort((a, b) => a.session.startsAt.compareTo(b.session.startsAt));
    }
    try {
      final rows = await _db.rpc('my_verification_sessions', params: {'p_branch_id': branchId}) as List;
      _sync(rows);
      return [
        for (final r in rows.cast<Map<String, dynamic>>())
          MyCheckIn(
            VerificationSession.fromRow(r),
            verificationStatus: r['verification_status'] as String?,
            checkedInAt: r['checked_in_at'] == null ? null : DateTime.parse(r['checked_in_at'] as String).toLocal(),
            checkedOutAt: r['checked_out_at'] == null ? null : DateTime.parse(r['checked_out_at'] as String).toLocal(),
          ),
      ];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load your check-ins.'));
    }
  }

  static String? offlineTitle(String sessionId) =>
      _instance._offline.where((x) => x.id == sessionId).firstOrNull?.title;

  /// Demo-mode check-in with the database's rules (the live app asks the
  /// database through `record_attendance`). Returns the confirmation text.
  String offlineCheckIn(String sessionId, {String action = 'check_in'}) {
    final me = _me ?? 'demo-user';
    final s = _offline.where((x) => x.id == sessionId).firstOrNull;
    if (s == null) throw StateError('Check-in session not found.');
    if (action == 'check_out') {
      final ins = _offlineCheckIns[sessionId] ?? const {};
      if (!ins.containsKey(me) || (_offlineCheckOuts[sessionId] ?? const {}).containsKey(me)) {
        throw StateError('No open check-in found to check out from.');
      }
      (_offlineCheckOuts[sessionId] ??= {})[me] = CheckInClock.now();
      return 'You have checked out of ${s.title}.';
    }
    switch (s.state) {
      case CheckInState.cancelled:
        throw StateError('This check-in session was cancelled.');
      case CheckInState.upcoming:
        throw StateError('This check-in session has not started yet.');
      case CheckInState.expired:
        throw StateError('This check-in session has ended.');
      case CheckInState.active:
        break;
    }
    if (!s.includesAllMembers && !(_offlineMembers[sessionId] ?? const []).contains(me)) {
      throw StateError('This check-in session is not for you.');
    }
    final ins = _offlineCheckIns[sessionId] ??= {};
    if (ins.containsKey(me)) return 'You have already checked in for ${s.title}.';
    ins[me] = CheckInClock.now();
    return 'You have successfully checked in for ${s.title}.';
  }

  /// Same rules as the database, checked before sending.
  static String? validate({
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    List<String>? memberIds,
  }) {
    final t = title.trim();
    if (t.isEmpty || t.length > 120) return 'Give the check-in a title (up to 120 characters).';
    if (!endsAt.isAfter(startsAt)) return 'The end time must be after the start time.';
    if (endsAt.difference(startsAt) > const Duration(days: 7)) return 'A check-in session can last at most 7 days.';
    if (!endsAt.isAfter(CheckInClock.now())) return 'The end time must be in the future.';
    if (memberIds != null && memberIds.isEmpty) return 'Choose at least one member.';
    return null;
  }

  // ---------------- Recurring schedules ----------------

  final List<CheckInSchedule> _offlineSchedules = [];

  Future<List<CheckInSchedule>> schedules(String branchId) async {
    if (!_live) {
      _offlineGenerateAll();
      return [
        for (final s in _offlineSchedules.reversed.where((s) => s.branchId == branchId))
          () {
            final next = _offline
                .where((x) => x.id.startsWith('sched-${s.id}-') && !x.cancelled && x.endsAt.isAfter(CheckInClock.now()))
                .fold<VerificationSession?>(null, (a, b) => a == null || b.startsAt.isBefore(a.startsAt) ? b : a);
            return s.copyWith(nextStart: next?.startsAt, nextEnd: next?.endsAt);
          }(),
      ];
    }
    try {
      final rows = await _db.rpc('check_in_schedules_overview', params: {'p_branch_id': branchId}) as List;
      return [for (final r in rows) CheckInSchedule.fromRow((r as Map).cast<String, dynamic>())];
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not load the check-in schedules.'));
    }
  }

  /// Creates a recurring schedule, or edits [scheduleId].
  Future<String> saveSchedule({
    required String branchId,
    required String title,
    required List<int> days,
    required List<CheckInSlot> slots,
    required DateTime startsOn,
    DateTime? endsOn,
    String? timezone,
    int weekInterval = 1,
    List<String>? memberIds,
    String? notes,
    String? scheduleId,
  }) async {
    final error = CheckInSchedule.validate(
        title: title,
        days: days,
        slots: slots,
        startsOn: startsOn,
        endsOn: endsOn,
        weekInterval: weekInterval,
        memberIds: memberIds);
    if (error != null) throw StateError(error);
    String d(DateTime x) =>
        '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    if (!_live) {
      final old = _offlineSchedules.where((s) => s.id == scheduleId).firstOrNull;
      if (old?.status == 'cancelled') throw StateError('This schedule was cancelled and can no longer be changed.');
      if (old == null && _dateOnly(startsOn).isBefore(_dateOnly(CheckInClock.now()))) {
        throw StateError('The first date is in the past.');
      }
      final id = scheduleId ?? 'offline-schedule-${_offlineSchedules.length + 1}';
      _offlineSchedules.removeWhere((s) => s.id == id);
      _offlineSchedules.add(CheckInSchedule(
        id: id,
        branchId: branchId,
        title: title.trim(),
        notes: (notes ?? '').trim().isEmpty ? null : notes!.trim(),
        timezone: timezone,
        days: [...days]..sort(),
        weekInterval: weekInterval,
        slots: [...slots]..sort((a, b) => a.startMinutes - b.startMinutes),
        startsOn: _dateOnly(startsOn),
        endsOn: endsOn == null ? null : _dateOnly(endsOn),
        memberIds: memberIds,
        status: old?.status ?? 'active',
      ));
      _offlineClearFuture(id);
      _offlineGenerate(id);
      return id;
    }
    try {
      final id = await _db.rpc('save_check_in_schedule', params: {
        'p_branch_id': branchId,
        'p_title': title.trim(),
        'p_days': days,
        'p_slots': [for (final s in slots) s.toJson()],
        'p_starts_on': d(startsOn),
        'p_ends_on': endsOn == null ? null : d(endsOn),
        'p_timezone': timezone,
        'p_week_interval': weekInterval,
        'p_member_ids': memberIds,
        'p_notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
        'p_schedule_id': scheduleId,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not save the schedule.'));
    }
  }

  /// [status]: active (resume), paused or cancelled.
  Future<void> setScheduleStatus(String scheduleId, String status) async {
    if (!_live) {
      final i = _offlineSchedules.indexWhere((s) => s.id == scheduleId);
      if (i < 0) throw StateError('Schedule not found.');
      final s = _offlineSchedules[i];
      if (s.status == status) return;
      if (s.status == 'cancelled') throw StateError('This schedule was cancelled and can no longer be changed.');
      _offlineSchedules[i] = s.copyWith(status: status);
      if (status == 'active') {
        _offlineGenerate(scheduleId);
      } else {
        _offlineClearFuture(scheduleId);
      }
      return;
    }
    try {
      await _db.rpc('set_check_in_schedule_status', params: {'p_schedule_id': scheduleId, 'p_status': status});
    } on PostgrestException catch (e) {
      throw StateError(_message(e, 'Could not change the schedule.'));
    }
  }

  // Offline generation follows generate_check_in_sessions (device time zone).
  void _offlineGenerateAll() {
    for (final s in _offlineSchedules) {
      if (s.status == 'active') _offlineGenerate(s.id);
    }
  }

  void _offlineGenerate(String scheduleId) {
    final s = _offlineSchedules.where((x) => x.id == scheduleId).firstOrNull;
    if (s == null || s.status != 'active') return;
    final now = CheckInClock.now();
    final today = _dateOnly(now);
    DateTime monday(DateTime d) => _dateOnly(d).subtract(Duration(days: d.weekday - 1));
    for (var i = 0; i <= 7; i++) {
      final d = DateTime(today.year, today.month, today.day + i);
      if (d.isBefore(s.startsOn) || (s.endsOn != null && d.isAfter(s.endsOn!))) continue;
      if (!s.days.contains(d.weekday)) continue;
      final weeks = monday(d).difference(monday(s.startsOn)).inDays ~/ 7;
      if (weeks % s.weekInterval != 0) continue;
      for (final slot in s.slots) {
        final start = DateTime(d.year, d.month, d.day, slot.startMinutes ~/ 60, slot.startMinutes % 60);
        final end = DateTime(d.year, d.month, d.day, slot.endMinutes ~/ 60, slot.endMinutes % 60);
        if (!end.isAfter(now)) continue;
        final id = 'sched-${s.id}-${start.toIso8601String()}';
        if (_offline.any((x) => x.id == id)) continue;
        _offline.add(VerificationSession(
            id: id,
            branchId: s.branchId,
            title: s.title,
            startsAt: start,
            endsAt: end,
            notes: s.notes,
            includesAllMembers: s.memberIds == null));
        _offlineMembers[id] = s.memberIds ?? const [];
      }
    }
  }

  void _offlineClearFuture(String scheduleId) {
    final now = CheckInClock.now();
    _offline.removeWhere((x) =>
        x.id.startsWith('sched-$scheduleId-') &&
        x.startsAt.isAfter(now) &&
        (_offlineCheckIns[x.id] ?? const {}).isEmpty);
  }

  @visibleForTesting
  void resetForTests() {
    _offlineSchedules.clear();
    _offline.clear();
    _offlineMembers.clear();
    _offlineCheckIns.clear();
    _offlineCheckOuts.clear();
    CheckInClock.reset();
  }
}
