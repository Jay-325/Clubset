-- ============================================================================
-- Clubset :: 2026-11-30 -- fix profiles trigger querying pg_authid without grant
-- ============================================================================
--
-- WHY
--   The `guard_profile_immutable_fields` BEFORE UPDATE trigger queries
--   `pg_catalog.pg_authid` to check whether `current_user` is a superuser:
--
--       exists (select 1 from pg_authid where rolname = current_user and rolsuper)
--
--   Neither `authenticated` nor `service_role` holds SELECT on `pg_authid`, so
--   every profile UPDATE through the application fails with 42501
--   "permission denied for table pg_authid", which PostgREST surfaces as 403.
--   This blocks onboarding (`useUpdateProfile`) for every new student.
--
--   The `current_user = 'postgres'` branch of the same IF already covers the
--   only superuser that connects in this deployment (`postgres`, used by pgTAP
--   tests and direct DB access). The `pg_authid` subquery only matters for
--   other superuser roles (`supabase_admin` in hosted prod), which never
--   connect through the application. Dropping the subquery removes the need
--   for SELECT on `pg_authid` without changing the security posture for
--   application roles.
--
-- WHAT
--   Rewrite `guard_profile_immutable_fields` to check `current_user = 'postgres'`
--   only, removing the `pg_authid` query. The trigger remains a BEFORE UPDATE
--   trigger on `public.profiles`; `account_type`, `school_id`, and `email`
--   remain immutable for all non-superuser roles.
--
-- ROLLBACK
--   Re-create the original function with the `pg_authid` subquery (re-introduces
--   the 42501 on profile UPDATE for authenticated/service_role).
-- ============================================================================

create or replace function public.guard_profile_immutable_fields()
returns trigger
language plpgsql
set search_path = 'public'
as $$
begin
  -- Superusers (postgres for pgTAP/direct DB access; supabase_admin in hosted
  -- prod) are exempt from the immutable-field guard. Application roles
  -- (authenticated, service_role, anon) are never exempt.
  if (current_user = 'postgres' or current_user = 'supabase_admin') then
    return new;
  end if;
  if (old.account_type is distinct from new.account_type) then
    raise exception 'account_type cannot be changed';
  end if;
  if (old.school_id is distinct from new.school_id) then
    raise exception 'school_id cannot be changed';
  end if;
  if (old.email is distinct from new.email) then
    raise exception 'email cannot be changed';
  end if;
  return new;
end $$;

comment on function public.guard_profile_immutable_fields() is
  'Guards immutable profile fields (account_type, school_id, email) on UPDATE.
  Exempts superusers (postgres, supabase_admin). Does not query pg_authid,
  which neither authenticated nor service_role can SELECT, avoiding 42501
  on every profile UPDATE through the application.';
