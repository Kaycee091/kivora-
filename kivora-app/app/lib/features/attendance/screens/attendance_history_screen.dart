import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class AttendanceHistoryScreen extends StatefulWidget {
  const AttendanceHistoryScreen({super.key});

  @override
  State<AttendanceHistoryScreen> createState() => _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState extends State<AttendanceHistoryScreen> {
  bool _isLoading = false;
  String? _errorMessage;
  List<Map<String, dynamic>> _sessions = [];

  @override
  void initState() {
    super.initState();
    _loadAttendanceHistory();
  }

  Future<void> _loadAttendanceHistory() async {
    final userId = AuthService().currentUserId ?? KivoraService().currentUserId;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final List<Map<String, dynamic>> items = [];

      if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
        final client = Supabase.instance.client;
        final res = await client
            .from('attendance_records')
            .select(
                'id, check_in_time, check_out_time, status, overall_verification_status, schedule_sessions(id, title, start_time, end_time)')
            .eq('user_id', userId)
            .order('check_in_time', ascending: false);

        for (final row in (res as List)) {
          final session = row['schedule_sessions'] as Map<String, dynamic>?;
          final title = session?['title'] as String? ?? 'Verified Session';
          final checkIn = DateTime.tryParse(row['check_in_time']?.toString() ?? '')?.toLocal();
          final timeStr = checkIn != null ? _formatRecordTime(checkIn) : 'Recorded';
          final status = (row['status']?.toString() ?? 'present').toUpperCase();

          items.add({
            'id': row['id']?.toString() ?? '',
            'title': title,
            'time': timeStr,
            'status': status == 'PRESENT' ? 'Present' : (status == 'LATE' ? 'Late' : 'Absent'),
            'isVerified': row['overall_verification_status'] == 'passed',
          });
        }
      }

      // Also incorporate in-memory records from this active session for the authenticated user
      final localRecords = KivoraService().attendanceRecords.where((r) => r.memberId == userId).toList();
      for (final rec in localRecords) {
        if (!items.any((i) => i['id'] == rec.id)) {
          final hour = rec.signInTime.hour % 12 == 0 ? 12 : rec.signInTime.hour % 12;
          final ampm = rec.signInTime.hour >= 12 ? 'PM' : 'AM';
          final min = rec.signInTime.minute.toString().padLeft(2, '0');
          items.insert(0, {
            'id': rec.id,
            'title': 'Session Check-In',
            'time': '$hour:$min $ampm (${rec.verificationMethod})',
            'status': rec.status == 'late' ? 'Late' : 'Present',
            'isVerified': rec.verificationStatus == 'passed',
          });
        }
      }

      if (mounted) {
        setState(() {
          _sessions = items;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[Kivora] Error loading attendance history: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Could not load your attendance records. Please try again.';
        });
      }
    }
  }

  String _formatRecordTime(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '$hour:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dateDisplay = 'Today, ${now.day} ${months[now.month - 1]} ${now.year}';

    final presentCount = _sessions.where((s) => s['status'] == 'Present').length;
    final totalCount = _sessions.length;
    final percentage = totalCount > 0 ? ((presentCount / totalCount) * 100).round() : 0;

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
          tr('Attendance History'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.calendar_month, color: KivoraColors.textMuted),
            onPressed: () => context.push('/member/schedule'),
          ),
        ],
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
                          onPressed: _loadAttendanceHistory,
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
              : RefreshIndicator(
                  onRefresh: _loadAttendanceHistory,
                  color: KivoraColors.primary,
                  child: _sessions.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(height: 120),
                            Center(
                              child: Column(
                                children: [
                                  Icon(Icons.event_busy, size: 48, color: KivoraColors.textMuted),
                                  SizedBox(height: 12),
                                  Text(
                                    tr('No attendance records found'),
                                    style: TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    tr('Your check-in records will appear here after verification.'),
                                    style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(20.0),
                          child: Column(
                            children: [
                              // Date Switcher Header
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: KivoraColors.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: KivoraColors.border),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Icon(Icons.chevron_left, color: KivoraColors.textMuted),
                                    Text(
                                      dateDisplay,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: KivoraColors.textPrimary,
                                      ),
                                    ),
                                    Icon(Icons.chevron_right, color: KivoraColors.textMuted),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: KivoraColors.successSurface,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '$percentage%',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: KivoraColors.success,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 20),

                              // Session List
                              ListView.separated(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _sessions.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  final s = _sessions[index];
                                  final isPresent = s['status'] == 'Present';

                                  return GestureDetector(
                                    onTap: () => context.push('/member/attendance/records/${s['id']}'),
                                    child: Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: KivoraColors.surface,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: KivoraColors.border),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: KivoraColors.primarySubtle,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Icon(Icons.calendar_today_outlined,
                                                color: KivoraColors.primary, size: 20),
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  s['title'] as String,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.bold,
                                                    color: KivoraColors.textPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  s['time'] as String,
                                                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                            decoration: BoxDecoration(
                                              color:
                                                  isPresent ? KivoraColors.successSurface : KivoraColors.warningSurface,
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              s['status'] as String,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: isPresent ? KivoraColors.success : KivoraColors.warning,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),

                              const SizedBox(height: 24),

                              // Progress Bar
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: KivoraColors.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: KivoraColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          tr('Session Progress'),
                                          style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: KivoraColors.textPrimary),
                                        ),
                                        Text(
                                          '$presentCount/$totalCount Sessions',
                                          style: TextStyle(
                                              fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: totalCount > 0 ? (presentCount / totalCount).clamp(0.0, 1.0) : 0.0,
                                        minHeight: 8,
                                        backgroundColor: KivoraColors.border,
                                        color: KivoraColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
    );
  }
}
