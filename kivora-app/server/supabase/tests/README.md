# RLS and migration harness

Runs every migration in `../migrations` against an in-process Postgres (PGlite)
with stub `auth`/`storage` schemas, then checks row-level security and the
RPCs as different users (members, admins, outsiders).

```
cd server/supabase/tests
npm install
npm test
```

This is a local simulation. It does not touch the live Supabase project, and
passing it does not mean a migration has been applied there.
