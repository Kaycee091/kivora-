-- ============================================================================
-- 00013: Transactional Atomic Branch Provisioning & Privileges Alignment
-- ============================================================================
-- Guarantees atomic provisioning of Organization, Branch, Manager Assignment,
-- Branch Invite Code, and Form Configurations in a single database transaction.
-- If any operation fails, all changes are automatically rolled back by PostgreSQL.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.create_branch_atomic(
    p_name TEXT,
    p_org_type TEXT,
    p_address TEXT,
    p_contact_phone TEXT,
    p_contact_email TEXT,
    p_description TEXT,
    p_user_id UUID,
    p_invite_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_org_id UUID := gen_random_uuid();
    v_branch_id UUID := gen_random_uuid();
    v_expires_at TIMESTAMPTZ := NOW() + INTERVAL '365 days';
    v_clean_code TEXT;
    v_result JSONB;
BEGIN
    -- 1. Input Validation
    IF p_name IS NULL OR TRIM(p_name) = '' THEN
        RAISE EXCEPTION 'Branch name is required';
    END IF;

    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'User ID is required';
    END IF;

    -- Verify user profile exists
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User profile % does not exist in public.profiles', p_user_id;
    END IF;

    -- Standardize invite code
    v_clean_code := UPPER(TRIM(p_invite_code));
    IF v_clean_code IS NULL OR LENGTH(v_clean_code) < 4 THEN
        v_clean_code := 'KIV-' || LPAD(FLOOR(RANDOM() * 9000 + 1000)::TEXT, 4, '0');
    END IF;

    -- Check if invite code already exists
    IF EXISTS (SELECT 1 FROM public.branch_invite_codes WHERE UPPER(TRIM(code)) = v_clean_code) THEN
        v_clean_code := v_clean_code || '-' || FLOOR(RANDOM() * 90 + 10)::TEXT;
    END IF;

    -- 2. Insert Organization (table: id, name, organization_type, created_at)
    INSERT INTO public.organizations (
        id,
        name,
        organization_type,
        created_at
    )
    VALUES (
        v_org_id,
        TRIM(p_name) || ' Organization',
        LOWER(COALESCE(p_org_type, 'school')),
        NOW()
    );

    -- 3. Insert Branch
    INSERT INTO public.branches (
        id,
        organization_id,
        name,
        branch_code,
        description,
        address,
        contact_phone,
        contact_email,
        created_by,
        created_at
    )
    VALUES (
        v_branch_id,
        v_org_id,
        TRIM(p_name),
        v_clean_code,
        COALESCE(p_description, ''),
        p_address,
        p_contact_phone,
        p_contact_email,
        p_user_id,
        NOW()
    );

    -- 4. Insert Manager Assignment
    INSERT INTO public.user_branch_assignments (
        user_id,
        branch_id,
        role,
        is_active,
        effective_from,
        created_at
    )
    VALUES (
        p_user_id,
        v_branch_id,
        'branch_manager',
        TRUE,
        NOW(),
        NOW()
    );

    -- 5. Insert Branch Invite Code
    INSERT INTO public.branch_invite_codes (
        branch_id,
        code,
        created_by,
        allowed_roles,
        expires_at,
        is_revoked,
        used_count,
        created_at
    )
    VALUES (
        v_branch_id,
        v_clean_code,
        p_user_id,
        ARRAY['member'],
        v_expires_at,
        FALSE,
        0,
        NOW()
    );

    -- 6. Insert Default ID Form Configuration
    INSERT INTO public.branch_id_form_configs (
        branch_id,
        fields,
        created_at
    )
    VALUES (
        v_branch_id,
        '[
            {"id": "photo", "label": "Identity Photo", "type": "photo", "isRequired": true, "isEnabled": true, "order": 0},
            {"id": "full_name", "label": "Full Name", "type": "text", "isRequired": true, "isEnabled": true, "order": 1},
            {"id": "email", "label": "Email Address", "type": "email", "isRequired": true, "isEnabled": true, "order": 2},
            {"id": "phone", "label": "Phone Number", "type": "phone", "isRequired": true, "isEnabled": true, "order": 3},
            {"id": "student_id", "label": "Student / Employee ID", "type": "text", "isRequired": true, "isEnabled": true, "order": 4}
        ]'::jsonb,
        NOW()
    );

    -- 7. Build and return result object
    v_result := jsonb_build_object(
        'id', v_branch_id,
        'organization_id', v_org_id,
        'name', TRIM(p_name),
        'branch_code', v_clean_code,
        'inviteCode', v_clean_code,
        'description', COALESCE(p_description, ''),
        'address', p_address,
        'contactPhone', p_contact_phone,
        'contactEmail', p_contact_email,
        'managerId', p_user_id,
        'isActive', true
    );

    RETURN v_result;
END;
$$;

-- Grant execution permissions
GRANT EXECUTE ON FUNCTION public.create_branch_atomic(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, TEXT) TO authenticated, service_role;

-- Grant execution on essential RPC helpers to prevent 42501 permission errors
GRANT EXECUTE ON FUNCTION public.validate_branch_invite_code(TEXT) TO authenticated, service_role, anon;
GRANT EXECUTE ON FUNCTION public.is_branch_manager(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_branch_member(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.has_branch_membership_request(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.shares_active_branch_with(UUID) TO authenticated, service_role;

-- Grant comprehensive table permissions for authenticated and service_role to avoid 42501 errors
GRANT ALL ON TABLE public.organizations TO authenticated, service_role;
GRANT ALL ON TABLE public.branches TO authenticated, service_role;
GRANT ALL ON TABLE public.user_branch_assignments TO authenticated, service_role;
GRANT ALL ON TABLE public.branch_invite_codes TO authenticated, service_role;
GRANT ALL ON TABLE public.branch_membership_requests TO authenticated, service_role;
GRANT ALL ON TABLE public.branch_id_form_configs TO authenticated, service_role;
GRANT ALL ON TABLE public.profiles TO authenticated, service_role;
GRANT ALL ON TABLE public.email_verification_codes TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';

