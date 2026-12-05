import 'package:kivora_app/core/services/branch_data_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';

/// Sample data and sign-in rules for tests. The app ships none of this: it only
/// exists here, and is installed for every test by test/flutter_test_config.dart.
/// It fills the in-memory store that the app uses when there is no Supabase backend.
void installOfflineFixtures() {
  KivoraService.offlineFixtures = _seedKivora;
  BranchDataService.offlineFixtures = _seedBranchData;
  KivoraService.offlineSignIn = _offlineSignIn;
}

void _seedKivora(KivoraService service) {
  final branches = <BranchModel>[];
  final inviteCodes = <BranchInviteCodeModel>[];
  final idFormConfigs = <String, List<IdFormFieldModel>>{};
  final members = <String, MemberProfileModel>{};
  final attendanceRecords = <AttendanceRecordModel>[];
  final applications = <MembershipApplicationModel>[];

  final now = DateTime.now();

  // Seed default Techverve invite code record
  inviteCodes.add(
    BranchInviteCodeModel(
      id: 'd1f7351c-e218-4000-8437-6f12a17b6550',
      branchId: '73cf9e88-8dca-47d7-84b7-89a62107bb43',
      code: 'KAYCEE2006',
      createdBy: '511e1b7e-5cdf-4619-99a0-7e2fa9beafb4',
      allowedRoles: const ['member'],
      maxUses: 100,
      usedCount: 0,
      expiresAt: DateTime.now().add(const Duration(days: 730)),
      isRevoked: false,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
  );
  inviteCodes.add(
    BranchInviteCodeModel(
      id: 'ic-west-001',
      branchId: 'branch-west',
      code: 'WEST-2026',
      createdBy: 'mgr-001',
      allowedRoles: const ['member'],
      maxUses: 50,
      usedCount: 0,
      expiresAt: DateTime.now().add(const Duration(days: 30)),
      isRevoked: false,
      createdAt: DateTime.now(),
    ),
  );
  inviteCodes.add(
    BranchInviteCodeModel(
      id: 'ic-east-001',
      branchId: 'branch-east',
      code: 'EAST-2026',
      createdBy: 'mgr-002',
      allowedRoles: const ['member'],
      maxUses: 50,
      usedCount: 0,
      expiresAt: DateTime.now().add(const Duration(days: 30)),
      isRevoked: false,
      createdAt: DateTime.now(),
    ),
  );

  // Seed branches (Techverve primary branch preserved)
  branches.addAll([
    BranchModel(
      id: '73cf9e88-8dca-47d7-84b7-89a62107bb43',
      name: 'Techverve',
      organizationType: 'Organization',
      address: 'Techverve Main Campus',
      contactPhone: '+234 801 234 5678',
      contactEmail: 'asogwakenechukwu284@gmail.com',
      inviteCode: 'KAYCEE2006',
      isActive: true,
      managerId: '511e1b7e-5cdf-4619-99a0-7e2fa9beafb4',
    ),
    BranchModel(
      id: 'branch-west',
      name: 'West Campus',
      organizationType: 'School',
      address: '12 Education Road, Lagos, Nigeria',
      contactPhone: '+234 801 234 5678',
      contactEmail: 'westcampus@kivora.edu.ng',
      inviteCode: 'WEST-2026',
      isActive: true,
      managerId: 'mgr-001',
    ),
    BranchModel(
      id: 'branch-east',
      name: 'East Campus',
      organizationType: 'College',
      address: '45 Independence Layout, Enugu, Nigeria',
      contactPhone: '+234 802 345 6789',
      contactEmail: 'eastcampus@kivora.edu.ng',
      inviteCode: 'EAST-2026',
      isActive: true,
      managerId: 'mgr-002',
    ),
    BranchModel(
      id: 'branch-north',
      name: 'North Campus',
      organizationType: 'Institute',
      address: '88 Bompai Road, Kano, Nigeria',
      contactPhone: '+234 803 456 7890',
      contactEmail: 'northcampus@kivora.edu.ng',
      inviteCode: 'NORTH-2026',
      isActive: true,
      managerId: 'mgr-003',
    ),
  ]);

  // Demo ID Form Configs
  idFormConfigs['73cf9e88-8dca-47d7-84b7-89a62107bb43'] = [
    IdFormFieldModel(
        id: 'photo', label: 'Identity Photo', type: FieldType.photo, isRequired: true, isEnabled: true, order: 0),
    IdFormFieldModel(
        id: 'full_name', label: 'Full Name', type: FieldType.text, isRequired: true, isEnabled: true, order: 1),
    IdFormFieldModel(
        id: 'email', label: 'Email Address', type: FieldType.email, isRequired: true, isEnabled: true, order: 2),
    IdFormFieldModel(
        id: 'phone', label: 'Phone Number', type: FieldType.phone, isRequired: true, isEnabled: true, order: 3),
    IdFormFieldModel(
        id: 'student_id',
        label: 'Student / Employee ID',
        type: FieldType.text,
        isRequired: true,
        isEnabled: true,
        order: 4),
  ];
  idFormConfigs['branch-west'] = [
    IdFormFieldModel(
        id: 'photo', label: 'Identity Photo', type: FieldType.photo, isRequired: true, isEnabled: true, order: 0),
    IdFormFieldModel(
        id: 'full_name', label: 'Full Name', type: FieldType.text, isRequired: true, isEnabled: true, order: 1),
    IdFormFieldModel(
        id: 'email', label: 'Email Address', type: FieldType.email, isRequired: true, isEnabled: true, order: 2),
    IdFormFieldModel(
        id: 'phone', label: 'Phone Number', type: FieldType.phone, isRequired: true, isEnabled: true, order: 3),
    IdFormFieldModel(
        id: 'student_id',
        label: 'Student / Employee ID',
        type: FieldType.text,
        isRequired: true,
        isEnabled: true,
        order: 4),
    IdFormFieldModel(
        id: 'nin_id', label: 'National ID (NIN)', type: FieldType.text, isRequired: false, isEnabled: true, order: 5),
  ];

  idFormConfigs['branch-east'] = [
    IdFormFieldModel(
        id: 'photo', label: 'Profile Photo', type: FieldType.photo, isRequired: true, isEnabled: true, order: 0),
    IdFormFieldModel(
        id: 'full_name', label: 'Full Name', type: FieldType.text, isRequired: true, isEnabled: true, order: 1),
    IdFormFieldModel(
        id: 'email', label: 'Email Address', type: FieldType.email, isRequired: true, isEnabled: true, order: 2),
    IdFormFieldModel(
        id: 'phone', label: 'Phone Number', type: FieldType.phone, isRequired: true, isEnabled: true, order: 3),
    IdFormFieldModel(
        id: 'student_id',
        label: 'Matriculation Number',
        type: FieldType.text,
        isRequired: true,
        isEnabled: true,
        order: 4),
  ];

  // Demo Member Profiles
  members['usr-001'] = MemberProfileModel(
    memberId: 'usr-001',
    name: 'Alex Johnson',
    email: 'alex.johnson@kivora.edu.ng',
    phone: '+234 801 234 5678',
    branchId: 'branch-west',
    branchName: 'West Campus',
    role: 'Student',
    status: 'Active',
    photoAttached: true,
    submittedFields: {
      'Full Name': 'Alex Johnson',
      'Email Address': 'alex.johnson@kivora.edu.ng',
      'Phone Number': '+234 801 234 5678',
      'Student / Employee ID': 'KIV-2026-0891',
      'National ID (NIN)': 'NIN-99482710492',
    },
    joinedAt: DateTime(now.year, now.month - 2, 12),
  );

  members['usr-002'] = MemberProfileModel(
    memberId: 'usr-002',
    name: 'Michael Brown',
    email: 'michael.brown@kivora.edu.ng',
    phone: '+234 802 345 6789',
    branchId: 'branch-west',
    branchName: 'West Campus',
    role: 'Teacher',
    status: 'Active',
    photoAttached: true,
    submittedFields: {
      'full_name': 'Michael Brown',
      'email': 'michael.brown@kivora.edu.ng',
      'phone': '+234 802 345 6789',
      'student_id': 'STAFF-042',
    },
    joinedAt: DateTime(now.year, now.month - 3, 5),
  );

  members['usr-003'] = MemberProfileModel(
    memberId: 'usr-003',
    name: 'Emily Davis',
    email: 'emily.davis@kivora.edu.ng',
    phone: '+234 803 456 7890',
    branchId: 'branch-west',
    branchName: 'West Campus',
    role: 'Staff',
    status: 'Active',
    photoAttached: true,
    submittedFields: {
      'full_name': 'Emily Davis',
      'email': 'emily.davis@kivora.edu.ng',
      'phone': '+234 803 456 7890',
      'student_id': 'STAFF-088',
    },
    joinedAt: DateTime(now.year, now.month - 1, 20),
  );

  // Demo Attendance Records
  attendanceRecords.addAll([
    AttendanceRecordModel(
      id: 'att-101',
      memberId: 'usr-001',
      memberName: 'Alex Johnson',
      memberEmail: 'alex.johnson@kivora.edu.ng',
      branchId: 'branch-west',
      signInTime: DateTime(now.year, now.month, now.day, 8, 14),
      verificationMethod: 'Biometric (Fingerprint)',
    ),
    AttendanceRecordModel(
      id: 'att-102',
      memberId: 'usr-002',
      memberName: 'Michael Brown',
      memberEmail: 'michael.brown@kivora.edu.ng',
      branchId: 'branch-west',
      signInTime: DateTime(now.year, now.month, now.day, 8, 22),
      verificationMethod: 'GPS Geofence',
    ),
    AttendanceRecordModel(
      id: 'att-103',
      memberId: 'usr-003',
      memberName: 'Emily Davis',
      memberEmail: 'emily.davis@kivora.edu.ng',
      branchId: 'branch-west',
      signInTime: DateTime(now.year, now.month, now.day, 8, 30),
      verificationMethod: 'Wi-Fi Network',
    ),
  ]);

  // Demo Pending Applications
  applications.add(
    MembershipApplicationModel(
      id: 'app-001',
      userId: 'usr-david',
      userName: 'David Wilson',
      userEmail: 'david.wilson@kivora.edu.ng',
      branchId: 'branch-west',
      branchName: 'West Campus',
      inviteCode: 'WEST-2026',
      photoAttached: true,
      submittedData: {
        'photo': 'attached',
        'full_name': 'David Wilson',
        'email': 'david.wilson@kivora.edu.ng',
        'phone': '+234 809 111 2233',
        'student_id': 'STU00456',
        'nin_id': 'NIN-1092837465',
      },
      status: 'pending',
      submittedAt: DateTime.now().subtract(const Duration(hours: 3)),
    ),
  );

  service.loadOfflineFixtures(
    branches: branches,
    inviteCodes: inviteCodes,
    idFormConfigs: idFormConfigs,
    members: members,
    attendanceRecords: attendanceRecords,
    applications: applications,
  );
}

void _seedBranchData(BranchDataService service) {
  final corrections = <CorrectionRequestItem>[];
  final notifications = <NotificationItem>[];
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  const self = PersonRef(id: BranchDataService.offlineSelfId, name: 'You');
  PersonRef p(String id, String name) => PersonRef(id: id, name: name, email: '$id@demo.kivora.local');
  corrections.addAll([
    CorrectionRequestItem(
        id: 'demo-corr-1',
        attendanceRecordId: 'demo-rec-1',
        branchId: BranchDataService.offlineAnyBranchId,
        member: self,
        originalCheckIn: day.subtract(const Duration(days: 1)).add(const Duration(hours: 8, minutes: 40)),
        proposedCheckIn: day.subtract(const Duration(days: 1)).add(const Duration(hours: 8)),
        reason: 'GPS was slow to respond',
        status: 'pending',
        createdAt: now.subtract(const Duration(hours: 20))),
    CorrectionRequestItem(
        id: 'demo-corr-2',
        attendanceRecordId: 'demo-rec-2',
        branchId: BranchDataService.offlineAnyBranchId,
        member: p('demo-kwame', 'Kwame Asante'),
        originalCheckIn: day.subtract(const Duration(days: 2)).add(const Duration(hours: 8)),
        proposedCheckOut: day.subtract(const Duration(days: 2)).add(const Duration(hours: 16)),
        reason: 'Forgot to check out',
        status: 'pending',
        createdAt: now.subtract(const Duration(days: 1))),
  ]);
  notifications.addAll([
    NotificationItem(
        id: 'demo-notif-1',
        category: 'attendance',
        title: 'Attendance Confirmed',
        body: 'Your check-in was recorded.',
        isRead: false,
        createdAt: now.subtract(const Duration(hours: 1))),
    NotificationItem(
        id: 'demo-notif-2',
        category: 'system',
        title: 'Welcome to Kivora',
        body: 'You are exploring the demo.',
        isRead: true,
        createdAt: now.subtract(const Duration(days: 2))),
  ]);

  service.loadOfflineFixtures(corrections: corrections, notifications: notifications);
}

/// Where a test account lands after signing in, by email:
/// manager/admin opens the manager dashboard (demo managers get the sample
/// branch), pending opens the application status, new opens the branch gateway,
/// and anything else signs in as a member of the sample branch.
String _offlineSignIn(String email, {required bool managerPortal}) {
  final svc = KivoraService();
  final isManager = managerPortal || email.contains('manager') || email.contains('admin');
  final isPending = email.contains('pending') ||
      svc.applications.any((a) => a.userEmail.toLowerCase() == email && a.status == 'pending');
  final hasNoBranch = email.contains('new');
  final member = svc.members.cast<MemberProfileModel?>().firstWhere(
        (m) => m?.email.toLowerCase() == email,
        orElse: () => null,
      );
  final memberBranchId =
      member?.branchId ?? svc.branches.firstWhere((b) => b.id == 'branch-west', orElse: () => svc.branches.first).id;

  if (isManager) {
    final managerBranch =
        svc.branches.cast<BranchModel?>().firstWhere((b) => b?.managerId == email, orElse: () => null) ??
            (!managerPortal && email.contains('demo')
                ? svc.branches.cast<BranchModel?>().firstWhere((b) => b?.id == 'branch-west', orElse: () => null)
                : null);
    svc.setCurrentUser(email: email, name: 'Branch Manager', role: 'manager', branchId: managerBranch?.id);
    return '/manager/dashboard';
  }
  if (isPending) {
    svc.setCurrentUser(email: email, name: 'Applicant', role: 'guest', branchId: memberBranchId);
    return '/branch/status';
  }
  if (hasNoBranch) {
    svc.setCurrentUser(email: email, name: 'New User', role: 'guest');
    return '/branch/gateway';
  }
  svc.setCurrentUser(email: email, name: member?.name ?? 'Alex Johnson', role: 'member', branchId: memberBranchId);
  return '/member/home';
}
