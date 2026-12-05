import '../../../core/l10n/strings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/services/id_card_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Checks a member's digital ID: scan its QR code with the camera or paste
/// the code. The Kivora server verifies the signature and expiry and only
/// shows details to people in the same branch.
class IdVerifyScreen extends StatefulWidget {
  const IdVerifyScreen({super.key});
  @override
  State<IdVerifyScreen> createState() => _IdVerifyScreenState();
}

class _IdVerifyScreenState extends State<IdVerifyScreen> {
  final _code = TextEditingController();
  bool _scanning = false;
  bool _checking = false;
  IdVerification? _result;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _check(String token) async {
    final t = token.trim();
    if (t.isEmpty) {
      setState(() => _error = 'Scan or paste an ID code first.');
      return;
    }
    setState(() {
      _checking = true;
      _scanning = false;
      _error = null;
      _result = null;
    });
    try {
      final r = await IdCardService.verify(t);
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Verify a digital ID',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_scanning)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 300,
              child: MobileScanner(
                onDetect: (capture) {
                  final value = capture.barcodes.firstOrNull?.rawValue;
                  if (value != null && !_checking) _check(value);
                },
                errorBuilder: (context, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? 'Camera permission is off. Allow it in Device Permissions, or paste the code below.'
                          : 'The camera could not start. Paste the code below instead.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _checking ? null : () => setState(() => _scanning = true),
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(kIsWeb ? 'Scan with the camera' : 'Scan QR code'),
          ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('id-code'),
          controller: _code,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Or paste the ID code', hintText: 'kv1.…'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _checking ? null : () => _check(_code.text),
          child: _checking
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Check code')),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: KivoraColors.error)),
        ],
        if (r != null) ...[
          const SizedBox(height: 16),
          KivoraCard(
            child: Column(children: [
              Icon(r.valid ? Icons.verified : Icons.gpp_bad_outlined,
                  size: 48, color: r.valid ? KivoraColors.success : KivoraColors.error),
              const SizedBox(height: 8),
              Text(r.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              if (r.valid && r.fullName != null) ...[
                const SizedBox(height: 14),
                KivoraAvatar(name: r.fullName!, imageUrl: r.avatarUrl, radius: 36),
                const SizedBox(height: 8),
                Text(r.fullName!, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                if (r.branchName != null) Text(r.branchName!, style: TextStyle(color: KivoraColors.textMuted)),
                const SizedBox(height: 10),
                if (r.className != null && r.className!.isNotEmpty)
                  KivoraInfoRow(icon: Icons.class_outlined, label: 'Class', value: r.className!),
                if (r.memberId != null)
                  KivoraInfoRow(icon: Icons.badge_outlined, label: 'Member ID', value: r.memberId!),
              ],
            ]),
          ),
        ],
      ]),
    );
  }
}
