import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

class BranchInfoScreen extends StatefulWidget {
  final String? branchId;

  const BranchInfoScreen({super.key, this.branchId});

  @override
  State<BranchInfoScreen> createState() => _BranchInfoScreenState();
}

class _BranchInfoScreenState extends State<BranchInfoScreen> {
  BranchModel? _branch;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadBranchDetails();
  }

  @override
  void didUpdateWidget(covariant BranchInfoScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) {
      _loadBranchDetails();
    }
  }

  Future<void> _loadBranchDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final targetBranchId = widget.branchId ?? KivoraService().currentBranchId;
      BranchModel? branch;

      if (targetBranchId != null && targetBranchId.isNotEmpty) {
        branch = await KivoraService().fetchBranch(targetBranchId);
      } else {
        branch = await KivoraService().fetchCurrentBranch();
      }

      if (!mounted) return;
      setState(() {
        _branch = branch;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  /// Only admins of this branch can edit; members see the details read-only.
  bool get _canEdit {
    final b = _branch;
    return b != null && KivoraService().isManagerOrAdmin && b.id == KivoraService().currentBranchId;
  }

  Future<void> _edit() async {
    final b = _branch!;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _BranchInfoEditor(branch: b),
    );
    if (saved == true && mounted) {
      showKivoraSnack(context, 'Branch information saved.');
      await _loadBranchDetails();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/branch/gateway');
            }
          },
        ),
        title: Text(
          tr('Branch Information'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
        actions: [
          if (_canEdit)
            IconButton(
              key: const Key('branch-info-edit'),
              tooltip: 'Edit branch information',
              icon: Icon(Icons.edit_outlined, color: KivoraColors.primary),
              onPressed: _edit,
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: KivoraColors.primary),
      );
    }

    if (_branch == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: KivoraColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(Icons.domain_disabled_outlined, size: 40, color: KivoraColors.textMuted),
              ),
              const SizedBox(height: 20),
              Text(
                tr('No Branch Information Found'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                tr('No branch details are currently associated with this account or workspace.'),
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted, height: 1.4),
                textAlign: TextAlign.center,
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: TextStyle(fontSize: 12, color: KivoraColors.error),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () => context.go('/branch/gateway'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: KivoraColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                icon: const Icon(Icons.arrow_back, size: 18, color: Colors.white),
                label: Text(tr('Go to Branch Gateway'), style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    final branch = _branch!;
    final addressText = branch.address.isNotEmpty ? branch.address : 'No address provided';
    final phoneText = branch.contactPhone.isNotEmpty ? branch.contactPhone : 'Not provided';
    final emailText = branch.contactEmail.isNotEmpty ? branch.contactEmail : 'Not provided';
    final orgTypeText = branch.organizationType.isNotEmpty ? branch.organizationType : 'Workspace';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        children: [
          // Top Hero Illustration Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: KivoraColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: KivoraColors.border),
            ),
            child: Column(
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: KivoraColors.primarySubtle,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(Icons.apartment, size: 48, color: KivoraColors.primary),
                ),
                const SizedBox(height: 16),
                Text(
                  branch.name,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.location_on, size: 14, color: KivoraColors.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        addressText,
                        style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: KivoraColors.successSurface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    orgTypeText,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: KivoraColors.success),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Branch Details Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: KivoraColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: KivoraColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Branch Details'),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                ),
                const SizedBox(height: 16),
                _buildItem(Icons.business_outlined, 'Branch Name', branch.name),
                if (branch.description.trim().isNotEmpty) ...[
                  Divider(height: 24, color: KivoraColors.surfaceMuted),
                  _buildItem(Icons.info_outline, 'About', branch.description),
                ],
                Divider(height: 24, color: KivoraColors.surfaceMuted),
                _buildItem(Icons.category_outlined, 'Organization Type', orgTypeText),
                Divider(height: 24, color: KivoraColors.surfaceMuted),
                _buildItem(Icons.place_outlined, 'Location / Address', addressText),
                Divider(height: 24, color: KivoraColors.surfaceMuted),
                _buildItem(Icons.phone_outlined, 'Contact Phone', phoneText),
                Divider(height: 24, color: KivoraColors.surfaceMuted),
                _buildItem(Icons.email_outlined, 'Contact Email', emailText),
                if (branch.inviteCode.isNotEmpty) ...[
                  Divider(height: 24, color: KivoraColors.surfaceMuted),
                  _buildItem(Icons.qr_code, 'Invite Code', branch.inviteCode),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItem(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: KivoraColors.primary),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BranchInfoEditor extends StatefulWidget {
  final BranchModel branch;
  const _BranchInfoEditor({required this.branch});
  @override
  State<_BranchInfoEditor> createState() => _BranchInfoEditorState();
}

class _BranchInfoEditorState extends State<_BranchInfoEditor> {
  late final _name = TextEditingController(text: widget.branch.name);
  late final _description = TextEditingController(text: widget.branch.description);
  late final _address = TextEditingController(text: widget.branch.address);
  late final _phone = TextEditingController(text: widget.branch.contactPhone);
  late final _email = TextEditingController(text: widget.branch.contactEmail);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _description, _address, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final email = _email.text.trim();
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'The branch name cannot be empty.');
      return;
    }
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid contact email, or leave it empty.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await BranchProfileService().update(widget.branch.id, {
        'name': _name.text.trim(),
        'description': _description.text.trim(),
        'address': _address.text.trim(),
        'contact_phone': _phone.text.trim(),
        'contact_email': email,
      });
      await KivoraService().fetchBranch(widget.branch.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Edit branch information'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 12),
            TextField(
                key: const Key('branch-name'),
                controller: _name,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Branch name')),
            TextField(
                controller: _description,
                minLines: 2,
                maxLines: 5,
                maxLength: 1000,
                decoration: const InputDecoration(labelText: 'About this branch', alignLabelWithHint: true)),
            TextField(
                controller: _address,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Location / address')),
            TextField(
                controller: _phone,
                maxLength: 40,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Contact phone')),
            TextField(
                controller: _email,
                maxLength: 120,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Contact email')),
            if (_error != null) Text(_error!, style: TextStyle(color: KivoraColors.error)),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('branch-info-save'),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(tr('Save')),
            ),
          ]),
        ),
      );
}
