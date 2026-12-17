-- ============================================================================
-- Clubset :: 2026-12-13 -- prevent administrator self-appointment
--
-- FIND-03: The club_admins_write policy allows any user with manage_settings
-- permission to INSERT into club_administrators, including themselves. This
-- lets a club leader grant themselves school-wide administrator privileges.
--
-- Fix: Add WITH CHECK clause preventing self-appointment (administrator_id
-- <> auth.uid()). Also add a BEFORE INSERT trigger for defense-in-depth with
-- a clear error message.
--
-- The trusted authority for administrator assignment is:
--   - Existing school administrators (is_administrator())
--   - The review_club() SECURITY DEFINER function (which provisions the
--     founder's President role on club approval)
-- Club leaders with manage_settings may manage club settings but NOT appoint
-- administrators.
--
-- ROLLBACK
--   Drop the trigger and function, restore the policy from
--   20260101000002_clubs.sql (WITH CHECK only checks is_administrator /
--   has_club_permission)
-- ============================================================================

begin;

-- 1. Tighten the RLS policy to prevent self-appointment
drop policy if exists club_admins_write on public.club_administrators;

create policy club_admins_write on public.club_administrators
  for all
  using (
    public.is_administrator()
    or public.has_club_permission(club_id, 'manage_settings')
  )
  with check (
    public.is_administrator()
    or public.has_club_permission(club_id, 'manage_settings')
    -- Prevent self-appointment: a user cannot insert themselves as an administrator
    and administrator_id <> auth.uid()
  );

comment on policy club_admins_write on public.club_administrators is
  'School administrators or club leaders with manage_settings may manage administrators, but cannot appoint themselves.';

-- 2. Defense-in-depth: BEFORE INSERT trigger with clear error message
create or replace function public.prevent_admin_self_appointment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- The RLS policy already blocks self-appointment, but this trigger
  -- provides a clearer error message and catches any RLS bypass.
  if new.administrator_id = auth.uid() then
    raise exception 'Cannot appoint yourself as an administrator'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists club_administrators_prevent_self_appointment on public.club_administrators;

create trigger club_administrators_prevent_self_appointment
  before insert on public.club_administrators
  for each row execute function public.prevent_admin_self_appointment();

comment on function public.prevent_admin_self_appointment() is
  'BEFORE INSERT guard on club_administrators: prevents self-appointment with a clear error. RLS policy club_admins_write is the primary enforcement.';

commit;