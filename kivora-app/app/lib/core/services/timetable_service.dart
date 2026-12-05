import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';

/// One weekly timetable slot.
class TimetableEntry {
  final String id;
  final String branchId;
  final int dayOfWeek; // 1 = Monday … 7 = Sunday
  final TimeOfDay start;
  final TimeOfDay end;
  final String activity;
  final String className;
  final String location;

  const TimetableEntry({
    required this.id,
    required this.branchId,
    required this.dayOfWeek,
    required this.start,
    required this.end,
    required this.activity,
    this.className = '',
    this.location = '',
  });

  static const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static TimeOfDay parseTime(String s) {
    final p = s.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  static String formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

  factory TimetableEntry.fromRow(Map<String, dynamic> r) => TimetableEntry(
        id: r['id'] as String,
        branchId: r['branch_id'] as String,
        dayOfWeek: (r['day_of_week'] as num).toInt(),
        start: parseTime(r['start_time'] as String),
        end: parseTime(r['end_time'] as String),
        activity: r['activity'] as String? ?? '',
        className: r['class_name'] as String? ?? '',
        location: r['location'] as String? ?? '',
      );

  Map<String, dynamic> toRow() => {
        'branch_id': branchId,
        'day_of_week': dayOfWeek,
        'start_time': formatTime(start),
        'end_time': formatTime(end),
        'activity': activity.trim(),
        'class_name': className.trim().isEmpty ? null : className.trim(),
        'location': location.trim().isEmpty ? null : location.trim(),
      };

  /// Why this entry cannot be saved, or null.
  String? get problem {
    if (dayOfWeek < 1 || dayOfWeek > 7) return 'Choose a day.';
    if (activity.trim().isEmpty) return 'Enter what happens in this slot.';
    if (activity.trim().length > 120) return 'The activity can be at most 120 characters.';
    if (className.trim().length > 80) return 'The class can be at most 80 characters.';
    if (location.trim().length > 120) return 'The location can be at most 120 characters.';
    if (_minutes(end) <= _minutes(start)) return 'The end time must be after the start time.';
    return null;
  }

  int compareTo(TimetableEntry o) =>
      dayOfWeek != o.dayOfWeek ? dayOfWeek.compareTo(o.dayOfWeek) : _minutes(start).compareTo(_minutes(o.start));
}

/// Branch weekly timetable. Members read it; people with
/// `schedules.create_session` edit it (RLS enforces this).
class TimetableService extends ChangeNotifier {
  static final TimetableService _instance = TimetableService._();
  factory TimetableService() => _instance;
  TimetableService._();

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;
  static final Map<String, List<TimetableEntry>> _memory = {};

  Future<List<TimetableEntry>> fetch(String branchId) async {
    if (!_live) return List.of(_memory[branchId] ?? const [])..sort((a, b) => a.compareTo(b));
    try {
      final rows = await _db.from('timetable_entries').select().eq('branch_id', branchId);
      return rows.map(TimetableEntry.fromRow).toList()..sort((a, b) => a.compareTo(b));
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] timetable load failed: ${e.code} ${e.message}');
      throw StateError('Could not load the timetable.');
    }
  }

  /// Creates (empty id) or updates an entry.
  Future<void> save(TimetableEntry e) async {
    final problem = e.problem;
    if (problem != null) throw StateError(problem);
    if (!_live) {
      final list = _memory[e.branchId] ??= [];
      final id = e.id.isEmpty ? 'tt-${DateTime.now().microsecondsSinceEpoch}' : e.id;
      list.removeWhere((x) => x.id == id);
      list.add(TimetableEntry(
          id: id,
          branchId: e.branchId,
          dayOfWeek: e.dayOfWeek,
          start: e.start,
          end: e.end,
          activity: e.activity.trim(),
          className: e.className.trim(),
          location: e.location.trim()));
      notifyListeners();
      return;
    }
    try {
      if (e.id.isEmpty) {
        await _db.from('timetable_entries').insert({...e.toRow(), 'created_by': AuthService().currentUserId});
      } else {
        await _db
            .from('timetable_entries')
            .update({...e.toRow(), 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', e.id);
      }
      notifyListeners();
    } on PostgrestException catch (err) {
      debugPrint('[Kivora] timetable save failed: ${err.code} ${err.message}');
      throw StateError(err.code == '42501' ? 'You do not have permission to edit the timetable.' : 'Could not save.');
    }
  }

  Future<void> delete(TimetableEntry e) async {
    if (!_live) {
      _memory[e.branchId]?.removeWhere((x) => x.id == e.id);
      notifyListeners();
      return;
    }
    try {
      await _db.from('timetable_entries').delete().eq('id', e.id);
      notifyListeners();
    } on PostgrestException catch (err) {
      debugPrint('[Kivora] timetable delete failed: ${err.code} ${err.message}');
      throw StateError('Could not delete this entry.');
    }
  }

  @visibleForTesting
  void resetForTests() => _memory.clear();
}
