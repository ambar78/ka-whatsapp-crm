# Agency and platform tenancy foundation

This repository now includes the first database layer for agency/reseller workspaces.

## Apply migrations

Apply the new migrations in order after the existing migration 039:

- `040_platform_agency_foundation.sql` — platform-admin registry, tenant lifecycle/plan/branding fields, agency-to-client mapping, audit log.
- `041_channels_commerce_bookings.sql` — channel connections, commerce provider connections and orders, bookings.
- `042_enforce_tenant_lifecycle.sql` — denies normal tenant access through RLS when an account is suspended or expired.

Use your normal Supabase migration workflow. Back up the database before applying migrations in production.

## Provision platform administrators

Platform-admin access is intentionally not self-service. After migration 040, a trusted database operator must add the exact existing Auth user UUID:

```sql
INSERT INTO public.platform_admins (user_id)
VALUES ('00000000-0000-0000-0000-000000000000')
ON CONFLICT (user_id) DO NOTHING;
```

Replace the example UUID with the intended operator's `auth.users.id`. Never grant this role based on an email address supplied by a client request.

## Tenant lifecycle

`accounts.status` supports `active`, `suspended`, and `expired`. The account and its business data are retained when status changes. Migration 042 makes `is_account_member` reject normal tenant sessions for suspended or expired accounts, including child records whose policies use that helper. Platform administrators retain access for recovery.

`expires_at`, `plan_code`, `usage_limits`, and `branding` store entitlement metadata. Enforcement of individual plan quotas and automated expiry processing must be implemented in application/server workflows before treating those limits as enforced.

## Agency/client mapping

`agency_client_accounts` maps one client account to one agency account. The client remains a separate account: existing account-scoped RLS continues to isolate the client's CRM data from the agency's own workspace. The mapping table exposes relationship metadata to agency owners and the client account, not the client's underlying conversations or contacts.

## Connected providers

`connected_channels` and `commerce_integrations` hold provider metadata. Credentials are represented by `encrypted_credentials` and must be encrypted/decrypted only by trusted server code using the application's secret-management/encryption facilities. Never write plaintext access tokens into these columns or return credentials to browser clients.

## Important implementation boundary

These migrations establish schema and database access foundations. They do not, by themselves, implement provider OAuth/embedded signup, Instagram/Messenger webhook ingestion, payment webhook verification, Shopify/WooCommerce sync, campaign execution, a visual automation editor, an agency admin UI, custom-domain routing, quota metering, or end-to-end tests. Those require separate application and provider integration work.
