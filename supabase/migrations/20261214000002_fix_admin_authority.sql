-- ============================================================================
-- Clubset :: 2026-12-14 -- fix administrator authority (FIND-03)
--
-- FIND-03: The club_admins_write policy allows manage_settings leaders to
-- INSERT/DELETE in club_administrators, letting them appoint/remove club
-- administrators. The prevent_admin_self_appointment trigger over-blocks
-- school administrators from linking themselves.
--
-- Fix:
-- 1. Restrict club_administrators INSERT/DELETE to is_administrator() only
--    (school-wide administrators). manage_settings leaders retain club
--    leadership management (role_assignments, leadership_roles) but NOT
--    club_administrators links.
-- 2. Fix prevent_admin_self_appointment trigger to allow school admins
--    (is_administrator()) to link themselves.
--
-- The trusted authority for club_administrators links is:
--   - School administrators (is_administrator()) via direct DB or dashboard
--   - review_club() SECURITY DEFINER (provisions President role, not club_administrators)
-- Club leaders with manage_settings manage club settings, NOT administrator links.
--
-- ROLLBACK
--   Restore club_admins_write policy from 20261213000002_prevent_admin_self_appointment.sql
--   Restore prevent_admin_self_appointment trigger from same migration
-- ============================================================================

begin;

-- ============================================================================
-- 1. Restrict club_admins_write: only school administrators can manage links
-- ============================================================================

drop policy if exists club_admins_write on public.club_administrators;

create policy club_admins_write on public.club_administrators
  for all
  using (
    public.is_administrator()
  )
  with check (
    public.is_administrator()
  );

comment on policy club_admins_write on public.club_administrators is
  'Only school administrators (is_administrator()) may manage club administrator links. Club leaders with manage_settings manage role_assignments, not club_administrators.';

-- ============================================================================
-- 2. Fix prevent_admin_self_appointment trigger: allow school admins
-- ============================================================================

create or replace function public.prevent_admin_self_appointment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- School administrators (is_administrator()) may link themselves.
  -- This trigger only blocks non-administrators from self-appointment.
  if new.administrator_id = auth.uid() and not public.is_administrator() then
    raise exception 'Cannot appoint yourself as an administrator'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

comment on function public.prevent_admin_self_appointment() is
  'BEFORE INSERT guard on club_administrators: prevents self-appointment by non-administrators. School administrators (is_administrator()) may link themselves.';

commit;