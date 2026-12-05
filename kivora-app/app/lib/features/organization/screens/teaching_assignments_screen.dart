import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Teaching assignments / department (M24): classes in the member's branch,
/// with the ones they instruct listed first.
class TeachingAssignmentsScreen extends StatefulWidget {
  const TeachingAssignmentsScreen({super.key});

  @override
  State<TeachingAssignmentsScreen> createState() => _TeachingAssignmentsScreenState();
}

class _TeachingAssignmentsScreenState extends State<TeachingAssignmentsScreen> {
  int _tab = 0; // 0: assigned to me, 1: all classes

  String? get _me => AuthService().currentUserId ?? KivoraService().currentUserId;

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Teaching Assignments',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/profile')),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch yet')
          : Column(children: [
              KivoraFilterBar(
                labels: const ['Assigned to me', 'All classes'],
                selected: _tab,
                onSelected: (i) => setState(() => _tab = i),
              ),
              Expanded(
                child: KivoraAsyncList<ClassItem>(
                  load: () => data.fetchClasses(branchId),
                  refreshOn: data,
                  empty: const KivoraEmptyView(
                    icon: Icons.class_outlined,
                    title: 'No classes yet',
                    message: 'Your branch has not added any classes.',
                  ),
                  builder: (context, all, _) {
                    final items = _tab == 0 ? all.where((c) => c.instructorId == _me).toList() : all;
                    if (items.isEmpty) {
                      return const KivoraEmptyView(
                        icon: Icons.assignment_ind_outlined,
                        title: 'No classes assigned to you',
                        message: 'Classes where you are the instructor will appear here.',
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        if (i == items.length) {
                          return OutlinedButton.icon(
                            onPressed: () => context.push('/member/schedule'),
                            icon: const Icon(Icons.calendar_month_outlined),
                            label: Text(tr('View full schedule')),
                          );
                        }
                        final c = items[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => context.push('/member/classes/${c.id}'),
                          child: KivoraCard(
                            child: Row(children: [
                              CircleAvatar(
                                backgroundColor: KivoraColors.primarySubtle,
                                child: Icon(Icons.class_outlined, color: KivoraColors.primary),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text(
                                    [
                                      if (c.departmentName != null) c.departmentName!,
                                      if (c.room != null) 'Room ${c.room}',
                                      if (c.instructorName != null && c.instructorId != _me) c.instructorName!,
                                    ].join(' · '),
                                    style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary),
                                  ),
                                ]),
                              ),
                              Icon(Icons.chevron_right, color: KivoraColors.textMuted),
                            ]),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ]),
    );
  }
}
