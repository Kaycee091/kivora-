-- ============================================================================
-- 00014: Grant Complete Operational Table & Function Privileges
-- ============================================================================
-- Fixes PostgreSQL Error 42501 across all operational tables.
-- Grants complete access to service_role (backend administrative operations)
-- and standard CRUD permissions to authenticated users (governed by RLS policies).
-- ============================================================================

GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

-- Grant ALL to service_role
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL ROUTINES IN SCHEMA public TO service_role;

-- Grant to authenticated users for all application tables
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.organizations TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.branches TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.user_branch_assignments TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.branch_invite_codes TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.branch_membership_requests TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.branch_id_form_configs TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.email_verification_codes TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.attendance_records TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.schedule_sessions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.leave_requests TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.correction_requests TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.transfer_requests TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.notifications TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.announcements TO authenticated;

-- Ensure execute permissions on all security and helper functions
GRANT EXECUTE ON FUNCTION public.is_branch_manager(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_branch_member(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.validate_branch_invite_code(TEXT) TO authenticated, service_role, anon;
GRANT EXECUTE ON FUNCTION public.get_auth_user_by_email(TEXT) TO authenticated, service_role;

-- Ensure default privileges for any future tables created in public
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON ROUTINES TO service_role;

ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO authenticated;

-- Refresh PostgREST schema cache
NOTIFY pgrst, 'reload schema';

