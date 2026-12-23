-- Merge overlapping RLS policies and move is_admin_user() out of the API schema (#522).
--
-- Clears the Supabase advisor lints `multiple_permissive_policies` (166 findings on
-- production: 28 table/action pairs, repeated per role) and
-- `authenticated_security_definer_function_executable` (is_admin_user).
--
-- Postgres ORs permissive policies together and runs every one that applies to the role
-- and command. A FOR ALL admin policy next to a FOR SELECT own-rows policy therefore costs
-- two checks per read. Here each table ends up with at most one permissive policy per
-- command and role: the reads are merged with OR, and FOR ALL admin policies are split
-- into INSERT / UPDATE / DELETE so that they no longer overlap the read policy.
--
-- Nobody gains or loses access through the API. Policies that are dropped without a
-- replacement had no effect:
--   * "service role" policies (users, system_events, policy_acceptance_logs): service_role
--     has BYPASSRLS, so policies are never evaluated for it.
--   * admin write policies on payments, user_memberships and user_registrations, and admin
--     INSERT on users: authenticated holds no such grant (20261109213000).
--   * a second, identical INSERT and SELECT policy on user_survey_responses.
--
-- DESTRUCTIVE (policies and one function only, no data): drops the policies replaced here
-- and public.is_admin_user(). Safe to apply early: no code refers to a policy by name or
-- calls that function. Each replacement is created before the policies it replaces are
-- dropped, so access is never interrupted. Re-runnable.

-- -----------------------------------------------------------------------------
-- Own rows + admin. Admin writes are kept where authenticated holds the grant.
-- -----------------------------------------------------------------------------

-- discount_usage
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.discount_usage;
CREATE POLICY "Users can view own rows, admins all" ON public.discount_usage
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Users can insert own rows, admins any" ON public.discount_usage;
CREATE POLICY "Users can insert own rows, admins any" ON public.discount_usage
  FOR INSERT TO public
  WITH CHECK (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.discount_usage;
CREATE POLICY "Admins can update" ON public.discount_usage
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.discount_usage;
CREATE POLICY "Admins can delete" ON public.discount_usage
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all discount usage" ON public.discount_usage;
DROP POLICY IF EXISTS "Users can view their own discount usage" ON public.discount_usage;
DROP POLICY IF EXISTS "Users can insert their own discount usage" ON public.discount_usage;

-- registration_captains
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.registration_captains;
CREATE POLICY "Users can view own rows, admins all" ON public.registration_captains
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can insert" ON public.registration_captains;
CREATE POLICY "Admins can insert" ON public.registration_captains
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.registration_captains;
CREATE POLICY "Admins can update" ON public.registration_captains
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.registration_captains;
CREATE POLICY "Admins can delete" ON public.registration_captains
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can manage captains" ON public.registration_captains;
DROP POLICY IF EXISTS "Captains can view their assignments" ON public.registration_captains;

-- user_discount_allowances
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.user_discount_allowances;
CREATE POLICY "Users can view own rows, admins all" ON public.user_discount_allowances
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can insert" ON public.user_discount_allowances;
CREATE POLICY "Admins can insert" ON public.user_discount_allowances
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.user_discount_allowances;
CREATE POLICY "Admins can update" ON public.user_discount_allowances
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.user_discount_allowances;
CREATE POLICY "Admins can delete" ON public.user_discount_allowances
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "user_discount_allowances_admin_all" ON public.user_discount_allowances;
DROP POLICY IF EXISTS "user_discount_allowances_user_read_own" ON public.user_discount_allowances;

-- -----------------------------------------------------------------------------
-- Own rows + admin, read-only for signed-in clients: writes go through service_role.
-- -----------------------------------------------------------------------------

-- payments
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.payments;
CREATE POLICY "Users can view own rows, admins all" ON public.payments
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all payments" ON public.payments;
DROP POLICY IF EXISTS "Users can view their own payments" ON public.payments;

-- user_memberships
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.user_memberships;
CREATE POLICY "Users can view own rows, admins all" ON public.user_memberships
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all memberships" ON public.user_memberships;
DROP POLICY IF EXISTS "Users can view their own memberships" ON public.user_memberships;

-- user_registrations
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.user_registrations;
CREATE POLICY "Users can view own rows, admins all" ON public.user_registrations
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all registrations" ON public.user_registrations;
DROP POLICY IF EXISTS "Users can view their own registrations" ON public.user_registrations;

-- email_logs
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.email_logs;
CREATE POLICY "Users can view own rows, admins all" ON public.email_logs
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all email logs" ON public.email_logs;
DROP POLICY IF EXISTS "Users can view their own email logs" ON public.email_logs;

-- email_change_logs
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.email_change_logs;
CREATE POLICY "Users can view own rows, admins all" ON public.email_change_logs
  FOR SELECT TO authenticated
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all email change logs" ON public.email_change_logs;
DROP POLICY IF EXISTS "Users can view own email change logs" ON public.email_change_logs;

-- waitlists (its admin UPDATE and DELETE policies do not overlap anything and stay)
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.waitlists;
CREATE POLICY "Users can view own rows, admins all" ON public.waitlists
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can view all waitlist entries" ON public.waitlists;
DROP POLICY IF EXISTS "Users can view their own waitlist entries" ON public.waitlists;

-- -----------------------------------------------------------------------------
-- Own rows + captains of the registration + admin.
-- -----------------------------------------------------------------------------

-- alternate_selections
DROP POLICY IF EXISTS "Users can view own rows, captains their teams, admins all" ON public.alternate_selections;
CREATE POLICY "Users can view own rows, captains their teams, admins all" ON public.alternate_selections
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1
      FROM public.alternate_registrations ar
      JOIN public.registration_captains rc ON rc.registration_id = ar.registration_id
      WHERE ar.id = alternate_selections.alternate_registration_id
        AND rc.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Captains and admins can view selections" ON public.alternate_selections;
DROP POLICY IF EXISTS "Users can view their own selections" ON public.alternate_selections;

-- user_alternate_registrations
DROP POLICY IF EXISTS "Users can view own rows, captains their teams, admins all" ON public.user_alternate_registrations;
CREATE POLICY "Users can view own rows, captains their teams, admins all" ON public.user_alternate_registrations
  FOR SELECT TO public
  USING (
    (SELECT auth.uid()) = user_id
    OR EXISTS (
      SELECT 1
      FROM public.registration_captains rc
      WHERE rc.registration_id = user_alternate_registrations.registration_id
        AND rc.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins and captains can view alternate registrations" ON public.user_alternate_registrations;
DROP POLICY IF EXISTS "Users can view their own alternate registrations" ON public.user_alternate_registrations;

-- -----------------------------------------------------------------------------
-- Catalog tables: the existing "Anyone can view ..." policy already covers admin reads, so
-- only the admin writes need a policy of their own.
-- -----------------------------------------------------------------------------

-- memberships
DROP POLICY IF EXISTS "Admins can insert" ON public.memberships;
CREATE POLICY "Admins can insert" ON public.memberships
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.memberships;
CREATE POLICY "Admins can update" ON public.memberships
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.memberships;
CREATE POLICY "Admins can delete" ON public.memberships
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Only admins can modify memberships" ON public.memberships;

-- registrations
DROP POLICY IF EXISTS "Admins can insert" ON public.registrations;
CREATE POLICY "Admins can insert" ON public.registrations
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.registrations;
CREATE POLICY "Admins can update" ON public.registrations
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.registrations;
CREATE POLICY "Admins can delete" ON public.registrations
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Only admins can modify registrations" ON public.registrations;

-- seasons
DROP POLICY IF EXISTS "Admins can insert" ON public.seasons;
CREATE POLICY "Admins can insert" ON public.seasons
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.seasons;
CREATE POLICY "Admins can update" ON public.seasons
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.seasons;
CREATE POLICY "Admins can delete" ON public.seasons
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Only admins can modify seasons" ON public.seasons;

-- registration_categories
DROP POLICY IF EXISTS "Admins can insert" ON public.registration_categories;
CREATE POLICY "Admins can insert" ON public.registration_categories
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.registration_categories;
CREATE POLICY "Admins can update" ON public.registration_categories
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.registration_categories;
CREATE POLICY "Admins can delete" ON public.registration_categories
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Only admins can modify registration categories" ON public.registration_categories;

-- registration_pricing_tiers
DROP POLICY IF EXISTS "Admins can insert" ON public.registration_pricing_tiers;
CREATE POLICY "Admins can insert" ON public.registration_pricing_tiers
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.registration_pricing_tiers;
CREATE POLICY "Admins can update" ON public.registration_pricing_tiers
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.registration_pricing_tiers;
CREATE POLICY "Admins can delete" ON public.registration_pricing_tiers
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "registration_pricing_tiers_admin_only" ON public.registration_pricing_tiers;

-- -----------------------------------------------------------------------------
-- Rows owned through another table + admin.
-- -----------------------------------------------------------------------------

-- discount_codes: members see only codes on their own entries
DROP POLICY IF EXISTS "Users can view codes on own entries, admins all" ON public.discount_codes;
CREATE POLICY "Users can view codes on own entries, admins all" ON public.discount_codes
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.user_alternate_registrations uar
      WHERE uar.discount_code_id = discount_codes.id AND uar.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.waitlists w
      WHERE w.discount_code_id = discount_codes.id AND w.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can insert" ON public.discount_codes;
CREATE POLICY "Admins can insert" ON public.discount_codes
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.discount_codes;
CREATE POLICY "Admins can update" ON public.discount_codes
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.discount_codes;
CREATE POLICY "Admins can delete" ON public.discount_codes
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "discount_codes_admin_only" ON public.discount_codes;
DROP POLICY IF EXISTS "Users can view discount codes from their own registrations" ON public.discount_codes;
DROP POLICY IF EXISTS "Users can view discount codes on their own waitlist entries" ON public.discount_codes;

-- xero_invoices
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.xero_invoices;
CREATE POLICY "Users can view own rows, admins all" ON public.xero_invoices
  FOR SELECT TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.id = xero_invoices.payment_id AND p.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can insert" ON public.xero_invoices;
CREATE POLICY "Admins can insert" ON public.xero_invoices
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.xero_invoices;
CREATE POLICY "Admins can update" ON public.xero_invoices
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.xero_invoices;
CREATE POLICY "Admins can delete" ON public.xero_invoices
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "xero_invoices_admin_only" ON public.xero_invoices;
DROP POLICY IF EXISTS "xero_invoices_user_discount_access" ON public.xero_invoices;

-- xero_invoice_line_items
DROP POLICY IF EXISTS "Users can view own rows, admins all" ON public.xero_invoice_line_items;
CREATE POLICY "Users can view own rows, admins all" ON public.xero_invoice_line_items
  FOR SELECT TO public
  USING (
    EXISTS (
      SELECT 1
      FROM public.xero_invoices xi
      JOIN public.payments p ON p.id = xi.payment_id
      WHERE xi.id = xero_invoice_line_items.xero_invoice_id
        AND p.user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can insert" ON public.xero_invoice_line_items;
CREATE POLICY "Admins can insert" ON public.xero_invoice_line_items
  FOR INSERT TO public
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can update" ON public.xero_invoice_line_items;
CREATE POLICY "Admins can update" ON public.xero_invoice_line_items
  FOR UPDATE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.xero_invoice_line_items;
CREATE POLICY "Admins can delete" ON public.xero_invoice_line_items
  FOR DELETE TO public
  USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (SELECT auth.uid()) AND u.is_admin = true
    )
  );
DROP POLICY IF EXISTS "xero_invoice_line_items_admin_only" ON public.xero_invoice_line_items;
DROP POLICY IF EXISTS "xero_invoice_line_items_user_discount_access" ON public.xero_invoice_line_items;

-- -----------------------------------------------------------------------------
-- Redundant policies with nothing to replace.
-- -----------------------------------------------------------------------------

-- service_role bypasses RLS; the admin read policies stay.
DROP POLICY IF EXISTS "Service role can manage policy acceptance logs" ON public.policy_acceptance_logs;
DROP POLICY IF EXISTS "Service role can manage system events" ON public.system_events;

-- Identical to "Users can insert/view their own survey responses", which stay.
DROP POLICY IF EXISTS "Users can insert own survey responses" ON public.user_survey_responses;
DROP POLICY IF EXISTS "Users can read own survey responses" ON public.user_survey_responses;

-- -----------------------------------------------------------------------------
-- users, and is_admin_user()
-- 
-- A policy on users cannot look the caller up in users directly (infinite recursion), so it
-- calls a SECURITY DEFINER function. Policies run as the querying role, so authenticated
-- needs EXECUTE on it. PostgREST only exposes the public schema, so keeping the function in
-- `private` lets policies use it without publishing it at /rest/v1/rpc/is_admin_user.
-- -----------------------------------------------------------------------------

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE OR REPLACE FUNCTION private.is_admin_user()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM public.users
        WHERE id = auth.uid()
        AND is_admin = true
    );
END;
$function$;

REVOKE EXECUTE ON FUNCTION private.is_admin_user() FROM PUBLIC;
-- lint-ok: required by the RLS policies on public.users; not in an API schema, and returns the caller's own admin flag only
GRANT EXECUTE ON FUNCTION private.is_admin_user() TO authenticated;

-- TO authenticated: anon has no uid, so it matched no rows before either, and it must not
-- evaluate a function it cannot execute.
DROP POLICY IF EXISTS "Users can view own profile, admins all" ON public.users;
CREATE POLICY "Users can view own profile, admins all" ON public.users
  FOR SELECT TO authenticated
  USING (
    (SELECT auth.uid()) = id
    OR (SELECT private.is_admin_user())
  );
DROP POLICY IF EXISTS "Users can update own profile, admins any" ON public.users;
CREATE POLICY "Users can update own profile, admins any" ON public.users
  FOR UPDATE TO authenticated
  USING (
    (SELECT auth.uid()) = id
    OR (SELECT private.is_admin_user())
  )
  WITH CHECK (
    (SELECT auth.uid()) = id
    OR (SELECT private.is_admin_user())
  );
DROP POLICY IF EXISTS "Admins can delete" ON public.users;
CREATE POLICY "Admins can delete" ON public.users
  FOR DELETE TO authenticated
  USING (
    (SELECT private.is_admin_user())
  );
DROP POLICY IF EXISTS "Admins can view all users" ON public.users;
DROP POLICY IF EXISTS "users_service_role_all" ON public.users;
DROP POLICY IF EXISTS "Users can view their own profile" ON public.users;
DROP POLICY IF EXISTS "Users can update their own profile" ON public.users;

-- No CASCADE: if anything still depends on it, this fails and nothing is applied.
DROP FUNCTION IF EXISTS public.is_admin_user();
