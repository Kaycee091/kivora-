import '../../../core/l10n/strings.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ProfileSetupScreen extends StatefulWidget {
  final String? branchId;
  final String? branchName;
  final String? inviteCode;
  final String? inviteCodeId;

  const ProfileSetupScreen({
    super.key,
    this.branchId,
    this.branchName,
    this.inviteCode,
    this.inviteCodeId,
  });

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  late final String _activeBranchId;
  late final String _activeBranchName;
  late final String _activeInviteCode;

  late final List<IdFormFieldModel> _formFields;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String?> _errors = {};

  // Live mode needs a real upload. Only the in-memory test store, which has nowhere
  // to upload to, starts with the photo marked as attached.
  bool _photoAttached = !AuthService().isLiveMode;
  Uint8List? _photoBytes;
  String? _photoFileName;
  String? _photoError;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _activeBranchId = widget.branchId ?? KivoraService().currentBranchId ?? '';
    final branch = _activeBranchId.isNotEmpty ? KivoraService().getBranchById(_activeBranchId) : null;
    _activeBranchName = widget.branchName ?? branch?.name ?? 'Branch';
    _activeInviteCode = widget.inviteCode ?? branch?.inviteCode ?? '';

    // Load branch manager's configured identification fields
    _formFields = KivoraService().getIdFormConfig(_activeBranchId).where((f) => f.isEnabled).toList();

    for (var field in _formFields) {
      if (field.type != FieldType.photo) {
        String defaultVal = '';
        if (field.id == 'full_name' || field.label.toLowerCase().contains('name')) {
          defaultVal = KivoraService().currentUserName.isNotEmpty ? KivoraService().currentUserName : '';
        } else if (field.id == 'email' || field.label.toLowerCase().contains('email')) {
          defaultVal = KivoraService().currentUserEmail.isNotEmpty ? KivoraService().currentUserEmail : '';
        }
        _controllers[field.id] = TextEditingController(text: defaultVal);
      }
    }
  }

  @override
  void dispose() {
    for (var c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        if (file.bytes != null) {
          if (file.bytes!.length > 5 * 1024 * 1024) {
            setState(() => _photoError = 'The photo is too large. Please choose one under 5 MB.');
            return;
          }
          setState(() {
            _photoBytes = file.bytes;
            _photoFileName = file.name;
            _photoAttached = true;
            _photoError = null;
          });
        }
      }
    } catch (e) {
      debugPrint('Photo picker error: $e');
    }
  }

  bool _validateForm() {
    bool isValid = true;
    setState(() {
      _errors.clear();
      _photoError = null;
    });

    for (var field in _formFields) {
      if (field.type == FieldType.photo) {
        if (field.isRequired && !_photoAttached) {
          setState(() {
            _photoError = 'A valid photo is required by this branch.';
          });
          isValid = false;
        }
      } else {
        final ctrl = _controllers[field.id];
        final val = ctrl?.text.trim() ?? '';

        if (field.isRequired && val.isEmpty) {
          setState(() {
            _errors[field.id] = '${field.label} is required.';
          });
          isValid = false;
        } else if (val.isNotEmpty) {
          if (field.type == FieldType.email && (!val.contains('@') || !val.contains('.'))) {
            setState(() {
              _errors[field.id] = 'Please enter a valid email address.';
            });
            isValid = false;
          } else if (field.type == FieldType.phone && val.replaceAll(RegExp(r'[\s\-\+\(\)]'), '').length < 7) {
            setState(() {
              _errors[field.id] = 'Please enter a valid phone number.';
            });
            isValid = false;
          }
        }
      }
    }

    return isValid;
  }

  Future<void> _handleSubmit() async {
    if (!_validateForm()) return;
    if (_activeBranchId.isEmpty || _activeInviteCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Your invite code was lost. Please enter it again.'))),
      );
      context.go('/branch/discover');
      return;
    }

    setState(() => _isSubmitting = true);

    final submittedData = <String, dynamic>{};
    for (var field in _formFields) {
      if (field.type != FieldType.photo) {
        submittedData[field.id] = _controllers[field.id]?.text.trim();
      }
    }

    final applicantName = submittedData['full_name']?.toString() ??
        submittedData.values
            .firstWhere((v) => v != null && v.toString().isNotEmpty, orElse: () => 'Applicant')
            .toString();
    final rawApplicantEmail = submittedData['email'] as String?;
    final applicantEmail = (rawApplicantEmail != null && rawApplicantEmail.trim().isNotEmpty)
        ? rawApplicantEmail.trim()
        : KivoraService().currentUserEmail;

    try {
      String? photoPath;
      if (_photoBytes != null && _photoFileName != null) {
        final ext = _photoFileName!.contains('.') ? _photoFileName!.split('.').last.toLowerCase() : 'jpg';
        photoPath = await KivoraService().uploadPhotoToSupabase(
          _photoBytes!,
          'id_${DateTime.now().millisecondsSinceEpoch}.$ext',
        );
      }

      // Saved on the server first (LIVE mode); only then shown as pending.
      await KivoraService().submitMembershipRequest(
        branchId: _activeBranchId,
        inviteCode: _activeInviteCode,
        inviteCodeId: widget.inviteCodeId,
        userName: applicantName,
        userEmail: applicantEmail,
        submittedData: submittedData,
        photoAttached: _photoAttached,
        photoPath: photoPath,
      );

      if (!mounted) return;
      context.go(
        '/branch/status',
        extra: {
          'branchId': _activeBranchId,
          'branchName': _activeBranchName,
          'userName': applicantName,
        },
      );
    } catch (e) {
      if (!mounted) return;
      final message = e is StateError ? e.message : 'Could not submit your request. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: KivoraColors.error));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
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
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/branch/preview');
            }
          },
        ),
        title: Text(
          tr('Profile & Identity Setup'),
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
                tr('Complete Your Profile'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Please provide the identification information requested by this branch to submit your membership application.'),
                style: TextStyle(fontSize: 13, color: KivoraColors.textMuted, height: 1.4),
              ),
              const SizedBox(height: 28),
              Text(
                tr('Identification Details'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: KivoraColors.primarySubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _activeBranchName,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.primary),
                ),
              ),
              const SizedBox(height: 16),

              // Dynamically build the configured form fields
              ..._formFields.map((field) {
                if (field.type == FieldType.photo) {
                  return _buildPhotoUploadField(field);
                } else {
                  return _buildTextField(field);
                }
              }),

              const SizedBox(height: 28),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivoraColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : Text(
                          tr('Submit Application'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoUploadField(IdFormFieldModel field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${field.label}${field.isRequired ? ' *' : ' (Optional)'}',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _pickPhoto,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: KivoraColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _photoError != null
                    ? Colors.red
                    : (_photoAttached ? KivoraColors.success : KivoraColors.borderStrong),
                width: _photoAttached ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              children: [
                if (_photoBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      _photoBytes!,
                      width: 80,
                      height: 80,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Photo Attached: ${_photoFileName ?? "image.jpg"}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: KivoraColors.success,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Tap to choose another photo'),
                    style: TextStyle(fontSize: 11, color: KivoraColors.textMuted),
                  ),
                ] else ...[
                  Icon(
                    _photoAttached ? Icons.check_circle : Icons.add_a_photo_outlined,
                    size: 40,
                    color: _photoAttached ? KivoraColors.success : KivoraColors.primary,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _photoAttached
                        ? 'Photo Attached (${_photoFileName ?? 'identity_photo.jpg'})'
                        : 'Tap to upload identity photo (JPEG/PNG/WebP, max 5 MB)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _photoAttached ? KivoraColors.success : KivoraColors.textPrimary,
                    ),
                  ),
                  if (!_photoAttached)
                    Text(
                      tr('Clear, forward-facing photo required for verification'),
                      style: TextStyle(fontSize: 11, color: KivoraColors.textMuted),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (_photoError != null) ...[
          const SizedBox(height: 6),
          Text(
            _photoError!,
            style: const TextStyle(fontSize: 12, color: Colors.red),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildTextField(IdFormFieldModel field) {
    final ctrl = _controllers[field.id];
    final error = _errors[field.id];

    TextInputType keyboardType;
    switch (field.type) {
      case FieldType.email:
        keyboardType = TextInputType.emailAddress;
        break;
      case FieldType.phone:
        keyboardType = TextInputType.phone;
        break;
      case FieldType.date:
        keyboardType = TextInputType.datetime;
        break;
      case FieldType.longText:
        keyboardType = TextInputType.multiline;
        break;
      default:
        keyboardType = TextInputType.text;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${field.label}${field.isRequired ? ' *' : ' (Optional)'}',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          maxLines: field.type == FieldType.longText ? 3 : 1,
          decoration: InputDecoration(
            hintText: 'Enter ${field.label.toLowerCase()}',
            errorText: error,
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
            if (_errors[field.id] != null) {
              setState(() => _errors[field.id] = null);
            }
          },
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}
