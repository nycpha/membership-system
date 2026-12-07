-- Security review 2026-12-07, part 1: grants, extensions and two read policies.
--
-- DESTRUCTIVE (conditional, re-runnable):
--   * DROP EXTENSION IF EXISTS pg_graphql. Installed on development only; production
--     never had it, so this is a no-op there. Nothing in the app uses GraphQL.
--   * REVOKE table privileges from anon/authenticated on three server-only tables that
--     nothing in the app reads through a signed-in client, and EXECUTE on
--     is_admin_user() from PUBLIC/anon.
--   * DROP + CREATE of the "Admins can view all users" policy on users, scoped to
--     authenticated instead of public (unchanged for signed-in users).
--
-- Safe to apply early: nothing here removes access the current code uses. The policy
-- drops that the code changes in this release make possible (S1, S2, L7) are in a
-- later migration, applied once that code is on development.

-- Members will lose the "active discount codes" policy in part 2. Their dashboard shows
-- the code on their own waitlist entries, so give them read access to exactly those codes.
DROP POLICY IF EXISTS "Users can view discount codes on their own waitlist entries" ON public.discount_codes;
CREATE POLICY "Users can view discount codes on their own waitlist entries"
  ON public.discount_codes
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.waitlists w
      WHERE w.discount_code_id = discount_codes.id
        AND w.user_id = (SELECT auth.uid())
    )
  );

-- S3: is_admin_user() is SECURITY DEFINER and was executable without signing in. It only
-- returns a boolean for the caller, but anon has no reason to call it.
--
-- Earlier migrations left it alone because the "Admins can view all users" policy is
-- TO public: policy expressions run as the querying role, so revoking anon's EXECUTE
-- would make every anon read of public.users fail with "permission denied for function".
-- An anonymous caller can never be an admin, so scope that policy to authenticated first
-- (same name, same condition for signed-in users); anon then never evaluates it.
DROP POLICY IF EXISTS "Admins can view all users" ON public.users;
CREATE POLICY "Admins can view all users" ON public.users FOR ALL TO authenticated
  USING ((SELECT public.is_admin_user()));

-- authenticated must keep EXECUTE: the users admin policy above runs as the caller. On a
-- database rebuilt from migrations it held EXECUTE only through PUBLIC, so grant it
-- explicitly before that is revoked. It is SECURITY DEFINER with a fixed search_path and
-- returns only whether the caller is an admin.
-- lint-ok: required by the "Admins can view all users" RLS policy; returns the caller's own admin flag only
GRANT EXECUTE ON FUNCTION public.is_admin_user() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin_user() TO service_role;
REVOKE EXECUTE ON FUNCTION public.is_admin_user() FROM PUBLIC, anon;

-- S4: server-only tables with RLS enabled and no policies. RLS already returns nothing to
-- the API roles; revoking the grants means a future permissive policy cannot expose them.
-- Nothing in the app reads them through a signed-in client.
REVOKE ALL ON public.magic_link_tokens FROM anon, authenticated;
REVOKE ALL ON public.login_attempts FROM anon, authenticated;
REVOKE ALL ON public.access_code_usage FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.magic_link_tokens TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.login_attempts TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.access_code_usage TO service_role;

-- S5 / daily health check: pg_graphql on development exposes the schema of 47 tables and
-- views to anon and authenticated over /graphql/v1. Production does not have it.
DROP EXTENSION IF EXISTS pg_graphql;
