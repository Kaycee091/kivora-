import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/id_card_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Digital ID (M22): the member's pass for their current branch, built from
/// their own assignment and membership record, with a signed QR code that
/// branch admins can scan to confirm it. Can be saved as a PNG.
class DigitalIdScreen extends StatefulWidget {
  const DigitalIdScreen({super.key});

  @override
  State<DigitalIdScreen> createState() => _DigitalIdScreenState();
}

class _DigitalIdScreenState extends State<DigitalIdScreen> {
  final _cardKey = GlobalKey();
  BranchMemberItem? _me;
  String? _photoUrl;
  bool _loading = true;
  bool _saving = false;
  String? _qrToken;
  String? _qrError;
  final _profiles = ProfileService();

  String get _uid => AuthService().currentUserId ?? KivoraService().currentUserId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final branchId = KivoraService().currentBranchId;
    try {
      await _profiles.load();
    } catch (_) {/* card falls back to session details */}
    if (branchId != null) {
      _loadQr(branchId);
      try {
        final roster = await BranchDataService().fetchBranchRoster(branchId);
        _me = roster.where((m) => m.person.id == _uid).firstOrNull;
        final sub = await BranchDataService().fetchMemberSubmission(branchId, _uid);
        _photoUrl = sub?.photoUrl;
      } catch (_) {
        // The card still shows what the session knows.
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadQr(String branchId) async {
    setState(() => _qrError = null);
    try {
      final token = await IdCardService.issueToken(branchId);
      if (mounted) setState(() => _qrToken = token);
    } catch (e) {
      if (mounted) setState(() => _qrError = kErrorText(e));
    }
  }

  Future<void> _download() async {
    setState(() => _saving = true);
    try {
      final boundary = _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Could not render the card.');
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save Digital ID',
        fileName: 'kivora-digital-id.png',
        type: FileType.image,
        bytes: png.buffer.asUint8List(),
      );
      if (mounted && path != null) showKivoraSnack(context, 'Digital ID saved.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e, 'Could not save the Digital ID.'), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final svc = KivoraService();
    final profile = _profiles.profile;
    final photo = profile?.avatarUrl ?? _photoUrl;
    final name = (profile?.fullName.isNotEmpty ?? false)
        ? profile!.fullName
        : svc.currentUserName.isNotEmpty
            ? svc.currentUserName
            : (svc.currentUserEmail.isNotEmpty ? svc.currentUserEmail.split('@').first : 'Member');
    final branchName = BranchProfileService().current?.shownName ?? svc.currentBranch?.name ?? 'No branch';
    final isManager = (_me?.role ?? svc.currentRole) == 'manager';
    final active = _me?.isActive ?? svc.membershipStatus == 'approved';

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Digital ID',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/profile')),
      body: _loading
          ? const KivoraLoadingView()
          : LayoutBuilder(builder: (context, box) {
              // Narrow phones get smaller margins; wide screens a centred card.
              final pad = box.maxWidth < 360 ? 12.0 : 24.0;
              final side = box.maxWidth > 520 ? (box.maxWidth - 480) / 2 : pad;
              final cardWidth = box.maxWidth - 2 * side;
              final qrSize = (cardWidth - 68).clamp(120.0, 260.0) * (box.maxWidth > 520 ? 0.7 : 0.62);
              return ListView(padding: EdgeInsets.symmetric(horizontal: side, vertical: pad), children: [
                RepaintBoundary(
                  key: _cardKey,
                  child: Container(
                    decoration: BoxDecoration(
                      color: KivoraColors.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: KivoraColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                        color: KivoraColors.primary,
                        child: Row(children: [
                          const Icon(Icons.hub, color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Text(tr('Kivora'),
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                          const Spacer(),
                          Text(isManager ? 'MANAGER PASS' : 'MEMBER PASS',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(children: [
                          CircleAvatar(
                            radius: 48,
                            backgroundColor: KivoraColors.primarySubtle,
                            backgroundImage: photo != null && photo.startsWith('http') ? NetworkImage(photo) : null,
                            child: photo == null || !photo.startsWith('http')
                                ? Text(
                                    PersonRef(id: '', name: name).initials,
                                    style: TextStyle(
                                        fontSize: 28, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 14),
                          Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                          if (svc.currentUserEmail.isNotEmpty)
                            Text(svc.currentUserEmail, style: TextStyle(color: KivoraColors.textSecondary)),
                          const SizedBox(height: 10),
                          KivoraStatusPill(status: active ? 'active' : 'inactive'),
                          const SizedBox(height: 18),
                          if (profile?.memberId != null)
                            KivoraInfoRow(icon: Icons.tag, label: tr('Member ID'), value: profile!.memberId!),
                          if (profile != null && profile.className.isNotEmpty)
                            KivoraInfoRow(icon: Icons.class_outlined, label: tr('Class'), value: profile.className),
                          if (_me?.identifierCode != null && _me!.identifierCode!.isNotEmpty)
                            KivoraInfoRow(icon: Icons.badge_outlined, label: 'ID number', value: _me!.identifierCode!),
                          KivoraInfoRow(icon: Icons.apartment_outlined, label: 'Branch', value: branchName),
                          KivoraInfoRow(
                              icon: Icons.person_outline, label: 'Role', value: isManager ? 'Manager' : 'Member'),
                          if (_me != null)
                            KivoraInfoRow(
                                icon: Icons.event_outlined, label: 'Member since', value: kFormatDate(_me!.joinedAt)),
                          const SizedBox(height: 16),
                          if (_qrToken != null)
                            Tooltip(
                              message: tr('Tap to enlarge'),
                              child: InkWell(
                                key: const Key('digital-id-qr'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showQrLarge(context),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration:
                                      BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                                  child: QrImageView(
                                    data: _qrToken!,
                                    size: qrSize,
                                    backgroundColor: Colors.white,
                                    semanticsLabel: 'Digital ID QR code',
                                  ),
                                ),
                              ),
                            )
                          else if (_qrError != null)
                            Column(children: [
                              Text('QR code unavailable: $_qrError',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                              TextButton(
                                onPressed: () {
                                  final b = svc.currentBranchId;
                                  if (b != null) _loadQr(b);
                                },
                                child: Text(tr('Retry')),
                              ),
                            ])
                          else if (svc.currentBranchId != null)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          if (_qrToken != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                  tr('Branch admins can scan this code to confirm your membership. It renews daily.'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted)),
                            ),
                        ]),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _saving ? null : _download,
                  icon: const Icon(Icons.download),
                  label: Text(_saving ? 'Saving…' : 'Download ID'),
                ),
              ]);
            }),
    );
  }

  /// The QR code as large as the screen allows, for scanning from a distance.
  void _showQrLarge(BuildContext context) {
    final token = _qrToken;
    if (token == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (ctx, box) {
          final size = (box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight - 80).clamp(160.0, 520.0) - 32;
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              QrImageView(
                key: const Key('digital-id-qr-large'),
                data: token,
                size: size,
                backgroundColor: Colors.white,
                semanticsLabel: 'Digital ID QR code',
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('Close'))),
            ]),
          );
        }),
      ),
    );
  }
}
