import '../l10n/strings.dart';

/// Greeting for the device's local time: morning 05:00–11:59,
/// afternoon 12:00–16:59, evening otherwise.
String greetingFor(DateTime localTime) {
  final h = localTime.hour;
  if (h >= 5 && h < 12) return tr('Good morning');
  if (h >= 12 && h < 17) return tr('Good afternoon');
  return tr('Good evening');
}
