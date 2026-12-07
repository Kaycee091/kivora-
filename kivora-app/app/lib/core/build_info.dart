/// Identifies the exact build that is running. Set by scripts/build-mobile.ps1
/// (and scripts/build-mobile.sh on macOS) with --dart-define=KIVORA_BUILD=...;
/// empty for `flutter run` and test builds. Shown on the About screen so the
/// installed app can be checked against the build that was just made.
const String kBuildStamp = String.fromEnvironment('KIVORA_BUILD');
