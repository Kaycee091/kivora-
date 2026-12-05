import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_data_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';

/// Announcement notifications on the in-memory test store; no database is touched.
void main() {
  final svc = KivoraService();

  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    svc.resetToDefaults();
  });

  test('publishing a demo announcement adds a notification', () async {
    svc.setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');
    final data = BranchDataService();
    await data.postAnnouncement(branchId: 'branch-west', title: 'Exam week', content: 'Bring your ID.');
    final notes = await data.fetchNotifications();
    expect(notes.any((n) => n.category == 'announcement' && n.title == 'Exam week' && !n.isRead), isTrue);
  });
}
