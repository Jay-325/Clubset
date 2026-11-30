-- ============================================================================
-- Clubset :: 2026-11-29 -- correct the table-privilege migration
--
-- WHY
--   20261129000000_grant_table_privileges_to_authenticated.sql looped over
--   `pg_tables` and had two gaps:
--
--   1. It granted SELECT on public.profiles to `anon`, undoing the deliberate
--      revoke in 20261107000003_restrict_profile_column_exposure.sql (VULN-003).
--      RLS still returns zero rows for `anon` today only because
--      current_school_id() is null for a signed-out caller -- i.e. the denial
--      depends on data, not on privilege. Any future policy that is true for a
--      signed-out visitor would expose the profiles table.
--
--   2. Views are not in `pg_tables`, so `authenticated` never received SELECT on
--      public.club_finances or public.finalized_attendance. Verified live:
--        set role authenticated; select * from public.club_finances;
--        -> ERROR: permission denied for view club_finances
--      src/routes/clubs/$clubId/finance.tsx and funds.tsx read club_finances, so
--      the finance summary silently rendered $0.00 for every club.
--
-- WHAT
--   * Revoke SELECT on public.profiles from `anon`. No RLS policy on any table
--     reads `profiles` as the querying role (only profiles_update_self_safe,
--     which is on profiles itself), so this cannot break a policy predicate.
--     Every legitimate reader of profiles is either `authenticated` or a
--     SECURITY DEFINER function.
--   * Grant SELECT on the two views to `authenticated`. Both are declared
--     `security_invoker = true`, so RLS on clubs/transactions/attendance still
--     decides row visibility -- the grant does not bypass row security.
--   * public.profiles_public is left alone: it is the sanctioned anon-readable
--     projection (security_invoker = false, filtered by current_school_id()).
--
-- ROLLBACK
--   grant select on table public.profiles to anon;
--   revoke select on table public.club_finances from authenticated;
--   revoke select on table public.finalized_attendance from authenticated;
-- ============================================================================

revoke select on table public.profiles from anon;

grant select on table public.club_finances to authenticated;
grant select on table public.finalized_attendance to authenticated;
