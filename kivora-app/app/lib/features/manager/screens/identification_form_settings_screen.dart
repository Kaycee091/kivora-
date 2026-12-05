import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class IdentificationFormSettingsScreen extends StatefulWidget {
  final String? branchId;
  const IdentificationFormSettingsScreen({super.key, this.branchId});

  @override
  State<IdentificationFormSettingsScreen> createState() => _IdentificationFormSettingsScreenState();
}

class _IdentificationFormSettingsScreenState extends State<IdentificationFormSettingsScreen> {
  late String _branchId;
  late List<IdFormFieldModel> _fields;
  bool _hasUnsavedChanges = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _branchId = widget.branchId ?? KivoraService().currentBranchId ?? '';
    _loadFields();
    // Refresh from the database so the editor shows what applicants really see.
    KivoraService().loadIdFormConfig(_branchId).then((_) {
      if (mounted && !_hasUnsavedChanges) setState(_loadFields);
    });
  }

  void _loadFields() {
    _fields = KivoraService().getIdFormConfig(_branchId).map((f) => f.copyWith()).toList();
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await KivoraService().saveIdFormConfig(_branchId, _fields);
      if (!mounted) return;
      setState(() => _hasUnsavedChanges = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Identification form saved. New applicants will see these fields.')),
          backgroundColor: KivoraColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is StateError ? e.message : 'Could not save the form settings.'),
        backgroundColor: KivoraColors.error,
      ));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _openFieldEditor([IdFormFieldModel? field]) {
    final isNew = field == null;
    final labelCtrl = TextEditingController(text: field?.label ?? '');
    FieldType selectedType = field?.type ?? FieldType.text;
    bool isRequired = field?.isRequired ?? true;
    bool isEnabled = field?.isEnabled ?? true;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: KivoraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            isNew ? 'Add Custom Identification Field' : 'Edit Identification Field',
                            style:
                                TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                    SizedBox(height: 16),
                    Text(tr('Field Label / Display Name *'),
                        style:
                            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                    SizedBox(height: 6),
                    TextField(
                      controller: labelCtrl,
                      decoration: InputDecoration(
                        hintText: 'e.g. National ID Number, Matriculation No.',
                        filled: true,
                        fillColor: KivoraColors.background,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    SizedBox(height: 16),
                    Text(tr('Field Input Type'),
                        style:
                            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                    SizedBox(height: 6),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: KivoraColors.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: KivoraColors.borderStrong),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<FieldType>(
                          value: selectedType,
                          isExpanded: true,
                          items: [
                            DropdownMenuItem(value: FieldType.text, child: Text(tr('Short Text'))),
                            DropdownMenuItem(value: FieldType.longText, child: Text(tr('Longer Text / Paragraph'))),
                            DropdownMenuItem(value: FieldType.phone, child: Text(tr('Phone Number'))),
                            DropdownMenuItem(value: FieldType.email, child: Text(tr('Email Address'))),
                            DropdownMenuItem(value: FieldType.date, child: Text(tr('Date'))),
                            DropdownMenuItem(value: FieldType.photo, child: Text(tr('Photo or Image Upload'))),
                          ],
                          onChanged: (val) {
                            if (val != null) setModalState(() => selectedType = val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Mandatory (Required Field)'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text(tr('Applicant cannot submit without filling this'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      value: isRequired,
                      activeColor: KivoraColors.primary,
                      onChanged: (v) => setModalState(() => isRequired = v),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Enable on Form'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text(tr('Show this field on branch joining application'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      value: isEnabled,
                      activeColor: KivoraColors.primary,
                      onChanged: (v) => setModalState(() => isEnabled = v),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () {
                          final label = labelCtrl.text.trim();
                          if (label.isEmpty) return;

                          setState(() {
                            _hasUnsavedChanges = true;
                            if (isNew) {
                              _fields.add(
                                IdFormFieldModel(
                                  id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                                  label: label,
                                  type: selectedType,
                                  isRequired: isRequired,
                                  isEnabled: isEnabled,
                                  order: _fields.length,
                                ),
                              );
                            } else {
                              field.label = label;
                              field.type = selectedType;
                              field.isRequired = isRequired;
                              field.isEnabled = isEnabled;
                            }
                          });
                          Navigator.pop(ctx);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KivoraColors.primary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(isNew ? 'Add Field' : 'Save Field',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final branch = KivoraService().getBranchById(_branchId);
    final branchName = branch?.name ?? 'Branch';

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
          tr('Identification Form Settings'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
        actions: [
          if (_hasUnsavedChanges)
            TextButton(
              onPressed: _saveChanges,
              child: Text(tr('Save'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.primary)),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: KivoraColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.tune, color: KivoraColors.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Branch: $branchName',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr('Configure what members must provide when applying to join.'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: KivoraColors.border),

            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _fields.length,
                onReorder: (oldIndex, newIndex) {
                  setState(() {
                    _hasUnsavedChanges = true;
                    if (oldIndex < newIndex) newIndex -= 1;
                    final item = _fields.removeAt(oldIndex);
                    _fields.insert(newIndex, item);
                    for (int i = 0; i < _fields.length; i++) {
                      _fields[i].order = i;
                    }
                  });
                },
                itemBuilder: (context, index) {
                  final field = _fields[index];
                  return Container(
                    key: ValueKey(field.id),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: KivoraColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: field.isEnabled ? KivoraColors.border : KivoraColors.surfaceMuted,
                      ),
                    ),
                    child: Row(
                      children: [
                        // Drag handle
                        Icon(Icons.drag_indicator, color: KivoraColors.borderStrong, size: 20),
                        const SizedBox(width: 10),

                        // Info
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      field.label,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: field.isEnabled ? KivoraColors.textPrimary : KivoraColors.textMuted,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: field.isRequired ? KivoraColors.errorSurface : KivoraColors.surfaceMuted,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      field.isRequired ? 'Required' : 'Optional',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: field.isRequired ? KivoraColors.error : KivoraColors.textMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Text(
                                    'Type: ${_getFieldTypeName(field.type)}',
                                    style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '•  ${field.isEnabled ? "Enabled" : "Disabled"}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: field.isEnabled ? KivoraColors.success : KivoraColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Actions
                        IconButton(
                          icon: Icon(Icons.edit_outlined, size: 18, color: KivoraColors.primary),
                          onPressed: () => _openFieldEditor(field),
                          tooltip: 'Edit Field',
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline, size: 18, color: KivoraColors.error),
                          onPressed: () {
                            setState(() {
                              _hasUnsavedChanges = true;
                              _fields.removeAt(index);
                            });
                          },
                          tooltip: 'Remove Field',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Bottom Buttons
            Container(
              padding: const EdgeInsets.all(16),
              color: KivoraColors.surface,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openFieldEditor(),
                      icon: Icon(Icons.add, size: 18, color: KivoraColors.primary),
                      label: Text(tr('Add Custom Field'),
                          style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.primary)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: KivoraColors.primary),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _saveChanges,
                      icon: const Icon(Icons.save, size: 18, color: Colors.white),
                      label: Text(tr('Save Form'), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: KivoraColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getFieldTypeName(FieldType type) {
    switch (type) {
      case FieldType.text:
        return 'Short Text';
      case FieldType.longText:
        return 'Long Text';
      case FieldType.phone:
        return 'Phone';
      case FieldType.email:
        return 'Email';
      case FieldType.date:
        return 'Date';
      case FieldType.photo:
        return 'Photo Upload';
    }
  }
}
