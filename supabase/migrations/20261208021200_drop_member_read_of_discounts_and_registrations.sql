-- Follow-up to 20261208013800_security_review_policy_and_grant_tightening.sql (2026-12-07
-- security review). That migration and its code moved every member-facing read of these
-- rows to the service role; this one removes the access they no longer need.
--
-- DESTRUCTIVE (policies and grants only, no data): drops three SELECT policies and one
-- INSERT policy, and revokes INSERT/UPDATE/DELETE on email_change_logs from anon and
-- authenticated. Safe once development carries #555 and #556, which it does: nothing
-- that reads through the member client still depends on them.
--
-- Re-runnable: DROP POLICY IF EXISTS and REVOKE are no-ops the second time.

-- S1: any signed-in member could read every member's paid registrations (user_id,
-- amount_paid, stripe_payment_intent_id, presale code). Members read their own rows
-- through "Users can view their own registrations"; spot counts and the captain
-- dashboard read with the service role.
DROP POLICY IF EXISTS "Anyone can count paid registrations" ON public.user_registrations;

-- S2: any signed-in member could list every active discount code (100% and scholarship
-- codes included) and category. Checkout validation and the member discount-usage panel
-- read them with the service role. Members keep read access to the codes on their own
-- alternate registrations and waitlist entries (existing policies).
DROP POLICY IF EXISTS "Users can read active discount codes for validation" ON public.discount_codes;
DROP POLICY IF EXISTS "Users can read active discount categories for validation" ON public.discount_categories;

-- L7: members could insert email-change audit rows with arbitrary IP and metadata, and
-- the email-change rate limit counts those rows. The routes write with the service
-- role; members keep SELECT on their own rows and admins on all rows.
DROP POLICY IF EXISTS "Users can insert own email change logs" ON public.email_change_logs;
REVOKE INSERT, UPDATE, DELETE ON public.email_change_logs FROM anon, authenticated;
