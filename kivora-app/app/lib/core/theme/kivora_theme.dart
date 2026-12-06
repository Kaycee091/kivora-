import 'package:flutter/material.dart';

/// Kivora colour tokens. Values follow the active theme (light or dark) and the
/// branch's brand colour, set through [configure] by the app shell, which
/// rebuilds the widget tree whenever either changes.
class KivoraColors {
  KivoraColors._();

  static bool _dark = false;
  static Color? _brandPrimary;
  static Color? _brandAccent;

  /// Kivora's own teal, used when a branch has no brand colour.
  static const Color kivoraTeal = Color(0xFF0D9488);

  static bool get isDark => _dark;

  /// Applies the theme brightness and an optional branch brand colour.
  /// The brand colour is adjusted, if needed, so white text on it and the
  /// colour itself on the page background both stay readable.
  static void configure({required bool dark, Color? brandPrimary, Color? brandSecondary}) {
    _dark = dark;
    _brandPrimary = brandPrimary == null ? null : readableBrand(brandPrimary, dark: dark);
    _brandAccent = brandSecondary == null ? null : readableBrand(brandSecondary, dark: dark);
  }

  // Brand
  static Color get primary => _brandPrimary ?? kivoraTeal;
  static Color get primaryDark =>
      _brandPrimary != null ? Color.lerp(_brandPrimary, Colors.black, 0.2)! : const Color(0xFF0F766E);
  static Color get primaryLight => _dark
      ? Color.alphaBlend(primary.withValues(alpha: 0.35), const Color(0xFF0B1220))
      : Color.alphaBlend(primary.withValues(alpha: 0.22), Colors.white);
  static Color get primarySubtle => _dark
      ? Color.alphaBlend(primary.withValues(alpha: 0.18), const Color(0xFF0B1220))
      : Color.alphaBlend(primary.withValues(alpha: 0.07), Colors.white);

  /// The branch's accent colour (highlights, selected chips, the floating
  /// action button). Falls back to the main colour.
  static Color get accent => _brandAccent ?? primary;
  static Color get accentSubtle => _dark
      ? Color.alphaBlend(accent.withValues(alpha: 0.22), const Color(0xFF0B1220))
      : Color.alphaBlend(accent.withValues(alpha: 0.12), Colors.white);

  // Background & surfaces
  static Color get background => _dark ? const Color(0xFF0B1220) : const Color(0xFFF8FAFC);
  static Color get surface => _dark ? const Color(0xFF131C2E) : const Color(0xFFFFFFFF);
  static Color get surfaceMuted => _dark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
  static Color get border => _dark ? const Color(0xFF2A3A52) : const Color(0xFFE2E8F0);
  static Color get borderStrong => _dark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);

  // Text
  static Color get textPrimary => _dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
  static Color get textSecondary => _dark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
  static Color get textMuted => _dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

  // Feedback
  static Color get success => _dark ? const Color(0xFF34D399) : const Color(0xFF10B981);
  static Color get successSurface => _dark ? const Color(0xFF0B2E24) : const Color(0xFFECFDF5);
  static Color get warning => _dark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);
  static Color get warningSurface => _dark ? const Color(0xFF332508) : const Color(0xFFFFFBEB);
  static Color get error => _dark ? const Color(0xFFF87171) : const Color(0xFFEF4444);
  static Color get errorSurface => _dark ? const Color(0xFF3B1515) : const Color(0xFFFEF2F2);
  static Color get info => _dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
  static Color get infoSurface => _dark ? const Color(0xFF0C2A3D) : const Color(0xFFF0F9FF);

  /// WCAG contrast ratio between two colours (1–21).
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// Darkens [c] until white text on it reaches 3:1 (large/bold text and
  /// buttons), then, in dark mode, makes sure it still stands out on the page.
  static Color readableBrand(Color c, {required bool dark}) {
    var out = c.withValues(alpha: 1);
    for (var i = 0; i < 20 && contrast(out, Colors.white) < 3.0; i++) {
      out = Color.lerp(out, Colors.black, 0.08)!;
    }
    if (dark) {
      const page = Color(0xFF0B1220);
      for (var i = 0; i < 20 && contrast(out, page) < 2.4 && contrast(out, Colors.white) > 3.2; i++) {
        out = Color.lerp(out, Colors.white, 0.06)!;
      }
    }
    return out;
  }
}

class KivoraTheme {
  static ThemeData get lightTheme => build(dark: false);
  static ThemeData get darkTheme => build(dark: true);

  /// Builds the Material theme from the current [KivoraColors] values.
  static ThemeData build({required bool dark}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: KivoraColors.primary,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: KivoraColors.primary,
      onPrimary: Colors.white,
      primaryContainer: KivoraColors.primaryLight,
      onPrimaryContainer: KivoraColors.textPrimary,
      secondary: KivoraColors.accent,
      onSecondary: Colors.white,
      secondaryContainer: KivoraColors.accentSubtle,
      onSecondaryContainer: KivoraColors.textPrimary,
      tertiary: KivoraColors.accent,
      surface: KivoraColors.surface,
      onSurface: KivoraColors.textPrimary,
      onSurfaceVariant: KivoraColors.textSecondary,
      surfaceContainerHighest: KivoraColors.surfaceMuted,
      outline: KivoraColors.border,
      error: KivoraColors.error,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: KivoraColors.background,
      canvasColor: KivoraColors.surface,
      dividerColor: KivoraColors.border,
      appBarTheme: AppBarTheme(
        backgroundColor: KivoraColors.background,
        foregroundColor: KivoraColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: KivoraColors.primary),
        actionsIconTheme: IconThemeData(color: KivoraColors.primary),
        titleTextStyle: TextStyle(
          color: KivoraColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: KivoraColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          elevation: 0,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(backgroundColor: KivoraColors.primary, foregroundColor: Colors.white),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            foregroundColor: KivoraColors.primary, side: BorderSide(color: KivoraColors.primary.withValues(alpha: 0.6))),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: KivoraColors.primary)),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(highlightColor: KivoraColors.primarySubtle)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: KivoraColors.accent,
        foregroundColor: Colors.white,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: KivoraColors.surface,
        indicatorColor: KivoraColors.primaryLight,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? KivoraColors.primary : KivoraColors.textMuted)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? KivoraColors.primary : KivoraColors.textMuted)),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: KivoraColors.surface,
        selectedItemColor: KivoraColors.primary,
        unselectedItemColor: KivoraColors.textMuted,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: KivoraColors.surface,
        indicatorColor: KivoraColors.primaryLight,
        selectedIconTheme: IconThemeData(color: KivoraColors.primary),
        unselectedIconTheme: IconThemeData(color: KivoraColors.textMuted),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: KivoraColors.primary,
        unselectedLabelColor: KivoraColors.textMuted,
        indicatorColor: KivoraColors.primary,
        dividerColor: KivoraColors.border,
      ),
      chipTheme: ChipThemeData(
        selectedColor: KivoraColors.accentSubtle,
        checkmarkColor: KivoraColors.accent,
        side: BorderSide(color: KivoraColors.border),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor:
            WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? KivoraColors.primary : null),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor:
            WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? KivoraColors.primary : null),
        checkColor: const WidgetStatePropertyAll(Colors.white),
      ),
      radioTheme: RadioThemeData(
        fillColor:
            WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? KivoraColors.primary : null),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: KivoraColors.primary),
      popupMenuTheme: PopupMenuThemeData(color: KivoraColors.surface),
      drawerTheme: DrawerThemeData(backgroundColor: KivoraColors.surface),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: KivoraColors.primary,
        selectionHandleColor: KivoraColors.primary,
        selectionColor: KivoraColors.primary.withValues(alpha: 0.3),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: KivoraColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: KivoraColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: KivoraColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: KivoraColors.primary, width: 2),
        ),
        hintStyle: TextStyle(color: KivoraColors.textMuted, fontSize: 14),
        labelStyle: TextStyle(color: KivoraColors.textSecondary),
      ),
      cardTheme: CardThemeData(
        color: KivoraColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: KivoraColors.border),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: KivoraColors.surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: KivoraColors.surface),
      listTileTheme: ListTileThemeData(iconColor: KivoraColors.textSecondary, textColor: KivoraColors.textPrimary),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? const Color(0xFF1E293B) : const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
