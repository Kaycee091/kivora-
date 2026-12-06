import { PGlite } from '@electric-sql/pglite';
import fs from 'node:fs';
import path from 'node:path';

const MIG = process.argv[2];
const mode = process.argv[3] || 'full'; // 'full' = all old migrations, 'live' = the subset found on the live project
const db = new PGlite();

const stub = `
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth; CREATE SCHEMA storage; CREATE SCHEMA extensions;
GRANT USAGE ON SCHEMA public, auth, storage TO anon, authenticated, service_role;
CREATE TABLE auth.users (id uuid primary key, email text, email_confirmed_at timestamptz, raw_user_meta_data jsonb default '{}');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.role', true), '') $$;
GRANT EXECUTE ON FUNCTION auth.uid(), auth.role() TO anon, authenticated, service_role;
CREATE TABLE storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
CREATE TABLE storage.objects (id uuid default gen_random_uuid() primary key, bucket_id text, name text);
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$ SELECT (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'),1)-1] $$;
GRANT SELECT, INSERT ON storage.objects TO authenticated;
GRANT EXECUTE ON FUNCTION storage.foldername(text) TO authenticated;
`;
await db.exec(stub);

const all = fs.readdirSync(MIG).filter((f) => f.endsWith('.sql')).sort();
const liveSubset = ['00001', '00002', '00003', '00004', '00005', '00006', '00007', '00010', '00012'];
for (const f of all) {
  const v = f.slice(0, 5);
  if (v === '00015' || v === '00016' || v >= '00017') continue;
  if (v === '00008' || v === '00009') continue; // personal test-data scripts, not schema
  if (mode === 'live' && !liveSubset.includes(v)) continue;
  let sql = fs.readFileSync(path.join(MIG, f), 'utf8').replace(/CREATE EXTENSION[^;]+;/g, '');
  try { await db.exec(sql); } catch (e) { console.log('  (old migration', f, 'failed in harness:', e.message, ')'); }
}
const m15 = fs.readFileSync(path.join(MIG, '00015_production_hardening.sql'), 'utf8');
await db.exec(m15);
await db.exec(m15); // idempotency
console.log(`[${mode}] 00015 applied twice OK`);

const ids = { M: '11111111-1111-1111-1111-111111111111', A: '22222222-2222-2222-2222-222222222222', X: '33333333-3333-3333-3333-333333333333', U: '44444444-4444-4444-4444-444444444444' };
for (const [k, id] of Object.entries(ids)) {
  await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES ($1, $2, $3, $4)`, [id, `${k.toLowerCase()}@test.dev`, k === 'U' ? null : new Date().toISOString(), { full_name: 'User ' + k }]);
}

async function as(who, sql, params = []) {
  await db.exec(`RESET ROLE; SELECT set_config('request.jwt.claim.sub', '${ids[who]}', false); SELECT set_config('request.jwt.claim.role', 'authenticated', false); SET ROLE authenticated;`);
  try { return await db.query(sql, params); } finally { await db.exec('RESET ROLE'); }
}
let pass = 0, fail = 0;
async function expectOk(name, fn) { try { const r = await fn(); pass++; console.log('  ok  ', name); return r; } catch (e) { fail++; console.log('  FAIL', name, '->', e.message); } }
async function expectErr(name, fn, re) { try { await fn(); fail++; console.log('  FAIL', name, '-> expected error'); } catch (e) { if (re && !re.test(e.message)) { fail++; console.log('  FAIL', name, '-> wrong error', e.message); } else { pass++; console.log('  ok  ', name, '(' + e.message.slice(0, 70) + ')'); } } }
const one = (r) => r.rows[0];

const b = one(await expectOk('manager creates branch', () => as('M', `SELECT public.create_branch('Test Academy','school','1 Road','0800','a@b.c','desc') AS r`))).r;
const b2 = one(await as('M', `SELECT public.create_branch('Test Academy') AS r`)).r;
b2.id === b.id ? (pass++, console.log('  ok   double-submit returns same branch')) : (fail++, console.log('  FAIL idempotency'));
await expectErr('unverified user cannot create branch', () => as('U', `SELECT public.create_branch('Nope')`), /verify your email/);
await expectErr('attacker cannot self-assign as manager', () => as('X', `INSERT INTO public.user_branch_assignments (user_id, branch_id, role) VALUES ($1,$2,'branch_manager')`, [ids.X, b.id]));
await expectErr('attacker cannot add invite code to branch', () => as('X', `INSERT INTO public.branch_invite_codes (branch_id, code, created_by) VALUES ($1,'HACK-1',$2)`, [b.id, ids.X]));
await expectErr('client cannot insert branches directly', () => as('X', `INSERT INTO public.branches (name, created_by) VALUES ('x',$1)`, [ids.X]));
await expectErr('get_auth_user_by_email not callable by users', () => as('X', `SELECT * FROM public.get_auth_user_by_email('m@test.dev')`), /permission denied/);
await expectErr('email codes table not readable by users', () => as('X', `SELECT * FROM public.email_verification_codes`), /permission denied/);
const xb = await as('X', `SELECT * FROM public.branches`); xb.rows.length === 0 ? (pass++, console.log('  ok   attacker sees no branches')) : (fail++, console.log('  FAIL attacker sees branches'));

const v = one(await expectOk('applicant validates code', () => as('A', `SELECT * FROM public.validate_branch_invite_code($1)`, [b.branch_code.toLowerCase()])));
(v?.is_valid && v.branch_id === b.id && Array.isArray(v.form_fields)) ? (pass++, console.log('  ok   validator returns branch + form fields')) : (fail++, console.log('  FAIL validator', v));
const bad = await as('A', `SELECT * FROM public.validate_branch_invite_code('NOPE-0000')`); bad.rows.length === 0 ? (pass++, console.log('  ok   unknown code -> no rows')) : (fail++, console.log('  FAIL unknown code'));
await expectErr('photo path must be own folder', () => as('A', `SELECT public.submit_membership_request($1, '{}'::jsonb, $2)`, [b.branch_code, ids.X + '/p.jpg']), /own folder/);
const req = one(await expectOk('applicant submits request', () => as('A', `SELECT public.submit_membership_request($1, $2::jsonb, $3) AS r`, [b.branch_code, { full_name: 'Ada A', phone: '0801', student_id: 'S-1' }, ids.A + '/p.jpg']))).r;
const req2 = one(await as('A', `SELECT public.submit_membership_request($1, '{"full_name":"Ada B"}'::jsonb, NULL) AS r`, [b.branch_code])).r;
req2.id === req.id ? (pass++, console.log('  ok   resubmission updates pending request')) : (fail++, console.log('  FAIL resubmit'));
const used = one(await db.query(`SELECT used_count FROM public.branch_invite_codes WHERE branch_id=$1`, [b.id])).used_count;
used === 1 ? (pass++, console.log('  ok   invite used_count = 1')) : (fail++, console.log('  FAIL used_count', used));
await expectErr('applicant cannot approve self', () => as('A', `SELECT public.review_membership_request($1,'approved')`, [req.id]), /manager/);
await expectErr('attacker cannot approve', () => as('X', `SELECT public.review_membership_request($1,'approved')`, [req.id]), /manager/);
await expectErr('applicant cannot update request directly', async () => { const r = await as('A', `UPDATE public.branch_membership_requests SET status='approved' WHERE id=$1 RETURNING id`, [req.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });
const mprof = await as('M', `SELECT full_name, phone_number FROM public.profiles WHERE id=$1`, [ids.A]);
mprof.rows[0]?.full_name === 'Ada B' ? (pass++, console.log('  ok   manager sees applicant profile filled from form')) : (fail++, console.log('  FAIL applicant profile', mprof.rows));
const rv = one(await expectOk('manager approves', () => as('M', `SELECT public.review_membership_request($1,'approved','Welcome') AS r`, [req.id]))).r;
rv.applicant_email === 'a@test.dev' ? (pass++, console.log('  ok   review returns applicant email for notification')) : (fail++, console.log('  FAIL review payload', rv));
await expectErr('cannot review twice', () => as('M', `SELECT public.review_membership_request($1,'rejected')`, [req.id]), /already/);
const asg = await as('A', `SELECT role, is_active FROM public.user_branch_assignments WHERE user_id=$1`, [ids.A]);
(asg.rows.length === 1 && asg.rows[0].is_active) ? (pass++, console.log('  ok   applicant now active member')) : (fail++, console.log('  FAIL assignment', asg.rows));
const notes = await as('A', `SELECT title FROM public.notifications`); notes.rows.length === 1 ? (pass++, console.log('  ok   applicant got in-app notification')) : (fail++, console.log('  FAIL notification', notes.rows));
await expectErr('member cannot change own account_status', () => as('A', `UPDATE public.profiles SET account_status='archived' WHERE id=$1`, [ids.A]), /administrator/);

// Attendance without geofence: needs_review
const c0 = one(await expectOk('check-in without geofence', () => as('A', `SELECT public.record_attendance('check_in', NULL, 6.5, 3.3, 10, true) AS r`))).r;
(c0.success && c0.overall === 'passed' && c0.gps === 'unavailable') ? (pass++, console.log('  ok   biometric-only check-in passes when no geofence set')) : (fail++, console.log('  FAIL c0', c0));
await db.query(`DELETE FROM public.attendance_records`);
// Manager configures geofence
await expectOk('manager sets geofence', () => as('M', `UPDATE public.branches SET latitude=6.5244, longitude=3.3792, geofence_radius_meters=150 WHERE id=$1`, [b.id]));
await expectErr('member cannot edit branch', async () => { const r = await as('A', `UPDATE public.branches SET name='x' WHERE id=$1 RETURNING id`, [b.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });
const out = one(await as('A', `SELECT public.record_attendance('check_in', NULL, 6.60, 3.40, 5, true) AS r`)).r;
(!out.success && out.gps === 'failed') ? (pass++, console.log('  ok   outside geofence rejected (' + out.distance_m + ' m)')) : (fail++, console.log('  FAIL outside', out));
const cin = one(await expectOk('check-in inside geofence', () => as('A', `SELECT public.record_attendance('check_in', NULL, 6.5245, 3.3793, 8, true, '{"platform":"test"}'::jsonb) AS r`))).r;
(cin.success && cin.status === 'present' && cin.overall === 'passed') ? (pass++, console.log('  ok   present/passed')) : (fail++, console.log('  FAIL cin', cin));
const again = one(await as('A', `SELECT public.record_attendance('check_in', NULL, 6.5245, 3.3793, 8, true) AS r`)).r;
again.already_recorded ? (pass++, console.log('  ok   duplicate check-in returns existing')) : (fail++, console.log('  FAIL dup', again));
const cout = one(await expectOk('check-out', () => as('A', `SELECT public.record_attendance('check_out', NULL, 6.5245, 3.3793, 8, true) AS r`))).r;
cout.check_out_time ? (pass++, console.log('  ok   check-out time set')) : (fail++, console.log('  FAIL cout', cout));
await expectErr('member cannot insert attendance directly', () => as('A', `INSERT INTO public.attendance_records (branch_id, session_id, user_id, status) SELECT branch_id, session_id, user_id, 'present' FROM public.attendance_records LIMIT 1`));
await expectErr('attacker cannot record attendance', () => as('X', `SELECT public.record_attendance('check_in')`), /active branch/);
const mview = await as('M', `SELECT ar.status, p.full_name FROM public.attendance_records ar JOIN public.profiles p ON p.id = ar.user_id`);
mview.rows.length === 1 ? (pass++, console.log('  ok   manager sees branch attendance with names')) : (fail++, console.log('  FAIL manager view', mview.rows));
const xview = await as('X', `SELECT * FROM public.attendance_records`); xview.rows.length === 0 ? (pass++, console.log('  ok   attacker sees no attendance')) : (fail++, console.log('  FAIL attacker attendance'));
const logs = await as('M', `SELECT count(*)::int AS n FROM public.verification_logs`); console.log('       manager-visible verification logs:', logs.rows[0].n);

// Invite codes from the app: unlimited & never-expiring allowed
await expectOk('manager creates unlimited, non-expiring code', () => as('M', `INSERT INTO public.branch_invite_codes (branch_id, code, created_by, max_uses, expires_at) VALUES ($1,'TEST-OPEN',$2,NULL,NULL)`, [b.id, ids.M]));
const vo = one(await as('X', `SELECT * FROM public.validate_branch_invite_code('test-open')`)); vo?.is_valid ? (pass++, console.log('  ok   open code validates')) : (fail++, console.log('  FAIL open code', vo));
await expectOk('manager revokes code', () => as('M', `UPDATE public.branch_invite_codes SET is_revoked=true WHERE code='TEST-OPEN'`));
const vr = one(await as('X', `SELECT * FROM public.validate_branch_invite_code('TEST-OPEN')`)); (vr && !vr.is_valid && vr.status === 'revoked' && vr.branch_id === null) ? (pass++, console.log('  ok   revoked code reports status without branch details')) : (fail++, console.log('  FAIL revoked', vr));

// Form config
await expectOk('manager saves form config', () => as('M', `UPDATE public.branch_id_form_configs SET fields='[{"id":"photo","label":"Photo","type":"photo","isRequired":false,"isEnabled":true,"order":0}]'::jsonb WHERE branch_id=$1`, [b.id]));
await expectErr('attacker cannot change form config', async () => { const r = await as('X', `UPDATE public.branch_id_form_configs SET fields='[]' WHERE branch_id=$1 RETURNING id`, [b.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });

// Announcements fan out
await expectOk('manager posts announcement', () => as('M', `INSERT INTO public.announcements (branch_id, author_id, title, content) VALUES ($1,$2,'Hello','Body')`, [b.id, ids.M]));
const n2 = await as('A', `SELECT count(*)::int AS n FROM public.notifications`); n2.rows[0].n === 2 ? (pass++, console.log('  ok   announcement notified member')) : (fail++, console.log('  FAIL announce', n2.rows));

// Storage
await db.query(`INSERT INTO storage.objects (bucket_id, name) VALUES ('id-documents', $1), ('id-documents', 'not-a-uuid/x.jpg')`, [ids.A + '/p.jpg']);
const so = await as('M', `SELECT name FROM storage.objects`); (so.rows.length === 1) ? (pass++, console.log('  ok   manager sees applicant photo only (no uuid cast error)')) : (fail++, console.log('  FAIL storage', so.rows));
const sx = await as('X', `SELECT name FROM storage.objects`); sx.rows.length === 0 ? (pass++, console.log('  ok   attacker sees no photos')) : (fail++, console.log('  FAIL storage attacker'));

// ---------------- 00016 request workflows ----------------
const m16 = fs.readFileSync(path.join(MIG, '00016_request_workflows.sql'), 'utf8');
await db.exec(m16); await db.exec(m16);
console.log(`[${mode}] 00016 applied twice OK`);
const N = '55555555-5555-5555-5555-555555555555';
await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES ($1,'n@test.dev',now(),'{"full_name":"User N"}')`, [N]);
await db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ($1,'n@test.dev','User N') ON CONFLICT (id) DO NOTHING`, [N]);
ids.N = N;
const b3 = one(await as('N', `SELECT public.create_branch('Second Site') AS r`)).r;

// leave
const lr = one(await expectOk('member submits leave', () => as('A', `INSERT INTO public.leave_requests (branch_id, user_id, leave_type, start_date, end_date, reason) VALUES ($1,$2,'sick',now(),now()+interval '1 day','Flu') RETURNING id`, [b.id, ids.A])));
await expectErr('member cannot self-approve leave by UPDATE', async () => { const r = await as('A', `UPDATE public.leave_requests SET status='approved' WHERE id=$1 RETURNING id`, [lr.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });
await expectErr('member cannot review own leave via RPC', () => as('A', `SELECT public.review_leave_request($1,'approved')`, [lr.id]), /manager/);
await expectErr('other-branch manager cannot review leave', () => as('N', `SELECT public.review_leave_request($1,'approved')`, [lr.id]), /manager/);
await expectOk('manager approves leave', () => as('M', `SELECT public.review_leave_request($1,'approved','Get well')`, [lr.id]));
const lrow = one(await db.query(`SELECT status, reviewed_by FROM public.leave_requests WHERE id=$1`, [lr.id]));
(lrow.status === 'approved' && lrow.reviewed_by === ids.M) ? (pass++, console.log('  ok   leave reviewer recorded by server')) : (fail++, console.log('  FAIL leave row', lrow));
await expectErr('cannot review twice', () => as('M', `SELECT public.review_leave_request($1,'rejected')`, [lr.id]), /already/);

// correction
const rec = one(await db.query(`SELECT id, check_in_time FROM public.attendance_records WHERE user_id=$1 LIMIT 1`, [ids.A]));
const cr = one(await expectOk('member submits correction', () => as('A', `INSERT INTO public.correction_requests (attendance_record_id, user_id, proposed_check_out, reason) VALUES ($1,$2,$3,'Forgot') RETURNING id`, [rec.id, ids.A, new Date(new Date(rec.check_in_time).getTime() + 3600e3).toISOString()])));
await expectOk('manager approves correction', () => as('M', `SELECT public.review_correction_request($1,'approved')`, [cr.id]));
const ev = await db.query(`SELECT client_metadata FROM public.attendance_events WHERE attendance_record_id=$1 AND event_type='correction_applied'`, [rec.id]);
(ev.rows.length === 1 && 'previous_check_out' in ev.rows[0].client_metadata) ? (pass++, console.log('  ok   original times kept in attendance_events')) : (fail++, console.log('  FAIL correction event', ev.rows));
const rec2 = one(await db.query(`SELECT duration_seconds FROM public.attendance_records WHERE id=$1`, [rec.id]));
rec2.duration_seconds === 3600 ? (pass++, console.log('  ok   corrected duration recalculated')) : (fail++, console.log('  FAIL duration', rec2));

// transfer
const code3 = one(await db.query(`SELECT code FROM public.branch_invite_codes WHERE branch_id=$1 LIMIT 1`, [b3.id])).code;
await expectErr('transfer to own branch rejected', () => as('A', `SELECT public.submit_transfer_request($1,'x')`, [b.branch_code]), /already a member/);
await expectErr('transfer needs a reason', () => as('A', `SELECT public.submit_transfer_request($1,'  ')`, [code3]), /reason/);
await expectErr('non-member cannot request transfer', () => as('X', `SELECT public.submit_transfer_request($1,'x')`, [code3]), /active branch membership/);
const tr = one(await expectOk('member requests transfer by code', () => as('A', `SELECT public.submit_transfer_request($1,'Moving city') AS r`, [code3]))).r;
await expectErr('duplicate pending transfer blocked', () => as('A', `SELECT public.submit_transfer_request($1,'again')`, [code3]), /pending/);
const tb = await as('A', `SELECT name FROM public.branches WHERE id=$1`, [b3.id]); tb.rows.length === 1 ? (pass++, console.log('  ok   requester sees destination branch name')) : (fail++, console.log('  FAIL target branch visibility'));
const np = await as('N', `SELECT full_name FROM public.profiles WHERE id=$1`, [ids.A]); np.rows.length === 1 ? (pass++, console.log('  ok   destination manager sees requester profile')) : (fail++, console.log('  FAIL target manager profile'));
await expectErr('source manager cannot approve', () => as('M', `SELECT public.review_transfer_request($1,'approved')`, [tr.id]), /destination/);
await expectErr('attacker cannot review transfer', () => as('X', `SELECT public.review_transfer_request($1,'rejected')`, [tr.id]), /manager/);
await expectOk('destination manager approves', () => as('N', `SELECT public.review_transfer_request($1,'approved','Welcome')`, [tr.id]));
const act = await db.query(`SELECT branch_id FROM public.user_branch_assignments WHERE user_id=$1 AND role='member' AND is_active`, [ids.A]);
(act.rows.length === 1 && act.rows[0].branch_id === b3.id) ? (pass++, console.log('  ok   exactly one active membership, in destination')) : (fail++, console.log('  FAIL assignments', act.rows));
const oldAtt = await db.query(`SELECT count(*)::int AS n FROM public.attendance_records WHERE branch_id=$1 AND user_id=$2`, [b.id, ids.A]);
oldAtt.rows[0].n > 0 ? (pass++, console.log('  ok   history stays with old branch')) : (fail++, console.log('  FAIL history'));

// needs_information resubmission returns to pending
const reqB = one(await as('X', `SELECT public.submit_membership_request($1,'{"full_name":"Xavier"}'::jsonb,NULL) AS r`, [b.branch_code])).r;
await expectOk('manager asks for more information', () => as('M', `SELECT public.review_membership_request($1,'needs_information','Add phone')`, [reqB.id]));
const reqB2 = one(await expectOk('applicant resubmits', () => as('X', `SELECT public.submit_membership_request($1,'{"full_name":"Xavier","phone":"080"}'::jsonb,NULL) AS r`, [b.branch_code]))).r;
(reqB2.id === reqB.id && reqB2.status === 'pending') ? (pass++, console.log('  ok   resubmission reuses request and returns to pending')) : (fail++, console.log('  FAIL resubmit', reqB2));

// ---- role colour column (00016) ----
await expectOk('manager saves a role with a colour', () => as('M', `INSERT INTO public.role_definitions (branch_id, name, color) VALUES ($1, 'Supervisor', '#0D9488') RETURNING id`, [b.id]));
await expectErr('role colour must be #RRGGBB', () => as('M', `INSERT INTO public.role_definitions (branch_id, name, color) VALUES ($1, 'Bad', 'red')`, [b.id]), /color_format|check constraint/);

// ---- lateness honours the session's grace period (00015) ----
{
  const actA = await db.query(`SELECT branch_id FROM public.user_branch_assignments WHERE user_id=$1 AND is_active LIMIT 1`, [ids.A]);
  const brA = actA.rows[0]?.branch_id;
  if (!brA) { fail++; console.log('  FAIL no active branch for A'); }
  else {
    await db.query(`UPDATE public.branches SET latitude=NULL, longitude=NULL WHERE id=$1`, [brA]);
    await db.query(`INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time, check_in_window_minutes_before, check_in_window_minutes_after, status)
                    VALUES ($1, 'Grace test', now() - interval '20 minutes', now() + interval '1 hour', 30, 30, 'scheduled')`, [brA]);
    const g = one(await expectOk('check-in 20 min after start with 30 min grace', () => as('A', `SELECT public.record_attendance('check_in', NULL, 6.5, 3.3, 10, true) AS r`))).r;
    (g?.session_title === 'Grace test' && g?.status === 'present')
      ? (pass++, console.log('  ok   within grace period counts as present'))
      : (fail++, console.log('  FAIL grace period', g));
  }
}

// ---------------- 00017 feature update ----------------
{
const m17 = fs.readFileSync(path.join(MIG, '00017_feature_update.sql'), 'utf8');
await db.exec(m17); await db.exec(m17);
console.log(`[${mode}] 00017 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));

// Member IDs
const mids = (await db.query(`SELECT p.id, m.member_id FROM public.profiles p LEFT JOIN public.member_ids m ON m.user_id = p.id`)).rows;
ok(mids.length > 0 && mids.every((r) => /^[1-9]\d{5}$/.test(r.member_id || '')), 'every existing profile backfilled with a 6-digit member ID', mids);
ok(new Set(mids.map((r) => r.member_id)).size === mids.length, 'member IDs unique');
for (let i = 0; i < 300; i++) {
  const id = `00000000-0000-4000-8000-${String(i).padStart(12, '0')}`;
  await db.query(`INSERT INTO auth.users (id, email) VALUES ($1, $2)`, [id, `bulk${i}@test.dev`]);
  await db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ($1, $2, 'Bulk') ON CONFLICT (id) DO NOTHING`, [id, `bulk${i}@test.dev`]);
}
const bulk = one(await db.query(`SELECT count(*)::int n, count(DISTINCT member_id)::int d FROM public.member_ids`));
ok(bulk.n === bulk.d && bulk.n >= 300, 'new profiles get unique member IDs automatically', bulk);
await expectErr('member IDs cannot be written by users', () => as('A', `UPDATE public.member_ids SET member_id='123456' WHERE user_id=$1`, [ids.A]), /permission denied/);
const aMid = one(await as('A', `SELECT member_id FROM public.member_ids WHERE user_id=$1`, [ids.A]))?.member_id;
ok(!!aMid, 'member sees own member ID');

// Case-insensitive unique email
await db.query(`INSERT INTO auth.users (id, email) VALUES ('66666666-6666-6666-6666-666666666666', 'A@TEST.DEV')`);
await expectErr('email unique regardless of case', () => db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ('66666666-6666-6666-6666-666666666666', 'A@Test.Dev', 'Dup')`), /uq_profiles_email_lower|duplicate/);

// Second member Y in A's branch (b3, managed by N)
const Y = '77777777-7777-7777-7777-777777777777'; ids.Y = Y;
await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at) VALUES ($1,'y@test.dev',now())`, [Y]);
await db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ($1,'y@test.dev','Yemi Y') ON CONFLICT (id) DO NOTHING`, [Y]);
const reqY = one(await as('Y', `SELECT public.submit_membership_request($1,'{"full_name":"Yemi Y"}'::jsonb,NULL) AS r`, [b3.branch_code])).r;
await as('N', `SELECT public.review_membership_request($1,'approved')`, [reqY.id]);
const yMid = one(await db.query(`SELECT member_id FROM public.member_ids WHERE user_id=$1`, [Y])).member_id;
ok((await as('A', `SELECT 1 FROM public.member_ids WHERE user_id=$1`, [Y])).rows.length === 0, 'member cannot see another member\'s ID');
ok((await as('N', `SELECT 1 FROM public.member_ids WHERE user_id=$1`, [Y])).rows.length === 1, 'branch admin sees members\' IDs');
ok((await as('M', `SELECT 1 FROM public.member_ids WHERE user_id=$1`, [Y])).rows.length === 0, 'admin of another branch cannot see the ID');

// Directory
const dirA = (await as('A', `SELECT * FROM public.branch_member_directory($1, NULL)`, [b3.id])).rows;
ok(dirA.length >= 2 && dirA.find((r) => r.user_id === Y)?.member_id === null && dirA.find((r) => r.user_id === ids.A)?.member_id === aMid, 'directory hides others\' member IDs from members', dirA);
ok((await as('A', `SELECT * FROM public.branch_member_directory($1, $2)`, [b3.id, yMid])).rows.length === 0, 'members cannot search by member ID');
ok((await as('A', `SELECT * FROM public.branch_member_directory($1, 'yemi')`, [b3.id])).rows.length === 1, 'members can search by name');
ok((await as('N', `SELECT * FROM public.branch_member_directory($1, $2)`, [b3.id, yMid])).rows[0]?.user_id === Y, 'admins can search by member ID');
await expectErr('outsider cannot read directory', () => as('X', `SELECT * FROM public.branch_member_directory($1, NULL)`, [b3.id]), /not a member/);

// Roles & permissions
const role = one(await expectOk('admin creates role', () => as('N', `INSERT INTO public.role_definitions (branch_id, name) VALUES ($1,'Class rep') RETURNING id`, [b3.id])));
await as('N', `INSERT INTO public.role_permissions (role_id, permission_id) VALUES ($1,'chat.moderate'),($1,'announcements.create'),($1,'chat.send_when_locked')`, [role.id]);
await expectErr('member cannot announce without permission', () => as('A', `INSERT INTO public.announcements (branch_id, author_id, title, content) VALUES ($1,$2,'x','y')`, [b3.id, ids.A]), /row-level security/);
await expectErr('member cannot assign roles', () => as('A', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [role.id, ids.A, b3.id]), /row-level security/);
await expectErr('role cannot go to a non-member', () => as('N', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [role.id, ids.X, b3.id]), /active branch members/);
await expectOk('admin assigns role to two members', () => as('N', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$4),($1,$3,$4)`, [role.id, ids.A, Y, b3.id]));
const perms = one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [b3.id])).p;
ok(perms.includes('chat.moderate') && perms.includes('announcements.create') && !perms.includes('members.remove'), 'member permissions follow assigned role', perms);
ok((await as('A', `SELECT 1 FROM public.notifications WHERE category='role'`)).rows.length === 1, 'role assignment notifies the member');
ok((await as('Y', `SELECT 1 FROM public.branch_role_members`)).rows.length === 2, 'both assigned members listed');
await as('N', `DELETE FROM public.branch_role_members WHERE role_id=$1 AND user_id=$2`, [role.id, Y]);
await expectOk('member with role can announce', () => as('A', `INSERT INTO public.announcements (branch_id, author_id, title, content, category, icon) VALUES ($1,$2,'Rep note','Hi','event','🎉')`, [b3.id, ids.A]));
await expectErr('bad announcement category rejected', () => as('N', `INSERT INTO public.announcements (branch_id, author_id, title, content, category) VALUES ($1,$2,'x','y','spam')`, [b3.id, N]), /category/);

// Audience-scoped announcements
await as('N', `INSERT INTO public.announcements (branch_id, author_id, title, content, target_role) VALUES ($1,$2,'Admins only','secret','manager')`, [b3.id, N]);
ok((await as('Y', `SELECT 1 FROM public.announcements WHERE title='Admins only'`)).rows.length === 0, 'members cannot read manager-only announcements');
ok((await as('Y', `SELECT 1 FROM public.notifications WHERE title='Admins only'`)).rows.length === 0, 'manager-only announcement not sent to members');
ok((await as('Y', `SELECT 1 FROM public.announcements WHERE title='Rep note'`)).rows.length === 1, 'members read "everyone" announcements');

// Chat
await expectOk('member sends chat message', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'hello')`, [b3.id, Y]));
await expectErr('plain member cannot tag everyone', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body, mention_all) VALUES ($1,$2,'@all',true)`, [b3.id, Y]), /row-level security/);
await expectErr('cannot send as someone else', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'fake')`, [b3.id, ids.A]), /row-level security/);
await expectErr('empty message rejected', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'  ')`, [b3.id, Y]), /not_empty/);
await expectErr('attachment path must be own folder in this branch', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, attachment_path, attachment_name, attachment_size) VALUES ($1,$2,$3,'f.pdf',10)`, [b3.id, Y, `${b.id}/${Y}/f.pdf`]), /row-level security/);
ok((await as('M', `SELECT 1 FROM public.chat_messages WHERE branch_id=$1`, [b3.id])).rows.length === 0, 'other branch admin cannot read this chat');
const tag = one(await expectOk('role holder tags one member', () => as('A', `INSERT INTO public.chat_messages (branch_id, sender_id, body, mentions) VALUES ($1,$2,'see me',ARRAY[$3]::uuid[]) RETURNING id`, [b3.id, ids.A, Y])));
ok((await as('Y', `SELECT 1 FROM public.notifications WHERE category='chat'`)).rows.length === 1, 'tagged member notified');
await expectOk('admin tags everyone', () => as('N', `INSERT INTO public.chat_messages (branch_id, sender_id, body, mention_all) VALUES ($1,$2,'meeting',true)`, [b3.id, N]));
ok((await as('Y', `SELECT 1 FROM public.notifications WHERE category='chat'`)).rows.length === 2, 'tag-everyone notifies members');
await expectErr('member cannot pin', () => as('Y', `SELECT public.chat_set_pinned($1,true)`, [tag.id]), /admins/);
await expectOk('admin pins', () => as('N', `SELECT public.chat_set_pinned($1,true)`, [tag.id]));
ok(one(await db.query(`SELECT is_pinned FROM public.chat_messages WHERE id=$1`, [tag.id])).is_pinned, 'message pinned');
await expectErr('members cannot update messages directly', async () => { const r = await as('Y', `UPDATE public.chat_messages SET body='x' WHERE id=$1 RETURNING id`, [tag.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });
await expectErr('member cannot delete another member\'s message for everyone', () => as('Y', `SELECT public.chat_delete_for_everyone($1)`, [tag.id]), /cannot delete/);
const yMsg = one(await as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'oops') RETURNING id`, [b3.id, Y]));
await expectOk('sender deletes own message for everyone', () => as('Y', `SELECT public.chat_delete_for_everyone($1)`, [yMsg.id]));
const del = one(await as('A', `SELECT body, deleted_for_everyone FROM public.chat_messages WHERE id=$1`, [yMsg.id]));
ok(del.deleted_for_everyone && del.body === '', 'deleted message content removed for everyone', del);
await expectOk('admin deletes any message', () => as('N', `SELECT public.chat_delete_for_everyone($1)`, [tag.id]));
await expectOk('member hides a message for themself', () => as('Y', `INSERT INTO public.chat_message_hidden (message_id, user_id) VALUES ($1,$2)`, [tag.id, Y]));
ok((await as('A', `SELECT 1 FROM public.chat_message_hidden`)).rows.length === 0, 'hidden list is private');
await expectOk('admin locks chat', () => as('N', `UPDATE public.branches SET chat_locked=true WHERE id=$1`, [b3.id]));
await expectErr('locked chat: member cannot send', () => as('Y', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'hi')`, [b3.id, Y]), /row-level security/);
await expectOk('locked chat: role with permission can send', () => as('A', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'still here')`, [b3.id, ids.A]));
await expectOk('locked chat: admin can send', () => as('N', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'admin')`, [b3.id, N]));
await as('N', `UPDATE public.branches SET chat_locked=false WHERE id=$1`, [b3.id]);
await expectErr('member cannot unlock chat', async () => { const r = await as('Y', `UPDATE public.branches SET chat_locked=false WHERE id=$1 RETURNING id`, [b3.id]); if (!r.rows.length) throw new Error('0 rows (blocked)'); });

// Removing the role takes the permission away immediately
await expectOk('admin removes role from member', () => as('N', `DELETE FROM public.branch_role_members WHERE role_id=$1 AND user_id=$2`, [role.id, ids.A]));
ok(!(one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [b3.id])).p).includes('chat.moderate'), 'permission gone after removal');
ok((await as('A', `SELECT 1 FROM public.notifications WHERE category='role'`)).rows.length === 2, 'role removal notifies the member');

// Direct messages
await expectOk('member messages admin', () => as('Y', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body) VALUES ($1,$2,$3,'Hello admin')`, [b3.id, Y, N]));
await expectErr('member cannot message another member', () => as('Y', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body) VALUES ($1,$2,$3,'psst')`, [b3.id, Y, ids.A]), /row-level security/);
await expectErr('outsider cannot message admin', () => as('X', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body) VALUES ($1,$2,$3,'hi')`, [b3.id, ids.X, N]), /row-level security/);
const conv = (await as('N', `SELECT * FROM public.my_conversations($1)`, [b3.id])).rows;
ok(conv.length === 1 && conv[0].unread === 1 && conv[0].other_user_id === Y, 'admin sees conversation with unread count', conv);
ok((await as('A', `SELECT 1 FROM public.direct_messages`)).rows.length === 0, 'third parties cannot read personal messages');
await expectOk('recipient marks as read', () => as('N', `UPDATE public.direct_messages SET read_at=now() WHERE recipient_id=$1`, [N]));
await expectErr('recipient cannot edit message text', () => as('N', `UPDATE public.direct_messages SET body='changed' WHERE recipient_id=$1`, [N]), /cannot be edited/);
ok((await as('N', `SELECT 1 FROM public.notifications WHERE category='message'`)).rows.length === 1, 'personal message notifies recipient');
const contactsY = (await as('Y', `SELECT * FROM public.message_contacts($1)`, [b3.id])).rows;
ok(contactsY.length === 1 && contactsY[0].user_id === N, 'members can only start conversations with admins', contactsY);

// Attendance settings
await expectErr('radius above 10 km rejected', () => as('N', `UPDATE public.branches SET geofence_radius_meters=10001 WHERE id=$1`, [b3.id]), /10km|check constraint/);
await db.query(`DELETE FROM public.attendance_records WHERE user_id=$1`, [Y]);
await as('N', `UPDATE public.branches SET verify_location=false, verify_fingerprint=false, verify_wifi=true, approved_wifi='[{"ssid":"Campus"},{"ssid":"Lab","bssid":"AA:BB:CC:DD:EE:FF"}]' WHERE id=$1`, [b3.id]);
const w1 = one(await as('Y', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, 'Guest', NULL) AS r`)).r;
ok(!w1.success && w1.wifi === 'failed', 'wrong Wi-Fi rejected', w1);
const w2 = one(await as('Y', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, 'Lab', '11:22:33:44:55:66') AS r`)).r;
ok(!w2.success, 'approved SSID with wrong BSSID rejected when BSSID is pinned', w2);
const w3 = one(await as('Y', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, 'Campus', NULL) AS r`)).r;
ok(w3.success && w3.overall === 'passed' && w3.wifi === 'passed', 'approved Wi-Fi passes', w3);
await db.query(`DELETE FROM public.attendance_records WHERE user_id=$1`, [Y]);
await as('N', `UPDATE public.branches SET verify_wifi=true, verify_fingerprint=true WHERE id=$1`, [b3.id]);
const w4 = one(await as('Y', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, false, '{}'::jsonb, 'Campus', NULL) AS r`)).r;
ok(!w4.success && w4.biometric === 'failed', 'combined Wi-Fi + fingerprint: missing fingerprint rejected', w4);
await as('N', `UPDATE public.branches SET verify_wifi=false, verify_fingerprint=false, verify_location=true, latitude=NULL, longitude=NULL WHERE id=$1`, [b3.id]);
const w5 = one(await as('Y', `SELECT public.record_attendance('check_in', NULL, 6.5, 3.3, 5, true) AS r`)).r;
ok(!w5.success && /not been set up/.test(w5.message), 'location required but not configured -> rejected, never approved', w5);
await as('N', `UPDATE public.branches SET verify_location=false WHERE id=$1`, [b3.id]);
const w6 = one(await as('Y', `SELECT public.record_attendance('check_in') AS r`)).r;
ok(w6.success && w6.overall === 'needs_review', 'no method enabled -> needs review, not auto-approved', w6);

// Timetable
await expectOk('admin adds timetable entry', () => as('N', `INSERT INTO public.timetable_entries (branch_id, day_of_week, start_time, end_time, activity, class_name) VALUES ($1,1,'09:00','10:00','Maths','JSS1')`, [b3.id]));
await expectErr('end before start rejected', () => as('N', `INSERT INTO public.timetable_entries (branch_id, day_of_week, start_time, end_time, activity) VALUES ($1,1,'11:00','10:00','x')`, [b3.id]), /time_order/);
ok((await as('Y', `SELECT 1 FROM public.timetable_entries`)).rows.length === 1, 'members read the timetable');
await expectErr('members cannot edit the timetable', () => as('Y', `INSERT INTO public.timetable_entries (branch_id, day_of_week, start_time, end_time, activity) VALUES ($1,2,'09:00','10:00','x')`, [b3.id]), /row-level security/);
ok((await as('M', `SELECT 1 FROM public.timetable_entries`)).rows.length === 0, 'other branch cannot read the timetable');

// Codes
ok(one(await as('N', `SELECT public.is_branch_code_available($1) AS a`, [b.branch_code.toLowerCase()])).a === false, 'taken branch code reported unavailable (any case)');
ok(one(await as('N', `SELECT public.is_branch_code_available('FRESH-CODE-1') AS a`)).a === true, 'free branch code reported available');
await expectErr('branch code unique regardless of case', () => db.query(`UPDATE public.branches SET branch_code=lower($1) WHERE id=$2`, [b.branch_code, b3.id]), /uq_branches_code_upper|duplicate/);

// Customization
await expectOk('admin sets branding', () => as('N', `UPDATE public.branches SET display_name='Second', brand_primary='#123456', logo_position='center' WHERE id=$1`, [b3.id]));
await expectErr('bad brand colour rejected', () => as('N', `UPDATE public.branches SET brand_primary='blue' WHERE id=$1`, [b3.id]), /brand_colors/);
await expectErr('bad logo position rejected', () => as('N', `UPDATE public.branches SET logo_position='top' WHERE id=$1`, [b3.id]), /logo_position/);

// Storage
await db.query(`INSERT INTO storage.objects (bucket_id, name) VALUES ('chat-attachments', $1)`, [`${b3.id}/${Y}/a.pdf`]);
ok((await as('A', `SELECT 1 FROM storage.objects WHERE bucket_id='chat-attachments'`)).rows.length === 1, 'branch members read chat attachments');
ok((await as('X', `SELECT 1 FROM storage.objects WHERE bucket_id='chat-attachments'`)).rows.length === 0, 'outsiders cannot read chat attachments');
await expectErr('cannot upload avatar into someone else\'s folder', () => as('Y', `INSERT INTO storage.objects (bucket_id, name) VALUES ('avatars', $1)`, [`${ids.A}/a.jpg`]), /row-level security/);
await expectOk('upload own avatar', () => as('Y', `INSERT INTO storage.objects (bucket_id, name) VALUES ('avatars', $1)`, [`${Y}/a.jpg`]));
await expectErr('member cannot upload a branch logo', () => as('Y', `INSERT INTO storage.objects (bucket_id, name) VALUES ('branch-logos', $1)`, [`${b3.id}/logo.png`]), /row-level security/);
await expectOk('admin uploads a branch logo', () => as('N', `INSERT INTO storage.objects (bucket_id, name) VALUES ('branch-logos', $1)`, [`${b3.id}/logo.png`]));

// Removal
await expectErr('member cannot remove members', () => as('A', `SELECT public.remove_branch_member($1,$2)`, [b3.id, Y]), /permission/);
await expectErr('admin cannot remove themself', () => as('N', `SELECT public.remove_branch_member($1,$2)`, [b3.id, N]), /yourself/);
await expectOk('admin removes a member', () => as('N', `SELECT public.remove_branch_member($1,$2,'Left school')`, [b3.id, Y]));
const yAsg = (await db.query(`SELECT is_active FROM public.user_branch_assignments WHERE user_id=$1 AND branch_id=$2`, [Y, b3.id])).rows;
ok(yAsg.length === 1 && !yAsg[0].is_active, 'membership ended, record kept');
ok((await db.query(`SELECT 1 FROM public.profiles WHERE id=$1`, [Y])).rows.length === 1, 'global account kept');
ok((await db.query(`SELECT 1 FROM public.attendance_records WHERE user_id=$1`, [Y])).rows.length > 0, 'attendance history kept');
ok((await db.query(`SELECT 1 FROM public.branch_role_members WHERE user_id=$1`, [Y])).rows.length === 0, 'branch roles cleared on removal');
ok((await as('Y', `SELECT 1 FROM public.chat_messages`)).rows.length === 0, 'removed member loses chat access');

// Removed workflows
for (const fn of ['submit_transfer_request', 'review_transfer_request', 'cancel_transfer_request', 'review_leave_request']) {
  ok((await db.query(`SELECT 1 FROM pg_proc WHERE proname=$1`, [fn])).rows.length === 0, `${fn} removed`);
}
ok((await db.query(`SELECT count(*)::int n FROM public.transfer_requests`)).rows[0].n > 0, 'transfer history rows kept');
ok((await db.query(`SELECT count(*)::int n FROM public.leave_requests`)).rows[0].n > 0, 'leave history rows kept');
await expectErr('new leave requests can no longer be created', () => as('A', `INSERT INTO public.leave_requests (branch_id, user_id, leave_type, start_date, end_date, reason) VALUES ($1,$2,'sick',now(),now(),'x')`, [b3.id, ids.A]), /row-level security/);
}

// ---------------- 00018 push notifications ----------------
{
const m18 = fs.readFileSync(path.join(MIG, '00018_push_notifications.sql'), 'utf8');
await db.exec(m18); await db.exec(m18);
console.log(`[${mode}] 00018 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));
async function asService(sql, params = []) {
  await db.exec(`RESET ROLE; SELECT set_config('request.jwt.claim.sub', '', false); SELECT set_config('request.jwt.claim.role', 'service_role', false); SET ROLE service_role;`);
  try { return await db.query(sql, params); } finally { await db.exec('RESET ROLE'); }
}
const tokA = 'device-token-aaaaaaaaaaaaaaaaaaaaaaaa';
await expectErr('users cannot insert tokens directly', () => as('A', `INSERT INTO public.push_tokens (token, user_id, platform) VALUES ($1,$2,'android')`, [tokA, ids.A]), /permission denied|row-level security/);
await expectErr('short token rejected', () => as('A', `SELECT public.register_push_token('abc','android')`), /Invalid push token/);
await expectErr('unknown platform rejected', () => as('A', `SELECT public.register_push_token($1,'desktop')`, [tokA]), /Invalid platform/);
await expectOk('member registers a device', () => as('A', `SELECT public.register_push_token($1,'android')`, [tokA]));
await expectOk('registering again is fine', () => as('A', `SELECT public.register_push_token($1,'android')`, [tokA]));
ok((await as('A', `SELECT token FROM public.push_tokens`)).rows.length === 1, 'member sees own device');
ok((await as('X', `SELECT token FROM public.push_tokens`)).rows.length === 0, 'others cannot see the device');
await expectOk('another account signs in on the same phone', () => as('X', `SELECT public.register_push_token($1,'android')`, [tokA]));
ok(one(await db.query(`SELECT user_id FROM public.push_tokens WHERE token=$1`, [tokA])).user_id === ids.X, 'token moves to the new account');
await as('A', `SELECT public.unregister_push_token($1)`, [tokA]);
ok((await db.query(`SELECT 1 FROM public.push_tokens WHERE token=$1`, [tokA])).rows.length === 1, 'previous account cannot remove the new owner\'s device');
await as('X', `SELECT public.unregister_push_token($1)`, [tokA]);
ok((await db.query(`SELECT 1 FROM public.push_tokens WHERE token=$1`, [tokA])).rows.length === 0, 'sign-out removes the device');
for (let i = 0; i < 12; i++) await as('A', `SELECT public.register_push_token($1,'android')`, [`many-devices-token-${String(i).padStart(4, '0')}-xxxx`]);
ok(one(await db.query(`SELECT count(*)::int n FROM public.push_tokens WHERE user_id=$1`, [ids.A])).n === 10, 'at most 10 devices per person');

await expectErr('members cannot claim notifications for sending', () => as('A', `SELECT * FROM public.claim_push_notifications()`), /permission denied/);
await db.query(`UPDATE public.notifications SET push_sent_at = now() WHERE push_sent_at IS NULL`); // earlier test rows
await db.query(`INSERT INTO public.notifications (user_id, category, title, body, created_at) VALUES ($1,'system','Old','old', now() - interval '2 hours')`, [ids.A]);
const fresh = one(await db.query(`INSERT INTO public.notifications (user_id, category, title, body, data_payload) VALUES ($1,'announcement','Hello','World','{"k":1}') RETURNING id`, [ids.A])).id;
const claimed = (await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows;
ok(claimed.length === 1 && claimed[0].notification_id === fresh && claimed[0].tokens.length === 10 && claimed[0].push_title === 'Hello', 'server claims the new notification with the recipient\'s devices', claimed.map((c) => ({ ...c, tokens: c.tokens.length })));
ok((await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows.length === 0, 'a notification is claimed only once');
ok(one(await db.query(`SELECT push_sent_at FROM public.notifications WHERE title='Old'`)).push_sent_at === null, 'old notifications are never pushed');
await db.query(`INSERT INTO public.notifications (user_id, category, title, body) VALUES ($1,'system','No device','x')`, [ids.Y]);
const noDev = (await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows;
ok(noDev.length === 1 && noDev[0].tokens.length === 0, 'people without devices are claimed with no tokens');
}

// ---------------- 00019 live updates, verification sessions, voice notes ----------------
{
const m19 = fs.readFileSync(path.join(MIG, '00019_realtime_verification_voice.sql'), 'utf8');
await db.exec(m19); await db.exec(m19);
console.log(`[${mode}] 00019 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));
async function asService(sql, params = []) {
  await db.exec(`RESET ROLE; SELECT set_config('request.jwt.claim.sub', '', false); SELECT set_config('request.jwt.claim.role', 'service_role', false); SET ROLE service_role;`);
  try { return await db.query(sql, params); } finally { await db.exec('RESET ROLE'); }
}
const N = ids.N;
const b3id = one(await db.query(`SELECT id FROM public.branches WHERE created_by=$1 ORDER BY created_at DESC LIMIT 1`, [N])).id;
await db.query(`UPDATE public.notifications SET is_read = TRUE`); // start clean
await db.query(`UPDATE public.profiles SET phone_number='0800-SECRET', identifier_code='STU-9' WHERE id=$1`, [ids.A]);

// Profile privacy
await expectErr('members cannot read another person\'s phone number', () => as('N', `SELECT phone_number FROM public.profiles WHERE id=$1`, [ids.A]), /permission denied/);
ok((await as('A', `SELECT full_name, avatar_url FROM public.profiles WHERE id=$1`, [N])).rows.length === 1, 'names and photos stay visible');
ok(one(await as('A', `SELECT * FROM public.my_private_profile()`)).phone_number === '0800-SECRET', 'people read their own phone number');
ok((await as('Y', `SELECT * FROM public.branch_members_private($1)`, [b3id])).rows.length === 0, 'members get no private details of others');
ok((await as('N', `SELECT * FROM public.branch_members_private($1)`, [b3id])).rows.some((r) => r.phone_number === '0800-SECRET'), 'branch admin gets members\' private details');
await expectOk('people can still update their own profile', () => as('A', `UPDATE public.profiles SET phone_number='0800-NEW' WHERE id=$1`, [ids.A]));

// Digital ID lookup
const aMid = one(await db.query(`SELECT member_id FROM public.member_ids WHERE user_id=$1`, [ids.A])).member_id;
const v1 = one(await as('N', `SELECT public.verify_branch_member($1, NULL, $2) AS r`, [b3id, aMid])).r;
ok(v1.valid === true && v1.member.user_id === ids.A && v1.member.member_id === aMid, 'admin finds a member by member ID', v1);
await expectErr('members cannot look people up by member ID', () => as('A', `SELECT public.verify_branch_member($1, NULL, $2)`, [b3id, aMid]), /not allowed/);
const v2 = one(await as('A', `SELECT public.verify_branch_member($1, $2) AS r`, [b3id, N])).r;
ok(v2.valid === true && v2.member.member_id === null, 'scanned ID of the branch owner verifies, member ID hidden from members', v2);
ok(one(await as('N', `SELECT public.verify_branch_member($1, NULL, '123') AS r`, [b3id])).r.reason === 'invalid', 'malformed member ID rejected');
const unknownId = '1' + String(Date.now()).slice(-5);
const v3 = one(await as('N', `SELECT public.verify_branch_member($1, NULL, $2) AS r`, [b3id, unknownId])).r;
ok(['unknown', 'not_member'].includes(v3.reason) && v3.valid === false, 'unknown member ID reported', v3);
ok(one(await as('N', `SELECT public.verify_branch_member($1, $2) AS r`, [b3id, ids.Y])).r.reason === 'removed', 'removed member reported as removed');
ok(one(await as('N', `SELECT public.verify_branch_member($1, $2) AS r`, [b3id, ids.X])).r.member === undefined, 'outsiders are not described');
await expectErr('outsiders cannot check IDs', () => as('X', `SELECT public.verify_branch_member($1, $2)`, [b3id, ids.A]), /own branch/);

// Verification sessions
const start = new Date(Date.now() + 5 * 60000).toISOString(), end = new Date(Date.now() + 65 * 60000).toISOString();
await expectErr('members cannot schedule verifications', () => as('A', `SELECT public.save_verification_session($1,'Sneaky',$2,$3)`, [b3id, start, end]), /permission/);
await expectErr('end must follow start', () => as('N', `SELECT public.save_verification_session($1,'Bad',$2,$3)`, [b3id, end, start]), /after the start/);
await expectErr('only branch members can be chosen', () => as('N', `SELECT public.save_verification_session($1,'X',$2,$3,$4)`, [b3id, start, end, [ids.X]]), /not members/);
const vs = one(await expectOk('admin schedules a verification for chosen members', () => as('N', `SELECT public.save_verification_session($1,'ID check',$2,$3,$4,'Bring your card') AS id`, [b3id, start, end, [ids.A]]))).id;
const nA = (await db.query(`SELECT title, data_payload FROM public.notifications WHERE user_id=$1 AND NOT is_read AND title='Verification scheduled'`, [ids.A])).rows;
ok(nA.length === 1 && nA[0].data_payload.session_id === vs && nA[0].data_payload.route === '/member/verifications', 'chosen member is notified', nA);
const mine = (await as('A', `SELECT * FROM public.my_verification_sessions()`)).rows;
ok(mine.length === 1 && mine[0].session_id === vs && mine[0].status === 'open', 'member sees the scheduled verification', mine);
const parts = (await as('N', `SELECT * FROM public.verification_session_participants($1)`, [vs])).rows;
ok(parts.length === 1 && parts[0].member_id === aMid && parts[0].attendance_status === null, 'admin sees participants with member IDs', parts);
await expectErr('members cannot list participants', () => as('A', `SELECT * FROM public.verification_session_participants($1)`, [vs]), /permission/);
const ci = one(await as('A', `SELECT public.record_attendance('check_in', $1, 6.5245, 3.3793, 8, true) AS r`, [b3id])).r;
ok(ci.success && ci.session_title === 'ID check' && !ci.already_recorded, 'check-in counts for the member verification session', ci);
const ov = (await as('N', `SELECT * FROM public.verification_sessions_overview($1)`, [b3id])).rows.find((r) => r.session_id === vs);
ok(ov && ov.participants === 1 && ov.status === 'open', 'overview counts participants', ov);
await expectOk('admin edits the verification', () => as('N', `SELECT public.save_verification_session($1,'ID check (moved)',$2,$3,$4,NULL,$5)`, [b3id, start, new Date(Date.now() + 90 * 60000).toISOString(), [ids.A], vs]));
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='Verification changed'`, [ids.A])).rows.length === 1, 'participants told about changes');
await expectErr('members cannot cancel', () => as('A', `SELECT public.cancel_verification_session($1)`, [vs]), /permission/);
await expectOk('admin cancels the verification', () => as('N', `SELECT public.cancel_verification_session($1,'Rescheduling')`, [vs]));
ok(one(await db.query(`SELECT status FROM public.schedule_sessions WHERE id=$1`, [vs])).status === 'cancelled', 'session marked cancelled, not deleted');
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='Verification cancelled' AND body LIKE '%Rescheduling%'`, [ids.A])).rows.length === 1, 'participants told about cancellation');
await expectErr('cancelled verification cannot be edited', () => as('N', `SELECT public.save_verification_session($1,'Again',$2,$3,$4,NULL,$5)`, [b3id, start, end, [ids.A], vs]), /cancelled/);

// Branch chat activity: one notification per person, kept up to date
await db.query(`UPDATE public.notifications SET is_read = TRUE`);
await as('N', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'first')`, [b3id, N]);
await as('N', `INSERT INTO public.chat_messages (branch_id, sender_id, body) VALUES ($1,$2,'second')`, [b3id, N]);
const chatN = (await db.query(`SELECT body, data_payload FROM public.notifications WHERE user_id=$1 AND category='chat' AND NOT is_read`, [ids.A])).rows;
ok(chatN.length === 1 && chatN[0].body.endsWith('second') && chatN[0].data_payload.route === '/chat', 'chat messages collapse into one up-to-date notification', chatN);
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND category='chat' AND NOT is_read`, [N])).rows.length === 0, 'sender is not notified of own message');

// Branch updates, routes and the change feed
await as('N', `UPDATE public.branches SET display_name='Second Site Campus' WHERE id=$1`, [b3id]);
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='Branch information updated'`, [ids.A])).rows.length === 1, 'members told about branch changes');
const feedA = (await as('A', `SELECT topic FROM public.branch_change_feed WHERE branch_id=$1`, [b3id])).rows.map((r) => r.topic);
ok(feedA.includes('branch') && feedA.includes('schedule'), 'members receive their branch\'s change feed', feedA);
ok((await as('X', `SELECT 1 FROM public.branch_change_feed WHERE branch_id=$1`, [b3id])).rows.length === 0, 'other branches do not see the feed');
await expectErr('nobody writes the feed directly', () => as('A', `INSERT INTO public.branch_change_feed (branch_id, topic) VALUES ($1,'x')`, [b3id]), /permission denied/);

// Member directory privacy (00019)
const dirA19 = (await as('A', `SELECT * FROM public.branch_member_directory($1, NULL)`, [b3id])).rows;
const yRowA = dirA19.find((r) => r.user_id === N); // another person in the branch (the admin)
ok(yRowA && yRowA.email === null && yRowA.class_name === null && yRowA.full_name, 'members only see the names and photos of other members', yRowA);
ok(dirA19.find((r) => r.user_id === ids.A)?.email != null, 'members still see their own email in the directory');
ok((await as('N', `SELECT * FROM public.branch_member_directory($1, NULL)`, [b3id])).rows.find((r) => r.user_id === ids.A)?.email != null, 'branch admins see the email of members');
const yEmail = one(await db.query(`SELECT email FROM public.profiles WHERE id=$1`, [N])).email;
ok((await as('A', `SELECT * FROM public.branch_member_directory($1, $2)`, [b3id, yEmail])).rows.length === 0, 'members cannot find people by email');

// Voice notes in personal messages
const vpath = `${b3id}/${N}/${ids.A}/voice.m4a`;
const dm = one(await expectOk('admin sends a voice note', () => as('N', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body, attachment_path, attachment_name, attachment_mime, attachment_size, voice_duration_ms) VALUES ($1,$2,$3,'',$4,'voice.m4a','audio/mp4',2048,3000) RETURNING id`, [b3id, N, ids.A, vpath]))).id;
const dmN = one(await db.query(`SELECT body, data_payload FROM public.notifications WHERE user_id=$1 AND category='message' ORDER BY created_at DESC LIMIT 1`, [ids.A]));
ok(dmN.body === 'Voice note' && dmN.data_payload.route === `/messages/${N}`, 'voice note notification opens the conversation', dmN);
await expectErr('cannot attach a file stored under someone else', () => as('A', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body, attachment_path) VALUES ($1,$2,$3,'',$4)`, [b3id, ids.A, N, vpath]), /row-level security/);
await expectErr('empty text-only message rejected', () => as('A', `INSERT INTO public.direct_messages (branch_id, sender_id, recipient_id, body) VALUES ($1,$2,$3,'  ')`, [b3id, ids.A, N]), /direct_messages_body/);
await db.query(`INSERT INTO storage.objects (bucket_id, name) VALUES ('dm-attachments', $1)`, [vpath]);
ok((await as('A', `SELECT 1 FROM storage.objects WHERE bucket_id='dm-attachments'`)).rows.length === 1, 'recipient can play the voice note');
ok((await as('X', `SELECT 1 FROM storage.objects WHERE bucket_id='dm-attachments'`)).rows.length === 0, 'others cannot read personal voice notes');
await expectErr('recipient cannot delete it for everyone', () => as('A', `SELECT public.delete_direct_message($1, true)`, [dm]), /cannot delete/);
await expectOk('recipient deletes it for themself', () => as('A', `SELECT public.delete_direct_message($1, false)`, [dm]));
ok((await as('A', `SELECT 1 FROM public.direct_message_hidden WHERE message_id=$1`, [dm])).rows.length === 1, 'hidden only for that person');
const convA = (await as('A', `SELECT * FROM public.my_conversations($1)`, [b3id])).rows.find((r) => r.other_user_id === N);
ok(!convA || convA.last_body !== 'Voice note', 'a message deleted for me leaves my conversation preview', convA);
ok((await as('N', `SELECT * FROM public.my_conversations($1)`, [b3id])).rows.find((r) => r.other_user_id === ids.A)?.last_body === 'Voice note', 'the other person still sees "Voice note" in their list');
ok(one(await db.query(`SELECT attachment_path FROM public.direct_messages WHERE id=$1`, [dm])).attachment_path === vpath, 'deleting for me keeps the recording for the other person');
const removedPath = one(await as('N', `SELECT public.delete_direct_message($1, true) AS p`, [dm])).p;
const gone = one(await db.query(`SELECT body, attachment_path, deleted_for_everyone FROM public.direct_messages WHERE id=$1`, [dm]));
ok(removedPath === vpath && gone.deleted_for_everyone && gone.attachment_path === null, 'sender deletes the voice note for everyone', gone);
ok((await as('N', `SELECT * FROM public.my_conversations($1)`, [b3id])).rows.find((r) => r.other_user_id === ids.A)?.last_body === 'Message deleted', 'conversation list shows the message was deleted');
await expectErr('messages still cannot be edited', () => as('A', `UPDATE public.direct_messages SET body='changed' WHERE recipient_id=$1`, [ids.A]), /cannot be edited/);

// Notification settings decide whether a push is sent
await as('A', `INSERT INTO public.notification_settings (user_id, push_enabled) VALUES ($1, false)`, [ids.A]);
await expectErr('cannot change someone else\'s settings', () => as('X', `INSERT INTO public.notification_settings (user_id) VALUES ($1)`, [ids.A]), /row-level security|duplicate/);
await db.query(`UPDATE public.notifications SET push_sent_at = now() WHERE push_sent_at IS NULL`);
await db.query(`SELECT public.notify_users(ARRAY[$1::uuid], 'system', 'Hi', 'there')`, [ids.A]);
const cl = (await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows.filter((r) => r.recipient_id === ids.A);
ok(cl.length === 1 && cl[0].tokens.length === 0, 'push turned off: kept in the app, not sent to the phone', cl.map((c) => c.tokens.length));
await expectOk('admin removes a member', () => as('N', `SELECT public.remove_branch_member($1,$2,'Moved away')`, [b3id, ids.A]));
ok((await as('A', `SELECT 1 FROM public.branch_change_feed WHERE branch_id=$1 AND user_id=$2 AND topic='members'`, [b3id, ids.A])).rows.length >= 1, 'removed member still receives their own removal');
ok((await as('A', `SELECT 1 FROM public.branch_change_feed WHERE branch_id=$1 AND topic='branch'`, [b3id])).rows.length === 0, 'removed member no longer sees the branch feed');
}

// ---------------- 00020 leave branch, request history, roles, banner, deactivation ----------------
{
const m20 = fs.readFileSync(path.join(MIG, '00020_membership_roles_banner.sql'), 'utf8');
await db.exec(m20); await db.exec(m20);
console.log(`[${mode}] 00020 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));
const N = ids.N, A = ids.A;
const bid = one(await db.query(`SELECT id FROM public.branches WHERE created_by=$1 ORDER BY created_at DESC LIMIT 1`, [N])).id;
const code = one(await db.query(`SELECT code FROM public.branch_invite_codes WHERE branch_id=$1 LIMIT 1`, [bid])).code;
const isMember = async () => one(await as('A', `SELECT public.is_branch_member($1) AS m`, [bid])).m;

// Removed earlier in the 00019 block: rejoining needs a new request and approval.
ok(!(await isMember()), 'removed member has no access');
const r1 = one(await expectOk('removed member asks to rejoin', () => as('A', `SELECT public.submit_membership_request($1,'{"full_name":"Ada A"}'::jsonb,NULL) AS r`, [code]))).r;
ok(r1.status === 'pending' && !(await isMember()), 'pending request does not restore access');
const r1b = one(await as('A', `SELECT public.submit_membership_request($1,'{"full_name":"Ada A"}'::jsonb,NULL) AS r`, [code])).r;
ok(r1b.id === r1.id, 'sending again keeps one pending request');
await expectErr('nobody else can cancel the request', () => as('X', `SELECT public.cancel_membership_request($1)`, [r1.id]), /no longer be cancelled/);
await expectOk('applicant cancels their request', () => as('A', `SELECT public.cancel_membership_request($1)`, [r1.id]));
await expectErr('a cancelled request cannot be cancelled again', () => as('A', `SELECT public.cancel_membership_request($1)`, [r1.id]), /no longer be cancelled/);
const r2 = one(await as('A', `SELECT public.submit_membership_request($1,'{"full_name":"Ada A"}'::jsonb,NULL) AS r`, [code])).r;
ok(r2.id !== r1.id && r2.status === 'pending', 'after cancelling, a new request can be sent');
await expectOk('admin approves the new request', () => as('N', `SELECT public.review_membership_request($1,'approved',NULL)`, [r2.id]));
ok(await isMember(), 'approval restores membership');
const hist = (await as('A', `SELECT * FROM public.my_membership_requests()`)).rows;
const st = hist.filter((h) => h.branch_id === bid).map((h) => h.status);
ok(st.includes('approved') && st.includes('cancelled') && hist.every((h) => h.branch_name), 'history keeps approved and cancelled requests with branch names', st);
ok((await as('X', `SELECT * FROM public.my_membership_requests()`)).rows.every((h) => h.branch_id !== bid || false), 'history only shows your own requests');

// Roles: assigned by an admin, never by yourself; audited.
const rr = one(await as('N', `INSERT INTO public.role_definitions (branch_id, name) VALUES ($1,'Role manager') RETURNING id`, [bid])).id;
await as('N', `INSERT INTO public.role_permissions (role_id, permission_id) VALUES ($1,'roles.manage_permissions')`, [rr]);
const rr2 = one(await as('N', `INSERT INTO public.role_definitions (branch_id, name) VALUES ($1,'Announcer') RETURNING id`, [bid])).id;
await as('N', `INSERT INTO public.role_permissions (role_id, permission_id) VALUES ($1,'announcements.create')`, [rr2]);
await expectOk('admin gives the member a role', () => as('N', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [rr, A, bid]));
ok(one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [bid])).p.includes('roles.manage_permissions'), 'the role gives exactly its permission');
ok(!one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [bid])).p.includes('announcements.create'), 'and nothing extra');
await expectErr('a role manager cannot give themself another role', () => as('A', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [rr2, A, bid]), /yourself/);
await expectErr('a role manager cannot add permissions to a role', () => as('A', `INSERT INTO public.role_permissions (role_id, permission_id) VALUES ($1,'members.remove')`, [rr]), /row-level security/);
await expectErr('an ordinary member cannot assign roles', () => as('X', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [rr2, ids.X, bid]), /row-level security|active branch members/);
ok((await db.query(`SELECT 1 FROM public.audit_logs WHERE action='role.assigned' AND target_id=$1`, [A])).rows.length >= 1, 'role assignment is audited');
// Role test 6: a role in one branch gives nothing in another.
const other = one(await as('N', `SELECT public.create_branch('Other Site') AS r`)).r.id;
const otherRole = one(await as('N', `INSERT INTO public.role_definitions (branch_id, name) VALUES ($1,'Other role') RETURNING id`, [other])).id;
ok(one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [other])).p.length === 0, 'a role in one branch gives no permissions in another');
ok(one(await as('A', `SELECT public.has_branch_permission($1,'roles.manage_permissions') AS h`, [other])).h === false, 'the role manager has no role rights in another branch');
await expectErr('a role manager cannot give roles in another branch', () => as('A', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [otherRole, ids.X, other]), /row-level security|active branch members/);
await expectErr('a role cannot be used under another branch id', () => as('N', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [rr2, N, other]), /.+/);
ok((await as('A', `SELECT 1 FROM public.role_definitions WHERE branch_id=$1`, [other])).rows.length === 0, "another branch's roles stay hidden");
ok((await as('A', `SELECT 1 FROM public.branch_membership_requests WHERE branch_id=$1`, [other])).rows.length === 0, "another branch's requests stay hidden");
await expectOk('admin removes the role', () => as('N', `DELETE FROM public.branch_role_members WHERE role_id=$1 AND user_id=$2`, [rr, A]));
ok(one(await as('A', `SELECT public.my_branch_permissions($1) AS p`, [bid])).p.length === 0, 'removing the role removes its permissions');
ok((await db.query(`SELECT 1 FROM public.audit_logs WHERE action='role.unassigned' AND target_id=$1`, [A])).rows.length >= 1, 'role removal is audited');

// Banner: admins only, sane length, NULL = default.
await expectOk('admin sets the banner', () => as('N', `UPDATE public.branches SET banner_text='Welcome back, team' WHERE id=$1`, [bid]));
await as('A', `UPDATE public.branches SET banner_text='hacked' WHERE id=$1`, [bid]);
ok(one(await db.query(`SELECT banner_text FROM public.branches WHERE id=$1`, [bid])).banner_text === 'Welcome back, team', 'members cannot change the banner');
await expectErr('banner text is limited to 120 characters', () => as('N', `UPDATE public.branches SET banner_text=$2 WHERE id=$1`, [bid, 'x'.repeat(121)]), /banner_text_len|check constraint/);
await expectOk('admin resets the banner', () => as('N', `UPDATE public.branches SET banner_text=NULL WHERE id=$1`, [bid]));

// Leaving a branch.
await as('N', `INSERT INTO public.branch_role_members (role_id, user_id, branch_id) VALUES ($1,$2,$3)`, [rr2, A, bid]);
await expectErr('an admin cannot leave their own branch', () => as('N', `SELECT public.leave_branch($1)`, [bid]), /cannot leave/);
await expectOk('member leaves the branch', () => as('A', `SELECT public.leave_branch($1)`, [bid]));
ok(!(await isMember()), 'leaving ends access immediately');
ok((await db.query(`SELECT 1 FROM public.branch_role_members WHERE user_id=$1 AND branch_id=$2`, [A, bid])).rows.length === 0, 'leaving removes the member\'s roles');
ok((await db.query(`SELECT 1 FROM public.user_branch_assignments WHERE user_id=$1 AND branch_id=$2`, [A, bid])).rows.length >= 1, 'the membership record is kept as history');
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='A member left'`, [N])).rows.length >= 1, 'the admin is told');
await expectErr('cannot leave twice', () => as('A', `SELECT public.leave_branch($1)`, [bid]), /not an active member/);

// Deactivation.
await expectErr('the only admin cannot deactivate', () => as('N', `SELECT public.deactivate_my_account()`), /only admin/);
await expectOk('a member deactivates their account', () => as('A', `SELECT public.deactivate_my_account()`));
ok(one(await db.query(`SELECT account_status FROM public.profiles WHERE id=$1`, [A])).account_status === 'deactivated', 'account marked deactivated');
await expectErr('a deactivated person cannot undo it themself', () => as('A', `UPDATE public.profiles SET account_status='active', deactivated_at=NULL WHERE id=$1`, [A]), /administrator/);
ok(one(await db.query(`SELECT account_status FROM public.profiles WHERE id=$1`, [A])).account_status === 'deactivated', 'a deactivated person cannot reactivate themself');
await expectErr('nobody can set account status directly', () => as('X', `UPDATE public.profiles SET account_status='deactivated' WHERE id=$1`, [ids.X]), /administrator/);
await expectErr('nor fake a deactivation date', () => as('X', `UPDATE public.profiles SET deactivated_at=now() WHERE id=$1`, [ids.X]), /administrator/);
ok(one(await db.query(`SELECT account_status FROM public.profiles WHERE id=$1`, [ids.X])).account_status !== 'suspended', 'nobody can change account status directly');
}

// ---------------- 00021 scheduled check-ins ----------------
{
const m21 = fs.readFileSync(path.join(MIG, '00021_scheduled_check_ins.sql'), 'utf8');
await db.exec(m21); await db.exec(m21);
console.log(`[${mode}] 00021 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));
async function asService(sql, params = []) {
  await db.exec(`RESET ROLE; SELECT set_config('request.jwt.claim.sub', '', false); SELECT set_config('request.jwt.claim.role', 'service_role', false); SET ROLE service_role;`);
  try { return await db.query(sql, params); } finally { await db.exec('RESET ROLE'); }
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const iso = (min) => new Date(Date.now() + min * 60000).toISOString();
const blocked = async (who, sql, params) => { const r = await as(who, sql, params); if (!r.rows.length) throw new Error('0 rows (blocked)'); };
async function person(key, id, name) {
  ids[key] = id;
  await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES ($1,$2,now(),$3)`, [id, `${key.toLowerCase()}@test.dev`, { full_name: name }]);
  await db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ($1,$2,$3) ON CONFLICT (id) DO NOTHING`, [id, `${key.toLowerCase()}@test.dev`, name]);
}
async function join(key, branch, admin) {
  const r = one(await as(key, `SELECT public.submit_membership_request($1,$2::jsonb,NULL) AS r`, [branch.branch_code, { full_name: 'Member ' + key }])).r;
  await as(admin, `SELECT public.review_membership_request($1,'approved')`, [r.id]);
}
await person('P', 'a1000000-0000-0000-0000-000000000001', 'Admin P');
await person('Q', 'a1000000-0000-0000-0000-000000000002', 'Member Q');
await person('R', 'a1000000-0000-0000-0000-000000000003', 'Member R');
await person('T', 'a1000000-0000-0000-0000-000000000004', 'Admin T');
await person('S', 'a1000000-0000-0000-0000-000000000005', 'Member S');
const bP = one(await as('P', `SELECT public.create_branch('Check-in Site') AS r`)).r;
const bT = one(await as('T', `SELECT public.create_branch('Other Check-in Site') AS r`)).r;
await join('Q', bP, 'P'); await join('R', bP, 'P'); await join('S', bT, 'T');
const save = (who, branch, title, s, e, members = null, notes = null, id = null) =>
  as(who, `SELECT public.save_verification_session($1,$2,$3,$4,$5,$6,$7) AS id`, [branch, title, s, e, members, notes, id]);
const checkIn = (who, session, branch = null) => as(who, `SELECT public.record_attendance('check_in', $1, NULL, NULL, NULL, NULL, '{}'::jsonb, NULL, NULL, $2) AS r`, [branch, session]);
const mine = async (who, branch = null) => (await as(who, `SELECT * FROM public.my_verification_sessions($1)`, [branch])).rows;

// Test 1: members cannot create sessions.
await expectErr('[1] members cannot create check-in sessions', () => save('Q', bP.id, 'Sneaky', iso(5), iso(60)), /permission/);
await expectErr('[1] members cannot insert sessions into the table', () => as('Q', `INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time, session_kind) VALUES ($1,'Sneaky',now(),now()+interval '1 hour','verification')`, [bP.id]), /row-level security/);
await expectErr('[1] outsiders cannot create sessions', () => save('X', bP.id, 'Sneaky', iso(5), iso(60)), /permission/);
await expectErr('[1] an admin of another branch cannot create sessions here', () => save('T', bP.id, 'Sneaky', iso(5), iso(60)), /permission/);

// Test 2: admins can create sessions (title, date, start, end, description).
const up = one(await expectOk('[2] admin publishes an upcoming session', () => save('P', bP.id, 'Morning assembly', iso(10), iso(70), null, 'Bring your ID card'))).id;
const act = one(await expectOk('[2] admin publishes a session that is open now', () => save('P', bP.id, 'Staff meeting', iso(-1), iso(30)))).id;
const row = one(await db.query(`SELECT branch_id, created_by, includes_all_members, notes, session_kind FROM public.schedule_sessions WHERE id=$1`, [up]));
ok(row.branch_id === bP.id && row.created_by === ids.P && row.includes_all_members && row.notes === 'Bring your ID card' && row.session_kind === 'verification', '[2] session belongs to the branch it was created in', row);
await expectErr('[2] end must follow start', () => save('P', bP.id, 'Bad', iso(60), iso(10)), /after the start/);
await expectErr('[2] a session cannot be created already over', () => save('P', bP.id, 'Bad', iso(-50), iso(-1)), /future/);
await expectErr('[2] title is required', () => save('P', bP.id, '   ', iso(5), iso(60)), /title/);
const nQ = (await db.query(`SELECT title, body, data_payload FROM public.notifications WHERE user_id=$1 AND title='New check-in session'`, [ids.Q])).rows;
ok(nQ.length === 2 && nQ.some((n) => n.body.startsWith('Morning assembly · ') && /\d\d:\d\d–\d\d:\d\d/.test(n.body)) && nQ.every((n) => n.data_payload.route === '/member/check-in'), '[2] members are notified with title, date and time', nQ);
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='New check-in session'`, [ids.S])).rows.length === 0, '[2] members of other branches are not notified');

// Test 3: sessions stay in their branch.
const tOther = one(await save('T', bT.id, 'Other branch roll call', iso(-1), iso(30))).id;
const qList = await mine('Q');
ok(qList.some((s) => s.session_id === up) && qList.some((s) => s.session_id === act) && !qList.some((s) => s.session_id === tOther), '[3] member sees own branch sessions only', qList.map((s) => s.title));
ok((await mine('S')).every((s) => s.branch_id === bT.id) && (await mine('S')).length === 1, '[3] the other branch sees only its own session');
ok((await as('Q', `SELECT 1 FROM public.schedule_sessions WHERE branch_id=$1`, [bT.id])).rows.length === 0, '[3] sessions of another branch are not readable');
ok((await mine('Q', bT.id)).length === 0, '[3] asking for another branch returns nothing');
await expectErr('[3] cannot check in to another branch\'s session', () => checkIn('Q', tOther), /not an active member/);
await expectErr('[3] a session cannot be used under another branch id', () => checkIn('Q', act, bT.id), /not found/);
await expectErr('[3] another branch admin cannot see the sessions', () => as('T', `SELECT * FROM public.verification_sessions_overview($1)`, [bP.id]), /permission/);
await expectErr('[3] another branch admin cannot see who checked in', () => as('T', `SELECT * FROM public.verification_session_participants($1)`, [act]), /permission/);
await expectErr('[3] a session cannot be moved to another branch', () => as('P', `UPDATE public.schedule_sessions SET branch_id=$2 WHERE id=$1`, [up, bT.id]), /another branch|row-level security/);
ok(qList.find((s) => s.session_id === up)?.status === 'upcoming' && qList.find((s) => s.session_id === act)?.status === 'active', '[3] statuses come from server time', qList.map((s) => [s.title, s.status]));

// Test 4: no check-in before the start.
await expectErr('[4] check-in before the start is refused', () => checkIn('Q', up), /not started/);
ok((await db.query(`SELECT 1 FROM public.attendance_records WHERE session_id=$1`, [up])).rows.length === 0, '[4] nothing was recorded');

// Unrestricted check-in is gone.
await expectErr('check-in without a session is refused', () => as('Q', `SELECT public.record_attendance('check_in', $1) AS r`, [bP.id]), /Choose a check-in session/);
await expectErr('old-style check-in with no arguments is refused', () => as('Q', `SELECT public.record_attendance('check_in') AS r`), /Choose a check-in session/);
ok(one(await db.query(`SELECT count(*)::int n FROM public.schedule_sessions WHERE branch_id=$1 AND is_auto_daily`, [bP.id])).n === 0, 'no automatic daily session is created');

// Test 5: check-in works during the session.
const ci = one(await expectOk('[5] check-in while the session is active', () => checkIn('Q', act))).r;
ok(ci.success && !ci.already_recorded && ci.message === 'You have successfully checked in for Staff meeting.' && ci.session_id === act && ci.check_in_time, '[5] confirmation names the session and the time is recorded', ci);
ok((await mine('Q')).find((s) => s.session_id === act)?.checked_in_at, '[5] the member\'s list shows them as checked in');

// Test 8: no double check-in.
const again = one(await checkIn('Q', act)).r;
ok(again.already_recorded && again.message === 'You have already checked in for Staff meeting.', '[8] a second check-in is reported, not recorded', again);
ok(one(await db.query(`SELECT count(*)::int n FROM public.attendance_records WHERE session_id=$1 AND user_id=$2`, [act, ids.Q])).n === 1, '[8] exactly one record exists');

// Sessions for chosen members only.
const onlyR = one(await save('P', bP.id, 'R only', iso(-1), iso(30), [ids.R])).id;
await expectErr('a member not chosen for a session cannot check in', () => checkIn('Q', onlyR), /not for you/);
ok(!(await mine('Q')).some((s) => s.session_id === onlyR) && (await mine('R')).some((s) => s.session_id === onlyR), 'only chosen members see the session');

// Tests 10 and 11: admins see attendance and who has not checked in.
const ov = (await as('P', `SELECT * FROM public.verification_sessions_overview($1)`, [bP.id])).rows;
const ovAct = ov.find((s) => s.session_id === act);
ok(ovAct && ovAct.status === 'active' && ovAct.participants === 2 && ovAct.checked_in === 1 && ovAct.not_checked_in === 1, '[10] admin sees the attendance total', ovAct);
ok(ov.find((s) => s.session_id === up)?.status === 'upcoming' && ov.find((s) => s.session_id === onlyR)?.participants === 1, '[10] overview lists every session with its status', ov.map((s) => [s.title, s.status, s.participants]));
const parts = (await as('P', `SELECT * FROM public.verification_session_participants($1)`, [act])).rows;
const pq = parts.find((p) => p.user_id === ids.Q), pr = parts.find((p) => p.user_id === ids.R);
ok(pq?.checked_in === true && pq.checked_in_at && pr?.checked_in === false && pr.checked_in_at === null, '[10] admin sees who checked in and when', parts);
ok(parts.filter((p) => !p.checked_in).map((p) => p.user_id).join() === ids.R, '[11] admin sees who has not checked in', parts);
await expectErr('[10] members cannot see the attendance list', () => as('Q', `SELECT * FROM public.verification_session_participants($1)`, [act]), /permission/);
await expectErr('[10] members cannot see the overview', () => as('Q', `SELECT * FROM public.verification_sessions_overview($1)`, [bP.id]), /permission/);

// Tests 6 and 7: refused after the end; the session closes on its own.
const short = one(await save('P', bP.id, 'Quick roll call', iso(-1), new Date(Date.now() + 2500).toISOString())).id;
ok((await mine('R')).find((s) => s.session_id === short)?.status === 'active', '[7] session is active before its end time');
await sleep(3000);
ok((await mine('R')).find((s) => s.session_id === short)?.status === 'expired', '[7] at the end time it turns expired without anyone touching it');
await expectErr('[6] check-in after the end is refused', () => checkIn('R', short), /ended/);
ok((await as('P', `SELECT * FROM public.verification_sessions_overview($1)`, [bP.id])).rows.find((s) => s.session_id === short)?.not_checked_in === 2, '[11] after it ends, everyone who did not check in is listed as missing');
await expectErr('expired sessions cannot be extended', () => save('P', bP.id, 'Quick roll call', iso(-1), iso(30), null, null, short), /ended/);
await expectErr('expired sessions cannot be reactivated in the table', () => as('P', `UPDATE public.schedule_sessions SET end_time=now()+interval '1 hour' WHERE id=$1`, [short]), /ended/);
await expectErr('expired sessions cannot be cancelled afterwards', () => as('P', `SELECT public.cancel_verification_session($1)`, [short]), /already ended/);

// Test 9: cancelled sessions refuse attendance.
const canc = one(await save('P', bP.id, 'Fire drill', iso(-1), iso(30))).id;
await expectErr('members cannot cancel sessions', () => as('Q', `SELECT public.cancel_verification_session($1)`, [canc]), /permission/);
await expectOk('[9] admin cancels a session', () => as('P', `SELECT public.cancel_verification_session($1,'Rain')`, [canc]));
await expectErr('[9] check-in to a cancelled session is refused', () => checkIn('Q', canc), /cancelled/);
ok((await mine('Q')).find((s) => s.session_id === canc)?.status === 'cancelled', '[9] members see it as cancelled');
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='Check-in session cancelled' AND body LIKE '%Rain%'`, [ids.Q])).rows.length === 1, '[9] members are told it was cancelled');
await expectErr('[9] a cancelled session cannot be reopened', () => as('P', `UPDATE public.schedule_sessions SET status='scheduled' WHERE id=$1`, [canc]), /cannot be reopened/);
await expectErr('[9] a cancelled session cannot be edited', () => save('P', bP.id, 'Fire drill', iso(-1), iso(40), null, null, canc), /cancelled/);

// Editing rules.
await expectErr('the start of a session that has begun cannot move', () => save('P', bP.id, 'Staff meeting', iso(5), iso(45), null, null, act), /started/);
const times = async (id) => one(await db.query(`SELECT start_time, end_time FROM public.schedule_sessions WHERE id=$1`, [id]));
const actStart = (await times(act)).start_time.toISOString();
await expectOk('admin extends an active session', () => save('P', bP.id, 'Staff meeting', actStart, iso(45), null, null, act));
await expectOk('admin reschedules an upcoming session', () => save('P', bP.id, 'Morning assembly', iso(20), iso(80), null, 'Bring your ID card', up));
const nUp = (await db.query(`SELECT title FROM public.notifications WHERE user_id=$1 AND data_payload->>'session_id'=$2`, [ids.Q, up])).rows;
ok(nUp.length === 1 && nUp[0].title === 'Check-in session changed', 'a change updates the unread notification instead of adding another', nUp);
await expectErr('members cannot extend a session in the table', () => blocked('Q', `UPDATE public.schedule_sessions SET end_time=now()+interval '5 hours' WHERE id=$1 RETURNING id`, [act]));
await expectErr('members cannot change session times', () => save('Q', bP.id, 'Staff meeting', iso(-1), iso(300), null, null, act), /permission/);

// Test 13: the database blocks unauthorised attendance changes.
const qRec = one(await db.query(`SELECT id FROM public.attendance_records WHERE session_id=$1 AND user_id=$2`, [act, ids.Q])).id;
await expectErr('[13] members cannot insert attendance for someone else', () => as('Q', `INSERT INTO public.attendance_records (branch_id, session_id, user_id, check_in_time, status) VALUES ($1,$2,$3,now(),'present')`, [bP.id, act, ids.R]), /row-level security/);
await expectErr('[13] members cannot insert their own attendance directly', () => as('R', `INSERT INTO public.attendance_records (branch_id, session_id, user_id, check_in_time, status) VALUES ($1,$2,$3,now(),'present')`, [bP.id, act, ids.R]), /row-level security/);
await expectErr('[13] members cannot change another member\'s record', () => blocked('R', `UPDATE public.attendance_records SET status='absent' WHERE id=$1 RETURNING id`, [qRec]));
await expectErr('[13] members cannot change their own record', () => blocked('Q', `UPDATE public.attendance_records SET status='late', check_in_time=now()-interval '1 day' WHERE id=$1 RETURNING id`, [qRec]));
await expectErr('[13] members cannot delete records', () => blocked('Q', `DELETE FROM public.attendance_records WHERE id=$1 RETURNING id`, [qRec]));
await expectErr('[13] members cannot add themselves to a session', () => as('Q', `INSERT INTO public.session_assignments (session_id, user_id, assignment_type) VALUES ($1,$2,'verification')`, [onlyR, ids.Q]), /row-level security/);
await expectErr('[13] even admins cannot move a record to another person', () => as('P', `UPDATE public.attendance_records SET user_id=$2 WHERE id=$1`, [qRec, ids.R]), /cannot be changed/);
await expectErr('[13] or to another session', () => as('P', `UPDATE public.attendance_records SET session_id=$2 WHERE id=$1`, [qRec, up]), /cannot be changed/);
await expectErr('[13] other branch admins cannot touch the record', () => blocked('T', `UPDATE public.attendance_records SET status='absent' WHERE id=$1 RETURNING id`, [qRec]));
ok(one(await db.query(`SELECT status, user_id FROM public.attendance_records WHERE id=$1`, [qRec])).user_id === ids.Q, '[13] the record is unchanged');
await expectOk('admins can still review a record', () => as('P', `UPDATE public.attendance_records SET notes='Seen' WHERE id=$1`, [qRec]));

// Test 12: notifications follow each person's settings.
await as('Q', `SELECT public.register_push_token($1,'android')`, ['checkin-token-qqqqqqqqqqqqqqqqqqqqqq']);
await as('R', `SELECT public.register_push_token($1,'android')`, ['checkin-token-rrrrrrrrrrrrrrrrrrrrrr']);
await as('R', `INSERT INTO public.notification_settings (user_id, push_enabled, muted_categories) VALUES ($1, true, ARRAY['attendance'])`, [ids.R]);
await db.query(`UPDATE public.notifications SET push_sent_at = now() WHERE push_sent_at IS NULL`);
const eve = one(await save('P', bP.id, 'Evening check', iso(60), iso(90))).id;
const claimed = (await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows;
const cq = claimed.find((c) => c.recipient_id === ids.Q), cr = claimed.find((c) => c.recipient_id === ids.R);
ok(cq?.tokens.length === 1 && cq.push_title === 'New check-in session' && /Evening check/.test(cq.push_body), '[12] push sent to a member who allows it', cq && { ...cq, tokens: cq.tokens.length });
ok(cr && cr.tokens.length === 0, '[12] no push for a member who muted check-in notifications', cr && { ...cr, tokens: cr.tokens.length });
ok((await as('R', `SELECT 1 FROM public.notifications WHERE data_payload->>'session_id'=$1`, [eve])).rows.length === 1, '[12] the muted member still sees it in the app');
ok((await asService(`SELECT * FROM public.claim_push_notifications(50)`)).rows.length === 0, '[12] each notification is pushed once');
const eveT = await times(eve);
await expectOk('publishing again with no change sends nothing new', () => save('P', bP.id, 'Evening check', eveT.start_time.toISOString(), eveT.end_time.toISOString(), null, null, eve));
ok(one(await db.query(`SELECT count(*)::int n FROM public.notifications WHERE user_id=$1 AND data_payload->>'session_id'=$2`, [ids.Q, eve])).n === 1, '[12] no repeated notifications');

// People who leave lose access; check-out still works for the session.
const co = one(await expectOk('check-out from a session', () => as('Q', `SELECT public.record_attendance('check_out', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, NULL, NULL, $1) AS r`, [act]))).r;
ok(co.success && co.check_out_time, 'check-out time recorded', co);
await as('R', `SELECT public.leave_branch($1)`, [bP.id]);
await expectErr('a member who left cannot check in', () => checkIn('R', onlyR), /not an active member/);
ok((await mine('R')).length === 0, 'a member who left no longer sees the branch sessions');
}

// ---------------- 00022 recurring check-ins, hand-over, leaving ----------------
{
const m22 = fs.readFileSync(path.join(MIG, '00022_recurring_check_ins_and_handover.sql'), 'utf8');
await db.exec(m22); await db.exec(m22);
console.log(`[${mode}] 00022 applied twice OK`);
const ok = (c, name, extra) => c ? (pass++, console.log('  ok  ', name)) : (fail++, console.log('  FAIL', name, extra === undefined ? '' : JSON.stringify(extra)));
const bP = one(await db.query(`SELECT id, branch_code FROM public.branches WHERE name='Check-in Site'`));
const bT = one(await db.query(`SELECT id FROM public.branches WHERE name='Other Check-in Site'`)).id;
ids.V = 'a1000000-0000-0000-0000-000000000006';
await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at) VALUES ($1,'v@test.dev',now())`, [ids.V]);
await db.query(`INSERT INTO public.profiles (id, email, full_name) VALUES ($1,'v@test.dev','Member V') ON CONFLICT (id) DO NOTHING`, [ids.V]);
const rv = one(await as('V', `SELECT public.submit_membership_request($1,'{"full_name":"Member V"}'::jsonb,NULL) AS r`, [bP.branch_code])).r;
await as('P', `SELECT public.review_membership_request($1,'approved')`, [rv.id]);

const sched = (who, o) => as(who, `SELECT public.save_check_in_schedule($1,$2,$3::smallint[],$4::jsonb,$5::date,$6::date,$7,$8,$9,$10,$11) AS id`,
  [o.branch ?? bP.id, o.title ?? 'Daily roll call', o.days ?? [1, 2, 3, 4, 5, 6, 7], JSON.stringify(o.slots ?? [{ start: '00:00', end: '23:59' }]),
   o.from ?? today, o.to ?? null, o.tz ?? 'UTC', o.every ?? 1, o.members ?? null, o.notes ?? null, o.id ?? null]);
const today = new Date().toISOString().slice(0, 10);
const isoDow = (d) => ((d.getUTCDay() + 6) % 7) + 1;
const tomorrow = new Date(Date.now() + 86400000);
const sessionsOf = async (id) => (await db.query(`SELECT id, start_time, end_time, status FROM public.schedule_sessions WHERE schedule_id=$1 ORDER BY start_time`, [id])).rows;
const mine = async (who) => (await as(who, `SELECT * FROM public.my_verification_sessions($1)`, [bP.id])).rows;

// Permissions and validation.
await expectErr('members cannot create schedules', () => sched('Q', {}), /permission/);
await expectErr('admins of another branch cannot create schedules here', () => sched('T', {}), /permission/);
await expectErr('members cannot write the schedule table', () => as('Q', `INSERT INTO public.check_in_schedules (branch_id, title, days_of_week, slots, starts_on) VALUES ($1,'x','{1}','[{"start":"08:00","end":"09:00"}]',now()::date)`, [bP.id]), /permission denied/);
await expectErr('end before start is refused', () => sched('P', { slots: [{ start: '09:00', end: '08:00' }] }), /after its start/);
await expectErr('overlapping times are refused', () => sched('P', { slots: [{ start: '08:00', end: '10:00' }, { start: '09:30', end: '11:00' }] }), /overlap/);
await expectErr('at least one day', () => sched('P', { days: [] }), /day of the week/);
await expectErr('unknown time zone refused', () => sched('P', { tz: 'Mars/Olympus' }), /time zone/);
await expectErr('bad time format refused', () => sched('P', { slots: [{ start: '8am', end: '9am' }] }), /08:30/);
await expectErr('last date before first date refused', () => sched('P', { from: today, to: '2000-01-01' }), /last date/);

// Every day.
await db.query(`UPDATE public.notifications SET is_read = TRUE`);
const daily = one(await expectOk('admin creates a daily schedule', () => sched('P', { notes: 'At the gate' }))).id;
const dailyS = await sessionsOf(daily);
ok(dailyS.length === 8, 'today and the next 7 days are generated', dailyS.length);
const active = dailyS[0];
ok(new Date(active.start_time) <= new Date() && new Date(active.end_time) > new Date(), "today's session is active now");
const qList = await mine('Q');
ok(qList.filter((s) => dailyS.some((d) => d.id === s.session_id)).length === 8 && qList.find((s) => s.session_id === active.id)?.status === 'active', 'members see the generated sessions with their status');
const ci = one(await as('Q', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, NULL, NULL, $1) AS r`, [active.id])).r;
ok(ci.success && ci.message === 'You have successfully checked in for Daily roll call.', 'check-in works in a generated session', ci);
await expectErr('a generated session that has not started refuses check-in', () => as('Q', `SELECT public.record_attendance('check_in', NULL, NULL, NULL, NULL, NULL, '{}'::jsonb, NULL, NULL, $1)`, [dailyS[1].id]), /not started/);
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND title='New check-in schedule' AND body LIKE '%Every day · 00:00–23:59 (UTC)%'`, [ids.Q])).rows.length === 1, 'members are told about the schedule once, with its days and times');
await as('Q', `SELECT * FROM public.my_verification_sessions($1)`, [bP.id]);
ok((await sessionsOf(daily)).length === 8, 'opening the list again does not create duplicates');

// Every week (one day), every 2 weeks, selected days, morning and evening.
const weekly = one(await sched('P', { title: 'Weekly assembly', days: [isoDow(tomorrow)], slots: [{ start: '09:00', end: '10:00' }] })).id;
ok((await sessionsOf(weekly)).length === 1, 'a weekly schedule makes one session in the next 7 days');
const twoWeeks = one(await sched('P', { title: 'Fortnightly', days: [isoDow(tomorrow)], every: 2, from: tomorrow.toISOString().slice(0, 10), slots: [{ start: '09:00', end: '10:00' }] })).id;
ok((await sessionsOf(twoWeeks)).length === 1, 'an every-2-weeks schedule is accepted');
const nowMin = new Date().getUTCHours() * 60 + new Date().getUTCMinutes();
const twice = one(await sched('P', { title: 'Morning and evening', slots: [{ start: '06:00', end: '07:00' }, { start: '18:00', end: '19:00' }] })).id;
const expectTwice = 14 + [7 * 60, 19 * 60].filter((end) => end > nowMin).length;
ok((await sessionsOf(twice)).length === expectTwice, 'several check-in times a day (morning and evening)', [(await sessionsOf(twice)).length, expectTwice]);
const kiri = one(await sched('P', { title: 'Kiribati time', tz: 'Pacific/Kiritimati', from: tomorrow.toISOString().slice(0, 10), slots: [{ start: '09:00', end: '10:00' }] })).id;
const kTimes = (await db.query(`SELECT DISTINCT to_char(start_time AT TIME ZONE 'Pacific/Kiritimati','HH24:MI') t FROM public.schedule_sessions WHERE schedule_id=$1`, [kiri])).rows;
ok(kTimes.length === 1 && kTimes[0].t === '09:00', 'times follow the schedule\'s time zone', kTimes);
const sel = one(await sched('P', { title: 'Mon Wed Fri', days: [1, 3, 5], from: new Date(Date.now() + 2 * 86400000).toISOString().slice(0, 10), slots: [{ start: '08:00', end: '09:00' }] })).id;
ok((await sessionsOf(sel)).every((s) => [1, 3, 5].includes(isoDow(new Date(s.start_time)))) && (await sessionsOf(sel)).length >= 2, 'selected days only, from the chosen first date');
const chosen = one(await sched('P', { title: 'V only', members: [ids.V] })).id;
ok(!(await mine('Q')).some((s) => s.title === 'V only') && (await mine('V')).some((s) => s.title === 'V only'), 'a schedule for chosen members reaches only them');

// Isolation.
ok((await as('T', `SELECT 1 FROM public.check_in_schedules WHERE branch_id=$1`, [bP.id])).rows.length === 0, 'another branch cannot read the schedules');
ok((await as('Q', `SELECT 1 FROM public.check_in_schedules`)).rows.length === 0, 'members cannot read the schedule settings');
ok(!(await as('S', `SELECT * FROM public.my_verification_sessions(NULL)`)).rows.some((s) => s.branch_id === bP.id), 'generated sessions never reach another branch');
await expectErr('another branch admin cannot pause it', () => as('T', `SELECT public.set_check_in_schedule_status($1,'paused')`, [daily]), /permission/);
await expectErr('members cannot pause it', () => as('Q', `SELECT public.set_check_in_schedule_status($1,'paused')`, [daily]), /permission/);
const ov = (await as('P', `SELECT * FROM public.check_in_schedules_overview($1)`, [bP.id])).rows;
ok(ov.length === 7 && ov.find((s) => s.schedule_id === daily)?.next_start, 'admin sees the schedules with the next session', ov.map((s) => s.title));

// Edit: future sessions get the new times; the one with a check-in stays.
await expectOk('admin edits the daily schedule', () => sched('P', { id: daily, slots: [{ start: '00:00', end: '23:58' }] }));
const after = await sessionsOf(daily);
ok(after.some((s) => s.id === active.id) && after.filter((s) => s.id !== active.id).every((s) => new Date(s.end_time).getUTCMinutes() === 58), 'edits change future sessions and keep the attended one', after.length);
ok(one(await db.query(`SELECT count(*)::int n FROM public.notifications WHERE user_id=$1 AND data_payload->>'schedule_id'=$2 AND NOT is_read`, [ids.Q, daily])).n === 1, 'the change updates the unread notification instead of adding one');

// Pause, resume, cancel.
await expectOk('admin pauses the schedule', () => as('P', `SELECT public.set_check_in_schedule_status($1,'paused')`, [daily]));
const paused = await sessionsOf(daily);
ok(paused.length === 1 && paused[0].id === active.id, 'pausing removes future sessions and keeps the attended one', paused.length);
await as('Q', `SELECT * FROM public.my_verification_sessions($1)`, [bP.id]);
ok((await sessionsOf(daily)).length === 1, 'a paused schedule generates nothing');
await expectOk('admin resumes it', () => as('P', `SELECT public.set_check_in_schedule_status($1,'active')`, [daily]));
ok((await sessionsOf(daily)).length === 8, 'resuming generates the sessions again');
await expectOk('admin cancels it', () => as('P', `SELECT public.set_check_in_schedule_status($1,'cancelled')`, [daily]));
ok((await sessionsOf(daily)).length === 1, 'cancelling removes the future sessions');
await expectErr('a cancelled schedule cannot be resumed', () => as('P', `SELECT public.set_check_in_schedule_status($1,'active')`, [daily]), /cancelled/);
await expectErr('a cancelled schedule cannot be edited', () => sched('P', { id: daily }), /cancelled/);
ok(one(await db.query(`SELECT count(*)::int n FROM public.attendance_records WHERE session_id=$1`, [active.id])).n === 1, 'attendance records are kept');

// Leaving and handing over.
await expectErr('the owner cannot just leave', () => as('P', `SELECT public.leave_branch($1)`, [bP.id]), /Hand it over/);
await expectErr('only the owner can hand over', () => as('Q', `SELECT public.hand_over_branch($1,$2)`, [bP.id, ids.V]), /Only the branch owner/);
await expectErr('cannot hand over to someone outside the branch', () => as('P', `SELECT public.hand_over_branch($1,$2)`, [bP.id, ids.S]), /active member/);
await expectOk('owner hands the branch over to a member', () => as('P', `SELECT public.hand_over_branch($1,$2)`, [bP.id, ids.Q]));
ok(one(await as('Q', `SELECT public.is_branch_manager($1) AS m`, [bP.id])).m === true, 'the new admin manages the branch');
ok(one(await as('P', `SELECT public.is_branch_member($1) AS m`, [bP.id])).m === false && one(await as('P', `SELECT public.is_branch_manager($1) AS m`, [bP.id])).m === false, 'the old owner has no access any more');
await expectErr('the old owner cannot manage check-ins any more', () => sched('P', {}), /permission/);
await expectOk('the new admin can manage check-ins', () => sched('Q', { title: 'New admin schedule' }));
ok((await db.query(`SELECT 1 FROM public.notifications WHERE user_id=$1 AND category='role' AND title='You are now the branch admin'`, [ids.Q])).rows.length === 1, 'the new admin is told (and the app reloads permissions)');
ok((await db.query(`SELECT 1 FROM public.audit_logs WHERE action='branch_handed_over' AND target_id=$1`, [ids.Q])).rows.length === 1, 'the hand-over is audited');
await expectErr('the new owner cannot leave without handing over', () => as('Q', `SELECT public.leave_branch($1)`, [bP.id]), /Hand it over/);
await expectOk('an ordinary member still leaves normally', () => as('V', `SELECT public.leave_branch($1)`, [bP.id]));
ok(one(await db.query(`SELECT account_status FROM public.profiles WHERE id=$1`, [ids.V])).account_status !== 'deactivated', 'leaving does not deactivate the account');
}

console.log(`\n[${mode}] ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
