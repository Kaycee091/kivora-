import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ManagerAttendanceLogsScreen extends StatefulWidget {
  final String? branchId;
  const ManagerAttendanceLogsScreen({super.key, this.branchId});

  @override
  State<ManagerAttendanceLogsScreen> createState() => _ManagerAttendanceLogsScreenState();
}

class _ManagerAttendanceLogsScreenState extends State<ManagerAttendanceLogsScreen> {
  int _selectedPeriod = 0; // 0: Today, 1: This Week, 2: All Records
  bool _isLoading = false;
  final List<AttendanceRecordModel> _liveRecords = [];

  @override
  void initState() {
    super.initState();
    if (AuthService().isLiveMode) {
      _loadLiveRecords();
    }
  }

  Future<void> _loadLiveRecords() async {
    final activeBranchId = widget.branchId ?? KivoraService().currentBranchId;
    if (activeBranchId == null) return;

    setState(() => _isLoading = true);
    try {
      final fetched = await KivoraService().fetchAttendance(branchId: activeBranchId);

      if (mounted) {
        setState(() {
          _liveRecords.clear();
          _liveRecords.addAll(fetched);
        });
      }
    } catch (e) {
      debugPrint('[Kivora] Error loading live attendance logs: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatTime(DateTime dt) {
    final rawHour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final hour = rawHour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $ampm';
  }

  String _formatDate(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final activeBranchId = widget.branchId ?? KivoraService().currentBranchId ?? '';
    final inMemory = KivoraService().attendanceRecords.where((r) => r.branchId == activeBranchId).toList();

    // Combine inMemory and _liveRecords without duplicate ids
    final Map<String, AttendanceRecordModel> recordMap = {};
    for (final r in _liveRecords) {
      recordMap[r.id] = r;
    }
    for (final r in inMemory) {
      recordMap[r.id] = r;
    }
    final allRecords = recordMap.values.toList()..sort((a, b) => b.signInTime.compareTo(a.signInTime));

    final now = DateTime.now();

    List<AttendanceRecordModel> filteredRecords;
    if (_selectedPeriod == 0) {
      // Today's sign-ins
      filteredRecords = allRecords.where((r) {
        return r.signInTime.year == now.year && r.signInTime.month == now.month && r.signInTime.day == now.day;
      }).toList();
    } else if (_selectedPeriod == 1) {
      // Past 7 days
      final weekAgo = now.subtract(const Duration(days: 7));
      filteredRecords = allRecords.where((r) => r.signInTime.isAfter(weekAgo)).toList();
    } else {
      filteredRecords = allRecords;
    }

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
          tr('Attendance Logs'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          // Filter Tabs
          Container(
            color: KivoraColors.surface,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                _buildPeriodTab('Today', 0),
                const SizedBox(width: 8),
                _buildPeriodTab('Past 7 Days', 1),
                const SizedBox(width: 8),
                _buildPeriodTab('All Sign-Ins', 2),
              ],
            ),
          ),
          Divider(height: 1, color: KivoraColors.border),

          // Sign-In Count Summary Card
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: KivoraColors.primarySubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.access_time_filled, color: KivoraColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${filteredRecords.length} Verified Sign-Ins',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr('Actual recorded sign-in timestamps. Tap any member to view full profile.'),
                          style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Actual Sign-Ins List
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: KivoraColors.primary))
                : RefreshIndicator(
                    onRefresh: AuthService().isLiveMode ? _loadLiveRecords : () async {},
                    color: KivoraColors.primary,
                    child: filteredRecords.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(height: 100),
                              Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.event_busy, size: 48, color: KivoraColors.textMuted),
                                    SizedBox(height: 12),
                                    Text(
                                      tr('No sign-in records for this period'),
                                      style: TextStyle(
                                          fontSize: 14, fontWeight: FontWeight.w600, color: KivoraColors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: filteredRecords.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final record = filteredRecords[index];

                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: KivoraColors.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: KivoraColors.border),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: KivoraColors.primarySubtle,
                                      child: Text(
                                        record.memberName.split(' ').map((n) => n.isNotEmpty ? n[0] : '').join(''),
                                        style: TextStyle(
                                            fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                                      ),
                                    ),
                                    const SizedBox(width: 14),

                                    // Clickable Member Name & Sign-in details
                                    Expanded(
                                      child: InkWell(
                                        onTap: () {
                                          context.push('/manager/members/${record.memberId}');
                                        },
                                        borderRadius: BorderRadius.circular(6),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  record.memberName,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.bold,
                                                    color: KivoraColors.textPrimary,
                                                    decoration: TextDecoration.underline,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Icon(Icons.open_in_new, size: 13, color: KivoraColors.primary),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Icon(Icons.calendar_today, size: 12, color: KivoraColors.textMuted),
                                                const SizedBox(width: 4),
                                                Text(
                                                  _formatDate(record.signInTime),
                                                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                                ),
                                                const SizedBox(width: 10),
                                                Icon(Icons.verified_user, size: 12, color: KivoraColors.primary),
                                                const SizedBox(width: 4),
                                                Text(
                                                  record.verificationMethod,
                                                  style: TextStyle(fontSize: 11.5, color: KivoraColors.textSecondary),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),

                                    // Actual Sign-in Time
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: KivoraColors.surfaceMuted,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(Icons.schedule, size: 13, color: KivoraColors.textSecondary),
                                          const SizedBox(width: 4),
                                          Text(
                                            _formatTime(record.signInTime),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: KivoraColors.textPrimary,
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
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodTab(String title, int index) {
    final isSelected = _selectedPeriod == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedPeriod = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? KivoraColors.primary : KivoraColors.surfaceMuted,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : KivoraColors.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
