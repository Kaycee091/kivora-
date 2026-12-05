import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class AttendanceTotalsScreen extends StatefulWidget {
  const AttendanceTotalsScreen({super.key});

  @override
  State<AttendanceTotalsScreen> createState() => _AttendanceTotalsScreenState();
}

class _AttendanceTotalsScreenState extends State<AttendanceTotalsScreen> {
  int _selectedPeriod = 0; // 0: Month, 1: Term, 2: Year
  bool _isLoading = false;
  String? _errorMessage;

  int _daysPresent = 0;
  int _daysAbsent = 0;
  int _halfDays = 0;
  int _totalSessions = 0;
  double _attendanceRate = 0.0;

  @override
  void initState() {
    super.initState();
    _loadMetrics();
  }

  /// Start of the selected period: this month, the current 4-month term
  /// (Jan–Apr, May–Aug, Sep–Dec) or this year.
  DateTime get _periodStart {
    final now = DateTime.now();
    return switch (_selectedPeriod) {
      1 => DateTime(now.year, ((now.month - 1) ~/ 4) * 4 + 1),
      2 => DateTime(now.year),
      _ => DateTime(now.year, now.month),
    };
  }

  Future<void> _loadMetrics() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final from = _periodStart;
      final records = (await KivoraService().fetchAttendance(mineOnly: true, limit: 2000))
          .where((r) => !r.signInTime.toLocal().isBefore(from))
          .toList();
      // A day counts once: present if any record that day was present or late.
      final byDay = <DateTime, List<String>>{};
      for (final r in records) {
        final t = r.signInTime.toLocal();
        byDay.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(r.status);
      }
      var present = 0, absent = 0, half = 0;
      for (final statuses in byDay.values) {
        if (statuses.any((x) => x == 'present' || x == 'late' || x == 'needs_review')) {
          present++;
        } else if (statuses.contains('half_day')) {
          half++;
        } else if (statuses.contains('absent')) {
          absent++;
        }
      }
      final counted = present + absent + half;
      if (mounted) {
        setState(() {
          _daysPresent = present;
          _daysAbsent = absent;
          _halfDays = half;
          _totalSessions = records.length;
          _attendanceRate = counted > 0 ? (present + half * 0.5) / counted : 0.0;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e is StateError ? e.message : 'Could not calculate attendance totals. Check your connection.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pctString = '${(_attendanceRate * 100).round()}%';

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Attendance Totals'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: KivoraColors.primary))
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.cloud_off, size: 48, color: KivoraColors.error),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _loadMetrics,
                          icon: const Icon(Icons.refresh, size: 16),
                          label: Text(tr('Retry Connection')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: KivoraColors.primary,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    children: [
                      // Member Info Header
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: KivoraColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: KivoraColors.border),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: KivoraColors.primarySubtle,
                              child: Text(
                                KivoraService().currentUserName.isNotEmpty
                                    ? KivoraService()
                                        .currentUserName
                                        .split(' ')
                                        .map((s) => s.isNotEmpty ? s[0] : '')
                                        .take(2)
                                        .join('')
                                        .toUpperCase()
                                    : 'M',
                                style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.primary),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    KivoraService().currentUserName.isNotEmpty
                                        ? KivoraService().currentUserName
                                        : 'Member',
                                    style: TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${KivoraService().currentRole.toUpperCase()} • ${KivoraService().currentBranch?.name ?? "Branch"}',
                                    style: TextStyle(fontSize: 11, color: KivoraColors.textMuted, height: 1.3),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Period Selector Tabs
                      Row(
                        children: [
                          _buildPeriodTab('This Month', 0),
                          const SizedBox(width: 10),
                          _buildPeriodTab('This Term', 1),
                          const SizedBox(width: 10),
                          _buildPeriodTab('This Year', 2),
                        ],
                      ),

                      const SizedBox(height: 24),

                      // Circular Rate Gauge Card
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: KivoraColors.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: KivoraColors.border),
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              width: 140,
                              height: 140,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 140,
                                    height: 140,
                                    child: CircularProgressIndicator(
                                      value: _attendanceRate > 0 ? _attendanceRate : 0.001,
                                      strokeWidth: 12,
                                      backgroundColor: KivoraColors.border,
                                      color: KivoraColors.primary,
                                    ),
                                  ),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        pctString,
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w800,
                                          color: KivoraColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        tr('Attendance Rate'),
                                        style: TextStyle(
                                            fontSize: 10, color: KivoraColors.textMuted, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 28),

                            // Legend (Computed directly from genuine records)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _buildLegendItem('$_daysPresent', 'Days Present', KivoraColors.success),
                                _buildLegendItem('$_daysAbsent', 'Days Absent', KivoraColors.error),
                                _buildLegendItem('$_halfDays', 'Half Day', KivoraColors.warning),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Total Sessions Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: KivoraColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: KivoraColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: KivoraColors.primarySubtle,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(Icons.class_outlined, color: KivoraColors.primary),
                            ),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Total Sessions'),
                                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                ),
                                Text(
                                  '$_totalSessions',
                                  style: TextStyle(
                                      fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildPeriodTab(String title, int index) {
    final isSelected = _selectedPeriod == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _selectedPeriod = index);
          _loadMetrics();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? KivoraColors.primary : KivoraColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isSelected ? KivoraColors.primary : KivoraColors.border),
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : KivoraColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegendItem(String count, String label, Color color) {
    return Column(
      children: [
        Text(count, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
      ],
    );
  }
}
