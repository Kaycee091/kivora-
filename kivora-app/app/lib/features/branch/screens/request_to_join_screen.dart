import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

/// BO09 — Request to Join (Role selector before submitting a join request)
class RequestToJoinScreen extends StatefulWidget {
  final String? branchName;
  const RequestToJoinScreen({super.key, this.branchName});

  @override
  State<RequestToJoinScreen> createState() => _RequestToJoinScreenState();
}

class _RequestToJoinScreenState extends State<RequestToJoinScreen> {
  String _selectedRole = 'Student';
  final _messageController = TextEditingController();

  final List<Map<String, dynamic>> _roles = [
    {
      'name': 'Student',
      'icon': Icons.school_outlined,
      'description': 'Enrolled as a student member',
    },
    {
      'name': 'Teacher',
      'icon': Icons.cast_for_education_outlined,
      'description': 'Teaching staff and instructors',
    },
    {
      'name': 'Staff',
      'icon': Icons.badge_outlined,
      'description': 'Non-teaching administrative staff',
    },
    {
      'name': 'Other',
      'icon': Icons.person_outline,
      'description': 'Any other organizational role',
    },
  ];

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, size: 18, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Request to Join'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Branch context
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: KivoraColors.primarySubtle,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: KivoraColors.primaryLight),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: KivoraColors.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.domain, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.branchName ??
                              (KivoraService().currentBranchId != null
                                  ? KivoraService().getBranchById(KivoraService().currentBranchId!)?.name
                                  : null) ??
                              'Branch',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                        ),
                        Text(tr('You are requesting to join this branch'),
                            style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            Text(tr('Select your role'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 6),
            Text(tr('Choose the role that best describes your position'),
                style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),

            const SizedBox(height: 16),

            // Role cards
            ..._roles.map((role) => GestureDetector(
                  onTap: () => setState(() => _selectedRole = role['name']),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _selectedRole == role['name'] ? KivoraColors.primary.withOpacity(0.05) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _selectedRole == role['name'] ? KivoraColors.primary : KivoraColors.border,
                        width: _selectedRole == role['name'] ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: _selectedRole == role['name'] ? KivoraColors.primary : KivoraColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            role['icon'],
                            color: _selectedRole == role['name'] ? Colors.white : KivoraColors.textMuted,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(role['name'],
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: _selectedRole == role['name']
                                          ? KivoraColors.primary
                                          : KivoraColors.textPrimary)),
                              Text(role['description'], style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
                            ],
                          ),
                        ),
                        if (_selectedRole == role['name'])
                          Icon(Icons.check_circle, color: KivoraColors.primary, size: 22),
                      ],
                    ),
                  ),
                )),

            const SizedBox(height: 20),

            // Optional message
            Text(tr('Message (optional)'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 8),
            TextField(
              controller: _messageController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Add a short note for the branch manager...',
                hintStyle: TextStyle(color: KivoraColors.borderStrong),
                filled: true,
                fillColor: KivoraColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: KivoraColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: KivoraColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: KivoraColors.primary, width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),

            const SizedBox(height: 32),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final branchId = KivoraService().currentBranchId;
                  final branch = branchId != null ? KivoraService().getBranchById(branchId) : null;
                  final invCode = branch?.inviteCode ?? '';
                  if (branch == null || invCode.isEmpty) {
                    // Joining always requires a valid invite code from the branch.
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr('Please enter your branch invite code first.'))),
                    );
                    context.go('/branch/discover');
                    return;
                  }
                  final bId = branch.id;
                  final bName = widget.branchName ?? branch.name;

                  try {
                    await KivoraService().submitMembershipRequest(
                      branchId: bId,
                      inviteCode: invCode,
                      userName:
                          KivoraService().currentUserName.isNotEmpty ? KivoraService().currentUserName : 'Applicant',
                      userEmail: KivoraService().currentUserEmail,
                      submittedData: {
                        'role': _selectedRole,
                        'message': _messageController.text.trim(),
                      },
                    );
                  } catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(e is StateError ? e.message : 'Could not submit your request.'),
                    ));
                    return;
                  }
                  if (!context.mounted) return;

                  context.go(
                    '/branch/status',
                    extra: {
                      'branchId': bId,
                      'branchName': bName,
                    },
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: KivoraColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(tr('Submit Join Request'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
