import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';

import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/utils/greeting.dart';
import '../../../core/widgets/branch_header.dart';
import '../../../core/widgets/notification_bell.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/permissions_intro_card.dart';
import '../../../core/widgets/role_tools_card.dart';

class MemberHomeScreen extends StatefulWidget {
  const MemberHomeScreen({super.key});

  @override
  State<MemberHomeScreen> createState() => _MemberHomeScreenState();
}

class _MemberHomeScreenState extends State<MemberHomeScreen> {
  int _bottomNavIndex = 0;
  DateTime _now = DateTime.now();
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Load this member's recent attendance so today's card reflects the server.
    _loadAttendance();
    ProfileService().load().then<void>((_) {},
        onError: (Object e) => debugPrint('[Kivora] profile load failed: $e'));
    // The greeting follows the local clock while the screen is open.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _loadAttendance() async {
    try {
      await KivoraService().fetchAttendance(mineOnly: true, limit: 30);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[Kivora] Could not load attendance: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BranchHeader(actions: [
                IconButton(
                  icon: Icon(Icons.chat_bubble_outline,
                      color: KivoraColors.textPrimary),
                  tooltip: tr('Messages'),
                  onPressed: () => showMessagesMenu(context, manager: false),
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
              const SizedBox(height: 16),

              // Greeting, name & branch
              GestureDetector(
                onTap: () => context.push('/member/profile'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${greetingFor(_now)},',
                        style: TextStyle(
                            fontSize: 14, color: KivoraColors.textSecondary)),
                    Text(
                      KivoraService().currentUserName.isNotEmpty
                          ? KivoraService().currentUserName
                          : (KivoraService().currentUserEmail.isNotEmpty
                              ? KivoraService()
                                  .currentUserEmail
                                  .split('@')
                                  .first
                              : 'Member'),
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: KivoraColors.textPrimary),
                    ),
                    ListenableBuilder(
                      listenable: BranchProfileService(),
                      builder: (context, _) {
                        final branchId = KivoraService().currentBranchId;
                        final branch = branchId != null
                            ? KivoraService().getBranchById(branchId)
                            : null;
                        final name =
                            BranchProfileService().current?.shownName ??
                                branch?.name;
                        return Text(
                          name != null ? 'Student • $name' : 'Student • Member',
                          style: TextStyle(
                              fontSize: 13,
                              color: KivoraColors.primary,
                              fontWeight: FontWeight.w600),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              const PermissionsIntroCard(),

              // Inspirational Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [KivoraColors.primaryDark, KivoraColors.primary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: KivoraColors.primary.withValues(alpha: 0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                // The branch's own banner text, else the default. Updates live
                // when an admin changes it; long text wraps and is capped.
                child: ListenableBuilder(
                  listenable: BranchProfileService(),
                  builder: (context, _) {
                    final p = BranchProfileService().current;
                    final text = p != null && p.hasCustomBanner
                        ? p.banner
                        : tr(BranchProfile.defaultBanner);
                    return Text(
                      text,
                      key: const Key('home-banner-text'),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      softWrap: true,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        height: 1.3,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),

              // Pages this member may open because of their roles (live).
              const RoleToolsCard(),

              // Today's Attendance Card (Dynamically bound to real records)
              Builder(
                builder: (context) {
                  final now = DateTime.now();
                  final memberId = AuthService().currentUserId;
                  AttendanceRecordModel? todayRecord;
                  for (final r in KivoraService().attendanceRecords) {
                    if ((memberId == null || r.memberId == memberId) &&
                        r.signInTime.year == now.year &&
                        r.signInTime.month == now.month &&
                        r.signInTime.day == now.day) {
                      todayRecord = r;
                      break;
                    }
                  }

                  final isPresent = todayRecord != null;
                  String timeStr = 'Tap to complete today\'s verification';
                  if (todayRecord != null) {
                    final rawHour = todayRecord.signInTime.hour % 12 == 0
                        ? 12
                        : todayRecord.signInTime.hour % 12;
                    final hour = rawHour.toString().padLeft(2, '0');
                    final min = todayRecord.signInTime.minute
                        .toString()
                        .padLeft(2, '0');
                    final ampm =
                        todayRecord.signInTime.hour >= 12 ? 'PM' : 'AM';
                    final review = todayRecord.verificationStatus == 'passed'
                        ? 'Verified'
                        : 'Pending review';
                    timeStr = 'Checked in $hour:$min $ampm • $review';
                  }

                  return GestureDetector(
                    onTap: () {
                      if (isPresent) {
                        context.push('/member/attendance/history');
                      } else {
                        context.push('/member/attendance/check-in');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: KivoraColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: KivoraColors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isPresent
                                  ? KivoraColors.successSurface
                                  : KivoraColors.warningSurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              isPresent ? Icons.check_circle : Icons.schedule,
                              color: isPresent
                                  ? KivoraColors.success
                                  : KivoraColors.warning,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Today's Attendance",
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: KivoraColors.textSecondary)),
                                const SizedBox(height: 2),
                                Text(
                                  isPresent ? "Present" : "Not Checked In",
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: KivoraColors.textPrimary),
                                ),
                                Text(
                                  timeStr,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isPresent
                                        ? KivoraColors.success
                                        : KivoraColors.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right,
                              color: KivoraColors.textMuted),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),

              // Quick Actions Grid Header & Link
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(tr('Quick Actions'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: KivoraColors.textPrimary)),
                  ),
                  TextButton(
                    onPressed: () => context.push('/member/search'),
                    child: Text(tr('View All'),
                        style: TextStyle(
                            fontSize: 13,
                            color: KivoraColors.primary,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // 2x3 Quick Actions Grid
              LayoutBuilder(
                  builder: (context, constraints) => GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        // Taller tiles on narrow phones so the label always fits.
                        childAspectRatio:
                            constraints.maxWidth < 340 ? 1.1 : 1.4,
                        children: [
                          _QuickActionCard(
                            title: 'Check In',
                            icon: Icons.fingerprint,
                            color: KivoraColors.primary,
                            onTap: () =>
                                context.push('/member/attendance/check-in'),
                          ),
                          _QuickActionCard(
                            title: 'My Schedule',
                            icon: Icons.calendar_today_outlined,
                            color: Colors.blue,
                            onTap: () => context.push('/member/schedule'),
                          ),
                          _QuickActionCard(
                            title: 'Attendance History',
                            icon: Icons.access_time,
                            color: Colors.teal,
                            onTap: () =>
                                context.push('/member/attendance/history'),
                          ),
                          _QuickActionCard(
                            title: 'Digital ID Card',
                            icon: Icons.badge_outlined,
                            color: Colors.indigo,
                            onTap: () => context.push('/member/digital-id'),
                          ),
                          _QuickActionCard(
                            title: 'Members',
                            icon: Icons.groups_outlined,
                            color: Colors.orange,
                            onTap: () => context.push('/member/members'),
                          ),
                          _QuickActionCard(
                            title: 'Timetable',
                            icon: Icons.view_week_outlined,
                            color: Colors.cyan,
                            onTap: () => context.push('/member/timetable'),
                          ),
                          // Same destinations as the message icon at the top (branch chat
                          // and announcements).
                          _QuickActionCard(
                            title: tr('Messages'),
                            icon: Icons.forum_outlined,
                            color: Colors.green,
                            onTap: () =>
                                showMessagesMenu(context, manager: false),
                          ),
                          _QuickActionCard(
                            title: 'Message an admin',
                            icon: Icons.mail_outline,
                            color: Colors.purple,
                            onTap: () => context.push('/messages'),
                          ),
                        ],
                      )),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _bottomNavIndex,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: KivoraColors.primary,
        unselectedItemColor: KivoraColors.textMuted,
        onTap: (index) {
          setState(() => _bottomNavIndex = index);
          if (index == 0) context.go('/member/home');
          if (index == 1) context.push('/member/schedule');
          if (index == 2) context.push('/member/attendance/history');
          if (index == 3) context.push('/member/profile');
        },
        items: [
          BottomNavigationBarItem(
              icon: const Icon(Icons.home), label: tr('Home')),
          BottomNavigationBarItem(
              icon: const Icon(Icons.calendar_month), label: tr('Schedule')),
          BottomNavigationBarItem(
              icon: const Icon(Icons.history), label: tr('History')),
          BottomNavigationBarItem(
              icon: const Icon(Icons.person), label: tr('Profile')),
        ],
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: KivoraColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: KivoraColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: KivoraColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
