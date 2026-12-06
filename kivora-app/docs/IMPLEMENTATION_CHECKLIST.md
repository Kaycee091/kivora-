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
  - **Database:** migration `00018_push_notifications.sql` adds `push_tokens`, `notifications.push_sent_at` and the register/unregister/claim functions. Checked with the PGlite harness (now part of the 261-check harness run). **Not applied to the live project yet.**
  - **Server:** the API sends a push for each new row in `notifications` (FCM HTTP v1), see `web/admin/src/lib/server/push.ts`. Unit tests cover message building, token clean-up and request signing. It stays off until `FIREBASE_SERVICE_ACCOUNT_FILE` is set; check `GET /api/push/status`.
  - **Not done:** web push (needs the Firebase web config and VAPID key) and iOS (needs `GoogleService-Info.plist` and an APNs key in Firebase).
  - **Limits:** a notification is marked sent before sending, so if FCM is down that push is skipped (the in-app notification still appears). Notifications older than 15 minutes are never pushed.
- In-app notifications work through realtime with or without push.
- Phone number and identifier are now column-protected by migration 00019 (see below); email and class are not yet.

## Additional changes round (December 2026)

Verified with: `flutter analyze` (no issues), `flutter test` (130/130, including `test/integration/additional_changes_test.dart`), the PGlite RLS harness (`node rls_harness.mjs ../migrations full|live`: 261/261 each), and the API (`tsc` clean, 35/35 tests). Nothing below has been tested on a physical phone yet.

| # | Item | Status | Notes |
|---|------|--------|-------|
| 1 | Logo position and size | [x] | `branches.logo_size` (24–96, migration 00019). Header measures the buttons first, so the logo never covers them; bar grows with the logo. Slider and preview in Branch customization. Size changes need 00019 on the live database. |
| 2 | Notifications | [x] | Push (Android), in-app list, tap opens the page, collapse keys stop duplicates. New Settings → Notifications page (push on/off, per-type mutes; in-app list keeps everything). iOS: background mode added; still needs `GoogleService-Info.plist` and APNs. |
| 3 | Dashboard box | [x] | "Active Branches" replaced by "Checked In Today" (real data, opens attendance overview). |
| 4 | Operation boxes | [x] | Messages opens the same menu as the top icon; Corrections box removed. |
| 5 | Verification sessions | [x] | Box under the operation boxes and a full management page (create, edit, cancel, choose members or all, participants and results, notifications). Database part in 00019. |
| 6 | Roles | [x] | Role badges beside names (members list, directory, member page, branch chat). Permissions are checked by the database; changes reach every screen live. |
| 7 | Real-time updates | [x] | `branch_change_feed` (00019) + `BranchLiveService`, with reload after a reconnect. |
| 8, 18 | Settings | [x] | Dashboard Settings tab and Advanced Settings are one page called "Settings"; "Roles & permissions" is now "Permissions"; Roles & Access and the separate branch-settings page removed. Audit log unchanged. |
| 9 | Verify Digital ID | [x] | QR scan, paste, or 6-digit member ID; one server call with clear invalid / removed / inactive results. |
| 10, 11 | Help, Privacy, About | [x] | One shared Help & Support, Privacy Policy and About page (old admin copies redirect). Content written from what the app does; false claims (AES-256, 3-year retention, deletion on request) removed. |
| 12 | Voice notes | [x] | Branch chat and personal messages: record, cancel, upload progress, playback with seeking, delete for me / for everyone, admins can delete. Files are uploaded to private storage. Personal-message voice notes and deletion need 00019; until then the mic is hidden there. |
| 13 | Profile privacy | [~] | Phone, identifier and member ID enforced by the database (00019). The member directory no longer returns other members' email or class to regular members. **Gap:** `profiles.email` and `class_name` are still readable by branch peers through direct queries, because about 10 admin screens embed them; closing that needs those queries moved to an admin-only function. |
| 14 | Invite sharing | [x] | Share button (admins only) with the native share sheet; link `kivora://app/join?code=…` (Android intent filter, iOS URL scheme). The link keeps the code through sign-up/sign-in and only fills in the join page; joining still needs the form and approval. A browser link needs `INVITE_BASE_URL` (no public domain yet). |
| 15 | Reports | [x] | Every box opens the records behind its number for the same period. |
| 16 | Home announcements box | [x] | Removed; announcements stay under Messages and the top icon. |
| 17 | Theme | [x] | "System default" renamed "Default", which is the light theme (also the starting theme). |
| 19 | Branch membership page | [x] | Only Join and Create remain. |
| 20 | Branch creation | [x] | "Add Admin" step removed; the signed-in creator becomes the admin. |
| 21 | Email from Android | [x] | Emails carry codes (no links needed). Phone build uses `KIVORA_API_URL=http://<PC LAN IP>:3001`; production needs the API on HTTPS. |
| 22 | QR code | [x] | Digital ID QR scales with the screen and opens full size on tap. |

Migrations 00018 and 00019 are **not applied to the live project**. Apply them in the Supabase SQL editor (00018 first). The app falls back to the old behaviour where a 00019 column or function is missing.

## Membership, roles, settings, banner and notifications round (December 2026)

Verified with: `flutter analyze` (no issues), `flutter test` (146/146, including `test/integration/membership_roles_notifications_test.dart`), the PGlite RLS harness (302/302 in both `full` and `live` modes, 41 new checks for 00020), and the API (`tsc` clean, 41/41 tests, production build, and the deactivate endpoint answers 401 without a valid session). Web and Android release builds succeed. Nothing below has been tested on a physical phone or on iOS.

| # | Item | Status | Notes |
|---|------|--------|-------|
| 1 | Sign-in page | [x] | "Setup or Switch Branch" removed. |
| 2 | Leave branch / removal | [x] | Settings → Membership & account → Leave branch (confirmation). `leave_branch()` (00020) ends the assignment and roles, notifies admins, writes an audit row. Admins cannot leave their own branch. Leaving or being removed shows "You are no longer a member of …" with an arrow to Join or create. Rejoining needs a new request and approval; one open request per branch (unique index). |
| 2 | Deactivate account | [x] | Separate from leaving. Needs the password and a tick. `/api/account/deactivate` checks the password, calls `deactivate_my_account()` (ends memberships, roles, requests and push tokens; status `deactivated`; nothing deleted), bans sign-in and signs out every session. Only the signed-in user can deactivate themselves; the sole admin of a branch is refused. |
| 3 | Request history | [x] | Pending, accepted, not accepted and cancelled, with sent and decided dates and status filters; a pending request can be cancelled. Reloads when the status changes or a notification arrives. Admins: History on the approvals page. |
| 4 | Roles | [x] | Role pages appear on the member home ("Your role") and the router allows them as soon as a role is given; they close as soon as it is removed (live, also after resume or reconnect). The database refuses role self-assignment by non-managers and audits every assign/unassign. The role editor offers only permissions the app enforces; role delegates can give a role but not change it. |
| 5 | Duplicate pages | [x] | Admin settings keep one "Account & app settings" entry; profile Settings appears once; one profile editor (`/manager/profile/edit` redirects). |
| 6 | Home banner | [x] | Default "Every presence builds a better tomorrow"; admins set up to 120 characters in Branch customization; empty restores the default; wraps on small screens. Needs 00020 (`branches.banner_text`). |
| 7 | Notifications | [x] | Bell with unread count on member home and the admin dashboard, live; Mark all as read; read state stored in the database; tapping opens the page, or says access was lost. |
| 8 | Small screens | [x] | Home quick-action tiles and the permissions card fit at 320 px. |

Migration **00020** (and 00018/00019 if still missing) must be applied in the Supabase SQL editor; the deactivate endpoint needs Render to redeploy from the pushed code.

## Web admin round (December 2026)

The old web admin pages were static mock-ups (hard-coded names and numbers, no sign-in). They were replaced by five working sections on real data: Dashboard, Users, Branches, Membership requests, Settings. Old addresses redirect to the new pages.

| Item | Status | Notes |
|------|--------|-------|
| Dashboard | [x] | Registered users, new users (7 days / today), users in a branch vs. registered but not in a branch, requests waiting. Newest registrations with member ID, time and branch status; one activity feed (registered, asked to join, approved, not accepted, left/removed, branch created). |
| New users from the app | [x] | Read from `profiles` (created when an account is made in the app) with `member_ids`; account and branch membership shown as separate states. |
| Users | [x] | Search by name, email or member ID (server-side, paged 25 at a time); user page with account status, email verified, last sign-in, branch history and request history. No phone numbers, ID numbers, PINs or tokens are returned. |
| Branches | [x] | Members, admins, waiting requests, approvals in the last 7 days, active invite codes; branch page with members, waiting, recently approved, recently left, invite codes. Read-only: approving/removing stays with branch admins in the app. |
| Membership requests | [x] | Waiting / approved / rejected / cancelled / all, paged. Read-only. |
| Live updates | [x] | Each page reloads every 10–20 s while visible, on focus and on reconnect; each reload replaces the list, so nothing is duplicated. |
| Access | [x] | Sign in with a Kivora account; every `/api/admin/*` call checks the verified session against `KIVORA_ADMIN_EMAILS` on the server (unverified emails never count). Service key stays on the server; browser bundle checked for secrets. |
| Responsive | [x] | Checked at 390, 820 and 1440 px wide: no sideways scrolling; phones get stacked lists. |

Verified with: `tsc` clean, 65/65 API tests (including access checks for every admin route and the data queries against an in-memory database), production build, and local checks that every admin route refuses no session and a fake session. **Not yet verified against the live database with a real admin sign-in**: needs `KIVORA_ADMIN_EMAILS` set on Render.
