-- ============================================================================
-- Clubset :: 2026-11-29 -- grant table-level privileges to authenticated/anon
--
-- WHY
--   The `authenticated` role holds table-level SELECT/INSERT/UPDATE/DELETE on
--   only `public.profiles` and `public.profiles_public`. Every other application
--   table (`transactions`, `clubs`, `dues`, `form_responses`, `rsvps`, ...) has
--   no grant for `authenticated`. PostgreSQL evaluates table privileges BEFORE
--   RLS policies, so any table operation as `authenticated` fails with
--
--       42501: permission denied for table <table>
--
--   before RLS can be evaluated. This breaks pgTAP tests (which `set local role
--   authenticated` then perform table operations) and signed-in reads through
--   PostgREST.
--
--   The `anon` role has no table SELECT on any application table, so signed-out
--   reads return 42501 instead of 200 with zero rows (the expected result when
--   RLS policies correctly deny all rows).
--
-- WHAT
--   Grant SELECT, INSERT, UPDATE, DELETE to `authenticated` on every
--   application table in schema `public` (except `admin_allowlist` and
--   `rate_limits`, which are deliberately locked). Grant SELECT to `anon` on
--   the same set (except the same two exclusions).
--
--   RLS policies are NOT modified. They remain the source of truth for which
--   rows a role can see. Table-level privilege is a prerequisite for RLS to be
--   evaluated at all; without it, PostgreSQL short-circuits with 42501.
--
--   This matches standard Supabase behavior: `anon` and `authenticated` receive
--   default table privileges on public tables, and RLS filters rows.
--
-- EXCLUSIONS
--   * public.admin_allowlist -- developer-managed, all privileges revoked from
--     anon and authenticated (20261103000000, 20261107000002). Read only by
--     SECURITY DEFINER functions.
--   * public.rate_limits -- locked (20261111014718), all privileges revoked.
--
-- ROLLBACK
--   revoke all on table public.<each table> from authenticated, anon;
--   (restores the pre-migration state where RLS cannot be evaluated as these
--    roles, i.e. 42501 before policy evaluation)
-- ============================================================================

do $$
declare
  t record;
begin
  for t in
    select tablename
    from pg_tables
    where schemaname = 'public'
      and tablename not in ('admin_allowlist', 'rate_limits')
  loop
    execute format(
      'grant select, insert, update, delete on table public.%I to authenticated',
      t.tablename
    );
  end loop;
end $$;

do $$
declare
  t record;
begin
  for t in
    select tablename
    from pg_tables
    where schemaname = 'public'
      and tablename not in ('admin_allowlist', 'rate_limits')
  loop
    execute format('grant select on table public.%I to anon', t.tablename);
  end loop;
end $$;

comment on table public.transactions is
  'Table-level SELECT/INSERT/UPDATE/DELETE granted to authenticated; RLS policies (can_read_club, manage_finances, is_club_admin) control row visibility.';

comment on table public.clubs is
  'Table-level SELECT/INSERT/UPDATE/DELETE granted to authenticated; RLS policies (school-scoped, can_read_club) control row visibility.';
