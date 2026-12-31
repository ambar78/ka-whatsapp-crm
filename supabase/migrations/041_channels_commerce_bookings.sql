-- 041_channels_commerce_bookings.sql
-- Extensible channel, commerce and booking records, all tenant-scoped.
-- Credentials/tokens must be encrypted by the application before storage.
ALTER TABLE public.conversations
  ADD COLUMN IF NOT EXISTS channel TEXT NOT NULL DEFAULT 'whatsapp',
  ADD COLUMN IF NOT EXISTS external_conversation_id TEXT;
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'conversations_channel_check'
      AND conrelid = 'public.conversations'::regclass
  ) THEN
    ALTER TABLE public.conversations
      ADD CONSTRAINT conversations_channel_check
      CHECK (channel IN ('whatsapp', 'instagram', 'messenger', 'webchat', 'other'));
  END IF;
END $$;
CREATE INDEX IF NOT EXISTS idx_conversations_account_channel
  ON public.conversations(account_id, channel, last_message_at DESC);

CREATE TABLE IF NOT EXISTS public.connected_channels (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE CASCADE,
  provider TEXT NOT NULL CHECK (provider IN ('whatsapp', 'instagram', 'messenger')),
  external_account_id TEXT NOT NULL,
  display_name TEXT,
  encrypted_credentials TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'disconnected'
    CHECK (status IN ('connected', 'disconnected', 'error')),
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  connected_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(account_id, provider, external_account_id)
);
CREATE INDEX IF NOT EXISTS idx_connected_channels_account
  ON public.connected_channels(account_id, provider);
ALTER TABLE public.connected_channels ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS connected_channels_select ON public.connected_channels;
CREATE POLICY connected_channels_select ON public.connected_channels
  FOR SELECT USING (public.is_account_member(account_id));
DROP POLICY IF EXISTS connected_channels_modify ON public.connected_channels;
CREATE POLICY connected_channels_modify ON public.connected_channels
  FOR ALL USING (public.is_account_member(account_id, 'admin'))
  WITH CHECK (public.is_account_member(account_id, 'admin'));
DROP TRIGGER IF EXISTS set_updated_at ON public.connected_channels;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.connected_channels
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TABLE IF NOT EXISTS public.commerce_integrations (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE CASCADE,
  provider TEXT NOT NULL CHECK (provider IN ('shopify', 'woocommerce', 'razorpay', 'stripe', 'webhook')),
  external_account_id TEXT,
  encrypted_credentials TEXT,
  status TEXT NOT NULL DEFAULT 'disconnected'
    CHECK (status IN ('connected', 'disconnected', 'error')),
  settings JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_commerce_integrations_account
  ON public.commerce_integrations(account_id, provider);
ALTER TABLE public.commerce_integrations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS commerce_integrations_select ON public.commerce_integrations;
CREATE POLICY commerce_integrations_select ON public.commerce_integrations
  FOR SELECT USING (public.is_account_member(account_id));
DROP POLICY IF EXISTS commerce_integrations_modify ON public.commerce_integrations;
CREATE POLICY commerce_integrations_modify ON public.commerce_integrations
  FOR ALL USING (public.is_account_member(account_id, 'admin'))
  WITH CHECK (public.is_account_member(account_id, 'admin'));
DROP TRIGGER IF EXISTS set_updated_at ON public.commerce_integrations;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.commerce_integrations
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TABLE IF NOT EXISTS public.commerce_orders (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE CASCADE,
  integration_id UUID REFERENCES public.commerce_integrations(id) ON DELETE SET NULL,
  contact_id UUID REFERENCES public.contacts(id) ON DELETE SET NULL,
  external_order_id TEXT NOT NULL,
  order_number TEXT,
  status TEXT NOT NULL DEFAULT 'pending',
  currency TEXT NOT NULL DEFAULT 'INR',
  total_amount NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  checkout_url TEXT,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  ordered_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(account_id, external_order_id)
);
CREATE INDEX IF NOT EXISTS idx_commerce_orders_account_created
  ON public.commerce_orders(account_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_commerce_orders_account_status
  ON public.commerce_orders(account_id, status);
ALTER TABLE public.commerce_orders ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS commerce_orders_select ON public.commerce_orders;
CREATE POLICY commerce_orders_select ON public.commerce_orders
  FOR SELECT USING (public.is_account_member(account_id));
DROP POLICY IF EXISTS commerce_orders_modify ON public.commerce_orders;
CREATE POLICY commerce_orders_modify ON public.commerce_orders
  FOR ALL USING (public.is_account_member(account_id, 'agent'))
  WITH CHECK (public.is_account_member(account_id, 'agent'));
DROP TRIGGER IF EXISTS set_updated_at ON public.commerce_orders;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.commerce_orders
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE TABLE IF NOT EXISTS public.bookings (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE CASCADE,
  contact_id UUID REFERENCES public.contacts(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  description TEXT,
  starts_at TIMESTAMPTZ NOT NULL,
  ends_at TIMESTAMPTZ NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'UTC',
  status TEXT NOT NULL DEFAULT 'scheduled'
    CHECK (status IN ('scheduled', 'confirmed', 'cancelled', 'completed', 'no_show')),
  external_event_id TEXT,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (ends_at > starts_at)
);
CREATE INDEX IF NOT EXISTS idx_bookings_account_starts
  ON public.bookings(account_id, starts_at);
ALTER TABLE public.bookings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS bookings_select ON public.bookings;
CREATE POLICY bookings_select ON public.bookings
  FOR SELECT USING (public.is_account_member(account_id));
DROP POLICY IF EXISTS bookings_modify ON public.bookings;
CREATE POLICY bookings_modify ON public.bookings
  FOR ALL USING (public.is_account_member(account_id, 'agent'))
  WITH CHECK (public.is_account_member(account_id, 'agent'));
DROP TRIGGER IF EXISTS set_updated_at ON public.bookings;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

COMMENT ON COLUMN public.connected_channels.encrypted_credentials IS
  'Application-encrypted provider credentials; never store plaintext access tokens.';
COMMENT ON TABLE public.commerce_orders IS
  'Tenant-isolated order and checkout events mirrored from connected commerce providers.';
