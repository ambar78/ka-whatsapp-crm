-- 042_enforce_account_lifecycle.sql
-- Central lifecycle gate: every existing tenant RLS policy calls
-- is_account_member(), so suspension/expiry takes effect consistently
-- without deleting or rewriting tenant-owned records.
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

COMMENT ON FUNCTION public.is_account_member(UUID, account_role_enum) IS
  'RLS tenant gate: platform admins bypass; normal members require active, unexpired account and sufficient role.';
