-- ============================================================================
-- OPTIONAL one-off cleanup: branches left behind by failed branch creation.
-- ----------------------------------------------------------------------------
-- Before migration 00015, branch creation ran as several separate inserts. When
-- a later insert failed, the branch row stayed behind with no manager
-- assignment, invite code, members, requests or attendance. Those rows are
-- unusable, and the user who created them was routed to them as a "manager".
--
-- Run step 1 first and review the rows. Only then run step 2.
-- ============================================================================

-- Step 1: preview
SELECT b.id, b.name, b.created_by, b.created_at
FROM public.branches b
WHERE NOT EXISTS (SELECT 1 FROM public.user_branch_assignments a WHERE a.branch_id = b.id)
  AND NOT EXISTS (SELECT 1 FROM public.branch_invite_codes c WHERE c.branch_id = b.id)
  AND NOT EXISTS (SELECT 1 FROM public.branch_membership_requests r WHERE r.branch_id = b.id)
  AND NOT EXISTS (SELECT 1 FROM public.attendance_records ar WHERE ar.branch_id = b.id)
ORDER BY b.created_at;

-- Step 2: delete them (and organizations that end up with no branches)
-- BEGIN;
-- WITH orphan AS (
--     SELECT b.id, b.organization_id
--     FROM public.branches b
--     WHERE NOT EXISTS (SELECT 1 FROM public.user_branch_assignments a WHERE a.branch_id = b.id)
--       AND NOT EXISTS (SELECT 1 FROM public.branch_invite_codes c WHERE c.branch_id = b.id)
--       AND NOT EXISTS (SELECT 1 FROM public.branch_membership_requests r WHERE r.branch_id = b.id)
--       AND NOT EXISTS (SELECT 1 FROM public.attendance_records ar WHERE ar.branch_id = b.id)
-- ), deleted AS (
--     DELETE FROM public.branches WHERE id IN (SELECT id FROM orphan) RETURNING organization_id
-- )
-- DELETE FROM public.organizations o
-- WHERE o.id IN (SELECT organization_id FROM deleted)
--   AND NOT EXISTS (SELECT 1 FROM public.branches b WHERE b.organization_id = o.id);
-- COMMIT;
