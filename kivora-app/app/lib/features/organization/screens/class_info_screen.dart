import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Class information (M23): overview, upcoming sessions and attendance.
class ClassInfoScreen extends StatefulWidget {
  final String classId;
  const ClassInfoScreen({super.key, required this.classId});

  @override
  State<ClassInfoScreen> createState() => _ClassInfoScreenState();
}

class _ClassInfoScreenState extends State<ClassInfoScreen> {
  final _data = BranchDataService();
  late Future<ClassItem?> _class;

  @override
  void initState() {
    super.initState();
    _class = _data.fetchClass(widget.classId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Class Information',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/schedule')),
      body: FutureBuilder<ClassItem?>(
        future: _class,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const KivoraLoadingView();
          if (snap.hasError) {
            return KivoraErrorView(
              message: kErrorText(snap.error!),
              onRetry: () => setState(() => _class = _data.fetchClass(widget.classId)),
            );
          }
          final c = snap.data;
          if (c == null) {
            return const KivoraEmptyView(icon: Icons.class_outlined, title: 'Class not found');
          }
          return DefaultTabController(
            length: 3,
            child: Column(children: [
              Container(
                width: double.infinity,
                color: KivoraColors.surface,
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  if (c.departmentName != null)
                    Text(c.departmentName!, style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                  TabBar(
                    labelColor: KivoraColors.primary,
                    indicatorColor: KivoraColors.primary,
                    unselectedLabelColor: KivoraColors.textSecondary,
                    tabs: [Tab(text: 'Overview'), Tab(text: 'Schedule'), Tab(text: 'Attendance')],
                  ),
                ]),
              ),
              Expanded(
                child: TabBarView(children: [
                  ListView(padding: const EdgeInsets.all(20), children: [
                    KivoraCard(
                      child: Column(children: [
                        KivoraInfoRow(icon: Icons.class_outlined, label: 'Class', value: c.name),
                        KivoraInfoRow(icon: Icons.meeting_room_outlined, label: 'Room', value: c.room ?? 'Not set'),
                        KivoraInfoRow(
                            icon: Icons.account_tree_outlined,
                            label: 'Department',
                            value: c.departmentName ?? 'Not set'),
                        KivoraInfoRow(
                            icon: Icons.person_outline, label: 'Instructor', value: c.instructorName ?? 'Not assigned'),
                      ]),
                    ),
                  ]),
                  KivoraAsyncList<SessionItem>(
                    load: () => _data.fetchSessions(c.branchId,
                        classId: c.id, from: DateTime.now().subtract(const Duration(days: 1))),
                    refreshOn: _data,
                    empty: const KivoraEmptyView(
                        icon: Icons.event_busy,
                        title: 'No upcoming sessions',
                        message: 'Sessions for this class will appear here.'),
                    builder: (context, items, _) => ListView.separated(
                      padding: const EdgeInsets.all(20),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final s = items[i];
                        return KivoraCard(
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(kFormatDate(s.startTime), style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text(
                                    '${kFormatTime(s.startTime)} – ${kFormatTime(s.endTime)}'
                                    '${(s.room ?? c.room) != null ? ' · ${s.room ?? c.room}' : ''}',
                                    style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                              ]),
                            ),
                            KivoraStatusPill(status: s.status),
                          ]),
                        );
                      },
                    ),
                  ),
                  KivoraAsyncList<MapEntry<PersonRef, int>>(
                    load: () => _data.fetchClassAttendees(c.id),
                    empty: const KivoraEmptyView(
                      icon: Icons.groups_outlined,
                      title: 'No attendance yet',
                      message: 'People who attend this class\'s sessions are listed here.',
                    ),
                    builder: (context, items, _) => ListView.separated(
                      padding: const EdgeInsets.all(20),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => KivoraCard(
                        child: Row(children: [
                          KivoraAvatar(name: items[i].key.name, radius: 18),
                          const SizedBox(width: 12),
                          Expanded(child: Text(items[i].key.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Text('${items[i].value} session${items[i].value == 1 ? '' : 's'}',
                              style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                        ]),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}
