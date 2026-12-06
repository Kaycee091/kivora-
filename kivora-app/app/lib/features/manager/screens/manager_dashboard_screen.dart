import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/utils/greeting.dart';
import '../../../core/widgets/branch_header.dart';
import '../../../core/widgets/notification_bell.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/permissions_intro_card.dart';
import '../widgets/manager_shortcuts.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/services/invite_link.dart';

class ManagerDashboardScreen extends StatefulWidget {
  const ManagerDashboardScreen({super.key});

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  int _bottomNavIndex = 0;
  bool _isLoadingBranch = false;
  DateTime _now = DateTime.now();
  Timer? _clock;
  Future<BranchStats>? _today;

  /// Today's check-ins: the same figures as the Today page it opens.
  void _loadToday() {
    final b = KivoraService().currentBranchId;
    final day = DateUtils.dateOnly(DateTime.now());
    _today =
        b == null ? null : BranchDataService().fetchBranchStats(b, from: day, to: day.add(const Duration(days: 1)));
  }

  void _onBranchData() {
    if (mounted) setState(_loadToday);
  }

  @override
  void initState() {
    super.initState();
    _loadToday();
    BranchDataService().addListener(_onBranchData);
    _loadCurrentBranch();
    ProfileService().load().then<void>((_) {}, onError: (Object e) => debugPrint('[Kivora] profile load failed: $e'));
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    BranchDataService().removeListener(_onBranchData);
    super.dispose();
  }

  Future<void> _loadCurrentBranch() async {
    setState(() => _isLoadingBranch = true);
    try {
      if (KivoraService().currentBranchId == null) {
        await KivoraService().fetchCurrentBranch();
      }
      final bId = KivoraService().currentBranchId;
      if (bId != null) {
        await Future.wait([
          KivoraService().fetchBranchMembers(bId),
          KivoraService().fetchApplicationsForBranch(bId),
          KivoraService().fetchAttendance(branchId: bId, limit: 500),
        ]);
      }
    } catch (e) {
      debugPrint('Dashboard branch fetch note: $e');
    }
    if (mounted) {
      setState(() {
        _isLoadingBranch = false;
        _loadToday();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BranchHeader(actions: [
                IconButton(
                  icon: Icon(Icons.chat_bubble_outline, color: KivoraColors.textPrimary),
                  tooltip: tr('Messages'),
                  onPressed: () => showMessagesMenu(context, manager: true),
                ),
                const NotificationBell(),
                GestureDetector(
                  onTap: () => context.push('/member/profile'),
                  child: ListenableBuilder(
                    listenable: ProfileService(),
                    builder: (context, _) {
                      final p = ProfileService().profile;
                      return KivoraAvatar(
                        name: p?.fullName ?? KivoraService().currentUserName,
                        imageUrl: p?.avatarUrl,
                        radius: 18,
                      );
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 20),

              // Greeting & Branch Identity
              Text(
                '${greetingFor(_now)},',
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
              ),
              Text(
                KivoraService().currentUserName.isNotEmpty ? KivoraService().currentUserName : 'Branch Manager',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              Builder(
                builder: (context) {
                  if (_isLoadingBranch) {
                    return Padding(
                      padding: EdgeInsets.symmetric(vertical: 4.0),
                      child: Text(tr('Loading branch details...'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                    );
                  }
                  final branchId = KivoraService().currentBranchId;
                  final branch = branchId != null ? KivoraService().getBranchById(branchId) : null;
                  final displayBranch = branch != null ? '${branch.name} Branch' : 'No branch assigned';
                  final inviteCode = branch?.inviteCode ?? '';

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayBranch,
                        style: TextStyle(
                          fontSize: 12,
                          color: branch != null ? KivoraColors.primary : KivoraColors.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (branch != null && inviteCode.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: KivoraColors.primarySubtle,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: KivoraColors.primaryLight),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.vpn_key_outlined, size: 13, color: KivoraColors.primary),
                              const SizedBox(width: 6),
                              Text(
                                'Invite Code: $inviteCode',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: KivoraColors.primaryDark,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Builder(
                                builder: (btn) => InkWell(
                                  key: const Key('dashboard-share-invite'),
                                  onTap: () => InviteLink.share(btn, inviteCode, branchName: branch.name),
                                  child: Tooltip(
                                    message: 'Share invite',
                                    child: Icon(Icons.share, size: 15, color: KivoraColors.primary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),

              const SizedBox(height: 16),

              // If No Branch Assigned, Show Actionable Setup Banner
              Builder(
                builder: (context) {
                  final branchId = KivoraService().currentBranchId;
                  final branch = branchId != null ? KivoraService().getBranchById(branchId) : null;
                  if (branch != null) return const SizedBox.shrink();

                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 20),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: KivoraColors.primarySubtle,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: KivoraColors.primaryLight),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: KivoraColors.primaryLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.add_business_outlined, color: KivoraColors.primary, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Establish Your Branch'),
                                style: TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tr('Create a branch to start registering members and tracking verified attendance.'),
                                style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary),
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: () => context.push('/manager/branch/new'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: KivoraColors.primary,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  elevation: 0,
                                ),
                                child: Text(
                                  tr('Create Branch'),
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              const PermissionsIntroCard(),

              // KPI Summary Cards
              Row(
                children: [
                  Expanded(
                    child: _buildMetricCard(
                      title: 'Registered Members',
                      route: '/manager/members',
                      count: KivoraService().members.length.toString(),
                      icon: Icons.people_outline,
                      color: KivoraColors.primary,
                      bg: KivoraColors.primarySubtle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildMetricCard(
                      title: 'Verified Logs',
                      route: '/manager/attendance/logs',
                      count: KivoraService()
                          .attendanceRecords
                          .where(
                              (r) => r.branchId == KivoraService().currentBranchId && r.verificationStatus == 'passed')
                          .length
                          .toString(),
                      icon: Icons.verified_outlined,
                      color: const Color(0xFF6366F1),
                      bg: const Color(0xFF6366F1).withValues(alpha: 0.14),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: _buildMetricCard(
                      title: 'Pending Approvals',
                      route: '/manager/requests/membership',
                      count: KivoraService().applications.where((a) => a.status == 'pending').length.toString(),
                      icon: Icons.pending_actions_outlined,
                      color: KivoraColors.warning,
                      bg: KivoraColors.warningSurface,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FutureBuilder<BranchStats>(
                      future: _today,
                      builder: (context, snap) => _buildMetricCard(
                        title: 'Checked In Today',
                        route: '/manager/attendance/overview',
                        count: snap.hasData ? '${snap.data!.uniqueAttendees} / ${snap.data!.activeMembers}' : '–',
                        icon: Icons.how_to_reg_outlined,
                        color: KivoraColors.success,
                        bg: KivoraColors.successSurface,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              if (KivoraService().currentBranchId != null) ...[
                ManagerShortcuts(branchId: KivoraService().currentBranchId!),
                const SizedBox(height: 24),
              ],

              // Fast Action Operations
              Text(
                tr('Manager Actions'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 14),

              _buildActionTile(
                icon: Icons.person_add_outlined,
                title: 'Review Membership Applications',
                subtitle: 'Approve or reject prospective branch members',
                onTap: () => context.push('/manager/requests/membership'),
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.badge_outlined,
                title: 'ID Form Configuration',
                subtitle: 'Customize membership fields and required ID uploads',
                onTap: () {
                  final branchId = KivoraService().currentBranchId;
                  context.push('/manager/settings/id-form', extra: {'branchId': branchId});
                },
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.qr_code_scanner_outlined,
                title: 'Generate Branch Invite Code',
                subtitle: 'Create onboarding codes for students or staff',
                onTap: () {
                  final branchId = KivoraService().currentBranchId;
                  context.push('/manager/invites/generate', extra: {'branchId': branchId});
                },
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.history_toggle_off,
                title: 'Attendance Sign-In Logs',
                subtitle: 'Review immutable timestamps and verification modalities',
                onTap: () => context.push('/manager/attendance/logs'),
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.security,
                title: 'Delegated Roles & Permissions',
                subtitle: 'Manage administrative privileges and access levels',
                onTap: () => context.push('/manager/settings/roles'),
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.domain,
                title: 'Branch Workspace Details',
                subtitle: 'View branch address, contact info, and settings',
                onTap: () {
                  final branchId = KivoraService().currentBranchId;
                  context.push('/member/branch', extra: {'branchId': branchId});
                },
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.mail_outline,
                title: 'Personal Messages',
                subtitle: 'Private conversations with members',
                onTap: () => context.push('/messages'),
              ),
              const SizedBox(height: 10),

              _buildActionTile(
                icon: Icons.tune,
                title: 'Settings',
                subtitle: 'Branch customization, attendance verification, roles and more',
                onTap: () => context.push('/manager/settings'),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _bottomNavIndex,
        selectedItemColor: KivoraColors.primary,
        unselectedItemColor: KivoraColors.textMuted,
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          setState(() => _bottomNavIndex = index);
          if (index == 1) context.push('/manager/members');
          if (index == 2) context.push('/manager/attendance/logs');
          if (index == 3) context.push('/manager/settings');
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.dashboard_outlined), label: 'Dashboard'),
          BottomNavigationBarItem(icon: Icon(Icons.people_outline), label: 'Members'),
          BottomNavigationBarItem(icon: Icon(Icons.fact_check_outlined), label: 'Attendance'),
          BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String count,
    required IconData icon,
    required Color color,
    required Color bg,
    required String route,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(route),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: KivoraColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: KivoraColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(height: 12),
              Text(
                count,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 2),
              Row(children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: KivoraColors.textMuted),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: KivoraColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: KivoraColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: KivoraColors.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: KivoraColors.primary, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: KivoraColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: KivoraColors.textMuted),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, size: 13, color: KivoraColors.borderStrong),
          ],
        ),
      ),
    );
  }
}
