import 'package:flutter/material.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/kivora_theme.dart';

/// A ready-made pair of branch colours.
class BrandPalette {
  final String name;
  final Color primary;
  final Color accent;
  const BrandPalette(this.name, this.primary, this.accent);
}

const kBrandPalettes = [
  BrandPalette('Ocean', Color(0xFF1976D2), Color(0xFF00ACC1)),
  BrandPalette('Royal', Color(0xFF5E35B1), Color(0xFFFF8F00)),
  BrandPalette('Forest', Color(0xFF2E7D32), Color(0xFF689F38)),
  BrandPalette('Sunset', Color(0xFFE64A19), Color(0xFFD81B60)),
  BrandPalette('Berry', Color(0xFFC2185B), Color(0xFFAB47BC)),
  BrandPalette('Slate', Color(0xFF37474F), Color(0xFF00897B)),
  BrandPalette('Crimson', Color(0xFFC62828), Color(0xFFEF6C00)),
  BrandPalette('Midnight', Color(0xFF1A237E), Color(0xFF039BE5)),
];

/// Swatch grid: colour families in four shades, named for screen readers.
const _families = <(String, MaterialColor)>[
  ('Red', Colors.red),
  ('Pink', Colors.pink),
  ('Purple', Colors.purple),
  ('Violet', Colors.deepPurple),
  ('Indigo', Colors.indigo),
  ('Blue', Colors.blue),
  ('Sky', Colors.lightBlue),
  ('Cyan', Colors.cyan),
  ('Teal', Colors.teal),
  ('Green', Colors.green),
  ('Olive', Colors.lightGreen),
  ('Amber', Colors.amber),
  ('Orange', Colors.orange),
  ('Coral', Colors.deepOrange),
  ('Brown', Colors.brown),
  ('Grey blue', Colors.blueGrey),
];
const _shades = <(String, int)>[('light', 400), ('medium', 600), ('deep', 800), ('darkest', 900)];

bool sameColour(Color? a, Color? b) => a?.toARGB32() == b?.toARGB32();

/// Pick a colour by tapping swatches, or fine-tune it with two sliders
/// (colour and brightness). No colour codes are shown anywhere.
class BranchColourPicker extends StatelessWidget {
  final String keyPrefix;
  final Color? value;
  final ValueChanged<Color?> onChanged;

  /// Label of the "no colour" choice, e.g. "Kivora teal" or "Same as main".
  final String noneLabel;
  final Color noneColour;
  const BranchColourPicker({
    super.key,
    required this.keyPrefix,
    required this.value,
    required this.onChanged,
    required this.noneLabel,
    required this.noneColour,
  });

  Widget _swatch(BuildContext context, {required Key key, required Color c, required String label, required bool selected, required VoidCallback onTap}) {
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          key: key,
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(
                  color: selected ? KivoraColors.textPrimary : KivoraColors.border, width: selected ? 3 : 1),
            ),
            child: selected
                ? Icon(Icons.check, size: 18, color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white)
                : null,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(value ?? noneColour);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        _swatch(context,
            key: Key('$keyPrefix-none'),
            c: noneColour,
            label: tr(noneLabel),
            selected: value == null,
            onTap: () => onChanged(null)),
        for (final (name, family) in _families)
          for (final (shade, n) in _shades)
            _swatch(context,
                key: Key('$keyPrefix-${name.toLowerCase().replaceAll(' ', '-')}-$shade'),
                c: family[n]!,
                label: '${tr(name)}, ${tr(shade)}',
                selected: sameColour(value, family[n]),
                onTap: () => onChanged(family[n])),
      ]),
      const SizedBox(height: 12),
      Text(tr('Fine-tune'), style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
      _GradientSlider(
        key: Key('$keyPrefix-hue'),
        semanticLabel: tr('Colour'),
        value: hsl.hue / 360,
        colours: [for (var h = 0; h <= 360; h += 30) HSLColor.fromAHSL(1, h.toDouble(), 0.7, 0.45).toColor()],
        onChanged: (v) => onChanged(HSLColor.fromAHSL(1, v * 360, hsl.saturation.clamp(0.35, 1.0), hsl.lightness.clamp(0.2, 0.6)).toColor()),
      ),
      _GradientSlider(
        key: Key('$keyPrefix-lightness'),
        semanticLabel: tr('Brightness'),
        value: ((hsl.lightness - 0.12) / 0.6).clamp(0.0, 1.0),
        colours: [
          hsl.withLightness(0.12).toColor(),
          hsl.withLightness(0.42).toColor(),
          hsl.withLightness(0.72).toColor(),
        ],
        onChanged: (v) => onChanged(hsl.withLightness(0.12 + v * 0.6).toColor()),
      ),
    ]);
  }
}

/// A slider whose track shows the colours it moves through, without numbers.
class _GradientSlider extends StatelessWidget {
  final double value;
  final List<Color> colours;
  final String semanticLabel;
  final ValueChanged<double> onChanged;
  const _GradientSlider(
      {super.key, required this.value, required this.colours, required this.semanticLabel, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Stack(alignment: Alignment.center, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              gradient: LinearGradient(colors: colours),
            ),
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 0,
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            thumbColor: Colors.white,
            overlayColor: KivoraColors.primary.withValues(alpha: 0.12),
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(value: value.clamp(0.0, 1.0), onChanged: onChanged, semanticFormatterCallback: (_) => semanticLabel),
        ),
      ]),
    );
  }
}

/// Live preview of the chosen colours on the parts of the app they change,
/// in light and dark mode, after the readability adjustment.
class BranchColourPreview extends StatelessWidget {
  final Color? primary;
  final Color? accent;
  const BranchColourPreview({super.key, this.primary, this.accent});

  Widget _phone(BuildContext context, {required bool dark}) {
    final p = KivoraColors.readableBrand(primary ?? KivoraColors.kivoraTeal, dark: dark);
    final a = KivoraColors.readableBrand(accent ?? primary ?? KivoraColors.kivoraTeal, dark: dark);
    final bg = dark ? const Color(0xFF0B1220) : const Color(0xFFF8FAFC);
    final surface = dark ? const Color(0xFF131C2E) : Colors.white;
    final text = dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final muted = dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final border = dark ? const Color(0xFF2A3A52) : const Color(0xFFE2E8F0);
    return Expanded(
      child: Container(
        key: Key(dark ? 'colour-preview-dark' : 'colour-preview-light'),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // App bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(children: [
              Icon(Icons.arrow_back, size: 16, color: p),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(tr(dark ? 'Dark mode' : 'Light mode'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: text))),
              Icon(Icons.notifications_none, size: 16, color: p),
            ]),
          ),
          // Tabs
          Row(children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p, width: 2))),
                alignment: Alignment.center,
                child: Text(tr('Active'), style: TextStyle(fontSize: 11, color: p, fontWeight: FontWeight.w600)),
              ),
            ),
            Expanded(
                child: Center(
                    child: Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(tr('Past'), style: TextStyle(fontSize: 11, color: muted))))),
          ]),
          // Card
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.fingerprint, size: 16, color: p),
                const SizedBox(width: 4),
                Expanded(
                    child: Text(tr('Check-In'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: text))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      color: a.withValues(alpha: dark ? 0.25 : 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Text(tr('Active'), style: TextStyle(fontSize: 9.5, color: dark ? Colors.white : a)),
                ),
              ]),
              const SizedBox(height: 8),
              Container(
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p, borderRadius: BorderRadius.circular(13)),
                child: Text(tr('Check In'),
                    style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          // Navigation bar with the floating button
          Container(
            color: surface,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              Icon(Icons.home, size: 16, color: p),
              Icon(Icons.chat_bubble_outline, size: 16, color: muted),
              CircleAvatar(radius: 11, backgroundColor: a, child: const Icon(Icons.add, size: 14, color: Colors.white)),
              Icon(Icons.person_outline, size: 16, color: muted),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        _phone(context, dark: false),
        const SizedBox(width: 10),
        _phone(context, dark: true),
      ]);
}
