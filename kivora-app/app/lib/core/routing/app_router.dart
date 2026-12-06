import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/kivora_service.dart';
import '../../core/services/invite_link.dart';
import '../../core/services/permission_service.dart';

// Authentication
import '../../features/authentication/screens/welcome_screen.dart';
import '../../features/authentication/screens/sign_in_screen.dart';
import '../../features/authentication/screens/register_screen.dart';
import '../../features/authentication/screens/email_verification_screen.dart';

// Member: Home, Notifications & Quick Actions
import '../../features/home/screens/member_home_screen.dart';
import '../../features/home/screens/notifications_screen.dart';
import '../../features/verification/screens/my_verifications_screen.dart';
import '../../features/verification/screens/verification_sessions_screen.dart';
import '../services/verification_session_service.dart' show CheckInTarget;
import '../../features/home/screens/announcements_screen.dart';
import '../../features/home/screens/quick_actions_screen.dart';

// Member: Attendance
import '../../features/attendance/screens/check_in_screen.dart';
import '../../features/attendance/screens/gps_verification_screen.dart';
import '../../features/attendance/screens/biometric_verification_screen.dart';
import '../../features/attendance/screens/verification_result_screen.dart';
import '../../features/attendance/screens/attendance_history_screen.dart';
import '../../features/attendance/screens/attendance_record_detail_screen.dart';
import '../../features/attendance/screens/attendance_totals_screen.dart';

// Member: Schedule
import '../../features/schedule/screens/schedule_calendar_screen.dart';

// Member: Organization
import '../../features/organization/screens/class_info_screen.dart';
import '../../features/organization/screens/teaching_assignments_screen.dart';

// Member: Branch
import '../../features/branch/screens/branch_selection_screen.dart';
import '../../features/branch/screens/branch_preview_screen.dart';
import '../../features/branch/screens/join_request_status_screen.dart';
import '../../features/branch/screens/branch_info_screen.dart';
import '../../features/branch/screens/request_to_join_screen.dart';

// Member: Profile
import '../../features/profile/screens/member_profile_screen.dart';
import '../../features/profile/screens/edit_profile_screen.dart';
import '../../features/profile/screens/digital_id_screen.dart';
import '../../features/profile/screens/profile_setup_screen.dart';

// Member: Requests
import '../../features/requests/screens/attendance_correction_screen.dart';
import '../../features/requests/screens/requests_history_screen.dart';

// Member: Settings
import '../../features/settings/screens/app_settings_screen.dart';
import '../../features/settings/screens/security_settings_screen.dart';
import '../../features/settings/screens/device_permissions_screen.dart';
import '../../features/settings/screens/help_support_screen.dart';
import '../../features/settings/screens/privacy_policy_screen.dart';
import '../../features/settings/screens/notification_settings_screen.dart';

// Manager: Auth & Onboarding
import '../../features/manager/screens/manager_sign_in_screen.dart';
import '../../features/manager/screens/manager_verify_email_screen.dart';
import '../../features/manager/screens/manager_branch_gateway_screen.dart';
import '../../features/manager/screens/create_branch_details_screen.dart';
import '../../features/manager/screens/branch_created_success_screen.dart';

// Manager: Main Screens
import '../../features/manager/screens/manager_dashboard_screen.dart';
import '../../features/manager/screens/manager_members_list_screen.dart';
import '../../features/manager/screens/manager_member_detail_screen.dart';
import '../../features/manager/screens/document_review_screen.dart';
import '../../features/manager/screens/membership_approval_screen.dart';
import '../../features/manager/screens/generate_invite_code_screen.dart';
import '../../features/manager/screens/manager_attendance_logs_screen.dart';
import '../../features/manager/screens/send_announcement_screen.dart';
import '../../features/manager/screens/manager_schedule_management_screen.dart';
import '../../features/manager/screens/manager_reports_screen.dart';
import '../../features/manager/screens/branch_location_screen.dart';
import '../../features/manager/screens/identification_form_settings_screen.dart';
import '../../features/manager/screens/role_permissions_screen.dart';
import '../../features/manager/screens/verification_logs_screen.dart';
import '../../features/manager/screens/manager_audit_history_screen.dart';
import '../../features/manager/screens/members_overview_screen.dart';
import '../../features/manager/screens/attendance_overview_screen.dart';

// Manager: BM25–BM27
import '../../features/manager/screens/manager_corrections_screen.dart';
import '../../features/manager/screens/create_edit_role_screen.dart';

// Manager: Extra
import '../../features/manager/screens/manager_settings_screen.dart';
import '../../features/manager/screens/report_detail_screen.dart';
import '../../features/settings/screens/about_screen.dart';
import '../../features/settings/screens/membership_account_screen.dart';
import '../../features/branch/screens/membership_ended_screen.dart';

// Chat, personal messages and the member directory
import '../../features/chat/screens/branch_chat_screen.dart';
import '../../features/chat/screens/messages_screen.dart';
import '../../features/members/screens/member_directory_screen.dart';
import '../../features/manager/screens/attendance_verification_settings_screen.dart';
import '../../features/manager/screens/branch_customization_screen.dart';
import '../../features/manager/screens/id_verify_screen.dart';
import '../../features/schedule/screens/timetable_screen.dart';

// ─────────────────────────────────────────────────────────────────
/// Management pages a member may open because of a role permission.
bool delegatedManagerPath(String path, bool Function(String) has) {
  final ids = has(Perm.viewMemberIds), remove = has(Perm.removeMembers);
  if (RegExp(r'^/manager/members/[^/]+$').hasMatch(path) && path != '/manager/members/overview') return ids || remove;
  if (path == '/manager/members') return ids || remove;
  if (path == '/manager/id-verify') return ids;
  if (path == '/manager/check-ins' || path == '/manager/verification-sessions' || path == '/manager/schedules') {
    return has(Perm.createSession);
  }
  if (path == '/manager/announcements/new') return has(Perm.createAnnouncement);
  if (path == '/manager/settings/roles' || path == '/manager/roles/edit') return has(Perm.manageRoles);
  return false;
}

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  // Permissions too: a removed role closes its pages straight away.
  refreshListenable: Listenable.merge([KivoraService(), PermissionService()]),
  redirect: (BuildContext context, GoRouterState state) {
    final path = state.uri.path;
    final kivoraService = KivoraService();

    // Invite link (kivora://app/join?code=… or #/join?code=…): keep the code
    // through sign-up / sign-in, then open the join page with it. The link
    // never grants membership by itself.
    if (path == '/join') {
      final code = InviteLink.clean(state.uri.queryParameters['code']);
      if (code != null) unawaited(InviteLink.remember(code));
      if (kivoraService.isAuthLoading) return null;
      if (!kivoraService.isAuthenticated) return '/welcome';
      return '/branch/discover';
    }

    // 0. Handle authentication loading before making routing decisions.
    // Prevents race conditions during startup or page refresh from triggering premature redirects.
    if (kivoraService.isAuthLoading) {
      return null;
    }

    final isAuth = kivoraService.isAuthenticated;

    // Public auth and landing routes
    final isWelcome = path == '/welcome';
    final isSignInOrRegister = path == '/auth/sign-in' ||
        path == '/sign-in' ||
        path == '/auth/register' ||
        path == '/register' ||
        path == '/manager/sign-in';

    final isPublic = isWelcome || isSignInOrRegister;
    final isVerify = path == '/auth/verify-email' || path == '/manager/verify-email';

    // 1. Unauthenticated users cannot access protected routes
    if (!isAuth) {
      if (path == '/') return '/welcome';
      if (isPublic || isVerify) return null;
      return path.startsWith('/manager') ? '/manager/sign-in' : '/welcome';
    }

    // 2. Authenticated users:
    // If email is not verified, require verification
    if (!kivoraService.isEmailVerified && !isVerify) {
      final emailParam = Uri.encodeComponent(kivoraService.currentUserEmail);
      return '/auth/verify-email?email=$emailParam';
    }

    // 3. Welcome route is intentionally accessible even with an existing session.
    // Do not automatically redirect a user away from /welcome merely because they have an active session.
    if (isWelcome) {
      return null;
    }

    // 4. Root path ('/') or sign-in / registration routes for authenticated users:
    // Route users according to their actual account status and active branch assignment.
    if (path == '/' || isSignInOrRegister) {
      if (kivoraService.isManagerOrAdmin) {
        return '/manager/dashboard';
      }
      if (kivoraService.membershipStatus == 'removed') return '/branch/removed';
      if (kivoraService.membershipStatus == 'pending' || kivoraService.membershipStatus == 'rejected') {
        return '/branch/status';
      }
      if (kivoraService.currentRole == 'member' &&
          kivoraService.membershipStatus == 'approved' &&
          kivoraService.currentBranchId != null) {
        return '/member/home';
      }
      if (InviteLink.pendingCode != null) return '/branch/discover';
      return '/branch/gateway';
    }

    // Signed in with an invite code still waiting: use it.
    if (path == '/branch/gateway' && InviteLink.pendingCode != null && !kivoraService.isManagerOrAdmin) {
      return '/branch/discover';
    }

    // 5. Manager routes authorization:
    final isBranchCreation = path.startsWith('/manager/branch/new') || path == '/manager/branch-gateway';
    // Members given a role reach the management pages that role covers. The
    // permissions reload live when the role changes, and the server checks
    // every action again.
    final delegatedMemberRecord =
        kivoraService.membershipStatus == 'approved' && delegatedManagerPath(path, PermissionService().has);
    if (path.startsWith('/manager') && !isVerify && !isBranchCreation && !delegatedMemberRecord) {
      if (!kivoraService.isManagerOrAdmin) {
        return (kivoraService.membershipStatus == 'approved' && kivoraService.currentBranchId != null)
            ? '/member/home'
            : '/branch/gateway';
      }
    }

    // Settings, help, the notification list and request history work without
    // a branch (pending, removed or not yet a member).
    final worksWithoutBranch = path.startsWith('/member/settings') || path == '/member/notifications';

    // No longer a member (left or removed): branch pages show that message.
    if (kivoraService.membershipStatus == 'removed' &&
        !kivoraService.isManagerOrAdmin &&
        !worksWithoutBranch &&
        (path.startsWith('/member') ||
            path == '/chat' ||
            path == '/messages' ||
            path.startsWith('/messages/') ||
            path == '/announcements/new')) {
      return '/branch/removed';
    }

    // 6. Member routes authorization:
    if (path.startsWith('/member') && !worksWithoutBranch) {
      if (kivoraService.membershipStatus == 'pending' || kivoraService.membershipStatus == 'rejected') {
        return '/branch/status';
      }
      if ((kivoraService.currentRole == 'guest' ||
              kivoraService.currentBranchId == null ||
              kivoraService.membershipStatus != 'approved') &&
          path != '/member/branch') {
        return '/branch/gateway';
      }
    }

    // 7. Branch chat and personal messages need an active branch.
    if (path == '/chat' || path == '/messages' || path.startsWith('/messages/') || path == '/announcements/new') {
      final hasBranch = kivoraService.currentBranchId != null &&
          (kivoraService.isManagerOrAdmin || kivoraService.membershipStatus == 'approved');
      if (!hasBranch) return '/branch/gateway';
    }

    return null;
  },
  routes: [
    // ── Root / Welcome / Onboarding ─────────────────────────────
    GoRoute(path: '/', builder: (_, __) => const WelcomeScreen()),
    GoRoute(path: '/branch/removed', builder: (_, __) => const MembershipEndedScreen()),
    GoRoute(path: '/member/settings/account', builder: (_, __) => const MembershipAccountScreen()),
    GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen()),

    // ── Member Auth ──────────────────────────────────────────────
    GoRoute(path: '/auth/sign-in', builder: (_, __) => const SignInScreen()),
    GoRoute(path: '/auth/register', builder: (_, __) => const RegisterScreen()),
    GoRoute(
      path: '/auth/verify-email',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        final email =
            extra?['email'] as String? ?? state.uri.queryParameters['email'] ?? KivoraService().currentUserEmail;
        return EmailVerificationScreen(email: email.trim().toLowerCase());
      },
    ),
    GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
    GoRoute(path: '/sign-in', builder: (_, __) => const SignInScreen()),

    // ── Branch Selection / Join / Onboarding (BO07–BO10, M05–M08) ──
    GoRoute(path: '/branch/gateway', builder: (_, __) => const ManagerBranchGatewayScreen()),
    GoRoute(path: '/branch/discover', builder: (_, __) => const BranchSelectionScreen()),
    // Only shown for a moment while sign-in state loads; the redirect moves on.
    GoRoute(path: '/join', builder: (_, __) => const Scaffold(body: Center(child: CircularProgressIndicator()))),
    GoRoute(
      path: '/branch/preview',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        return BranchPreviewScreen(
          branchId: extra?['branchId'] as String? ?? state.uri.queryParameters['branchId'],
          inviteCode: extra?['inviteCode'] as String? ?? state.uri.queryParameters['inviteCode'],
          inviteCodeId: extra?['inviteCodeId'] as String? ?? state.uri.queryParameters['inviteCodeId'],
        );
      },
    ),
    GoRoute(path: '/branch/join', builder: (_, __) => const RequestToJoinScreen()),
    GoRoute(
      path: '/branch/status',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        return JoinRequestStatusScreen(
          branchId: extra?['branchId'] as String?,
          branchName: extra?['branchName'] as String?,
          userName: extra?['userName'] as String?,
        );
      },
    ),

    // ── Profile Setup (M06) ──────────────────────────────────────
    GoRoute(
      path: '/profile/setup',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        return ProfileSetupScreen(
          branchId: extra?['branchId'] as String?,
          branchName: extra?['branchName'] as String?,
          inviteCode: extra?['inviteCode'] as String?,
          inviteCodeId: extra?['inviteCodeId'] as String? ?? state.uri.queryParameters['inviteCodeId'],
        );
      },
    ),

    // ── Member Home (M09) ────────────────────────────────────────
    GoRoute(path: '/member/home', builder: (_, __) => const MemberHomeScreen()),

    // ── Member Attendance (M12–M21) ──────────────────────────────
    // Check-in always names a published session; without one the member sees
    // their sessions instead (there is no open-ended check-in).
    GoRoute(
        path: '/member/attendance/check-in',
        builder: (_, state) => state.extra is CheckInTarget
            ? CheckInScreen(target: state.extra as CheckInTarget)
            : const MyVerificationsScreen()),
    GoRoute(path: '/member/check-in', builder: (_, __) => const MyVerificationsScreen()),
    GoRoute(path: '/member/attendance/biometric', builder: (_, __) => const BiometricVerificationScreen()),
    GoRoute(path: '/member/attendance/gps', builder: (_, __) => const GpsVerificationScreen()),
    GoRoute(
      path: '/member/attendance/result',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return VerificationResultScreen(
          isSuccess: extra['isSuccess'] ?? true,
          status: extra['status'] ?? 'PASSED',
          result: extra['result'] as AttendanceResult?,
        );
      },
    ),
    GoRoute(path: '/member/attendance/history', builder: (_, __) => const AttendanceHistoryScreen()),
    GoRoute(
      path: '/member/attendance/records/:id',
      builder: (_, state) => AttendanceRecordDetailScreen(recordId: state.pathParameters['id']!),
    ),
    GoRoute(path: '/member/attendance/totals', builder: (_, __) => const AttendanceTotalsScreen()),

    // ── Member Schedule (M20) ────────────────────────────────────
    GoRoute(path: '/member/schedule', builder: (_, __) => const ScheduleCalendarScreen()),

    // ── Member Organization (M23–M24) ────────────────────────────
    GoRoute(path: '/member/classes/:id', builder: (_, state) => ClassInfoScreen(classId: state.pathParameters['id']!)),
    GoRoute(path: '/member/department', builder: (_, __) => const TeachingAssignmentsScreen()),

    // ── Member Branch Info (M25) ─────────────────────────────────
    GoRoute(
      path: '/member/branch',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        final branchId =
            extra?['branchId'] as String? ?? state.uri.queryParameters['branchId'] ?? KivoraService().currentBranchId;
        return BranchInfoScreen(branchId: branchId);
      },
    ),
    GoRoute(
      path: '/branch/info',
      redirect: (_, state) {
        final id = state.uri.queryParameters['branchId'];
        return id != null ? '/member/branch?branchId=$id' : '/member/branch';
      },
    ),

    // ── Member Digital ID (M22) ──────────────────────────────────
    GoRoute(path: '/member/digital-id', builder: (_, __) => const DigitalIdScreen()),

    // ── Member Requests (M26–M28) ────────────────────────────────
    GoRoute(
      path: '/member/requests/correction/new',
      builder: (_, state) => AttendanceCorrectionScreen(
        recordId:
            (state.extra as Map<String, dynamic>?)?['recordId'] as String? ?? state.uri.queryParameters['recordId'],
      ),
    ),
    GoRoute(path: '/member/requests', builder: (_, __) => const RequestsHistoryScreen()),

    // ── Member Profile (M29–M30) ─────────────────────────────────
    GoRoute(path: '/member/profile', builder: (_, __) => const MemberProfileScreen()),
    GoRoute(path: '/member/profile/edit', builder: (_, __) => const EditProfileScreen()),
    GoRoute(path: '/manager/profile/edit', redirect: (_, __) => '/member/profile/edit'),

    // ── Member Settings (M33–M36) ────────────────────────────────
    GoRoute(path: '/member/settings', builder: (_, __) => const AppSettingsScreen()),
    GoRoute(path: '/member/settings/security', builder: (_, __) => const SecuritySettingsScreen()),
    GoRoute(path: '/member/settings/permissions', builder: (_, __) => const DevicePermissionsScreen()),
    GoRoute(path: '/member/settings/help', builder: (_, __) => const HelpSupportScreen()),
    GoRoute(path: '/member/settings/privacy', builder: (_, __) => const PrivacyPolicyScreen()),
    GoRoute(path: '/member/settings/about', builder: (_, __) => const AboutKivoraScreen()),
    GoRoute(path: '/member/settings/notifications', builder: (_, __) => const NotificationSettingsScreen()),

    // ── Quick Actions & Notifications (M10–M11) ──────────────────
    GoRoute(path: '/member/notifications', builder: (_, __) => const NotificationsScreen()),
    GoRoute(path: '/member/announcements', builder: (_, __) => const AnnouncementsScreen()),
    GoRoute(path: '/member/members', builder: (_, __) => const MemberDirectoryScreen()),
    GoRoute(path: '/chat', builder: (_, __) => const BranchChatScreen()),
    // Members whose role allows it can post too; the database checks the permission.
    GoRoute(path: '/announcements/new', builder: (_, __) => const SendAnnouncementScreen()),
    GoRoute(path: '/messages', builder: (_, __) => const MessagesScreen()),
    GoRoute(
      path: '/messages/:userId',
      builder: (_, state) => ConversationScreen(
        otherUserId: state.pathParameters['userId']!,
        name: state.uri.queryParameters['name'],
      ),
    ),
    GoRoute(path: '/member/search', builder: (_, __) => const QuickActionsScreen()),

    // ── Manager Auth & Branch Creation (BM01–BM06 / BO01–BO06) ──
    GoRoute(path: '/manager/sign-in', builder: (_, __) => const ManagerSignInScreen()),
    GoRoute(
      path: '/manager/verify-email',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        final rawEmail =
            extra?['email'] as String? ?? state.uri.queryParameters['email'] ?? KivoraService().currentUserEmail;
        final email = rawEmail.trim();
        // Guard: if email cannot be resolved, send back to sign-in.
        // Do NOT substitute a dummy placeholder address.
        if (email.isEmpty) {
          return const ManagerSignInScreen();
        }
        return ManagerVerifyEmailScreen(email: email);
      },
    ),
    GoRoute(
      path: '/manager/branch/new',
      builder: (_, state) => CreateBranchDetailsScreen(initialData: state.extra as Map<String, dynamic>?),
    ),
    // The "Add Admin" step was removed; old links go back to the details step.
    GoRoute(path: '/manager/branch/new/admin', redirect: (_, __) => '/manager/branch/new'),
    GoRoute(
      path: '/manager/branch/new/success',
      builder: (_, state) => BranchCreatedSuccessScreen(branchData: state.extra as Map<String, dynamic>?),
    ),

    // ── Manager Dashboard (BM07) ─────────────────────────────────
    GoRoute(path: '/manager/dashboard', builder: (_, __) => const ManagerDashboardScreen()),

    // ── Manager Members (BM08–BM12) ──────────────────────────────
    GoRoute(path: '/manager/members', builder: (_, __) => const ManagerMembersListScreen()),
    GoRoute(path: '/manager/members/overview', builder: (_, __) => const MembersOverviewScreen()),
    GoRoute(
        path: '/manager/members/:id',
        builder: (_, state) => ManagerMemberDetailScreen(memberId: state.pathParameters['id']!)),
    GoRoute(
      path: '/manager/members/:id/documents',
      builder: (_, state) => DocumentReviewScreen(memberId: state.pathParameters['id']!),
    ),
    GoRoute(path: '/manager/requests/membership', builder: (_, __) => const MembershipApprovalScreen()),
    GoRoute(
      path: '/manager/invites/generate',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        final branchId = extra?['branchId'] as String? ?? state.uri.queryParameters['branchId'];
        return GenerateInviteCodeScreen(branchId: branchId);
      },
    ),

    // ── Manager Attendance (BM13–BM14, BM24) ─────────────────────
    GoRoute(path: '/manager/attendance/logs', builder: (_, __) => const ManagerAttendanceLogsScreen()),
    GoRoute(path: '/manager/attendance/overview', builder: (_, __) => const AttendanceOverviewScreen()),

    // ── Manager Communication (BM15, BM22) ───────────────────────
    GoRoute(
      path: '/manager/announcements/new',
      builder: (_, state) => SendAnnouncementScreen(audience: state.uri.queryParameters['audience']),
    ),

    // ── Manager Schedules (BM16) ─────────────────────────────────
    GoRoute(path: '/manager/schedules', builder: (_, __) => const ManagerScheduleManagementScreen()),

    // ── Manager Reports (BM17) ───────────────────────────────────
    GoRoute(path: '/manager/reports', builder: (_, __) => const ManagerReportsScreen()),
    GoRoute(
      path: '/manager/reports/detail',
      builder: (_, state) => ReportDetailScreen.fromQuery(state.uri.queryParameters),
    ),

    // ── Manager Settings & Roles (BM18–BM19) ─────────────────────
    // The dashboard's Settings tab and Advanced Settings are the same page.
    GoRoute(path: '/manager/settings/branch', redirect: (_, __) => '/manager/settings'),
    GoRoute(path: '/manager/settings/location', builder: (_, __) => const BranchLocationScreen()),
    GoRoute(
      path: '/manager/settings/id-form',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return IdentificationFormSettingsScreen(
          branchId: extra['branchId'] as String? ?? KivoraService().currentBranchId,
        );
      },
    ),
    GoRoute(path: '/manager/settings/roles', builder: (_, __) => const RolePermissionsScreen()),

    // ── Manager Logs (BM20–BM21) ─────────────────────────────────
    GoRoute(path: '/manager/logs/verification', builder: (_, __) => const VerificationLogsScreen()),
    GoRoute(path: '/manager/logs/audit', builder: (_, __) => const ManagerAuditHistoryScreen()),

    // ── Manager Corrections & Roles ───────────────────────────────
    GoRoute(path: '/manager/requests/corrections', builder: (_, __) => const ManagerCorrectionsScreen()),
    GoRoute(
      path: '/manager/roles/edit',
      builder: (_, state) {
        final extra = state.extra as Map<String, dynamic>?;
        return CreateEditRoleScreen(
          roleId: extra?['roleId'] as String? ?? state.uri.queryParameters['roleId'],
          copy: extra?['copy'] as bool? ?? false,
        );
      },
    ),

    // ── Manager Extra ─────────────────────────────────────────────
    GoRoute(path: '/manager/settings', builder: (_, __) => const ManagerSettingsScreen()),
    GoRoute(path: '/manager/settings/customize', builder: (_, __) => const BranchCustomizationScreen()),
    GoRoute(path: '/manager/settings/attendance', builder: (_, __) => const AttendanceVerificationSettingsScreen()),
    GoRoute(path: '/manager/timetable', builder: (_, __) => const TimetableScreen()),
    GoRoute(path: '/manager/id-verify', builder: (_, __) => const IdVerifyScreen()),
    GoRoute(path: '/manager/check-ins', builder: (_, __) => const VerificationSessionsScreen()),
    GoRoute(path: '/manager/verification-sessions', builder: (_, __) => const VerificationSessionsScreen()),
    GoRoute(path: '/member/verifications', builder: (_, __) => const MyVerificationsScreen()),
    GoRoute(path: '/member/timetable', builder: (_, __) => const TimetableScreen()),
    // Old links to the admin copies of these pages open the shared ones.
    GoRoute(path: '/manager/support', redirect: (_, __) => '/member/settings/help'),
    GoRoute(path: '/manager/privacy', redirect: (_, __) => '/member/settings/privacy'),
    GoRoute(path: '/manager/about', redirect: (_, __) => '/member/settings/about'),
    GoRoute(path: '/manager/permissions', redirect: (_, __) => '/member/settings/permissions'),
  ],
);
