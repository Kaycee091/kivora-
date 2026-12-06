import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/services/invite_link.dart';

class BranchSelectionScreen extends StatefulWidget {
  const BranchSelectionScreen({super.key});

  @override
  State<BranchSelectionScreen> createState() => _BranchSelectionScreenState();
}

class _BranchSelectionScreenState extends State<BranchSelectionScreen> {
  final TextEditingController _codeController = TextEditingController();
  String? _errorMessage;
  bool _isValidating = false;

  bool _fromLink = false;

  @override
  void initState() {
    super.initState();
    // Arrived through an invite link: fill in its code and check it.
    final code = InviteLink.take();
    if (code != null) {
      _codeController.text = code;
      _fromLink = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleValidateAndContinue();
      });
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _handleValidateAndContinue() {
    final code = _codeController.text.trim();

    setState(() {
      _errorMessage = null;
    });

    if (code.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter an invitation code.';
      });
      return;
    }

    setState(() => _isValidating = true);

    Future.delayed(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      try {
        final kivora = KivoraService();

        // Check if member already has active assignment
        if (kivora.membershipStatus == 'approved' && kivora.currentBranchId != null) {
          setState(() {
            _isValidating = false;
            _errorMessage = 'You are already an approved member of this branch.';
          });
          return;
        }

        // Check if member already has pending application
        if (kivora.membershipStatus == 'pending') {
          setState(() {
            _isValidating = false;
            _errorMessage = 'You already have a pending application for this branch. Please check status.';
          });
          return;
        }

        final result = await kivora.validateInviteCodeDetailed(code);
        if (!mounted) return;

        if (!result.isValid || result.branch == null) {
          setState(() {
            _isValidating = false;
            _errorMessage = result.errorMessage ??
                'Invalid, inactive, or expired invitation code. Please check with your branch manager.';
          });
        } else {
          setState(() => _isValidating = false);
          context.push(
            '/branch/preview',
            extra: {
              'branchId': result.branch!.id,
              'inviteCode': result.code,
              'inviteCodeId': result.inviteCodeId,
            },
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isValidating = false;
          _errorMessage = 'Unable to validate code due to a connection error. Please try again.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.surface,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.canPop() ? context.pop() : context.go('/branch/gateway'),
        ),
        title: Text(
          tr('Join an Existing Branch'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Text(
                tr('Enter Branch Invitation Code'),
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Enter the unique invitation code provided by your branch manager or administrator.'),
                style: TextStyle(fontSize: 14, color: KivoraColors.textMuted, height: 1.4),
              ),
              const SizedBox(height: 32),

              if (_fromLink) ...[
                Container(
                  key: const Key('invite-link-notice'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: KivoraColors.primarySubtle,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(children: [
                    Icon(Icons.link, color: KivoraColors.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          tr('The code from your invite link is filled in. Joining still needs the branch form and approval by an admin.'),
                          style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                    ),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              // Invitation Code Input Field
              Text(
                tr('Invitation Code *'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _codeController,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'e.g. ABCD-1234',
                  prefixIcon: Icon(Icons.vpn_key_outlined, color: KivoraColors.primary),
                  errorText: _errorMessage,
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: KivoraColors.borderStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: KivoraColors.primary, width: 2),
                  ),
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
              ),

              const SizedBox(height: 36),

              // Continue Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isValidating ? null : _handleValidateAndContinue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isValidating
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : Text(
                          tr('Continue'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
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
