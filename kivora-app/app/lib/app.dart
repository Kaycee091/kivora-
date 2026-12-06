import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/l10n/strings.dart';
import 'core/routing/app_router.dart';
import 'core/services/app_lock_service.dart';
import 'core/services/auth_service.dart';
import 'core/services/branch_profile_service.dart';
import 'core/services/preferences_service.dart';
import 'core/services/push_service.dart';
import 'core/theme/kivora_theme.dart';

class KivoraApp extends ConsumerWidget {
  const KivoraApp({super.key});

  /// The theme, branch colour and language the widgets were last built with.
  static String? _lastLook;
  static ThemeData? _theme;

  /// Colour tokens and translations are read while widgets build, so when the
  /// look changes every widget is rebuilt in place. The app is not remounted:
  /// pages keep their state and the screen does not flash or reset.
  static void _rebuildEverything(Element root) {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = PreferencesService();
    final branding = BranchProfileService();
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, branding]),
      builder: (context, _) {
        final dark = prefs.isDark;
        final brand = branding.brandPrimary;
        final accent = branding.brandSecondary;
        KivoraColors.configure(dark: dark, brandPrimary: brand, brandSecondary: accent);
        final look = '${dark ? 'dark' : 'light'}-${brand?.toARGB32()}-${accent?.toARGB32()}-${prefs.localeCode}';
        if (_lastLook != null && _lastLook != look) {
          final root = context as Element;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (root.mounted) _rebuildEverything(root);
          });
        }
        // Reuse the theme while the look is unchanged, so unrelated updates do not
        // restart the theme animation across the whole app.
        if (_lastLook != look || _theme == null) _theme = KivoraTheme.build(dark: dark);
        _lastLook = look;
        final theme = _theme!;
        return MaterialApp.router(
          title: 'Kivora',
          scaffoldMessengerKey: kivoraMessengerKey,
          debugShowCheckedModeBanner: false,
          theme: theme,
          darkTheme: theme,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: prefs.locale,
          supportedLocales: [for (final code in AppStrings.supported.keys) Locale(code)],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: appRouter,
          builder: (context, child) => ListenableBuilder(
            listenable: AuthService(),
            builder: (context, _) {
              final isLiveUnconfigured = AuthService().isLiveMode && !AuthService().isLiveBackendConfigured;
              return Column(
                children: [
                  if (isLiveUnconfigured)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
                      child: const SafeArea(
                        bottom: false,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.cloud_off, size: 14, color: Colors.white),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'LIVE MODE: Supabase backend credentials are not configured.',
                                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(child: AppLockGate(child: child ?? const SizedBox.shrink())),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
