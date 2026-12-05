import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Edit the signed-in user's profile: photo, name, phone, ID number and class.
/// The email address is the sign-in identity and is shown read-only.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _profiles = ProfileService();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _idCode = TextEditingController();
  final _className = TextEditingController();
  Map<String, String> _errors = const {};
  bool _loading = true;
  String? _loadError;
  bool _saving = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _idCode.dispose();
    _className.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final p = await _profiles.load();
      _name.text = p.fullName;
      _phone.text = p.phone;
      _idCode.text = p.identifierCode;
      _className.text = p.className;
    } catch (e) {
      _loadError = kErrorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _back() => context.canPop()
      ? context.pop()
      : context.go(KivoraService().isManagerOrAdmin ? '/manager/settings' : '/member/profile');

  Future<void> _pickPhoto() async {
    final result = await FilePicker.pickFiles(type: FileType.image, withData: true);
    final bytes = result?.files.firstOrNull?.bytes;
    if (bytes == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      await _profiles.uploadAvatar(bytes);
      if (mounted) showKivoraSnack(context, 'Profile photo updated.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _save() async {
    final errors = ProfileService.validate(
        fullName: _name.text, phone: _phone.text, identifierCode: _idCode.text, className: _className.text);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      await _profiles.save(
          fullName: _name.text, phone: _phone.text, identifierCode: _idCode.text, className: _className.text);
      if (!mounted) return;
      showKivoraSnack(context, 'Profile saved.');
      _back();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Edit Profile'), onBack: _back),
      body: _loading
          ? const KivoraLoadingView()
          : _loadError != null
              ? KivoraErrorView(message: _loadError!, onRetry: _load)
              : ListenableBuilder(
                  listenable: _profiles,
                  builder: (context, _) {
                    final p = _profiles.profile;
                    return ListView(padding: const EdgeInsets.all(24), children: [
                      Center(
                        child: Stack(children: [
                          KivoraAvatar(name: p?.fullName ?? '', imageUrl: p?.avatarUrl, radius: 48),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Material(
                              color: KivoraColors.primary,
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: tr('Change photo'),
                                onPressed: _uploading ? null : _pickPhoto,
                                icon: _uploading
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.camera_alt, color: Colors.white, size: 18),
                              ),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(onPressed: _uploading ? null : _pickPhoto, child: Text(tr('Change photo'))),
                      ),
                      const SizedBox(height: 12),
                      _field(tr('Full Name'), _name, 'fullName', hints: const [AutofillHints.name]),
                      _field(tr('Phone Number'), _phone, 'phone',
                          keyboard: TextInputType.phone, hints: const [AutofillHints.telephoneNumber]),
                      _field('Student / Staff ID number', _idCode, 'identifierCode'),
                      _field(tr('Class'), _className, 'className',
                          helper: 'For example: JSS 2B, Year 3, Evening group'),
                      const SizedBox(height: 4),
                      KivoraInfoRow(icon: Icons.email_outlined, label: tr('Email'), value: p?.email ?? ''),
                      Text(tr('Your email is your sign-in address and cannot be changed here.'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      const SizedBox(height: 28),
                      FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : Text(tr('Save Changes')),
                      ),
                    ]);
                  },
                ),
    );
  }

  Widget _field(String label, TextEditingController c, String key,
          {TextInputType? keyboard, List<String>? hints, String? helper}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
          controller: c,
          keyboardType: keyboard,
          autofillHints: hints,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_errors.containsKey(key)) setState(() => _errors = Map.of(_errors)..remove(key));
          },
          decoration: InputDecoration(labelText: label, helperText: helper, errorText: _errors[key]),
        ),
      );
}
