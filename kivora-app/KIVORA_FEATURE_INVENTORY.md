# Kivora feature inventory

Audit of every route in `app/lib/core/routing/app_router.dart`. It records each feature's state before this pass, what it does now, and how that was checked.

**Status before this pass**

| Label | Meaning |
|---|---|
| Real | Already read and wrote real data. |
| Mock | Hard-coded sample data, or buttons that did nothing or claimed success without acting. |
| Partial | Real data, but with gaps. |
| Missing | Not reachable or not present. |

**Test column codes**

| Code | Meaning |
|---|---|
| W | Flutter widget or integration test, run against the in-memory test store (sample data lives only in `app/test/support/offline_fixtures.dart`). |
| U | Flutter unit test, in-memory test store. |
| H | PGlite harness. It applies the real migrations to an in-process Postgres and calls the RPCs and policies as different users (`node run.mjs <migrations> live\|full`). |
| — | Not covered by an automated test. Needs manual checking on a device against the live project. |

> **None of the tests below ran against the live Supabase project.**
>
> Migrations `00015` and `00016` have **not** been applied to it. Every live-mode path below depends on them. Until they are applied, those paths fail with a database error.

## Authentication & onboarding

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Welcome | `/`, `/welcome` | Real | Choose sign-in or register (demo mode removed: the app always runs live) | none | W (`app_startup_and_welcome_routing_test`) |
| Member sign in | `/auth/sign-in`, `/sign-in` | Real | Supabase password sign-in; unverified email goes to verification | Supabase Auth | W |
| Register + email code | `/auth/register`, `/auth/verify-email` | Real | Account created, 6-digit code sent by Brevo | Supabase Auth, web API `/api/auth/*`, Brevo | W (demo), web vitest (API) |
| Password reset | sign-in → "Forgot password" | Real | Code by email, then set a new password | web API `/api/auth/password-reset*` | web vitest |
| Manager sign in / verify | `/manager/sign-in`, `/manager/verify-email` | Partial | "Resend email" now calls `resendOtp` (before: fake snackbar) | web API | W (sign-in) / — (resend) |
| Change password | `/member/settings/security` | **Mock** | Checks the current password, then `auth.updateUser`. Before this pass it showed "Password updated" and changed nothing. | Supabase Auth | — |
| Biometric app lock | Security / App settings | **Mock** | Saved preference. Turning it on requires a biometric check. The app locks at launch and after 1 min in the background. "Sign out instead" is offered. | device biometrics | — (needs a physical device) |

## Branch membership

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Branch gateway / invite code | `/branch/gateway`, `/branch/preview`, `/branch/discover` | Real | Validate code via `validate_branch_invite_code` | 00015 | H, W |
| Membership form + photo | `/branch/join`, `/profile/setup` | Real | `submit_membership_request`; photo in private `id-documents` | 00015, Storage | H, W |
| Request status / resubmit | `/branch/status` | Real | Pending / needs-info / rejected; resubmission reuses the request | 00015 | H |
| Manager approval | `/manager/requests/membership` | Real | `review_membership_request` (API first, then RPC fallback) | 00015, web API | H, W |
| Invite codes | `/manager/invites/generate` | Real | Generate / revoke; usage counts preserved | 00015 | H |
| ID form configuration | `/manager/settings/id-form` | Real | Custom fields per branch | 00015 | W |
| Create branch | `/manager/branch/new*` | Real | `create_branch` (idempotent) | 00015 | H, W |
| Branch transfer request | `/member/transfer/new` | Mock | Destination found by invite code with a preview, then `submit_transfer_request` | **00016** | H |
| Transfer history / withdraw | `/member/transfer/history` | Mock | Own transfers; withdraw while pending (`cancel_transfer_request`) | **00016** | H |
| Manager transfers | `/manager/requests/transfers` | **Mock** (demo names) | Incoming / Outgoing / History tabs. Only the destination branch can approve; either branch can decline. Approving moves the membership. | **00016** | H |

## Attendance

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Check in / out | `/member/attendance/check-in` | Real | Real GPS and biometric evidence; `record_attendance` decides | 00015 | H, W |
| Network factor | check-in screen | Removed in an earlier pass | Shown as **Unavailable / Not configured**. It is never reported as passed. | none yet (no branch network config) | W |
| GPS verification | `/member/attendance/gps` | Removed in an earlier pass; now **restored** | Real location fix: accuracy, distance to the branch geofence, mock-location detection | branch geofence (00015) | W |
| Biometric verification | `/member/attendance/biometric` | Removed in an earlier pass; now **restored** | Runs the device's `local_auth`; unavailable is shown as such | device | W |
| Verification result | `/member/attendance/result` | Real | Per-factor outcome from the server | 00015 | W |
| Attendance history | `/member/attendance/history` | Real | Own records | 00015 | W |
| Record detail | `/member/attendance/records/:id` | **Mock** (fixed `rec-001`, "Main Campus") | Real record: factors, change history, link to a correction for that record | 00015, 00016 (events) | — |
| Attendance totals | `/member/attendance/totals` | Partial | Month / term / year filters now apply. Late counts as present; half days are separate. Before: late was counted as a half day and demo counted every record as present. | 00015 | — |
| Attendance calendar | `/member/schedule` | **Mock** ("April 2025") | Month grid coloured by own status; sessions and records for the chosen day | 00015 | — |
| Correction request | `/member/requests/correction/new` | Mock | Pick an own record and propose times. Opens prefilled from a record. | `correction_requests` (00015 RLS) | U |
| Manager attendance logs | `/manager/attendance/logs` | Real | Branch records; tap a name to open the profile | 00015 | W |
| Attendance overview | `/manager/attendance/overview` | Partial (local cache; **unreachable**) | Day picker; participation, on time, late, not checked in, needs review | 00015 | — |
| Verification logs | `/manager/logs/verification` | **Mock** (Sarah Johnson …) | Branch `verification_logs`, filter by factor, "issues only" switch | 00015 | — |
| Branch check-in location | `/manager/settings/location` | Real | Set geofence centre and radius | 00015 | — |

## Requests

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Leave / early-leave request | `/member/requests/leave/new` | Mock | Annual / sick / casual / early departure / other | 00015 RLS | U |
| Request history | `/member/requests` | Mock | All / Leave / Correction / Other; details sheet; withdraw while pending | 00015, 00016 | W, U |
| Manager leave + corrections | `/manager/requests/leave` | **Mock** (demo names) | Pending / **Corrections** / History tabs; approve or reject with a note | **00016** | W, U, H |
| Manager early leave | `/manager/requests/early-leave` | Partial (direct table update; **unreachable**) | Review through `review_leave_request` (records the reviewer, notifies, audits) | **00016** | W, H |

## Schedules & classes

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Schedule management | `/manager/schedules` | **Mock** (Math / Science / English; **unreachable**) | Classes / Shifts / Other (class list) tabs. Day navigator. Create, edit and cancel sessions with check-in window and grace period. Create and edit classes. | 00015 RLS | U |
| Lateness rule | `record_attendance` | Partial | Late only after the session's configured grace period. Before: capped at 15 min, ignoring the setting. | 00015 (edited, unapplied) | H |
| Class information | `/member/classes/:id` | **Mock** ("Computer Science 201", fixed id) | Overview, upcoming sessions, attendees derived from attendance | 00015 | — |
| Teaching assignments | `/member/department` | **Mock** (4 sample classes) | Assigned to me / All classes | 00015 | — |

## Communication

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Send announcement | `/manager/announcements/new` | Partial (errors swallowed, sample list) | Title, message and audience (Everyone / Members / Managers). Recent list with delete. A DB trigger sends notifications. | 00015 trigger | — |
| Branch messages | `/manager/messages` | **Mock** (3 fake channels; **unreachable**) | Channels by audience with latest message and count; open a channel to read or delete | 00015 | — |
| Member announcements | `/member/announcements` | **Missing** | Branch announcements for everyone and members | 00015 | — |
| Notifications | `/member/notifications` | Partial (raw DB errors) | All / Attendance / Requests / System; mark read; mark all read; swipe to delete; tap opens the related screen | 00015 | W, U |

## Members, roles, reports

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Members list | `/manager/members` | Partial (every row opened fixed `usr-001`) | Search; All / Active / Inactive / Managers; open the tapped member | 00015 | W |
| Members overview | `/manager/members/overview` | Partial | Counts, pending-request link, roster | 00015 | — |
| Member profile | `/manager/members/:id` | Partial (id ignored) | Contact details, submitted form and photo (signed URL), attendance, deactivate / reactivate, documents | 00015 | W |
| Document review | `/manager/members/:id/documents` | **Mock** (4 "Verified" docs) | Real `identity_documents` with signed previews; approve / reject / ask for a re-upload | 00015, private bucket | — |
| Roles list | `/manager/settings/roles` | **Mock** (5 toggles saving nothing) | Branch roles and templates. Templates open as a copy. | 00015 | U |
| Create / edit role | `/manager/roles/edit` | **Mock** (local toggles) | Name, description, colour, permissions from the server catalogue; delete | 00015, **00016** (colour) | U, H |
| Reports | `/manager/reports` | **Mock** (made-up rate formula; dead tiles; **unreachable**) | Today / 7 days / month / custom figures; tiles link to the real reports; CSV export to the clipboard | 00015 | — |
| Audit history | `/manager/logs/audit` | Partial | All / Admins / Members / Requests with change summary | 00015, 00016 | — |
| Manager dashboard | `/manager/dashboard` | Partial | Added **Needs attention** (live pending counts) and **Branch operations** links, so the screens marked unreachable above can now be opened | 00015 | W |

## Profile, ID, settings, help

| Feature | Screen / Route | Status before | Required behavior | Backend dependency | Test |
|---|---|---|---|---|---|
| Member profile | `/member/profile` | Partial ("Academic Details" opened a fixed demo class) | Now opens Teaching Assignments | — | W |
| Edit profile | `/member/profile/edit`, `/manager/profile/edit` (new) | Real (manager edit button did nothing) | Manager edit button now opens the editor | 00015 | — |
| Digital ID | `/member/digital-id` | **Mock** ("CS 201", "Year 2", fake "saved") | Real role, status, ID number, join date and photo; **Download ID** saves a PNG of the card | 00015, Storage | — |
| Device permissions | `/member/settings/permissions`, `/manager/permissions` | **Mock** (switches) | Real status from `permission_handler`; Allow / Open settings; biometric availability | device | — |
| App settings | `/member/settings` | Partial (Theme and Language did nothing) | Shows the single available option honestly; biometric switch is the app lock | — | — |
| Help & privacy | `/member/settings/help` | **Mock** (8 dead tiles) | FAQs, data use, cookies and third parties sheets; support and problem-report email drafts; permissions link | `SUPPORT_EMAIL` define | — |
| Manager support / privacy / about | `/manager/support`, `/manager/privacy`, `/manager/about` | Partial (dead "Report a Bug"; "Live Chat" that does not exist) | Email support / report a problem / bug report open real email drafts | `SUPPORT_EMAIL` | — |
| Quick actions | `/member/search` | Real | Shortcuts | — | — |

## Known gaps (not done in this pass)

| Gap | Detail |
|---|---|
| Network / Wi-Fi verification | No branch network configuration exists, so the factor is always reported as *Unavailable*. |
| Custom role permissions | They describe responsibilities only. Database access still comes from a person's member or manager assignment. The roles screen says so. |
| Theme and language | Only Light and English exist. |
| Branch messages | Built on announcements; there is no one-to-one chat. |
| Live verification | Nothing above has been verified against the live Supabase project. |
