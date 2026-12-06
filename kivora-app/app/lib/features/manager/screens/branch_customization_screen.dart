import '../../../core/l10n/strings.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/branch_header.dart';
import '../../../core/widgets/kivora_states.dart';

/// Branch admins set the branch's display name, logo (and where it sits in
/// the header) and colours. Changes reach every member of this branch only.
/// Colours are adjusted automatically, if needed, to stay readable in light
/// and dark mode.
class BranchCustomizationScreen extends StatefulWidget {
  const BranchCustomizationScreen({super.key});
  @override
  State<BranchCustomizationScreen> createState() => _BranchCustomizationScreenState();
}

class _BranchCustomizationScreenState extends State<BranchCustomizationScreen> {
  final _service = BranchProfileService();
  final _name = TextEditingController();
  final _primary = TextEditingController();
  final _secondary = TextEditingController();
  final _banner = TextEditingController();
  String _savedBanner = '';
  String _position = 'left';
  int _logoSize = 40;
  int _savedLogoSize = 40;
  String? _logoUrl;
  bool _loaded = false;
  bool _saving = false;
  bool _uploading = false;
  String? _error;

  static const _swatches = [
    '#0D9488',
    '#2563EB',
    '#7C3AED',
    '#DB2777',
    '#DC2626',
    '#EA580C',
    '#CA8A04',
    '#16A34A',
    '#0F172A'
  ];

  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _primary.dispose();
    _secondary.dispose();
    _banner.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _branchId;
    if (id == null) return;
    try {
      final p = await _service.fetch(id);
      if (!mounted) return;
      setState(() {
        _name.text = p.displayName ?? '';
        _primary.text = p.brandPrimary == null ? '' : BranchProfile.toHex(p.brandPrimary!);
        _secondary.text = p.brandSecondary == null ? '' : BranchProfile.toHex(p.brandSecondary!);
        _position = p.logoPosition;
        _logoSize = _savedLogoSize = p.logoSize;
        _logoUrl = p.logoUrl;
        _banner.text = _savedBanner = p.bannerText?.trim() ?? '';
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load the branch.');
    }
  }

  Future<void> _pickLogo() async {
    final id = _branchId;
    if (id == null) return;
    final res = await FilePicker.pickFiles(
        type: FileType.custom, allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'], withData: true);
    final f = res?.files.singleOrNull;
    if (f?.bytes == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await _service.uploadLogo(id, f!.bytes!, f.extension ?? f.name.split('.').last);
      if (mounted) setState(() => _logoUrl = url);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  String? _hexOrNull(TextEditingController c) {
    final t = c.text.trim().toUpperCase();
    if (t.isEmpty) return null;
    return t.startsWith('#') ? t : '#$t';
  }

  Future<void> _save({bool reset = false}) async {
    final id = _branchId;
    if (id == null) return;
    final changes = reset
        ? <String, dynamic>{
            'display_name': null,
            'logo_url': null,
            'logo_position': 'left',
            if (_savedLogoSize != 40) 'logo_size': 40,
            'brand_primary': null,
            'brand_secondary': null,
            if (_savedBanner.isNotEmpty) 'banner_text': null,
          }
        : <String, dynamic>{
            'display_name': _name.text.trim().isEmpty ? null : _name.text.trim(),
            'logo_url': _logoUrl,
            'logo_position': _position,
            // Only sent when changed, so the rest still saves on an older database.
            if (_logoSize != _savedLogoSize) 'logo_size': _logoSize,
            'brand_primary': _hexOrNull(_primary),
            'brand_secondary': _hexOrNull(_secondary),
            // Only sent when changed (empty = back to the default text).
            if (_banner.text.trim() != _savedBanner) 'banner_text': _banner.text.trim(),
          };
    if (reset) {
      final ok = await confirmKivora(context,
          title: 'Use Kivora defaults?',
          message: 'The branch name, logo, colours and home banner go back to the Kivora defaults for everyone in this branch.',
          confirmLabel: 'Reset');
      if (!ok) return;
    }
    setState(() => _saving = true);
    try {
      final saved = await _service.update(id, changes);
      _savedLogoSize = saved.logoSize;
      _savedBanner = saved.bannerText?.trim() ?? '';
      if (!mounted) return;
      if (reset) await _load();
      if (mounted) showKivoraSnack(context, reset ? 'Kivora defaults restored.' : 'Branch customization saved.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = BranchProfile.parseHex(_hexOrNull(_primary));
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Branch customization',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings')),
      body: _error != null
          ? KivoraErrorView(message: _error!, onRetry: _load)
          : !_loaded
              ? const KivoraLoadingView()
              : ListView(padding: const EdgeInsets.all(16), children: [
                  KivoraCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Current header'), style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      const SizedBox(height: 6),
                      const BranchHeader(),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  KivoraCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(
                        key: const Key('custom-name'),
                        controller: _name,
                        maxLength: 60,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                          helperText:
                              'Shown in the app instead of the branch name. Leave empty to use the branch name.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            border: Border.all(color: KivoraColors.border),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _logoUrl != null && _logoUrl!.startsWith('http')
                              ? Image.network(_logoUrl!, fit: BoxFit.cover)
                              : Icon(Icons.image_outlined, color: KivoraColors.textMuted),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            OutlinedButton.icon(
                              onPressed: _uploading ? null : _pickLogo,
                              icon: _uploading
                                  ? const SizedBox(
                                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.upload, size: 18),
                              label: Text(_logoUrl == null ? 'Upload logo' : 'Change logo'),
                            ),
                            if (_logoUrl != null)
                              TextButton(
                                onPressed: () => setState(() => _logoUrl = null),
                                child: Text(tr('Remove logo')),
                              ),
                            Text(tr('PNG, JPG or WebP, up to 2 MB.'),
                                style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted)),
                          ]),
                        ),
                      ]),
                      SizedBox(height: 14),
                      Text(tr('Logo position'), style: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 6),
                      SegmentedButton<String>(
                        segments: [
                          ButtonSegment(value: 'left', label: Text(tr('Left')), icon: Icon(Icons.format_align_left)),
                          ButtonSegment(
                              value: 'center', label: Text(tr('Center')), icon: Icon(Icons.format_align_center)),
                          ButtonSegment(value: 'right', label: Text(tr('Right')), icon: Icon(Icons.format_align_right)),
                        ],
                        selected: {_position},
                        onSelectionChanged: (s) => setState(() => _position = s.first),
                      ),
                      SizedBox(height: 14),
                      Row(children: [
                        Expanded(child: Text(tr('Logo size'), style: TextStyle(fontWeight: FontWeight.w600))),
                        Text('$_logoSize px', style: TextStyle(color: KivoraColors.textMuted)),
                      ]),
                      Slider(
                        key: const Key('logo-size-slider'),
                        min: BranchProfile.minLogoSize.toDouble(),
                        max: BranchProfile.maxLogoSize.toDouble(),
                        divisions: (BranchProfile.maxLogoSize - BranchProfile.minLogoSize) ~/ 4,
                        value: _logoSize.toDouble(),
                        label: '$_logoSize',
                        onChanged: (v) => setState(() => _logoSize = v.round()),
                      ),
                      Text(tr('Preview'), style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                      SizedBox(height: 6),
                      _HeaderPreview(position: _position, size: _logoSize, name: _name.text, logoUrl: _logoUrl),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  KivoraCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr('Home banner'), style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('custom-banner'),
                        controller: _banner,
                        maxLength: BranchProfile.maxBannerLength,
                        maxLines: 3,
                        minLines: 1,
                        decoration: InputDecoration(
                          labelText: tr('Banner text'),
                          hintText: tr(BranchProfile.defaultBanner),
                          helperText: tr('Shown on every member’s home screen. Leave empty to use the default text.'),
                          helperMaxLines: 2,
                          suffixIcon: _banner.text.isEmpty
                              ? null
                              : IconButton(
                                  key: const Key('custom-banner-clear'),
                                  tooltip: tr('Use the default text'),
                                  icon: const Icon(Icons.restart_alt),
                                  onPressed: () => setState(() => _banner.clear()),
                                ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  KivoraCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr('Colours'), style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final hex in _swatches)
                          InkWell(
                            onTap: () => setState(() => _primary.text = hex),
                            customBorder: const CircleBorder(),
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: BranchProfile.parseHex(hex),
                              child: _hexOrNull(_primary) == hex
                                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                                  : null,
                            ),
                          ),
                      ]),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('custom-primary'),
                        controller: _primary,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Main colour (hex)',
                          hintText: '#0D9488',
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(12),
                            child: CircleAvatar(radius: 8, backgroundColor: preview ?? KivoraColors.kivoraTeal),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('custom-secondary'),
                        controller: _secondary,
                        decoration:
                            const InputDecoration(labelText: 'Accent colour (hex, optional)', hintText: '#6366F1'),
                      ),
                      if (preview != null) ...[
                        const SizedBox(height: 12),
                        Row(children: [
                          _previewChip('Light', KivoraColors.readableBrand(preview, dark: false)),
                          const SizedBox(width: 8),
                          _previewChip('Dark', KivoraColors.readableBrand(preview, dark: true)),
                        ]),
                        const SizedBox(height: 4),
                        Text(tr('Buttons use this colour, adjusted if needed so text on it stays readable.'),
                            style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('custom-save'),
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: _saving || _uploading ? null : _save,
                    child: Text(tr('Save')),
                  ),
                  TextButton(
                    onPressed: _saving ? null : () => _save(reset: true),
                    child: Text(tr('Use Kivora defaults')),
                  ),
                ]),
    );
  }

  Widget _previewChip(String label, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.center,
          child: Text('$label mode', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      );
}

/// What the home header will look like: the same layout rules as the real
/// header (the logo never covers the buttons), with the unsaved choices.
class _HeaderPreview extends StatelessWidget {
  const _HeaderPreview({required this.position, required this.size, required this.name, this.logoUrl});
  final String position;
  final int size;
  final String name;
  final String? logoUrl;

  @override
  Widget build(BuildContext context) {
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: logoUrl != null && logoUrl!.startsWith('http')
          ? Image.network(logoUrl!,
              width: size.toDouble(), height: size.toDouble(), fit: BoxFit.cover, errorBuilder: (_, __, ___) => _mark())
          : _mark(),
    );
    final brand = Row(mainAxisSize: MainAxisSize.min, children: [
      logo,
      const SizedBox(width: 8),
      Flexible(
        child: Text(name.trim().isEmpty ? (BranchProfileService().current?.name ?? 'Branch') : name.trim(),
            overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
    ]);
    const acts = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.mail_outline, size: 22),
      SizedBox(width: 12),
      Icon(Icons.notifications_none, size: 22),
    ]);
    return Container(
      key: const Key('logo-preview'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: KivoraColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KivoraColors.border),
      ),
      height: (size > 40 ? size + 8 : 48) + 8,
      child: switch (position) {
        'right' => Row(children: [
            acts,
            const SizedBox(width: 8),
            Expanded(child: Align(alignment: Alignment.centerRight, child: brand))
          ]),
        'center' => Row(children: [Expanded(child: Center(child: brand)), const SizedBox(width: 8), acts]),
        _ => Row(children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: brand)),
            const SizedBox(width: 8),
            acts
          ]),
      },
    );
  }

  Widget _mark() => Container(
        width: size.toDouble(),
        height: size.toDouble(),
        color: KivoraColors.primary,
        alignment: Alignment.center,
        child: Text('K', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: size * 0.58)),
      );
}
