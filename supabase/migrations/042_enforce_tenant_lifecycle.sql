-- 042_enforce_tenant_lifecycle.sql
-- Enforce tenant suspension/expiry in the shared RLS membership helper.
-- Platform admins retain access for support and reactivation.
CREATE OR REPLACE FUNCTION public.is_account_member(
  target_account_id UUID,
  min_role account_role_enum DEFAULT 'viewer'
) RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    public.is_platform_admin()
    OR EXISTS (
      SELECT 1
      FROM public.profiles p
      JOIN public.accounts a ON a.id = p.account_id
      WHERE p.user_id = auth.uid()
        AND p.account_id = target_account_id
        AND a.status = 'active'
        AND (a.expires_at IS NULL OR a.expires_at > NOW())
        AND CASE p.account_role
              WHEN 'owner'  THEN 4
              WHEN 'admin'  THEN 3
              WHEN 'agent'  THEN 2
              WHEN 'viewer' THEN 1
            END
          >=
            CASE min_role
              WHEN 'owner'  THEN 4
              WHEN 'admin'  THEN 3
              WHEN 'agent'  THEN 2
              WHEN 'viewer' THEN 1
            END
    );
$$;
ALTER FUNCTION public.is_account_member(UUID, account_role_enum) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.is_account_member(UUID, account_role_enum)
  TO authenticated, service_role;

-- Allow platform administrators to list and update tenant metadata even
-- after the tenant has been suspended or expired. Tenant users retain the
-- existing admin-only update permission while active.
DROP POLICY IF EXISTS accounts_select ON public.accounts;
CREATE POLICY accounts_select ON public.accounts
  FOR SELECT USING (
    public.is_platform_admin() OR public.is_account_member(id)
  );
DROP POLICY IF EXISTS accounts_update ON public.accounts;
CREATE POLICY accounts_update ON public.accounts
  FOR UPDATE USING (
    public.is_platform_admin() OR public.is_account_member(id, 'admin')
  )
  WITH CHECK (
    public.is_platform_admin() OR public.is_account_member(id, 'admin')
  );

COMMENT ON FUNCTION public.is_account_member(UUID, account_role_enum) IS
  'Tenant membership and lifecycle guard. Suspended/expired tenants are denied by RLS; platform administrators retain recovery access.';
