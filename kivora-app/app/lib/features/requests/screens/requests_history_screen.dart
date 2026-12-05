import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Member: every attendance correction they have requested, with its current
/// status and the manager's note.
class RequestsHistoryScreen extends StatefulWidget {
  const RequestsHistoryScreen({super.key});

  @override
  State<RequestsHistoryScreen> createState() => _RequestsHistoryScreenState();
}

class _RequestEntry {
  final String kind; // correction
  final String id;
  final String title;
  final String subtitle;
  final String status;
  final String? note;
  final String detail;
  final DateTime createdAt;
  const _RequestEntry({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.status,
    this.note,
    required this.detail,
    required this.createdAt,
  });
}

class _RequestsHistoryScreenState extends State<RequestsHistoryScreen> {
  int _tab = 0;
  final _data = BranchDataService();

  Future<List<_RequestEntry>> _load() async {
    final corrections = await _data.fetchMyCorrections();
    final entries = <_RequestEntry>[
      for (final c in corrections)
        _RequestEntry(
          kind: 'correction',
          id: c.id,
          title: 'Attendance Correction',
          subtitle: [
            if (c.originalCheckIn != null) kFormatShortDate(c.originalCheckIn!),
            if (c.proposedCheckIn != null) 'in → ${kFormatTime(c.proposedCheckIn!)}',
            if (c.proposedCheckOut != null) 'out → ${kFormatTime(c.proposedCheckOut!)}',
          ].join(' · '),
          status: c.status,
          note: c.decisionReason,
          detail: c.reason,
          createdAt: c.createdAt,
        ),
    ];
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  bool _visible(_RequestEntry e) => switch (_tab) {
        1 => e.status == 'pending',
        2 => e.status != 'pending',
        _ => true,
      };

  void _showDetails(_RequestEntry e) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: KivoraColors.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(e.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                KivoraStatusPill(status: e.status),
              ]),
              const SizedBox(height: 4),
              Text(e.subtitle, style: TextStyle(color: KivoraColors.textSecondary)),
              const SizedBox(height: 16),
              Text(tr('Your reason'), style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(e.detail.isEmpty ? '—' : e.detail),
              if (e.note != null && e.note!.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(tr('Manager note'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(e.note!),
              ],
              const SizedBox(height: 12),
              Text('Submitted ${kFormatDateTime(e.createdAt)}',
                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  void _newRequest() => context.push('/member/requests/correction/new');

  IconData _icon(String kind) => Icons.edit_calendar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Request History',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: KivoraColors.primary,
        foregroundColor: Colors.white,
        onPressed: _newRequest,
        icon: const Icon(Icons.add),
        label: Text(tr('Request correction')),
      ),
      body: Column(
        children: [
          KivoraFilterBar(
            labels: const ['All', 'Pending', 'Decided'],
            selected: _tab,
            onSelected: (i) => setState(() => _tab = i),
          ),
          Expanded(
            child: KivoraAsyncList<_RequestEntry>(
              load: _load,
              refreshOn: _data,
              empty: const KivoraEmptyView(
                icon: Icons.inbox_outlined,
                title: 'No requests found',
                message: 'Attendance corrections you request will appear here.',
              ),
              builder: (context, items, reload) {
                final visible = items.where(_visible).toList();
                if (visible.isEmpty) {
                  return ListView(children: const [
                    SizedBox(height: 120),
                    KivoraEmptyView(icon: Icons.filter_alt_off, title: 'Nothing in this category'),
                  ]);
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final e = visible[i];
                    return KivoraCard(
                      onTap: () => _showDetails(e),
                      child: Row(children: [
                        CircleAvatar(
                          backgroundColor: KivoraColors.primarySubtle,
                          child: Icon(_icon(e.kind), color: KivoraColors.primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(e.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(e.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        KivoraStatusPill(status: e.status),
                      ]),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
