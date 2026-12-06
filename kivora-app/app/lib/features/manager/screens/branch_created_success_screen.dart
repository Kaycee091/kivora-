import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/services/invite_link.dart';

class BranchCreatedSuccessScreen extends StatelessWidget {
  final Map<String, dynamic>? branchData;
  const BranchCreatedSuccessScreen({super.key, this.branchData});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              // Big green checkmark
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: KivoraColors.primarySubtle,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(Icons.check_circle, size: 64, color: KivoraColors.primaryDark),
                ),
              ),

              const SizedBox(height: 28),

              Text(
                tr('Branch Created\nSuccessfully!'),
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: KivoraColors.textPrimary,
                  height: 1.25,
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 12),

              Text(
                tr('Your branch has been created and is now\nready. You can now manage members,\nroles and settings.'),
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted, height: 1.4),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 32),

              // Summary card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: KivoraColors.background,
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
                      child: Icon(Icons.apartment, color: KivoraColors.primary, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            branchData?['branchName'] as String? ?? '',
                            style:
                                TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if ((branchData?['orgType'] as String?)?.isNotEmpty == true)
                                branchData!['orgType'] as String,
                              if ((branchData?['address'] as String?)?.isNotEmpty == true)
                                branchData!['address'] as String,
                            ].join(' • '),
                            style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          if ((branchData?['inviteCode'] as String?)?.isNotEmpty == true)
                            Row(children: [
                              Flexible(
                                child: Text(
                                  'Invite Code: ${branchData!['inviteCode']}',
                                  style:
                                      TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: KivoraColors.primary),
                                ),
                              ),
                              Builder(
                                builder: (btn) => IconButton(
                                  key: const Key('share-invite-created'),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Share invite',
                                  icon: Icon(Icons.share, size: 18, color: KivoraColors.primary),
                                  onPressed: () => InviteLink.share(btn, branchData!['inviteCode'] as String,
                                      branchName: branchData!['branchName'] as String?),
                                ),
                              ),
                            ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 40),

              // Go to Dashboard
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => context.go('/manager/dashboard'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: Text(tr('Go to Dashboard'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),

              const SizedBox(height: 14),

              // View Branch Details
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: () => context.push(
                    '/member/branch',
                    extra: {'branchId': branchData?['branchId']},
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: KivoraColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    tr('View Branch Details'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textMuted),
                  ),
                ),
              ),

              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
