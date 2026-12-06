import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class CreateBranchDetailsScreen extends StatefulWidget {
  final Map<String, dynamic>? initialData;

  const CreateBranchDetailsScreen({super.key, this.initialData});

  @override
  State<CreateBranchDetailsScreen> createState() => _CreateBranchDetailsScreenState();
}

class _CreateBranchDetailsScreenState extends State<CreateBranchDetailsScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _locCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  String _orgType = 'School';

  String? _nameError;
  String? _locError;

  @override
  void initState() {
    super.initState();
    // 1. First check in-progress draft from KivoraService
    final draft = KivoraService().branchDraft;
    if (draft != null) {
      if (draft.name.isNotEmpty) _nameCtrl.text = draft.name;
      if (draft.description.isNotEmpty) _descCtrl.text = draft.description;
      if (draft.address.isNotEmpty) _locCtrl.text = draft.address;
      if (draft.contactPhone.isNotEmpty) _phoneCtrl.text = draft.contactPhone;
      if (draft.organizationType.isNotEmpty) _orgType = draft.organizationType;
    }

    // 2. Override with route extra if explicitly passed
    if (widget.initialData != null) {
      if (widget.initialData!['branchName'] != null) {
        _nameCtrl.text = widget.initialData!['branchName'];
      }
      if (widget.initialData!['description'] != null) {
        _descCtrl.text = widget.initialData!['description'];
      }
      if (widget.initialData!['address'] != null) {
        _locCtrl.text = widget.initialData!['address'];
      }
      if (widget.initialData!['contactPhone'] != null) {
        _phoneCtrl.text = widget.initialData!['contactPhone'];
      }
      if (widget.initialData!['orgType'] != null) {
        _orgType = widget.initialData!['orgType'];
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _locCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  bool _validate() {
    bool isValid = true;
    setState(() {
      _nameError = null;
      _locError = null;
    });

    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _nameError = 'Branch name is required.');
      isValid = false;
    }

    if (_locCtrl.text.trim().isEmpty) {
      setState(() => _locError = 'Branch location or address is required.');
      isValid = false;
    }

    return isValid;
  }

  bool _isCreating = false;

  /// Creates the branch with the signed-in account as its admin. (The old
  /// separate "Add Admin" step was removed: the creator is always the admin,
  /// and more admins are given roles later in Settings → Permissions.)
  Future<void> _handleCreate() async {
    if (_isCreating || !_validate()) return;

    final branchName = _nameCtrl.text.trim();
    final description = _descCtrl.text.trim();
    final address = _locCtrl.text.trim();
    final contactPhone = _phoneCtrl.text.trim();
    final orgType = _orgType;
    final service = KivoraService();

    // Persist the draft so a failed attempt or a refresh keeps every value.
    service.updateBranchDraftDetails(
      name: branchName,
      organizationType: orgType,
      address: address,
      contactPhone: contactPhone,
      description: description,
    );

    setState(() => _isCreating = true);
    try {
      final email = service.currentUserEmail;
      final created = await service.createBranch(
        name: branchName,
        organizationType: orgType,
        address: address,
        contactPhone: contactPhone,
        contactEmail: email,
        description: description,
      );
      service.setCurrentUser(
        email: email,
        name: service.currentUserName,
        role: 'manager',
        branchId: created.id,
      );
      if (!mounted) return;
      setState(() => _isCreating = false);
      context.push(
        '/manager/branch/new/success',
        extra: {
          'branchId': created.id,
          'branchName': created.name,
          'inviteCode': created.inviteCode,
          'orgType': created.organizationType,
          'address': created.address,
          'contactPhone': created.contactPhone,
          'contactEmail': created.contactEmail,
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCreating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save branch: $e'),
          backgroundColor: KivoraColors.error,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Retry', textColor: Colors.white, onPressed: _handleCreate),
        ),
      );
    }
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
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Create Branch - Details'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Branch Information'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Fill in the required information to establish a new branch workspace.'),
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted),
              ),
              const SizedBox(height: 28),

              // Branch Name
              Text(tr('Branch Name *'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  hintText: 'Enter branch name',
                  prefixIcon: Icon(Icons.apartment, size: 20, color: KivoraColors.primary),
                  errorText: _nameError,
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: KivoraColors.borderStrong)),
                ),
                onChanged: (val) {
                  if (_nameError != null) setState(() => _nameError = null);
                  KivoraService().updateBranchDraftDetails(
                    name: val.trim(),
                    organizationType: _orgType,
                    address: _locCtrl.text.trim(),
                    contactPhone: _phoneCtrl.text.trim(),
                    description: _descCtrl.text.trim(),
                  );
                },
              ),

              SizedBox(height: 18),

              // Organization Type Dropdown
              Text(tr('Organization Type *'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              SizedBox(height: 6),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: KivoraColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: KivoraColors.borderStrong),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _orgType,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: 'School', child: Text(tr('School'))),
                      DropdownMenuItem(value: 'University', child: Text(tr('University'))),
                      DropdownMenuItem(value: 'College', child: Text(tr('College'))),
                      DropdownMenuItem(value: 'Company', child: Text(tr('Company'))),
                      DropdownMenuItem(value: 'Organization', child: Text(tr('Organization'))),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _orgType = val);
                        KivoraService().updateBranchDraftDetails(
                          name: _nameCtrl.text.trim(),
                          organizationType: val,
                          address: _locCtrl.text.trim(),
                          contactPhone: _phoneCtrl.text.trim(),
                          description: _descCtrl.text.trim(),
                        );
                      }
                    },
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // Address / Location
              Text(tr('Address / Location *'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _locCtrl,
                decoration: InputDecoration(
                  hintText: 'Enter full branch address',
                  prefixIcon: Icon(Icons.location_on_outlined, size: 20, color: KivoraColors.primary),
                  errorText: _locError,
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: KivoraColors.borderStrong)),
                ),
                onChanged: (val) {
                  if (_locError != null) setState(() => _locError = null);
                  KivoraService().updateBranchDraftDetails(
                    name: _nameCtrl.text.trim(),
                    organizationType: _orgType,
                    address: val.trim(),
                    contactPhone: _phoneCtrl.text.trim(),
                    description: _descCtrl.text.trim(),
                  );
                },
              ),

              const SizedBox(height: 18),

              // Contact Phone
              Text(tr('Branch Contact Phone (Optional)'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  hintText: 'e.g. +234 801 234 5678',
                  prefixIcon: Icon(Icons.phone_outlined, size: 20, color: KivoraColors.primary),
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: KivoraColors.borderStrong)),
                ),
                onChanged: (val) {
                  KivoraService().updateBranchDraftDetails(
                    name: _nameCtrl.text.trim(),
                    organizationType: _orgType,
                    address: _locCtrl.text.trim(),
                    contactPhone: val.trim(),
                    description: _descCtrl.text.trim(),
                  );
                },
              ),

              const SizedBox(height: 18),

              // Description
              Text(tr('Description (Optional)'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _descCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Brief summary of this branch and its scope',
                  filled: true,
                  fillColor: KivoraColors.background,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: KivoraColors.borderStrong)),
                ),
                onChanged: (val) {
                  KivoraService().updateBranchDraftDetails(
                    name: _nameCtrl.text.trim(),
                    organizationType: _orgType,
                    address: _locCtrl.text.trim(),
                    contactPhone: _phoneCtrl.text.trim(),
                    description: val.trim(),
                  );
                },
              ),

              const SizedBox(height: 36),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isCreating ? null : _handleCreate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isCreating
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(tr('Create Branch'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
