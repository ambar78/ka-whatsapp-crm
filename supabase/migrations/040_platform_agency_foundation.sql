-- 040_platform_agency_foundation.sql
-- Agency/reseller tenancy foundation. Existing account IDs and data remain intact.
-- Platform administrators are provisioned explicitly by a trusted operator:
-- INSERT INTO public.platform_admins (user_id) VALUES ('<auth.users.id>');
-- Never expose platform_admins to normal authenticated clients.

CREATE TABLE IF NOT EXISTS public.platform_admins (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.platform_admins ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.is_platform_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.platform_admins pa WHERE pa.user_id = auth.uid()
  );
$$;
ALTER FUNCTION public.is_platform_admin() OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated, service_role;

-- Lifecycle and entitlement metadata belongs to the tenant account. Suspending
-- or expiring an account never deletes its data.
ALTER TABLE public.accounts
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'suspended', 'expired')),
  ADD COLUMN IF NOT EXISTS plan_code TEXT NOT NULL DEFAULT 'starter',
  ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS usage_limits JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS branding JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS idx_accounts_status_expiry
  ON public.accounts(status, expires_at);

CREATE TABLE IF NOT EXISTS public.agency_client_accounts (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  agency_account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE RESTRICT,
  client_account_id UUID NOT NULL UNIQUE REFERENCES public.accounts(id) ON DELETE RESTRICT,
  plan_code TEXT NOT NULL DEFAULT 'starter',
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'suspended', 'expired')),
  starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ,
  custom_domain TEXT,
  branding JSONB NOT NULL DEFAULT '{}'::jsonb,
  usage_limits JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT agency_client_accounts_distinct_accounts
    CHECK (agency_account_id <> client_account_id)
);
CREATE INDEX IF NOT EXISTS idx_agency_client_accounts_agency
  ON public.agency_client_accounts(agency_account_id);
CREATE INDEX IF NOT EXISTS idx_agency_client_accounts_lifecycle
  ON public.agency_client_accounts(status, expires_at);

ALTER TABLE public.agency_client_accounts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS agency_client_accounts_select ON public.agency_client_accounts;
CREATE POLICY agency_client_accounts_select ON public.agency_client_accounts
  FOR SELECT USING (
    public.is_platform_admin()
    OR public.is_account_member(agency_account_id)
    OR public.is_account_member(client_account_id)
  );
DROP POLICY IF EXISTS agency_client_accounts_insert ON public.agency_client_accounts;
CREATE POLICY agency_client_accounts_insert ON public.agency_client_accounts
  FOR INSERT WITH CHECK (
    public.is_platform_admin()
    OR public.is_account_member(agency_account_id, 'owner')
  );
DROP POLICY IF EXISTS agency_client_accounts_update ON public.agency_client_accounts;
CREATE POLICY agency_client_accounts_update ON public.agency_client_accounts
  FOR UPDATE USING (
    public.is_platform_admin()
    OR public.is_account_member(agency_account_id, 'owner')
  ) WITH CHECK (
    public.is_platform_admin()
    OR public.is_account_member(agency_account_id, 'owner')
  );
DROP POLICY IF EXISTS agency_client_accounts_delete ON public.agency_client_accounts;
CREATE POLICY agency_client_accounts_delete ON public.agency_client_accounts
  FOR DELETE USING (
    public.is_platform_admin()
    OR public.is_account_member(agency_account_id, 'owner')
  );

DROP TRIGGER IF EXISTS set_updated_at ON public.agency_client_accounts;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.agency_client_accounts
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Append-only audit trail for platform/agency lifecycle operations.
CREATE TABLE IF NOT EXISTS public.platform_audit_logs (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  actor_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  agency_account_id UUID REFERENCES public.accounts(id) ON DELETE SET NULL,
  client_account_id UUID REFERENCES public.accounts(id) ON DELETE SET NULL,
  action TEXT NOT NULL,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_platform_audit_logs_client_created
  ON public.platform_audit_logs(client_account_id, created_at DESC);
ALTER TABLE public.platform_audit_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS platform_audit_logs_select ON public.platform_audit_logs;
CREATE POLICY platform_audit_logs_select ON public.platform_audit_logs
  FOR SELECT USING (
    public.is_platform_admin()
    OR (agency_account_id IS NOT NULL AND public.is_account_member(agency_account_id, 'owner'))
  );
-- No client INSERT/UPDATE/DELETE policies: writes are reserved for trusted
-- server-side operations using the service role.

COMMENT ON TABLE public.agency_client_accounts IS
  'Maps agency tenant accounts to client tenant accounts; client data remains isolated by existing account-scoped RLS.';
COMMENT ON COLUMN public.accounts.status IS
  'Tenant lifecycle status. Suspended/expired accounts are retained, never cascade-deleted.';
