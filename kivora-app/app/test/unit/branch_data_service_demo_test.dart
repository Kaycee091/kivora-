import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_data_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';

/// Demo-mode behaviour of BranchDataService. These tests run against the
/// in-memory demo stores only; they do not touch a database.
void main() {
  final data = BranchDataService();

  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    KivoraService()
        .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');
  });

  test('corrections can be submitted, validated and reviewed once', () async {
    await expectLater(
      data.submitCorrection(attendanceRecordId: 'rec-x', reason: 'late GPS'),
      throwsA(isA<StateError>()),
    );
    final start = DateTime(2026, 1, 5, 9);
    await expectLater(
      data.submitCorrection(attendanceRecordId: 'rec-x', proposedCheckIn: start, proposedCheckOut: start, reason: 'x'),
      throwsA(isA<StateError>()),
    );
    await data.submitCorrection(attendanceRecordId: 'rec-x', proposedCheckIn: start, reason: 'GPS was slow');
    final mine = await data.fetchMyCorrections();
    final created = mine.firstWhere((c) => c.attendanceRecordId == 'rec-x');
    expect(created.status, 'pending');

    await data.reviewCorrection(created.id, 'rejected', reason: 'No evidence');
    final reviewed = (await data.fetchMyCorrections()).firstWhere((c) => c.id == created.id);
    expect(reviewed.status, 'rejected');
    await expectLater(data.reviewCorrection(created.id, 'approved'), throwsA(isA<StateError>()));
  });

  test('notifications can be marked read and deleted', () async {
    final before = await data.unreadNotificationCount();
    expect(before, greaterThan(0));
    final list = await data.fetchNotifications();
    await data.markNotificationsRead(list.where((n) => !n.isRead).map((n) => n.id).toList());
    expect(await data.unreadNotificationCount(), 0);
    await data.deleteNotification(list.first.id);
    expect((await data.fetchNotifications()).length, list.length - 1);
  });

  test('resetting the demo restores fixtures and drops session changes', () async {
    final list = await data.fetchNotifications();
    await data.deleteNotification(list.first.id);
    KivoraService().resetToDefaults();
    expect((await data.fetchNotifications()).length, list.length);
  });

  test('sessions require a title and an end after the start', () async {
    final s = DateTime(2026, 2, 1, 8);
    await expectLater(
        data.saveSession(branchId: 'branch-west', title: ' ', start: s, end: s.add(const Duration(hours: 1))),
        throwsA(isA<StateError>()));
    await expectLater(
        data.saveSession(branchId: 'branch-west', title: 'Shift', start: s, end: s), throwsA(isA<StateError>()));
    await data.saveSession(branchId: 'branch-west', title: 'Shift', start: s, end: s.add(const Duration(hours: 2)));
    final sessions = await data.fetchSessions('branch-west', from: s, to: s.add(const Duration(days: 1)));
    expect(sessions.single.title, 'Shift');
    expect(sessions.single.windowAfter, 15);
    await data.cancelSession('branch-west', sessions.single.id);
    expect((await data.fetchSessions('branch-west', from: s, to: s.add(const Duration(days: 1)))).single.status,
        'cancelled');
  });

  test('roles keep their colour and permissions', () async {
    await data.saveRole(
        branchId: 'branch-west', name: 'Supervisor', color: '#3B82F6', permissionIds: {'attendance.view_branch_logs'});
    final role = (await data.fetchRoles('branch-west')).single;
    expect(role.color, '#3B82F6');
    expect(role.permissionIds, {'attendance.view_branch_logs'});
    expect(role.isEditable, isTrue);
  });
}
