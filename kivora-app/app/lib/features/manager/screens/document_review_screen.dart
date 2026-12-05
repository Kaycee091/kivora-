import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: review a member's identity documents. Files live in the private
/// `id-documents` bucket and are shown through short-lived signed URLs.
class DocumentReviewScreen extends StatefulWidget {
  /// The member's user id.
  final String memberId;
  const DocumentReviewScreen({super.key, required this.memberId});

  @override
  State<DocumentReviewScreen> createState() => _DocumentReviewScreenState();
}

class _DocumentReviewScreenState extends State<DocumentReviewScreen> {
  final _data = BranchDataService();

  static const _typeLabels = {
    'profile_photo': 'Profile Photo',
    'national_id': 'National ID',
    'student_id': 'Student ID',
    'staff_id': 'Staff ID',
    'passport': 'Passport',
    'birth_certificate': 'Birth Certificate',
  };

  Future<void> _review(IdentityDocumentItem d, String status) async {
    String? reason;
    if (status != 'reviewed') {
      reason = await askKivoraReason(context,
          title: status == 'rejected' ? 'Reject document?' : 'Ask for a new upload?',
          hint: 'Reason shown to the member',
          confirmLabel: status == 'rejected' ? 'Reject' : 'Request',
          required: true);
      if (reason == null) return;
    }
    try {
      await _data.reviewIdentityDocument(
          branchId: KivoraService().currentBranchId ?? '', documentId: d.id, status: status, reason: reason);
      if (mounted) {
        showKivoraSnack(
            context,
            status == 'reviewed'
                ? 'Document verified.'
                : (status == 'rejected' ? 'Document rejected.' : 'New upload requested.'));
      }
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Document Review',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/members/${widget.memberId}')),
      body: KivoraAsyncList<IdentityDocumentItem>(
        load: () => _data.fetchIdentityDocuments(widget.memberId),
        refreshOn: _data,
        empty: const KivoraEmptyView(
          icon: Icons.folder_open_outlined,
          title: 'No documents uploaded',
          message: 'Identity documents the member uploads will appear here for review.',
        ),
        builder: (context, items, _) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final d = items[i];
            return KivoraCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.description_outlined, color: KivoraColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_typeLabels[d.documentType] ?? d.documentType,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  KivoraStatusPill(status: d.reviewStatus),
                ]),
                const SizedBox(height: 4),
                Text('Uploaded ${kFormatDateTime(d.createdAt)}',
                    style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
                if (d.rejectionReason != null && d.rejectionReason!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Note: ${d.rejectionReason}', style: const TextStyle(fontSize: 13)),
                  ),
                const SizedBox(height: 10),
                if (d.signedUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      d.signedUrl!,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => SizedBox(
                        height: 60,
                        child: Center(child: Text(tr('Preview unavailable (the file may not be an image).'))),
                      ),
                    ),
                  )
                else
                  Text(tr('Preview unavailable.'), style: TextStyle(color: KivoraColors.textMuted)),
                if (d.reviewStatus == 'pending_review') ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: KivoraColors.error),
                        onPressed: () => _review(d, 'rejected'),
                        child: Text(tr('Reject')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _review(d, 'needs_resubmission'),
                        child: Text(tr('Re-upload')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: KivoraColors.primary),
                        onPressed: () => _review(d, 'reviewed'),
                        child: Text(tr('Approve')),
                      ),
                    ),
                  ]),
                ],
              ]),
            );
          },
        ),
      ),
    );
  }
}
