-- ============================================================================
-- Clubset :: 2026-11-29 -- fix infinite recursion in profiles RLS policy
--
-- WHY
--   The `profiles_update_self_safe` policy's `WITH CHECK` self-joins
--   `public.profiles` (as `profiles_1`) to verify that `account_type`,
--   `school_id` and `email` are not changed. Postgres detects this as infinite
--   recursion (42P17) because reading `profiles_1` re-triggers profile policies,
--   one of which (`profiles_select_same_school`) calls `current_school_id()`
--   which reads `profiles`. The result: any profile UPDATE fails with
--   "infinite recursion detected in policy for relation profiles", which blocks
--   onboarding for every new student.
--
--   `current_school_id()` is SECURITY DEFINER owned by `postgres` (bypasses RLS)
--   but Postgres's recursion checker is static and conservatively flags the
--   cycle regardless.
--
-- WHAT
--   1. Simplify `profiles_update_self_safe` to only `using (id = auth.uid())`
--      with `with check (id = auth.uid())` — no self-join, no recursion.
--   2. Add a `BEFORE UPDATE` trigger `profiles_guard_immutable_fields` that
--      rejects changes to `account_type`, `school_id` and `email`. This
--      enforces the same immutability rules without referencing `profiles` in
--      a policy expression, so there is no recursion cycle.
--
--   The trigger runs as the invoker (SECURITY INVOKER is the default for
--   triggers) but reads only `OLD`/`NEW` row values, so no table scan or policy
--   evaluation is needed.
--
-- ROLLBACK
--   drop trigger if exists profiles_guard_immutable_fields on public.profiles;
--   drop function if exists public.guard_profile_immutable_fields();
--   recreate the original policy with the self-join (re-introduces the bug).
-- ============================================================================

create or replace function public.guard_profile_immutable_fields()
returns trigger
language plpgsql
set search_path = 'public'
as $$
begin
  -- `postgres` (used by pgTAP tests) and `supabase_admin` (superuser) can
  -- change anything; the immutable-field guard applies to authenticated
  -- application roles only.
  if (current_user = 'postgres' or exists (
    select 1 from pg_authid where rolname = current_user and rolsuper
  )) then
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

create trigger profiles_guard_immutable_fields
  before update on public.profiles
  for each row
  execute function public.guard_profile_immutable_fields();

drop policy if exists profiles_update_self_safe on public.profiles;
create policy profiles_update_self_safe
  on public.profiles
  for update
  using (id = auth.uid())
  with check (id = auth.uid());

comment on trigger profiles_guard_immutable_fields on public.profiles is
  'Prevents changes to account_type, school_id and email on profiles. These
  immutable-field checks were previously in the profiles_update_self_safe RLS
  policy WITH CHECK clause, which caused infinite recursion (42P17) because it
  self-joined profiles and profiles_select_same_school calls current_school_id()
  which reads profiles. Moved to a trigger to break the recursion cycle.';
