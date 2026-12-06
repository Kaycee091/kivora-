import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/membership_history.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class MembershipApprovalScreen extends StatefulWidget {
  final String? branchId;
  const MembershipApprovalScreen({super.key, this.branchId});

  @override
  State<MembershipApprovalScreen> createState() => _MembershipApprovalScreenState();
}

class _MembershipApprovalScreenState extends State<MembershipApprovalScreen> {
  int _selectedApplicationIndex = 0;
  bool _isLoading = false;
  bool _isDeciding = false;

  @override
  void initState() {
    super.initState();
    _loadApplications();
  }

  Future<void> _loadApplications() async {
    final activeBranchId = widget.branchId ?? KivoraService().currentBranchId ?? '';
    if (activeBranchId.isNotEmpty) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
      try {
        await KivoraService().fetchApplicationsForBranch(activeBranchId);
      } catch (e) {
        debugPrint('fetchApplicationsForBranch error: $e');
        _loadError = 'Could not load membership requests. Check your connection and try again.';
      }
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String? _loadError;

  /// Decided requests for this branch (accepted, not accepted, cancelled),
  /// newest first. Only this branch's admins can read them (database rules).
  void _showHistory(String branchId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RequestHistorySheet(branchId: branchId),
    );
  }

  void _showError(Object e, String fallback) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(e is StateError ? e.message : fallback),
      backgroundColor: KivoraColors.error,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final activeBranchId = widget.branchId ?? KivoraService().currentBranchId ?? '';
    final pendingApps = KivoraService().getPendingApplications(activeBranchId).reversed.toList();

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
          tr('Membership Requests'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            key: const Key('requests-history'),
            tooltip: tr('History'),
            icon: Icon(Icons.history, color: KivoraColors.textPrimary),
            onPressed: () => _showHistory(activeBranchId),
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: KivoraColors.primary))
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_off, size: 48, color: KivoraColors.error),
                          const SizedBox(height: 12),
                          Text(_loadError!,
                              textAlign: TextAlign.center, style: TextStyle(color: KivoraColors.textSecondary)),
                          const SizedBox(height: 12),
                          TextButton(onPressed: _loadApplications, child: Text(tr('Try again'))),
                        ],
                      ),
                    ),
                  )
                : pendingApps.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: KivoraColors.primarySubtle,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.check_circle_outline, size: 54, color: KivoraColors.primary),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              tr('No Pending Applications'),
                              style:
                                  TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr('All submitted membership requests for this branch have been reviewed.'),
                              style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(20.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Applications Queue Selector
                            Text(
                              'Pending Requests (${pendingApps.length})',
                              style:
                                  TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                            ),
                            const SizedBox(height: 10),

                            SizedBox(
                              height: 48,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: pendingApps.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 8),
                                itemBuilder: (context, idx) {
                                  final app = pendingApps[idx];
                                  final isSelected = _selectedApplicationIndex == idx;

                                  return ChoiceChip(
                                    label: Text(app.userName),
                                    selected: isSelected,
                                    selectedColor: KivoraColors.primary,
                                    backgroundColor: KivoraColors.surface,
                                    labelStyle: TextStyle(
                                      color: isSelected ? Colors.white : KivoraColors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5,
                                    ),
                                    onSelected: (_) => setState(() => _selectedApplicationIndex = idx),
                                  );
                                },
                              ),
                            ),

                            const SizedBox(height: 20),

                            // Detail review card for selected application
                            Builder(
                              builder: (context) {
                                final safeIdx =
                                    _selectedApplicationIndex < pendingApps.length ? _selectedApplicationIndex : 0;
                                final activeApp = pendingApps[safeIdx];

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: KivoraColors.surface,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: KivoraColors.border),
                                      ),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 28,
                                            backgroundColor: KivoraColors.primarySubtle,
                                            backgroundImage: (activeApp.photoUrl?.startsWith("http") ?? false)
                                                ? NetworkImage(activeApp.photoUrl!)
                                                : null,
                                            child: !(activeApp.photoUrl?.startsWith("http") ?? false)
                                                ? Text(
                                                    activeApp.userName
                                                        .split(' ')
                                                        .map((n) => n.isNotEmpty ? n[0] : '')
                                                        .join(''),
                                                    style: TextStyle(
                                                        fontWeight: FontWeight.bold,
                                                        color: KivoraColors.primary,
                                                        fontSize: 16),
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  activeApp.userName,
                                                  style: TextStyle(
                                                      fontSize: 18,
                                                      fontWeight: FontWeight.bold,
                                                      color: KivoraColors.textPrimary),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  'Applied to ${activeApp.branchName} • Code: ${activeApp.inviteCode}',
                                                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    const SizedBox(height: 20),

                                    // Submitted Identification Data Card
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: KivoraColors.surface,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: KivoraColors.border),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tr('Submitted Identification Details'),
                                            style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                                color: KivoraColors.textPrimary),
                                          ),
                                          const SizedBox(height: 16),
                                          _buildReviewRow('Full Name', activeApp.userName),
                                          Divider(height: 20, color: KivoraColors.surfaceMuted),
                                          _buildReviewRow('Email Address', activeApp.userEmail),
                                          Divider(height: 20, color: KivoraColors.surfaceMuted),
                                          _buildReviewRow(
                                            'Photo Provided',
                                            activeApp.photoAttached ? 'Yes (Verified Attached)' : 'No Photo',
                                          ),
                                          if (activeApp.photoUrl?.startsWith("http") ?? false) ...[
                                            Divider(height: 20, color: KivoraColors.surfaceMuted),
                                            Text(tr('Attached Identity Photograph'),
                                                style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                                            const SizedBox(height: 8),
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(10),
                                              child: Image.network(
                                                activeApp.photoUrl!,
                                                height: 120,
                                                width: 120,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => Text(tr('Could not load image preview'),
                                                    style: TextStyle(fontSize: 11, color: Colors.grey)),
                                              ),
                                            ),
                                          ],
                                          ...activeApp.submittedData.entries
                                              .where(
                                                  (e) => e.key != 'full_name' && e.key != 'email' && e.key != 'photo')
                                              .map((entry) {
                                            return Column(
                                              children: [
                                                Divider(height: 20, color: KivoraColors.surfaceMuted),
                                                _buildReviewRow(_formatKey(entry.key), entry.value?.toString() ?? '—'),
                                              ],
                                            );
                                          }),
                                        ],
                                      ),
                                    ),

                                    const SizedBox(height: 28),

                                    // Decision Action Buttons
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: _isDeciding
                                                ? null
                                                : () async {
                                                    setState(() => _isDeciding = true);
                                                    try {
                                                      await KivoraService().rejectApplication(activeApp.id);
                                                    } catch (e) {
                                                      _showError(e, 'Could not reject this request.');
                                                      return;
                                                    } finally {
                                                      if (mounted) setState(() => _isDeciding = false);
                                                    }
                                                    if (!context.mounted) return;
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      SnackBar(
                                                        content:
                                                            Text('Application for ${activeApp.userName} was rejected.'),
                                                        backgroundColor: KivoraColors.error,
                                                      ),
                                                    );
                                                    setState(() {
                                                      _selectedApplicationIndex = 0;
                                                    });
                                                  },
                                            style: OutlinedButton.styleFrom(
                                              side: BorderSide(color: KivoraColors.error),
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Icon(Icons.close, color: KivoraColors.error, size: 18),
                                                SizedBox(width: 6),
                                                Text(tr('Reject'),
                                                    style: TextStyle(
                                                        color: KivoraColors.error, fontWeight: FontWeight.bold)),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: ElevatedButton(
                                            onPressed: _isDeciding
                                                ? null
                                                : () async {
                                                    setState(() => _isDeciding = true);
                                                    try {
                                                      await KivoraService().approveApplication(activeApp.id);
                                                    } catch (e) {
                                                      _showError(e, 'Could not approve this request.');
                                                      return;
                                                    } finally {
                                                      if (mounted) setState(() => _isDeciding = false);
                                                    }
                                                    if (!context.mounted) return;
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                            'Application for ${activeApp.userName} approved! Member is now active.'),
                                                        backgroundColor: KivoraColors.primary,
                                                      ),
                                                    );
                                                    setState(() {
                                                      _selectedApplicationIndex = 0;
                                                    });
                                                  },
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: KivoraColors.primary,
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                              elevation: 0,
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Icon(Icons.check, color: Colors.white, size: 18),
                                                SizedBox(width: 6),
                                                Text(tr('Approve'),
                                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
      ),
    );
  }

  String _formatKey(String key) {
    if (key.contains('_')) {
      return key.split('_').map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '').join(' ');
    }
    return key;
  }

  Widget _buildReviewRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(label, style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted)),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _RequestHistorySheet extends StatefulWidget {
  const _RequestHistorySheet({required this.branchId});
  final String branchId;

  @override
  State<_RequestHistorySheet> createState() => _RequestHistorySheetState();
}

class _RequestHistorySheetState extends State<_RequestHistorySheet> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final decided = KivoraService()
        .getApplicationsForBranch(widget.branchId)
        .where((a) => a.status != 'pending' && a.status != 'needs_information')
        .where((a) => _filter == 'all' || a.status == _filter)
        .toList()
      ..sort((a, b) => (b.reviewedAt ?? b.submittedAt).compareTo(a.reviewedAt ?? a.submittedAt));
    String d(DateTime t) => '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tr('Request history'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final f in const ['all', 'approved', 'rejected', 'cancelled'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f == 'all' ? tr('All') : membershipStatusStyle(f).$1),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: decided.isEmpty
                ? Center(child: Text(tr('No decided requests yet.'), style: TextStyle(color: KivoraColors.textMuted)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: decided.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final a = decided[i];
                      final (label, color, icon) = membershipStatusStyle(a.status);
                      return KivoraCard(
                        child: Row(children: [
                          Icon(icon, color: color),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(a.userName, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(label, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
                              Text(
                                '${tr('Sent')} ${d(a.submittedAt)}${a.reviewedAt != null ? ' · ${tr('Decided')} ${d(a.reviewedAt!)}' : ''}',
                                style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                              ),
                            ]),
                          ),
                        ]),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
