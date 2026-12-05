# Kivora feature update — implementation checklist

Status key:
- `[x]` implemented and verified by the check named in the row
- `[~]` implemented, but part of it can only be checked on a real device or after the migration is applied (reason given)
- `[ ]` not done

## How things were verified

- **App:** `flutter analyze` (no issues) and `flutter test`. Tests run against the in-memory store, not the live database.
- **Database:** `server/supabase/migrations/00017_feature_update.sql` is additive and idempotent, and deletes no rows from user tables. It is checked with the PGlite harness in `server/supabase/tests` (183/183 checks pass). That harness is a local Postgres simulation.
- **Live database:** the tables migration 00017 adds (`chat_messages`, `member_ids`, `timetable_entries`) exist on the live Supabase project. Anonymous requests to them are refused by RLS (42501), so they are present and protected. Signed-in behaviour on the live project has not been checked end to end.
- **Not run:** nothing here was run on a physical phone.

## Status by spec section

| # | Feature | Status | Verified by |
|---|---------|--------|-------------|
| 2 | Profile: edit fields, Department → Class, avatar upload | [~] | Widget test opens Edit Profile. Avatar upload needs live storage and a device. |
| 3 | Notifications: one list | [~] | Analyze. Visual check only. |
| 4 | App lock: hashed 6-digit PIN, fingerprint only, forgot-PIN email, lock timing | [~] | PIN hashing and weak-PIN rules have unit tests. Fingerprint prompt needs a device. Forgot-PIN email needs the API and SMTP. |
| 5 | Password reset: code + new + confirm, eye toggles, generic message | [x] | Widget test `password_reset_sheet_test.dart` |
| 6 | Unique case-insensitive email | [x] | Harness |
| 7 | Member ID: 6 digits, sign in with it, restricted visibility | [x] | Harness, unit test, sign-in widget tests |
| 7 | Digital ID QR: signed and verifiable | [~] | API tests. Camera scan needs a device. |
| 8 | Greeting by local time | [x] | Unit test `greetingFor` |
| 9 | Light/dark theme, persisted | [~] | Analyze. Settings control exists; no dedicated test. |
| 10 | Language: functional, only implemented languages offered (en, fr) | [~] | Unit test for switching and fallback. Every screen label, dialog, button, empty/error state and in-app error message now goes through `tr()` with a French entry. Still English: notification titles written by the database and the email templates. |
| 11 | Device permissions: real status, first-launch intro | [~] | Reads real status via permission_handler. Android: notification permission declared (Android 13+); photos need no permission (system picker). iOS: photo permission row and usage strings. Real prompts need a device. |
| 11 | Branded emails | [~] | API render tests. Sending needs SMTP credentials. |
| 12 | Branch chat: attachments, delete for me/everyone, lock, pin, mentions, reconnect | [~] | Harness (RLS and RPCs). Unit tests for send, pin, delete and file rules. Upload, preview and open need live storage and a device. |
| 13 | Attendance verification: Wi-Fi / location ≤ 10 km / fingerprint, any combination | [~] | Harness for `record_attendance`. Unit tests for settings validation. Widget test for check-in showing only enabled methods. Real GPS, Wi-Fi and fingerprint need a device. |
| 14 | Manager dashboard boxes clickable | [~] | Analyze. Manual check. |
| 15 | Branch transfer removed | [x] | No route, screen or service references remain (code search). Harness: transfer functions dropped, history rows kept. |
| 16 | Home message icon: Branch chat and Announcements only | [~] | Analyze. |
| 17 | Announcements: on home 24 h, audience-scoped, category and icon | [x] | Harness (audience). Unit tests (24 h, category, icon). |
| 18 | Simplified timetable editor; members see their class plus whole-branch slots | [~] | Harness. Unit tests for entry validation. No widget test. |
| 19 | Record details: avatar, name, member ID | [~] | Analyze. |
| 20 | Leave management removed (corrections kept) | [x] | Code search. Harness: "new leave requests can no longer be created". |
| 21 | Personal messages member ↔ admin | [~] | Harness (RLS: member ↔ admin only). |
| 22 | Branch code uniqueness | [x] | Harness. Generate checks each candidate with the server and retries if taken (unit test). Invite-code creation no longer revokes the old code before the new one is saved. |
| 23 | Role managers: several members per role, immediate permissions | [~] | Harness (`has_branch_permission`). Realtime reload needs the live database. |
| 24 | Members, admin view: Remove instead of Deactivate; four sections | [x] | Harness (`remove_branch_member`). Widget test (tabs, no Deactivate). Members whose role allows removing members or viewing IDs can open member records too; the server checks each action. |
| 25 | Members, member view: directory with search and read-only public profile | [~] | Harness (`branch_member_directory`). |
| 26 | Branch info: admins edit, members view | [~] | Analyze. |
| 27 | Advanced Settings opens settings; audit log has its own entry | [~] | Analyze. |
| 28 | Branch customization: name, logo, position, colours, defaults | [~] | Unit tests for validation. Logo upload needs live storage. |
| 29 | Android | [~] | Manifest permissions added (Wi-Fi state, camera, fingerprint, intent queries). MainActivity is a FlutterFragmentActivity. Release build: see below. |
| 29 | iOS | [~] | `ios/` project generated. Info.plist usage strings, Wi-Fi entitlement and launcher icons configured. Not built: iOS builds need a Mac with Xcode. |
| 32 | Kivora launcher icon | [x] | Generated by `tool/generate_icon_test.dart` and `flutter_launcher_icons` for Android (legacy and adaptive), iOS (opaque square) and web. |
| 29 | Sign-out / account switch | [x] | Chat, personal messages and profile caches cleared on sign-out (unit test). |

## iOS

The `ios/` project was generated with `flutter create --platforms=ios`. It has the location, camera, photo and Face ID usage strings and the Access WiFi Information entitlement. On a Mac: run `flutter build ios`, then set the signing team in Xcode. Because of the Wi-Fi entitlement, the App ID needs that capability enabled.

## Known gaps

- Push notifications (Firebase project `kivora-afd3f`):
  - **App (Android):** `google-services.json` is in `android/app`. The app registers its token after sign-in and removes it on sign-out (`PushService`). Not yet tested on a phone.
  - **Database:** migration `00018_push_notifications.sql` adds `push_tokens`, `notifications.push_sent_at` and the register/unregister/claim functions. Checked with the PGlite harness (200/200). **Not applied to the live project yet.**
  - **Server:** the API sends a push for each new row in `notifications` (FCM HTTP v1), see `web/admin/src/lib/server/push.ts`. Unit tests cover message building, token clean-up and request signing. It stays off until `FIREBASE_SERVICE_ACCOUNT_FILE` is set; check `GET /api/push/status`.
  - **Not done:** web push (needs the Firebase web config and VAPID key) and iOS (needs `GoogleService-Info.plist` and an APNs key in Firebase).
  - **Limits:** a notification is marked sent before sending, so if FCM is down that push is skipped (the in-app notification still appears). Notifications older than 15 minutes are never pushed.
- In-app notifications work through realtime with or without push.
- The `profiles_select` policy still lets branch peers read each other's phone and identifier. Restricting it needs a column-level change that was not made in this update.
