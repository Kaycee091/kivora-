import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/theme/kivora_theme.dart';
import 'package:kivora_app/features/manager/widgets/branch_colour_picker.dart';

/// Branch colours: chosen visually (no colour codes on screen), saved per
/// branch, applied through the shared theme, readable in light and dark.
void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    KivoraService()
        .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');
  });

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go('/manager/settings/customize');
    await tester.pumpAndSettle();
  }

  final code = RegExp(r'#[0-9a-fA-F]{3,8}\b|\b0x[0-9a-fA-F]{6,8}\b|rgba?\(|\bhex\b', caseSensitive: false);
  void expectNoColourCodes(WidgetTester tester) {
    final shown = [
      for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? t.textSpan?.toPlainText() ?? '',
      for (final f in tester.widgetList<TextField>(find.byType(TextField))) ...[
        f.controller?.text ?? '',
        f.decoration?.labelText ?? '',
        f.decoration?.hintText ?? '',
      ],
      for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip))) t.message ?? '',
    ];
    final bad = shown.where(code.hasMatch).toList();
    expect(bad, isEmpty, reason: 'no colour codes may be shown: $bad');
  }

  testWidgets('colours are picked visually, previewed and saved for this branch only', (tester) async {
    tallScreen(tester);
    await open(tester);
    expect(find.byKey(const Key('custom-primary')), findsNothing, reason: 'the old code field is gone');
    expect(find.byKey(const Key('colour-preview-light')), findsOneWidget);
    expect(find.byKey(const Key('colour-preview-dark')), findsOneWidget);
    expectNoColourCodes(tester);

    await tester.tap(find.byKey(const Key('palette-ocean')));
    await tester.pumpAndSettle();
    expectNoColourCodes(tester);
    // Then a single swatch for the accent.
    await tester.ensureVisible(find.byKey(const Key('colour-accent-amber-deep')));
    await tester.tap(find.byKey(const Key('colour-accent-amber-deep')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('custom-save')));
    await tester.tap(find.byKey(const Key('custom-save')));
    await tester.pumpAndSettle();

    final west = await BranchProfileService().fetch('branch-west');
    expect(sameColour(west.brandPrimary, kBrandPalettes.firstWhere((p) => p.name == 'Ocean').primary), isTrue);
    expect(sameColour(west.brandSecondary, Colors.amber[800]), isTrue);
    final east = await BranchProfileService().fetch('branch-east');
    expect(east.brandPrimary, isNull, reason: 'another branch keeps its own colours');
    expect(east.brandSecondary, isNull);
    expectNoColourCodes(tester);
  });

  testWidgets('reset puts the Kivora colours back', (tester) async {
    tallScreen(tester);
    await BranchProfileService().update('branch-west', {'brand_primary': '#C62828', 'brand_secondary': '#EF6C00'});
    await open(tester);
    await tester.ensureVisible(find.byKey(const Key('colour-reset')));
    await tester.tap(find.byKey(const Key('colour-reset')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('custom-save')));
    await tester.tap(find.byKey(const Key('custom-save')));
    await tester.pumpAndSettle();
    final west = await BranchProfileService().fetch('branch-west');
    expect(west.brandPrimary, isNull);
    expect(west.brandSecondary, isNull);
  });

  test('the shared theme uses the branch colours everywhere and stays readable', () {
    for (final dark in [false, true]) {
      for (final p in kBrandPalettes) {
        KivoraColors.configure(dark: dark, brandPrimary: p.primary, brandSecondary: p.accent);
        final t = KivoraTheme.build(dark: dark);
        expect(t.colorScheme.primary, KivoraColors.primary);
        expect(t.colorScheme.secondary, KivoraColors.accent);
        expect(t.floatingActionButtonTheme.backgroundColor, KivoraColors.accent);
        expect(t.tabBarTheme.labelColor, KivoraColors.primary);
        expect(t.bottomNavigationBarTheme.selectedItemColor, KivoraColors.primary);
        expect(t.appBarTheme.iconTheme?.color, KivoraColors.primary);
        expect(t.progressIndicatorTheme.color, KivoraColors.primary);
        // White text on buttons stays readable.
        expect(KivoraColors.contrast(KivoraColors.primary, Colors.white), greaterThanOrEqualTo(3.0));
        expect(KivoraColors.contrast(KivoraColors.accent, Colors.white), greaterThanOrEqualTo(3.0));
      }
      // Even a very light pick is made readable.
      KivoraColors.configure(dark: dark, brandPrimary: Colors.yellow[200], brandSecondary: Colors.white);
      expect(KivoraColors.contrast(KivoraColors.primary, Colors.white), greaterThanOrEqualTo(3.0));
      expect(KivoraColors.contrast(KivoraColors.accent, Colors.white), greaterThanOrEqualTo(3.0));
    }
    // No branch colour: Kivora's default.
    KivoraColors.configure(dark: false);
    expect(KivoraColors.primary, KivoraColors.kivoraTeal);
    expect(KivoraColors.accent, KivoraColors.kivoraTeal);
  });
}
