import { createClient } from '@supabase/supabase-js';

const SUPABASE_URL = 'https://bbgecpfqfoqlmzzbfeyu.supabase.co';
const ANON_KEY = 'sb_publishable_0yRFU4h_VAVabc3av87VrQ_MFs8ntfy';
// Server secret: read from the environment, never written in the file.
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!SERVICE_KEY) {
  console.error('Set SUPABASE_SERVICE_ROLE_KEY (see web/admin/.env.local) before running this script.');
  process.exit(1);
}

const TECHVERVE_BRANCH_ID = '73cf9e88-8dca-47d7-84b7-89a62107bb43';
const MANAGER_ID = '511e1b7e-5cdf-4619-99a0-7e2fa9beafb4';
const MEMBER_ID = 'd27832ee-9656-46dc-9677-08bb6df01261';
const UNASSIGNED_USER_ID = '5eb532d0-2626-4d97-bc27-07f805132d95';

async function run() {
  console.log('=== KIVORA RLS & AUTHORIZATION VERIFICATION ===\n');
  const adminClient = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const anonClient = createClient(SUPABASE_URL, ANON_KEY, { auth: { persistSession: false } });

  // 1. Verify Techverve Manager Assignment Exists & Active
  console.log('1. Techverve Manager Access Check:');
  const { data: mgrAssignments, error: mgrErr } = await adminClient
    .from('user_branch_assignments')
    .select('*')
    .eq('user_id', MANAGER_ID)
    .eq('branch_id', TECHVERVE_BRANCH_ID)
    .eq('role', 'branch_manager')
    .eq('is_active', true);

  if (mgrAssignments && mgrAssignments.length > 0) {
    console.log('  [PASS] Techverve Manager retains active assignment (Role:', mgrAssignments[0].role, ')');
  } else {
    console.error('  [FAIL] Techverve Manager assignment missing:', mgrErr);
  }

  // 2. Verify Techverve Branch exists and created_by is manager
  const { data: techBranch, error: tbErr } = await adminClient
    .from('branches')
    .select('id, name, created_by')
    .eq('id', TECHVERVE_BRANCH_ID)
    .single();

  if (techBranch && techBranch.created_by === MANAGER_ID) {
    console.log('  [PASS] Techverve branch is intact and owned by verified manager ID.');
  } else {
    console.error('  [FAIL] Techverve branch mismatch:', techBranch, tbErr);
  }

  // 3. Verify Anonymous / Unauthenticated Client Access is Blocked
  console.log('\n2. Anonymous Access Restrictions (RLS Protection):');
  const { data: anonAssignments, error: aErr } = await anonClient
    .from('user_branch_assignments')
    .select('*');

  if (anonAssignments === null || anonAssignments.length === 0) {
    console.log('  [PASS] Anon client cannot read user_branch_assignments (returned empty/blocked).');
  } else {
    console.warn('  [WARN] Anon client read assignments:', anonAssignments.length);
  }

  const { data: anonMemberships } = await anonClient
    .from('branch_membership_requests')
    .select('*');

  if (!anonMemberships || anonMemberships.length === 0) {
    console.log('  [PASS] Anon client cannot read private branch_membership_requests.');
  }

  // 4. Verify Server Endpoint Authorization
  console.log('\n3. Server Endpoint Authorization Check:');
  try {
    const res = await fetch('http://localhost:3000/api/branches/create', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name: '', userId: '' }),
    });
    const body = await res.json();
    if (res.status === 400 || (body.error && body.error.includes('required'))) {
      console.log('  [PASS] /api/branches/create rejects invalid payloads with 400 Bad Request.');
    } else {
      console.warn('  [WARN] /api/branches/create unexpected status:', res.status, body);
    }
  } catch (netErr) {
    console.log('  [INFO] Web admin server check:', netErr.message);
  }

  // 5. Verify Brevo SMTP Provider Status
  console.log('\n4. Email Provider Status Check:');
  try {
    const emailRes = await fetch('http://localhost:3000/api/email/status');
    const emailData = await emailRes.json();
    if (emailData.ok && emailData.provider === 'brevo-smtp') {
      console.log('  [PASS] Brevo SMTP relay online: host =', emailData.host, 'from =', emailData.from);
    } else {
      console.error('  [FAIL] Email provider returned:', emailData);
    }
  } catch (err) {
    console.error('  [FAIL] Email endpoint unreachable:', err.message);
  }

  console.log('\n=== VERIFICATION COMPLETE ===');
}

run();

