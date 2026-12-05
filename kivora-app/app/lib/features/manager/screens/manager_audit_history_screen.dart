import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: the branch audit trail - who did what, and when. Entries are
/// written by the server for reviews and by the app for manager actions.
class ManagerAuditHistoryScreen extends StatefulWidget {
  const ManagerAuditHistoryScreen({super.key});

  @override
  State<ManagerAuditHistoryScreen> createState() => _ManagerAuditHistoryScreenState();
}

class _ManagerAuditHistoryScreenState extends State<ManagerAuditHistoryScreen> {
  int _filter = 0; // All, Admins, Members, Requests

  static const _groups = [null, 'admins', 'members', 'requests'];
  static const _icons = {
    'admins': Icons.admin_panel_settings_outlined,
    'members': Icons.people_outline,
    'requests': Icons.assignment_outlined,
  };

  String _detail(AuditLogItem a) {
    final parts = <String>[];
    for (final e in a.changes.entries) {
      final v = e.value;
      if (v == null || (v is String && v.isEmpty) || v is Map) continue;
      parts.add('${e.key.replaceAll('_', ' ')}: ${v is List ? v.join(', ') : v}');
      if (parts.length == 3) break;
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Audit History',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : Column(children: [
              KivoraFilterBar(
                labels: const ['All', 'Admins', 'Members', 'Requests'],
                selected: _filter,
                onSelected: (i) => setState(() => _filter = i),
              ),
              Expanded(
                child: KivoraAsyncList<AuditLogItem>(
                  load: () => data.fetchAuditLogs(branchId),
                  refreshOn: data,
                  empty: const KivoraEmptyView(
                    icon: Icons.history,
                    title: 'No activity yet',
                    message: 'Approvals, setting changes and other manager actions are recorded here.',
                  ),
                  builder: (context, all, reload) {
                    final g = _groups[_filter];
                    final items = g == null ? all : all.where((a) => a.group == g).toList();
                    if (items.isEmpty) {
                      return const KivoraEmptyView(icon: Icons.filter_alt_off, title: 'Nothing in this category');
                    }
                    return RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final a = items[i];
                          final detail = _detail(a);
                          return KivoraCard(
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              CircleAvatar(
                                backgroundColor: KivoraColors.primarySubtle,
                                child: Icon(_icons[a.group] ?? Icons.history, color: KivoraColors.primary, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(a.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text('${a.actorName} · ${kFormatDateTime(a.createdAt)}',
                                      style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                                  if (detail.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(detail, style: const TextStyle(fontSize: 12.5)),
                                    ),
                                ]),
                              ),
                            ]),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ]),
    );
  }
}
