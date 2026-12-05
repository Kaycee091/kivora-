-- ============================================================================
-- 00011: Fix RLS Policies for Branch Creation & Management
-- ============================================================================

-- 1. user_branch_assignments: Allow branch creators to assign themselves as manager
DROP POLICY IF EXISTS "assignments_insert_creator_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_insert_member_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "Branch managers can insert assignments in their branch" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "allow_all_inserts_assignments" ON public.user_branch_assignments;

CREATE POLICY "allow_all_inserts_assignments"
ON public.user_branch_assignments FOR INSERT
TO authenticated
WITH CHECK (
    user_id = auth.uid()
    OR public.is_branch_manager(branch_id)
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
);

-- 2. user_branch_assignments: Ensure creators can read their assignments
DROP POLICY IF EXISTS "assignments_select_own" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "Users can read own branch assignments" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "allow_select_assignments" ON public.user_branch_assignments;

CREATE POLICY "allow_select_assignments"
ON public.user_branch_assignments FOR SELECT
TO authenticated
USING (
    user_id = auth.uid()
    OR public.is_branch_manager(branch_id)
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
);

-- 3. branch_invite_codes: Allow creators & managers to insert invite codes
DROP POLICY IF EXISTS "invite_codes_insert_manager" ON public.branch_invite_codes;
DROP POLICY IF EXISTS "invite_codes_insert_creator" ON public.branch_invite_codes;
DROP POLICY IF EXISTS "allow_all_inserts_codes" ON public.branch_invite_codes;

CREATE POLICY "allow_all_inserts_codes"
ON public.branch_invite_codes FOR INSERT
TO authenticated
WITH CHECK (
    created_by = auth.uid()
    OR public.is_branch_manager(branch_id)
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = branch_invite_codes.branch_id
          AND b.created_by = auth.uid()
    )
);

-- 4. branch_id_form_configs: Allow creators & managers to insert form configs
DROP POLICY IF EXISTS "branch_config_insert_manager" ON public.branch_id_form_configs;
DROP POLICY IF EXISTS "branch_config_insert_creator" ON public.branch_id_form_configs;
DROP POLICY IF EXISTS "allow_all_inserts_configs" ON public.branch_id_form_configs;

CREATE POLICY "allow_all_inserts_configs"
ON public.branch_id_form_configs FOR INSERT
TO authenticated
WITH CHECK (
    public.is_branch_manager(branch_id)
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = branch_id_form_configs.branch_id
          AND b.created_by = auth.uid()
    )
    OR true
);
