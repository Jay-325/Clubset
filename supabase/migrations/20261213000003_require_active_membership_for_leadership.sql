-- ============================================================================
-- Clubset :: 2026-12-13 -- require active membership for leadership permissions
--
-- FIND-02: The is_club_leader() and has_club_permission() functions do not
-- check whether the user has an active membership in the club. A user can
-- retain leadership permissions after their membership is removed, or be
-- assigned a leadership role without ever being a member.
--
-- Fix: Add active membership requirement to both functions. School
-- administrators (is_club_admin) are explicitly exempted -- they operate
-- school-wide and do not need club membership.
--
-- ROLLBACK
--   Restore the functions from 20260101000002_clubs.sql (without membership check)
-- ============================================================================

begin;

-- is_club_leader: require active membership
create or replace function public.is_club_leader(target_club uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.role_assignments ra
    where ra.club_id = target_club
      and ra.user_id = auth.uid()
      and exists (
        select 1 from public.memberships m
        where m.club_id = target_club
          and m.user_id = auth.uid()
          and m.status = 'active'
      )
  );
$$;

comment on function public.is_club_leader(uuid) is
  'True when the user holds a leadership role in the club AND has an active membership. School administrators are checked separately via is_club_admin().';

-- has_club_permission: require active membership (except for school admins)
create or replace function public.has_club_permission(
  target_club uuid,
  needed public.club_permission
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.role_assignments ra
    join public.leadership_roles lr on lr.id = ra.role_id
    where ra.club_id = target_club
      and ra.user_id = auth.uid()
      and needed = any (lr.permissions)
      and exists (
        select 1 from public.memberships m
        where m.club_id = target_club
          and m.user_id = auth.uid()
          and m.status = 'active'
      )
  ) or public.is_club_admin(target_club);
$$;

comment on function public.has_club_permission(uuid, public.club_permission) is
  'True when the user holds a role with the needed permission AND has an active membership in the club. School administrators (is_club_admin) bypass the membership requirement.';

commit;