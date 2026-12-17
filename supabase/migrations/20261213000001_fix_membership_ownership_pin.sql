-- ============================================================================
-- Clubset :: 2026-12-13 -- pin membership identity columns in leader updates
--
-- FIND-01: The memberships_update_leader policy allows a leader with
-- manage_membership to change a membership's user_id or club_id, effectively
-- reassigning ownership. The guard_membership_self_update trigger only
-- protects self-updates; it returns early for leaders.
--
-- Fix: Extend the existing guard_membership_self_update trigger to also
-- validate leader updates. Leaders can change status, is_priority, etc., but
-- cannot reassign the membership to a different user or club.
--
-- ROLLBACK
--   Restore the trigger from 20261026000200_fix_membership_attendance_audit.sql
--   (which only validates self-updates)
-- ============================================================================

begin;

-- Extend the existing guard_membership_self_update trigger to also
-- pin identity columns for leader updates.
create or replace function public.guard_membership_self_update()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- Staff path: manage_membership / club administrator keeps existing rights.
  if public.has_club_permission(new.club_id, 'manage_membership')
     or public.is_club_admin(new.club_id) then
    -- Identity columns are immutable for everyone, including leaders.
    if new.id <> old.id
       or new.user_id <> old.user_id
       or new.club_id <> old.club_id then
      raise exception 'Membership identity cannot be changed'
        using errcode = '42501';
    end if;
    return new;
  end if;

  -- Trusted non-user context (service_role, a SECURITY DEFINER back-office
  -- path, a seed script). RLS already governs every client path: both
  -- memberships UPDATE policies are false when auth.uid() is null, so only a
  -- role that bypasses RLS can reach this branch.
  if auth.uid() is null then
    return new;
  end if;

  -- Self-update path: student may only change their own row.
  if new.user_id <> auth.uid() then
    raise exception 'You can only change your own membership'
      using errcode = '42501';
  end if;

  -- Identity columns are immutable for the student.
  if new.id <> old.id
     or new.user_id <> old.user_id
     or new.club_id <> old.club_id then
    raise exception 'Membership identity cannot be changed'
      using errcode = '42501';
  end if;

  -- joined_at is the "accepted" marker; only staff may set it.
  if new.joined_at is distinct from old.joined_at then
    raise exception 'Only club leadership can accept a membership'
      using errcode = '42501';
  end if;

  -- The only status transition a student may perform is withdrawal.
  if new.status is distinct from old.status then
    if not (old.status in ('pending', 'active') and new.status = 'removed') then
      raise exception 'Membership status can only be changed by club leadership'
        using errcode = '42501';
    end if;
  end if;

  -- is_priority is organizational only (PRD 22), so it stays self-service.

  return new;
end;
$$;

comment on function public.guard_membership_self_update() is
  'BEFORE UPDATE guard on memberships: staff keep full control but cannot change identity columns (id, user_id, club_id); a student may only set is_priority and withdraw (pending|active -> removed). Reproduces the live-only protection in a migration.';

-- Trigger already exists from 20261026000200, but we recreate it to pick up
-- the updated function definition.
drop trigger if exists memberships_guard_self_update on public.memberships;

create trigger memberships_guard_self_update
  before update on public.memberships
  for each row execute function public.guard_membership_self_update();

comment on trigger memberships_guard_self_update on public.memberships is
  'Enforces membership identity immutability and valid self-update transitions. Applies to both leaders and students.';

commit;