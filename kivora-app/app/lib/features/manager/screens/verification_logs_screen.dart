import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: every verification factor recorded with attendance in the branch
/// (biometric, GPS, network), with the outcome and any failure reason.
class VerificationLogsScreen extends StatefulWidget {
  const VerificationLogsScreen({super.key});

  @override
  State<VerificationLogsScreen> createState() => _VerificationLogsScreenState();
}

class _VerificationLogsScreenState extends State<VerificationLogsScreen> {
  int _filter = 0; // All, Biometric, GPS, Wi-Fi (network)
  bool _issuesOnly = false;

  static const _factors = [null, 'biometric', 'gps', 'network'];
  static const _labels = {'biometric': 'Biometric', 'gps': 'GPS', 'network': 'Wi-Fi / Network'};
  static const _icons = {'biometric': Icons.fingerprint, 'gps': Icons.location_on_outlined, 'network': Icons.wifi};

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Verification Logs',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : Column(children: [
              KivoraFilterBar(
                labels: const ['All', 'Biometric', 'GPS', 'Wi-Fi'],
                selected: _filter,
                onSelected: (i) => setState(() => _filter = i),
              ),
              SwitchListTile(
                dense: true,
                tileColor: Colors.white,
                activeColor: KivoraColors.primary,
                title: Text(tr('Show only failed or flagged checks')),
                value: _issuesOnly,
                onChanged: (v) => setState(() => _issuesOnly = v),
              ),
              Expanded(
                child: KivoraAsyncList<VerificationLogItem>(
                  load: () => data.fetchVerificationLogs(branchId),
                  refreshOn: data,
                  empty: const KivoraEmptyView(
                    icon: Icons.verified_user_outlined,
                    title: 'No verification logs yet',
                    message: 'Each check-in records its biometric, GPS and network results here.',
                  ),
                  builder: (context, all, reload) {
                    final factor = _factors[_filter];
                    final items = all
                        .where((l) => factor == null || l.factor == factor)
                        .where((l) => !_issuesOnly || l.result != 'passed')
                        .toList();
                    if (items.isEmpty) {
                      return const KivoraEmptyView(icon: Icons.filter_alt_off, title: 'Nothing matches these filters');
                    }
                    return RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final l = items[i];
                          return InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: l.attendanceRecordId == null
                                ? null
                                : () => context.push('/member/attendance/records/${l.attendanceRecordId}'),
                            child: KivoraCard(
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                CircleAvatar(
                                  backgroundColor: KivoraColors.primarySubtle,
                                  child: Icon(_icons[l.factor] ?? Icons.verified_user_outlined,
                                      color: KivoraColors.primary, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(l.member.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    Text('${_labels[l.factor] ?? l.factor} · ${kFormatDateTime(l.createdAt)}',
                                        style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                                    if (l.failureReason != null && l.failureReason!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(l.failureReason!, style: const TextStyle(fontSize: 12.5)),
                                      ),
                                  ]),
                                ),
                                KivoraStatusPill(status: l.result),
                              ]),
                            ),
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
