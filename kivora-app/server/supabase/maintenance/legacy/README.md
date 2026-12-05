# Legacy scripts (not migrations)

These files used to sit in `migrations/` as `00008_*` and `00009_*`. They are
one-off scripts that seed a specific test branch ("Techverve") for two named
personal accounts, and they abort if those accounts don't exist. Two files also
shared the version number `00008`, which makes `supabase db push` / `db reset`
fail.

They are kept here for reference only. Migration `00015_production_hardening.sql`
supersedes every schema, policy and function change they made.
