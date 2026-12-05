-- ============================================================================
-- 00012: Eliminate RLS Infinite Recursion on user_branch_assignments
-- ============================================================================
-- Root Cause: Old policies on user_branch_assignments called is_branch_manager(),
-- which queried user_branch_assignments, triggering the policy again in an infinite loop (error 42P17).
-- Fix: Replace all policies on user_branch_assignments with direct, non-recursive checks.
-- ============================================================================

-- 1. Drop ALL recursive and conflicting policies on user_branch_assignments
DROP POLICY IF EXISTS "assignments_select_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_initial_branch_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_insert_member_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_update_member_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_select_own" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_insert_creator_manager" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "Branch managers can view assignments in their branch" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "Branch managers can insert assignments in their branch" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "allow_all_inserts_assignments" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "allow_select_assignments" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_select_clean" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_insert_clean" ON public.user_branch_assignments;
DROP POLICY IF EXISTS "assignments_update_clean" ON public.user_branch_assignments;

-- 2. Create clean, non-recursive policies on user_branch_assignments
-- SELECT: Users see their own assignments, OR assignments for branches they created
CREATE POLICY "assignments_select_clean"
ON public.user_branch_assignments FOR SELECT
TO authenticated
USING (
    user_id = auth.uid()
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
);

-- INSERT: Users can assign themselves (e.g. initial manager), OR branch creators can assign users
CREATE POLICY "assignments_insert_clean"
ON public.user_branch_assignments FOR INSERT
TO authenticated
WITH CHECK (
    user_id = auth.uid()
    OR EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
);

-- UPDATE: Branch creators can update assignments
CREATE POLICY "assignments_update_clean"
ON public.user_branch_assignments FOR UPDATE
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
)
WITH CHECK (
    EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = user_branch_assignments.branch_id
          AND b.created_by = auth.uid()
    )
);

-- 3. Update is_branch_manager() to check branch ownership first
CREATE OR REPLACE FUNCTION public.is_branch_manager(lookup_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = lookup_branch_id AND b.created_by = auth.uid()
    )
    OR EXISTS (
        SELECT 1 FROM public.user_branch_assignments uba
        WHERE uba.user_id = auth.uid()
          AND uba.branch_id = lookup_branch_id
          AND uba.is_active = TRUE
          AND uba.role IN ('branch_manager', 'branch_admin', 'web_admin')
    );
$$;

-- 4. Reload PostgREST schema cache
NOTIFY pgrst, 'reload schema';

