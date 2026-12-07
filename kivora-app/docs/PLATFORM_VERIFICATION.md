# Kivora: Chrome vs Android vs iOS — why changes went missing, and how to verify a build

## Root cause (found 2026-12-07)

Chrome, Android and iOS all run the same code: one entry point (`app/lib/main.dart`),
one router (`app/lib/core/routing/app_router.dart`), one theme and one set of services.
There are no web-only screens. The `kIsWeb` / `defaultTargetPlatform` checks only switch
device capabilities (push setup, Wi-Fi name, voice-note format, PIN hashing on a worker).

The difference was in the **Android build**:

* Flutter's Gradle task `compileFlutterBuildRelease` decides whether the Dart code changed
  from the dependency file `app/build/app/intermediates/flutter/release/flutter_build.d`.
* That file writes the space in `...\my projects\...` as `my\ projects`. The Flutter Gradle
  plugin un-escapes `\\ ` instead of `\ `, so all ~2,700 Dart paths it gives Gradle point
  to files that do not exist.
* Gradle therefore never saw a Dart change and reported the task UP-TO-DATE. Every
  Android build after 2026-12-05 20:06 repackaged the Dart code compiled then
  (`intermediates/flutter/release/*/app.so`), while the APK file itself got a new date.
* It only recompiled when `pubspec.yaml` or the build options changed.
* `flutter build web` calls `flutter assemble` directly, which tracks changes correctly,
  so Chrome always had the new code. iOS builds run `flutter assemble` from Xcode's build
  script on every build and are not affected.
* Every build was also `1.0.0+1`, so Android accepted older APKs as "updates", and nothing
  in the app showed which build was installed.

Evidence: the APK built 2026-12-06 20:39 contained none of "Manage Check-Ins",
"Recurring schedules" or the Settings account actions; the web build from the same
folder 10 minutes earlier contained all of them.

## Fixes

| Fix | Where |
| --- | --- |
| Flutter's Gradle compile task always runs (`flutter assemble` underneath still skips work when nothing changed) | `app/android/app/build.gradle.kts` |
| Every build gets a new, increasing build number (versionCode / CFBundleVersion) and a build stamp | `scripts/build-mobile.ps1`, `scripts/build-mobile.sh`, `scripts/build-web.ps1` |
| The build stamp is shown in Settings > About Kivora | `app/lib/core/build_info.dart`, `about_screen.dart` |
| The Android script opens the finished APK and fails if the stamp is not inside the compiled Dart code (`libapp.so`) | `scripts/build-mobile.ps1` |
| Chrome: no offline-first service worker (`--pwa-strategy=none`), so a new deploy is loaded at once; the empty worker also replaces an old caching one | `scripts/build-web.ps1` |
| Builds refuse a defines file that contains a server-only secret | all three scripts |

Proof that the Gradle fix works (2026-12-07): two release builds with the identical
command, where only one Dart constant changed between them. Build 1 contained value A;
build 2 contained value B and no longer contained A. Before the fix, build 2 would have
shipped A.

## How to build

```powershell
# Android (Windows)
powershell -ExecutionPolicy Bypass -File scripts\build-mobile.ps1 -DefinesFile <path>\phone-defines.json
# -> dist\Kivora-<version>+<build>.apk  (install this file, nothing else)

# Chrome
powershell -ExecutionPolicy Bypass -File scripts\build-web.ps1 -DefinesFile <path>\web-defines.json
```

```bash
# iOS (macOS only)
scripts/build-mobile.sh <path>/phone-defines.json ipa
```

All builds use the same Supabase project and API (`SUPABASE_URL`, `SUPABASE_ANON_KEY`,
`KIVORA_API_URL`). The web file additionally has the Firebase web keys for browser push.
After installing, open **Settings > About Kivora**: it must show the version, build number
and stamp printed by the script. If it does not, the phone is running another build.

## Feature checklist

Legend: **yes (code)** = the feature's code is inside that build (checked in the compiled
output); **tests** = covered by automated tests (Flutter widget/integration tests, or the
Postgres harness `server/supabase/tests/rls_harness.mjs`); **device** = checked by hand on
a real phone or browser. Nothing in this table has been checked on a physical phone yet.

| Feature | Chrome | Android APK | iOS | Works (tests) | Backend data | Permissions / branch rules |
| --- | --- | --- | --- | --- | --- | --- |
| Check-in only during an admin session (00021) | yes (code) | yes (code) | same code; not built | Flutter + harness | same Supabase | enforced in database |
| Recurring schedules (00022) | yes (code) | yes (code) | same code; not built | Flutter + harness | needs migration 00022 on live | enforced in database |
| Check-in turns off at the end time | yes (code) | yes (code) | same code; not built | Flutter + harness | server time | enforced in database |
| Branch colours (picker, no codes, theme) | yes (code) | yes (code) | same code; not built | Flutter | branch row | admin-only update |
| Settings: Leave Branch / Deactivate Account | yes (code) | yes (code) | same code; not built | Flutter + harness + web admin tests | same Supabase / API | own account only |
| Admin hand-over before leaving | yes (code) | yes (code) | same code; not built | Flutter + harness | needs migration 00022 on live | owner only, enforced in database |
| Role pages on the member dashboard | yes (code) | yes (code) | same code; not built | Flutter + harness | `my_branch_permissions` | enforced in database |
| Membership changes / "no longer a member" | yes (code) | yes (code) | same code; not built | Flutter + harness | same Supabase | enforced in database |
| In-app notifications (realtime) | yes (code) | yes (code) | same code; not built | Flutter | same Supabase | per user |
| Push notifications | browser push (Firebase web) | FCM (google-services.json) | **not configured**: no GoogleService-Info.plist / push entitlement | — | — | — |

## Known limits

* **iOS** cannot be built on Windows. Run `scripts/build-mobile.sh` on a Mac with Xcode.
  For iOS push, register the iOS app in Firebase, add `GoogleService-Info.plist` to
  `ios/Runner`, enable Push Notifications (aps-environment) and upload an APNs key.
* **Release signing:** release APKs are signed with the debug key of the PC that builds
  them. A build from another PC cannot update an installed app (Android refuses a
  different signature). Before publishing, create a release keystore (kept out of git)
  and switch `signingConfig` to it; installed copies must be uninstalled once then.
* The project path contains a space. The Gradle fix makes that harmless; moving the
  project to a path without spaces is also fine.
