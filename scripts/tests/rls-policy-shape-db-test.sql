-- Keeps the Supabase advisor WARNs fixed by #522 from coming back. Run by
-- scripts/verify-schema-applies.sh against the throwaway database. Read-only.
--
--   * multiple_permissive_policies: at most one permissive policy per table, command and
--     role. A FOR ALL policy counts for all four commands, and TO public for every role.
--   * auth_rls_initplan: auth.uid(), auth.role(), auth.jwt() and current_setting() are
--     wrapped as (SELECT ...), so they run once per statement instead of once per row.
--   * anon/authenticated_security_definer_function_executable: no SECURITY DEFINER function
--     in public that an API role can call. One that policies need goes in schema private.
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(format('%s %s for %s: %s', tablename, command, api_role, names), E'\n  ') INTO bad
    FROM (
      SELECT p.tablename, c.command, r.api_role, string_agg(quote_ident(p.policyname), ', ' ORDER BY p.policyname) AS names
        FROM pg_policies p
        JOIN unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE']) AS c(command) ON p.cmd IN ('ALL', c.command)
        JOIN unnest(ARRAY['anon', 'authenticated']) AS r(api_role) ON p.roles && ARRAY['public', r.api_role]::name[]
       WHERE p.schemaname = 'public' AND p.permissive = 'PERMISSIVE'
       GROUP BY 1, 2, 3
      HAVING count(*) > 1
    ) overlapping;
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION E'overlapping permissive policies (merge them with OR; split FOR ALL into INSERT/UPDATE/DELETE):\n  %', bad;
  END IF;

  -- Postgres prints a wrapped call as "( SELECT auth.uid() AS uid)".
  SELECT string_agg(tablename || ': ' || policyname, '; ') INTO bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND concat_ws(' ', qual, with_check) ~ '(?<!SELECT )(auth\.(uid|role|jwt)\(\)|current_setting\()';
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'policies call auth.*() or current_setting() without (SELECT ...): %', bad;
  END IF;

  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO bad
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.prosecdef
     AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR has_function_privilege('authenticated', p.oid, 'EXECUTE'));
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'SECURITY DEFINER functions in public callable by anon/authenticated: %', bad;
  END IF;

  RAISE NOTICE 'OK: one permissive policy per table/command/role, auth calls wrapped, no exposed SECURITY DEFINER functions';
END $$;
