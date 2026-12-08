-- DB-level checks for what a signed-in member may read, run by
-- scripts/verify-schema-applies.sh against the throwaway database. Everything runs in
-- one transaction that is rolled back.
--
--   * a member sees only their own user_registrations rows, not other members' paid ones;
--   * a member cannot list discount codes or categories, but still sees the code on
--     their own waitlist entry;
--   * a member cannot insert, update or delete email_change_logs rows, and can still
--     read their own;
--   * an admin session still reads all of the above.
BEGIN;

CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE OR REPLACE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS
  $$ SELECT nullif(current_setting('request.jwt.claim.role', true), '') $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;

INSERT INTO public.users (id, email, first_name, last_name)
VALUES ('00000000-0000-4000-8000-000000000021', 'member@example.test', 'Pat', 'Member'),
       ('00000000-0000-4000-8000-000000000022', 'other@example.test', 'Oli', 'Other');
INSERT INTO public.users (id, email, first_name, last_name, is_admin)
VALUES ('00000000-0000-4000-8000-000000000023', 'admin@example.test', 'Ada', 'Admin', true);

INSERT INTO public.seasons (id, name, type, start_date, end_date)
VALUES ('00000000-0000-4000-8000-0000000000a1', 'Test Season', 'fall_winter', '2026-09-01', '2027-03-31');
INSERT INTO public.registrations (id, season_id, name, type)
VALUES ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a1', 'Test Team', 'team');
INSERT INTO public.user_registrations (user_id, registration_id, payment_status)
VALUES ('00000000-0000-4000-8000-000000000021', '00000000-0000-4000-8000-0000000000a2', 'paid'),
       ('00000000-0000-4000-8000-000000000022', '00000000-0000-4000-8000-0000000000a2', 'paid');

INSERT INTO public.discount_categories (id, name, accounting_code, is_active)
VALUES ('00000000-0000-4000-8000-0000000000b1', 'Scholarship', '400', true);
INSERT INTO public.discount_codes (id, discount_category_id, code, percentage, is_active)
VALUES ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b1', 'MINE', 50, true),
       ('00000000-0000-4000-8000-0000000000b3', '00000000-0000-4000-8000-0000000000b1', 'SECRET100', 100, true);
INSERT INTO public.waitlists (user_id, registration_id, position, discount_code_id)
VALUES ('00000000-0000-4000-8000-000000000021', '00000000-0000-4000-8000-0000000000a2', 1, '00000000-0000-4000-8000-0000000000b2');

INSERT INTO public.email_change_logs (user_id, old_email, event_type)
VALUES ('00000000-0000-4000-8000-000000000021', 'member@example.test', 'request_created'),
       ('00000000-0000-4000-8000-000000000022', 'other@example.test', 'request_created');

CREATE FUNCTION pg_temp.expect_denied(label text, stmt text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN insufficient_privilege THEN
    RETURN;
  END;
  RAISE EXCEPTION 'expected permission denied: %', label;
END $$;
GRANT EXECUTE ON FUNCTION pg_temp.expect_denied(text, text) TO anon, authenticated, service_role;

-- authenticated (signed-in member) ---------------------------------------------------
DO $$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000021', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.user_registrations;
  IF n <> 1 THEN
    RAISE EXCEPTION 'member should see only their own registration (saw % rows)', n;
  END IF;

  SELECT count(*) INTO n FROM public.discount_codes WHERE code = 'SECRET100';
  IF n <> 0 THEN
    RAISE EXCEPTION 'member can list a discount code that is not theirs';
  END IF;
  SELECT count(*) INTO n FROM public.discount_codes WHERE code = 'MINE';
  IF n <> 1 THEN
    RAISE EXCEPTION 'member cannot read the code on their own waitlist entry (saw %)', n;
  END IF;
  SELECT count(*) INTO n FROM public.discount_categories;
  IF n <> 0 THEN
    RAISE EXCEPTION 'member can list discount categories (saw %)', n;
  END IF;

  PERFORM pg_temp.expect_denied('member insert email_change_logs', $s$INSERT INTO public.email_change_logs (user_id, old_email, event_type) VALUES (auth.uid(), 'member@example.test', 'request_created')$s$);
  PERFORM pg_temp.expect_denied('member update email_change_logs', $s$UPDATE public.email_change_logs SET ip_address = NULL WHERE user_id = auth.uid()$s$);
  PERFORM pg_temp.expect_denied('member delete email_change_logs', $s$DELETE FROM public.email_change_logs WHERE user_id = auth.uid()$s$);
  SELECT count(*) INTO n FROM public.email_change_logs;
  IF n <> 1 THEN
    RAISE EXCEPTION 'member should read only their own email_change_logs row (saw %)', n;
  END IF;
END $$;
RESET ROLE;

-- authenticated (signed-in admin): still reads everything -------------------------------
DO $$ BEGIN PERFORM set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000023', true); END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.user_registrations;
  IF n < 2 THEN RAISE EXCEPTION 'admin cannot read all registrations (saw %)', n; END IF;
  SELECT count(*) INTO n FROM public.discount_codes;
  IF n < 2 THEN RAISE EXCEPTION 'admin cannot read all discount codes (saw %)', n; END IF;
  SELECT count(*) INTO n FROM public.discount_categories;
  IF n < 1 THEN RAISE EXCEPTION 'admin cannot read discount categories (saw %)', n; END IF;
  SELECT count(*) INTO n FROM public.email_change_logs;
  IF n < 2 THEN RAISE EXCEPTION 'admin cannot read all email_change_logs (saw %)', n; END IF;
END $$;
RESET ROLE;

-- The removed policies must not come back.
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(tablename || ': ' || policyname, '; ') INTO bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND (policyname IN ('Anyone can count paid registrations',
                         'Users can read active discount codes for validation',
                         'Users can read active discount categories for validation',
                         'Users can insert own email change logs')
          OR (tablename = 'email_change_logs' AND cmd IN ('INSERT', 'UPDATE', 'DELETE', 'ALL')));
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'member read/write policies that were removed are back: %', bad;
  END IF;
END $$;

DO $$ BEGIN RAISE NOTICE 'OK: member reads of registrations, discounts and email change logs'; END $$;
ROLLBACK;
