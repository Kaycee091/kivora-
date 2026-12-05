# Kivora Deployment Guide

## 1. Local Development Environment Setup

### 1. Web Admin (Next.js)
```bash
cd web/admin
pnpm install
pnpm dev
# Runs local development server at http://localhost:3000
```

### 2. Backend (Supabase Local Development)
```bash
cd server
supabase start
supabase db reset # Applies all migrations and dev seed data
```

### 3. Mobile App (Flutter)
```bash
cd app
flutter pub get
flutter run -d chrome # or android / ios simulator
```

## 2. Staging & Production Deployment

### Web Admin / API server (`web/admin`)
- Build command: `pnpm build` (Vercel, or any Node host).
- Set every variable listed in `web/admin/.env.example` in the host's environment settings.
  `SUPABASE_SERVICE_ROLE_KEY`, `BREVO_SMTP_KEY` and `EMAIL_OTP_SECRET` are server-only secrets.
- Add the deployed Flutter web origin to `CORS_ALLOWED_ORIGINS`.
- After deploying, open `/api/email/status`: it should return `{"ok":true}`.
- The mobile app must point `KIVORA_API_URL` (`--dart-define`, see environment-variables.md) at this server.

### Database
- Apply versioned migrations in order:
  ```bash
  supabase db push --linked
  ```
  Or paste each pending file into Supabase Dashboard → SQL Editor → Run.
- **`00015_production_hardening.sql` is required.** It provides every RPC the app calls
  (`create_branch`, `validate_branch_invite_code`, `submit_membership_request`,
  `review_membership_request`, `record_attendance`), replaces all RLS policies with a reviewed set,
  and makes the `id-documents` storage bucket private. It is safe to run more than once.
  Until it is applied the app shows "The database needs to be updated (migration 00015)".
- **`00016_request_workflows.sql` is required after 00015.** It adds the review functions for
  leave, attendance corrections and branch transfers (`review_leave_request`,
  `review_correction_request`, `submit_transfer_request`, `review_transfer_request`,
  `cancel_transfer_request`), tightens the matching RLS policies, and adds the optional
  `role_definitions.color` column. It changes no existing rows and is safe to run more than once.
  Without it, approving requests and loading roles fail with a database error.
- Order: `00015` → `00016`. Both run inside a transaction; if either fails nothing is changed.
- Optional clean-up of half-created branches: `server/supabase/maintenance/cleanup_orphan_branches.sql`
  (run the preview SELECT first; the DELETE is commented out).

### Business logic location
All server-side rules (membership, approvals, attendance geofence/biometric checks, invite-code
usage) live in Postgres functions in migration 00015, called through Supabase RPC. The earlier
Edge Function drafts were never wired to the app and have been moved to
`server/supabase/maintenance/legacy/edge-functions/`. If any were deployed to your project,
remove them: `supabase functions delete <name>`.

### Branch geofence
Check-ins are only GPS-verified once a manager sets the branch location:
Manager → Settings → Branch Settings → **Check-in Location**. Until then, check-ins are recorded
with the GPS factor marked as not checked.

### Mobile App Deployment
- Android: Build Signed App Bundle (`flutter build appbundle --release`).
- iOS: Build IPA via Xcode / Fastlane (`flutter build ipa --release`).
