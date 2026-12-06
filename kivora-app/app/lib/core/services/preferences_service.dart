import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import 'storage_service.dart';

/// App appearance and language, stored on the device.
class PreferencesService extends ChangeNotifier with WidgetsBindingObserver {
  static final PreferencesService _instance = PreferencesService._();
  factory PreferencesService() => _instance;
  PreferencesService._();

  static const _themeKey = 'kivora_pref_theme_mode';
  static const _localeKey = 'kivora_pref_locale';
  static const _permissionsIntroKey = 'kivora_pref_permissions_intro_done';

  // Kivora's original look is light; dark or system only when the user picks it.
  ThemeMode _themeMode = ThemeMode.light;
  String _localeCode = 'en';
  bool _permissionsIntroDone = false;
  bool _loaded = false;
  bool _observing = false;

  ThemeMode get themeMode => _themeMode;
  String get localeCode => _localeCode;
  Locale get locale => Locale(_localeCode);
  bool get permissionsIntroDone => _permissionsIntroDone;
  bool get loaded => _loaded;

  /// The brightness actually in use (resolves "system").
  bool get isDark => switch (_themeMode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
      };

  Future<void> load() async {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    if (_loaded) return;
    final storage = StorageService();
    _themeMode = switch (await storage.getString(_themeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      // "System" was replaced by Default, which is the light theme.
      _ => ThemeMode.light,
    };
    final code = await storage.getString(_localeKey);
    _localeCode = (code != null && AppStrings.supported.containsKey(code)) ? code : 'en';
    AppStrings.setLocale(_localeCode);
    _permissionsIntroDone = (await storage.getString(_permissionsIntroKey)) == 'true';
    _loaded = true;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == ThemeMode.system) mode = ThemeMode.light; // Default is light
    if (mode == _themeMode) return;
    _themeMode = mode;
    await StorageService().setString(
        _themeKey,
        switch (mode) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
        });
    notifyListeners();
  }

  /// Only languages listed in [AppStrings.supported] can be chosen.
  Future<void> setLocale(String code) async {
    if (!AppStrings.supported.containsKey(code) || code == _localeCode) return;
    _localeCode = code;
    AppStrings.setLocale(code);
    await StorageService().setString(_localeKey, code);
    notifyListeners();
  }

  Future<void> markPermissionsIntroDone() async {
    _permissionsIntroDone = true;
    await StorageService().setString(_permissionsIntroKey, 'true');
    notifyListeners();
  }

  @override
  void didChangePlatformBrightness() {
    if (_themeMode == ThemeMode.system) notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _themeMode = ThemeMode.light;
    _localeCode = 'en';
    AppStrings.setLocale('en');
    _permissionsIntroDone = false;
    _loaded = false;
  }
}
