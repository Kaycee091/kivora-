import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/services/invite_link.dart';

class GenerateInviteCodeScreen extends StatefulWidget {
  final String? branchId;
  const GenerateInviteCodeScreen({super.key, this.branchId});

  @override
  State<GenerateInviteCodeScreen> createState() => _GenerateInviteCodeScreenState();
}

class _GenerateInviteCodeScreenState extends State<GenerateInviteCodeScreen> {
  bool _isLoading = true;
  bool _isSaving = false;
  List<BranchInviteCodeModel> _codes = [];
  BranchInviteCodeModel? _activeCode;

  // New code form controllers
  final TextEditingController _customCodeController = TextEditingController();
  final TextEditingController _maxUsesController = TextEditingController(text: '50');
  bool _unlimitedUses = false;
  bool _noExpiry = false;
  // Codes stay valid through the whole chosen day (local time).
  DateTime? _selectedExpiryDate = _endOfDay(DateTime.now().add(const Duration(days: 30)));
  bool _showCreateForm = false;
  String? _codeError;
  String? _maxUsesError;

  static DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);

  @override
  void initState() {
    super.initState();
    _loadInviteCodes();
  }

  @override
  void dispose() {
    _customCodeController.dispose();
    _maxUsesController.dispose();
    super.dispose();
  }

  String get _effectiveBranchId => widget.branchId ?? KivoraService().currentBranchId ?? '';

  Future<void> _loadInviteCodes() async {
    setState(() => _isLoading = true);
    final branchId = _effectiveBranchId;
    if (branchId.isNotEmpty) {
      try {
        final codes = await KivoraService().fetchInviteCodesForBranch(branchId);
        if (mounted) {
          setState(() {
            _codes = codes;
            // Only a usable code is shown as the current one; otherwise the
            // "No Active Invite Code" card explains that members cannot join.
            _activeCode = codes.where((c) => c.isActive).firstOrNull;
            _isLoading = false;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(kErrorText(e, 'Could not load invite codes. Please try again.')),
                backgroundColor: KivoraColors.error,
              ),
            );
        }
      }
    } else {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _generating = false;

  /// Generates a random code and asks the server whether it is free across all
  /// branches; a code already in use is replaced with a new one.
  Future<void> _generateRandom() async {
    if (_generating) return;
    final branch = KivoraService().getBranchById(_effectiveBranchId);
    final prefix = KivoraService.inviteCodePrefixFor(branch?.name);
    setState(() => _generating = true);
    String? chosen;
    var unchecked = false;
    for (var attempt = 0; attempt < 8 && chosen == null; attempt++) {
      final candidate = KivoraService.generateSecureRandomCode(prefix: prefix);
      if (_codes.any((c) => c.code.toUpperCase() == candidate)) continue;
      final free = await KivoraService().isBranchCodeAvailable(candidate);
      if (free == false) continue;
      unchecked = free == null;
      chosen = candidate;
    }
    if (!mounted) return;
    setState(() {
      _generating = false;
      if (chosen == null) {
        _codeError = 'Could not find a free code. Please try again.';
      } else {
        _customCodeController.text = chosen;
        _codeError = null;
      }
    });
    if (chosen != null && unchecked) {
      showKivoraSnack(context, 'Availability could not be checked now; the code is checked again when you save.');
    }
  }

  Future<void> _copyToClipboard(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('Invite code "$code" copied')),
              ],
            ),
            backgroundColor: KivoraColors.primary,
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedExpiryDate ?? now.add(const Duration(days: 30)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 5)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: KivoraColors.primary,
              onPrimary: Colors.white,
              onSurface: KivoraColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _selectedExpiryDate = _endOfDay(picked);
        _noExpiry = false;
      });
    }
  }

  Future<void> _handleCreateOrReplaceCode() async {
    final code = _customCodeController.text.trim().toUpperCase();
    final int? parsedMaxUses = int.tryParse(_maxUsesController.text.trim());
    setState(() {
      _codeError = code.isEmpty ? 'Enter a code or tap Generate.' : KivoraService.inviteCodeProblem(code);
      if (_codeError == null && _codes.any((c) => c.code.toUpperCase() == code)) {
        _codeError = 'This branch has already used "$code". Choose a different code.';
      }
      _maxUsesError = _unlimitedUses
          ? null
          : (parsedMaxUses == null || parsedMaxUses < 1 ? 'Enter a whole number of 1 or more.' : null);
    });
    if (_codeError != null || _maxUsesError != null) return;

    final DateTime? expiry = _noExpiry ? null : _selectedExpiryDate;
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr('Choose an expiry date in the future, or turn on No Expiry.')),
            backgroundColor: KivoraColors.error,
          ),
        );
      return;
    }
    final int? maxUses = _unlimitedUses ? null : parsedMaxUses;

    // Show confirmation dialog before replacing active code
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Confirm New Invite Code')),
        content: Text(
          _activeCode != null && _activeCode!.isActive
              ? 'Activating "$code" will supersede your current active code "${_activeCode!.code}". Prospective members must use the new code. Continue?'
              : 'Create and activate new invitation code "$code"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel'), style: TextStyle(color: KivoraColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KivoraColors.primary,
            ),
            child: Text(tr('Confirm & Activate'), style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isSaving = true);
    try {
      final created = await KivoraService().createInviteCode(
        branchId: _effectiveBranchId,
        code: code,
        maxUses: maxUses,
        expiresAt: expiry,
        allowedRoles: const ['member'],
        revokeExisting: true,
      );

      if (mounted) {
        setState(() {
          _isSaving = false;
          _showCreateForm = false;
          _customCodeController.clear();
        });
        await _loadInviteCodes();
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('Invite code "${created.code}" is now live and active!'),
                backgroundColor: KivoraColors.primary,
              ),
            );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(kErrorText(e, 'Could not save the invite code. Please try again.')),
              backgroundColor: KivoraColors.error,
            ),
          );
      }
    }
  }

  Future<void> _handleRevokeCode(BranchInviteCodeModel code) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Revoke Invite Code')),
        content: Text(
          'Are you sure you want to revoke code "${code.code}"? Prospective members will no longer be able to use this code to join.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel'), style: TextStyle(color: KivoraColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KivoraColors.error,
            ),
            child: Text(tr('Revoke Code'), style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isSaving = true);
    try {
      await KivoraService().revokeInviteCode(
        inviteCodeId: code.id,
        branchId: _effectiveBranchId,
      );
      await _loadInviteCodes();
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Code "${code.code}" has been revoked.'),
              backgroundColor: KivoraColors.textPrimary,
            ),
          );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(kErrorText(e, 'Could not revoke the code. Please try again.')),
              backgroundColor: KivoraColors.error,
            ),
          );
      }
    }
  }

  Future<void> _handleReactivateCode(BranchInviteCodeModel code) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Reactivate Invite Code')),
        content: Text(
          _activeCode != null && _activeCode!.id != code.id
              ? 'Reactivate code "${code.code}"? It will replace the current code "${_activeCode!.code}", which will be revoked.'
              : 'Reactivate code "${code.code}" so prospective members can use it again?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel'), style: TextStyle(color: KivoraColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KivoraColors.primary,
            ),
            child: Text(tr('Reactivate'), style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isSaving = true);
    try {
      await KivoraService().reactivateInviteCode(
        inviteCodeId: code.id,
        branchId: _effectiveBranchId,
      );
      await _loadInviteCodes();
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Code "${code.code}" has been reactivated.'),
              backgroundColor: KivoraColors.primary,
            ),
          );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(kErrorText(e, 'Could not reactivate the code. Please try again.')),
              backgroundColor: KivoraColors.error,
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final branch = KivoraService().getBranchById(_effectiveBranchId);
    final branchName = branch?.name ?? 'Your Branch';

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.canPop() ? context.pop() : context.go('/manager/dashboard'),
        ),
        title: Text(
          tr('Branch Invite Codes'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: KivoraColors.textMuted),
            tooltip: 'Refresh codes',
            onPressed: _loadInviteCodes,
          ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: KivoraColors.primary))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Branch Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: KivoraColors.primarySubtle,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.domain, color: KivoraColors.primary, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              branchName,
                              style:
                                  TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                            ),
                            Text(
                              tr('Manage member onboarding invitation codes'),
                              style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // 1. Current Active Invite Code Card
                  if (_activeCode != null) ...[
                    _buildActiveCodeCard(_activeCode!),
                  ] else ...[
                    _buildNoActiveCodeCard(),
                  ],

                  const SizedBox(height: 24),

                  // 2. Create or Replace Code Section
                  _buildCreateOrReplaceSection(),

                  const SizedBox(height: 28),

                  // 3. History of Past Invite Codes
                  Text(
                    'All Invite Codes (${_codes.length})',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                  ),
                  const SizedBox(height: 12),

                  if (_codes.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: KivoraColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: KivoraColors.border),
                      ),
                      child: Center(
                        child: Text(
                          tr('No invite codes created yet for this branch.'),
                          style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
                        ),
                      ),
                    )
                  else
                    ..._codes.map((code) => _buildHistoryCodeTile(code)),

                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildActiveCodeCard(BranchInviteCodeModel code) {
    final statusColor = _getStatusColor(code);
    final statusBg = _getStatusBg(code);
    final expiryText =
        code.expiresAt != null ? 'Expires ${DateFormat('MMM d, yyyy').format(code.expiresAt!)}' : 'Never expires';
    final usesText =
        code.maxUses != null ? '${code.usedCount} of ${code.maxUses} uses' : '${code.usedCount} uses (Unlimited)';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: KivoraColors.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: KivoraColors.primary.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                tr('CURRENT INVITE CODE'),
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.bold, color: KivoraColors.textMuted, letterSpacing: 1.2),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  code.statusDisplay.toUpperCase(),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor, letterSpacing: 0.5),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Big Code Display
          SelectableText(
            code.code,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: KivoraColors.primary,
              letterSpacing: 3,
              fontFamily: 'monospace',
            ),
          ),

          const SizedBox(height: 12),

          // Metadata row (Uses & Expiry)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: KivoraColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Row(
                  children: [
                    Icon(Icons.people_alt_outlined, size: 16, color: KivoraColors.textMuted),
                    const SizedBox(width: 6),
                    Text(usesText,
                        style:
                            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                  ],
                ),
                Container(width: 1, height: 16, color: KivoraColors.border),
                Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 16, color: KivoraColors.textMuted),
                    const SizedBox(width: 6),
                    Text(expiryText,
                        style:
                            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Action buttons
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () => _copyToClipboard(code.code),
                    icon: const Icon(Icons.copy, size: 16, color: Colors.white),
                    label: Text(tr('Copy Code'), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: KivoraColors.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (!code.isRevoked)
                Builder(
                  builder: (btn) => SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      key: const Key('share-invite'),
                      onPressed: () => InviteLink.share(btn, code.code,
                          branchName: KivoraService().getBranchById(_effectiveBranchId)?.name),
                      icon: Icon(Icons.share, size: 16, color: KivoraColors.primary),
                      label: Text(tr('Share')),
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              if (!code.isRevoked)
                SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: _isSaving ? null : () => _handleRevokeCode(code),
                    icon: Icon(Icons.block, size: 16, color: KivoraColors.error),
                    label: Text(tr('Revoke'), style: TextStyle(color: KivoraColors.error, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: KivoraColors.error),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: _isSaving ? null : () => _handleReactivateCode(code),
                    icon: Icon(Icons.check, size: 16, color: KivoraColors.primary),
                    label: Text(tr('Reactivate'),
                        style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: KivoraColors.primary),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNoActiveCodeCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: KivoraColors.warningSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: KivoraColors.warning.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Icon(Icons.warning_amber_rounded, color: KivoraColors.warning, size: 36),
          const SizedBox(height: 10),
          Text(
            tr('No Active Invite Code'),
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: KivoraColors.isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E)),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Prospective members cannot join your branch until an active invitation code is created.'),
            style: TextStyle(fontSize: 12.5, color: KivoraColors.warning),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => setState(() => _showCreateForm = true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KivoraColors.warning,
              elevation: 0,
            ),
            child:
                // Dark text stays readable on amber in both themes.
                Text(tr('Create Invite Code Now'),
                    style: const TextStyle(color: Color(0xFF451A03), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateOrReplaceSection() {
    return Container(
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.add_circle_outline, color: KivoraColors.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    _activeCode != null ? 'Create or Replace Code' : 'Create New Invite Code',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => setState(() => _showCreateForm = !_showCreateForm),
                child: Text(_showCreateForm ? 'Hide' : 'Customize',
                    style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          if (_showCreateForm) ...[
            Divider(height: 24, color: KivoraColors.surfaceMuted),

            // Code input row
            Text(
              tr('Invite Code *'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customCodeController,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 32,
                    onChanged: (_) {
                      if (_codeError != null) setState(() => _codeError = null);
                    },
                    decoration: InputDecoration(
                      hintText: 'e.g. TECHVERVE-2026',
                      errorText: _codeError,
                      errorMaxLines: 3,
                      counterText: '',
                      filled: true,
                      fillColor: KivoraColors.background,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _generating ? null : _generateRandom,
                  icon: Icon(Icons.auto_awesome, size: 16, color: KivoraColors.primary),
                  label:
                      Text(tr('Generate'), style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: KivoraColors.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ],
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _customCodeController,
              builder: (context, value, _) {
                final generatedText = value.text.trim();
                if (generatedText.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Preview: $generatedText (Save & Activate to apply)',
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted, fontStyle: FontStyle.italic),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(tr('Please tap "Save & Activate Code" first to save before copying.')),
                                backgroundColor: KivoraColors.warning,
                                duration: Duration(seconds: 2),
                              ),
                            );
                        },
                        icon: Icon(Icons.copy, size: 14, color: KivoraColors.textMuted),
                        label: Text(tr('Copy'), style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            // Maximum uses setting
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  tr('Maximum Uses'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
                ),
                Row(
                  children: [
                    Text(tr('Unlimited'), style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                    Switch.adaptive(
                      value: _unlimitedUses,
                      activeColor: KivoraColors.primary,
                      onChanged: (val) => setState(() => _unlimitedUses = val),
                    ),
                  ],
                ),
              ],
            ),
            if (!_unlimitedUses) ...[
              TextField(
                controller: _maxUsesController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                onChanged: (_) {
                  if (_maxUsesError != null) setState(() => _maxUsesError = null);
                },
                decoration: InputDecoration(
                  hintText: '50',
                  errorText: _maxUsesError,
                  suffixText: 'uses',
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Expiry date setting
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  tr('Expiration Date'),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
                ),
                Row(
                  children: [
                    Text(tr('No Expiry'), style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                    Switch.adaptive(
                      value: _noExpiry,
                      activeColor: KivoraColors.primary,
                      onChanged: (val) => setState(() => _noExpiry = val),
                    ),
                  ],
                ),
              ],
            ),
            if (!_noExpiry) ...[
              InkWell(
                onTap: _pickExpiryDate,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: KivoraColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: KivoraColors.borderStrong),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _selectedExpiryDate != null
                            ? DateFormat('EEEE, MMMM d, yyyy').format(_selectedExpiryDate!)
                            : 'Select Expiry Date',
                        style: TextStyle(fontSize: 13, color: KivoraColors.textPrimary),
                      ),
                      Icon(Icons.calendar_today, size: 16, color: KivoraColors.primary),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 20),

            // Save button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _handleCreateOrReplaceCode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: KivoraColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(
                        tr('Save & Activate Code'),
                        style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistoryCodeTile(BranchInviteCodeModel code) {
    final statusColor = _getStatusColor(code);
    final statusBg = _getStatusBg(code);
    final dateStr = code.createdAt != null ? DateFormat('MMM d, yyyy').format(code.createdAt!) : 'Unknown date';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KivoraColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      code.code,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: KivoraColors.textPrimary,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        code.statusDisplay,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Created $dateStr • ${code.maxUses != null ? '${code.usedCount} / ${code.maxUses}' : '${code.usedCount} (unlimited)'} uses'
                  '${code.expiresAt != null ? ' • Expires ${DateFormat('MMM d, yyyy').format(code.expiresAt!)}' : ''}',
                  style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.copy, size: 18, color: KivoraColors.textMuted),
            tooltip: 'Copy code',
            onPressed: () => _copyToClipboard(code.code),
          ),
          if (!code.isRevoked)
            Builder(
              builder: (btn) => IconButton(
                icon: Icon(Icons.share, size: 18, color: KivoraColors.primary),
                tooltip: 'Share invite',
                onPressed: () => InviteLink.share(btn, code.code,
                    branchName: KivoraService().getBranchById(_effectiveBranchId)?.name),
              ),
            ),
          if (!code.isRevoked)
            IconButton(
              icon: Icon(Icons.block, size: 18, color: KivoraColors.error),
              tooltip: 'Revoke',
              onPressed: _isSaving ? null : () => _handleRevokeCode(code),
            )
          // Expired or used-up codes cannot come back: create a new code instead.
          else if (!code.isExpired && !code.isExhausted)
            IconButton(
              icon: Icon(Icons.check, size: 18, color: KivoraColors.primary),
              tooltip: 'Reactivate',
              onPressed: _isSaving ? null : () => _handleReactivateCode(code),
            ),
        ],
      ),
    );
  }

  Color _getStatusColor(BranchInviteCodeModel code) {
    if (code.isRevoked) return KivoraColors.error;
    if (code.isExpired) return KivoraColors.warning;
    if (code.isExhausted) return const Color(0xFF8B5CF6);
    return KivoraColors.success;
  }

  Color _getStatusBg(BranchInviteCodeModel code) {
    if (code.isRevoked) return KivoraColors.errorSurface;
    if (code.isExpired) return KivoraColors.warningSurface;
    if (code.isExhausted) return const Color(0xFF8B5CF6).withValues(alpha: 0.15);
    return KivoraColors.successSurface;
  }
}
